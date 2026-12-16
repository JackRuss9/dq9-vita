#!/bin/sh
# v033: checks the native math (runtime/io.c, wrap_fx_div ... wrap_vec_norm) against the
# game's own recompiled functions, on the PC, 2 million random inputs per function.
# Run from the dqix-enhanced folder after a build (it needs build/recomp/main_12.c, made
# from your ROM: nothing from the game is kept here).  Prints "mismatches: 0 of 10000000".
set -e
D=$(mktemp -d)
python3 - "$D/t.c" <<'PY'
import re, sys
t = open('build/recomp/main_12.c').read()
src = ''
for a in ['020c2c04','020c2c14','020c2c6c','020c2cd4','020c2d00','020c2ec8','020c2f28','020c3040']:
    m = re.search(r'void fn_main_%s_orig\(Cpu\* c\) \{.*?\n\}\n' % a, t, re.S) or re.search(r'void fn_main_%s\(Cpu\* c\) \{.*?\n\}\n' % a, t, re.S)
    src += m.group(0).replace('fn_main_%s_orig(' % a, 'o_%s(' % a).replace('void fn_main_%s(' % a, 'void o_%s(' % a) + '\n'
src = re.sub(r'fn_main_([0-9a-f]{8})\(c\)', r'o_\1(c)', src)
cpu = open('runtime/cpu.h').read()
helpers = cpu[cpu.index('static inline uint32_t add_s'):cpu.index('static inline uint32_t nz')] + \
    'static inline uint32_t nz(Cpu* c, uint32_t r) { c->n = r >> 31; c->z = r == 0; return r; }\n'
io = open('runtime/io.c').read()
mathc = io[io.index('void math_div(void) {'):io.index('/* ---------------------------------------------------------------- ARM9 registers */')]
mathc = re.sub(r'#ifdef __vita__\nint g_vita_native_math = 1;\n#else\nint g_vita_native_math = 0;\n#endif', 'int g_vita_native_math = 1;', mathc)
mathc = re.sub(r'void wrap_(\w+)_orig\(Cpu\* c\);', '', mathc)
for n, a in [('fx_div','020c2c04'),('fx_sqrt','020c2c14'),('vec_len','020c2ec8'),('vec_norm','020c2f28'),('vec_dist','020c3040')]:
    mathc = mathc.replace('wrap_%s_orig(c)' % n, 'o_%s(c)' % a)
hdr = r'''
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <math.h>
typedef struct Cpu { uint32_t r[16]; uint32_t n,z,cf,v,q; } Cpu;
uint8_t g_io[0x2000]; uint8_t ram[0x10000];
#define IO16(o) (*(uint16_t*)&g_io[o])
#define RECOMP_ENTER(x)
#define RECOMP_CYC(x)
#define RECOMP_LOOP()
#define COND_NE (!c->z)
#define COND_LT (c->n != c->v)
#define COND_LE (c->z || c->n != c->v)
void math_div(void); void math_sqrt(void);
static uint8_t* P(uint32_t a){ if ((a>>24)==4) return &g_io[a&0x1FFF]; return &ram[a&0xFFFF]; }
static void io_after(uint32_t a){ if((a>>24)!=4) return; uint32_t o=a&0x1FFF; if(o==0x280||o==0x290||o==0x294||o==0x298||o==0x29C) math_div(); if(o==0x2B0||o==0x2B8||o==0x2BC) math_sqrt(); }
static uint32_t mem_read32(uint32_t a){ uint32_t v; memcpy(&v,P(a&~3u),4); return v; }
static uint32_t mem_read16(uint32_t a){ uint16_t v; memcpy(&v,P(a&~1u),2); return v; }
static uint32_t ldr_word(uint32_t a){ return mem_read32(a); }
static void mem_write32(uint32_t a,uint32_t v){ memcpy(P(a&~3u),&v,4); io_after(a&~3u); }
static void mem_write16(uint32_t a,uint16_t v){ memcpy(P(a&~1u),&v,2); io_after(a&~1u); }
'''
main = r'''
static uint64_t rs=88172645463325252ull;
static uint32_t rnd(void){ rs^=rs<<13; rs^=rs>>7; rs^=rs<<17; uint32_t v=(uint32_t)rs; switch(rs>>60&7){case 0:return v>>((rs>>40)&31); case 1: return -(int32_t)(v>>((rs>>40)&31)); case 2: return (rs>>50&1)?0:1; default: return v;} }
int main(void){
  long bad=0;
  for (int it=0; it<2000000; it++) {
    uint32_t v[6]; for (int k=0;k<6;k++) v[k]=rnd();
    for (int f=0; f<5; f++) {
      Cpu A={0},B; static uint8_t ioA[0x2000], ramA[0x10000];
      memset(g_io,0,sizeof g_io); memset(ram,0,sizeof ram); memcpy(&ram[0x100],v,24);
      A.r[13]=0x8000; A.r[0]=0x100; A.r[1]=0x10C;
      if(f==0){A.r[0]=v[0];A.r[1]=v[1];} if(f==1)A.r[0]=v[0]; if(f==3)A.r[1]=(it&1)?0x100:0x200;
      B=A;
      void (*o[5])(Cpu*)={o_020c2c04,o_020c2c14,o_020c2ec8,o_020c2f28,o_020c3040};
      void (*w[5])(Cpu*)={wrap_fx_div,wrap_fx_sqrt,wrap_vec_len,wrap_vec_norm,wrap_vec_dist};
      o[f](&A); memcpy(ioA,g_io,sizeof ioA); memcpy(ramA,ram,sizeof ramA);
      memset(g_io,0,sizeof g_io); memset(ram,0,sizeof ram); memcpy(&ram[0x100],v,24);
      w[f](&B);
      if (A.r[0]!=B.r[0] || memcmp(ramA+0x100,ram+0x100,0x200) || memcmp(ioA+0x280,g_io+0x280,0x40)) {
        if (bad<10) printf("function %d, input %08x %08x %08x: r0 %08x / %08x\n",f,v[0],v[1],v[2],A.r[0],B.r[0]); bad++; }
    }
  }
  printf("mismatches: %ld of %d\n", bad, 2000000*5);
  return bad != 0;
}
'''
open(sys.argv[1], 'w').write(hdr + helpers + '\n' + src + '\n' + mathc + main)
PY
gcc -O2 -w "$D/t.c" -o "$D/t" -lm && "$D/t"
rm -rf "$D"
