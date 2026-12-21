# DQ9 Vita

Native PS Vita port of [DQIX Enhanced](https://github.com/sackchief/dqix-enhanced).
The current build targets the European DS release (game code `YDQP`).
It generates both CPUs' code and extracts overlays from your own cartridge dump.

## Build

Install VitaSDK, GNU Make, Python 3 and PyYAML. Set `VITASDK` to the SDK installation. Set `VITA_GL_PREFIX` to the VitaGL dependency prefix containing `include/vitaGL.h` and libraries for VitaGL, vitaShaRK, SceShaccCgExt and math-neon. The prefix built by `port/vita/deps.sh` in [sm64ds-vita](https://github.com/JackRuss9/sm64ds-vita) is compatible.

```sh
git clone https://github.com/JackRuss9/dq9-vita.git
git clone https://github.com/sackchief/dqix-enhanced.git
cd dqix-enhanced
git checkout 65fe2b5b2693741044d84fe27a731dcd510936de
git apply ../dq9-vita/patches/dqix-vita-v008.patch
git apply ../dq9-vita/patches/dqix-vita-v009-fix.patch
git apply ../dq9-vita/patches/dqix-vita-v010-textures.patch
git apply ../dq9-vita/patches/dqix-vita-v011-gpu.patch
git apply ../dq9-vita/patches/dqix-vita-v012-uploads.patch
git apply ../dq9-vita/patches/dqix-vita-v013-compositor.patch
git apply ../dq9-vita/patches/dqix-vita-v014-neon.patch
git apply ../dq9-vita/patches/dqix-vita-v015-fast-switch.patch
git apply ../dq9-vita/patches/dqix-vita-v015b-fiber-pool.patch
git apply ../dq9-vita/patches/dqix-vita-v015c-line-marks.patch
git apply ../dq9-vita/patches/dqix-vita-v016-core2-frameskip-o2.patch
git apply ../dq9-vita/patches/dqix-vita-v016b-settings.patch
git apply ../dq9-vita/patches/dqix-vita-v017-fast-memory-profile.patch
git apply ../dq9-vita/patches/dqix-vita-v018-profile-sound.patch
git apply ../dq9-vita/patches/dqix-vita-v019-tex-ring-callsites.patch
git apply ../dq9-vita/patches/dqix-vita-v020-fast-dma.patch
git apply ../dq9-vita/patches/dqix-vita-v021-geometry-core1.patch
git apply ../dq9-vita/patches/dqix-vita-v022-gxstat-no-wait.patch
git apply ../dq9-vita/patches/dqix-vita-v023-workers-awake.patch
git apply ../dq9-vita/patches/dqix-vita-v024-core-layout-sound.patch
git apply ../dq9-vita/patches/dqix-vita-v025-2d-phases.patch
git apply ../dq9-vita/patches/dqix-vita-v026-neon-hash-busy-nowait.patch
git apply ../dq9-vita/patches/dqix-vita-v027-bottom-only-3d-edge.patch
git apply ../dq9-vita/patches/dqix-vita-v028-widescreen.patch
git apply ../dq9-vita/patches/dqix-vita-v029-wide-fixes.patch
git apply ../dq9-vita/patches/dqix-vita-v030-shown-screen-sound-speed.patch
git apply ../dq9-vita/patches/dqix-vita-v031-fast-memory-2d-audio.patch
git apply ../dq9-vita/patches/dqix-vita-v032-box-test-gx-send.patch
git apply ../dq9-vita/patches/dqix-vita-v033-native-math.patch
git apply ../dq9-vita/patches/dqix-vita-v034-shadow-matrices-menu.patch
git apply ../dq9-vita/patches/dqix-vita-v035-render-thread-flat-corner.patch
git apply ../dq9-vita/patches/dqix-vita-v036-swap-core1-flat-backdrop.patch
git apply ../dq9-vita/patches/dqix-vita-v037-lazy-3d-wide-sides.patch
git apply ../dq9-vita/patches/dqix-vita-v038-skip-3d-build-gpu-timing.patch
git apply ../dq9-vita/patches/dqix-vita-v039-menu-resolution.patch
git apply ../dq9-vita/patches/dqix-vita-v040-gx-batches-rear-touch.patch
git apply ../dq9-vita/patches/dqix-vita-v041-no-wait-scene-start.patch
git apply ../dq9-vita/patches/dqix-vita-v042-no-wait-busy-gpu.patch
git apply ../dq9-vita/patches/dqix-vita-v043-profile-steps.patch
git apply ../dq9-vita/patches/dqix-vita-v044-smart-cap-2d-priority.patch
git apply ../dq9-vita/patches/dqix-vita-v045-2d-next-frame.patch
git apply ../dq9-vita/patches/dqix-vita-v046-smoother-skip.patch
git apply ../dq9-vita/patches/dqix-vita-v047-compose-small.patch
git apply ../dq9-vita/patches/dqix-vita-v048-two-pass.patch
git apply ../dq9-vita/patches/dqix-vita-v049-rt-cache.patch
git apply ../dq9-vita/patches/dqix-vita-v050-log-async.patch
git apply ../dq9-vita/patches/dqix-vita-v051-video-decoder.patch
git apply ../dq9-vita/patches/dqix-vita-v052-native-hot.patch
git apply ../dq9-vita/patches/dqix-vita-v053-char-creation.patch
git apply ../dq9-vita/patches/dqix-vita-v054-cpu-2d.patch
git apply ../dq9-vita/patches/dqix-vita-v055-geometry-cow.patch
git apply ../dq9-vita/patches/dqix-vita-v056-layouts-169.patch
git apply ../dq9-vita/patches/dqix-vita-v057-2d-b-geometry.patch
git apply ../dq9-vita/patches/dqix-vita-v058-gx-commands.patch
git apply ../dq9-vita/patches/dqix-vita-v059-gx-feed-callcache.patch
git apply ../dq9-vita/patches/dqix-vita-v060-romcache-menu.patch
git apply ../dq9-vita/patches/dqix-vita-v061-no43-pack.patch
git apply ../dq9-vita/patches/dqix-vita-v062-guard-rect.patch
git apply ../dq9-vita/patches/dqix-vita-v063-polysetup.patch
git apply ../dq9-vita/patches/dqix-vita-v064-shadowscan.patch
git apply ../dq9-vita/patches/dqix-vita-v065-feed-chunks.patch
git apply ../dq9-vita/patches/dqix-vita-v066-2dsteal-mathsave.patch
git apply ../dq9-vita/patches/dqix-vita-v067-steal-off.patch
git apply ../dq9-vita/patches/dqix-vita-v068-shared-polysetup.patch
git apply ../dq9-vita/patches/dqix-vita-v069-ps-in-2d-idle.patch
git apply ../dq9-vita/patches/dqix-vita-v070-gx-whole-neon.patch
git apply ../dq9-vita/patches/dqix-vita-v071-inplace-texvram.patch
git apply ../dq9-vita/patches/dqix-vita-v072-wdepth-neonmtx.patch
git apply ../dq9-vita/patches/dqix-vita-v073-tsort-cardnative.patch
git apply ../dq9-vita/patches/dqix-vita-v074-farplane-listcache.patch
git apply ../dq9-vita/patches/dqix-vita-v075-dsfog-lcsample.patch
git apply ../dq9-vita/patches/dqix-vita-v076-opaquesplit-deferbuild.patch
git apply ../dq9-vita/patches/dqix-vita-v077-nostutter-native3d.patch
git apply ../dq9-vita/patches/dqix-vita-v078-cores.patch
git apply ../dq9-vita/patches/dqix-vita-v079-notexwait.patch
git apply ../dq9-vita/patches/dqix-vita-v080-vbnowait.patch
git apply ../dq9-vita/patches/dqix-vita-v081-vbwatchdog.patch
git apply ../dq9-vita/patches/dqix-vita-v082-hangreport.patch
git apply ../dq9-vita/patches/dqix-vita-v083-follow3d.patch
git apply ../dq9-vita/patches/dqix-vita-v084-relfast.patch
git apply ../dq9-vita/patches/dqix-vita-v085-localregs.patch
git apply ../dq9-vita/patches/dqix-vita-v086-gamehelp2d.patch
git apply ../dq9-vita/patches/dqix-vita-v087-2dwatchdog.patch
git apply ../dq9-vita/patches/dqix-vita-v088-bclaims.patch
git apply ../dq9-vita/patches/dqix-vita-v089-shownpace.patch
git apply ../dq9-vita/patches/dqix-vita-v090-presentdiag.patch
git apply ../dq9-vita/patches/dqix-vita-v091-res3d.patch
git apply ../dq9-vita/patches/dqix-vita-v092-gpufill.patch
git apply ../dq9-vita/patches/dqix-vita-v093-shaderfix.patch
git apply ../dq9-vita/patches/dqix-vita-v094-fogcast.patch
git apply ../dq9-vita/patches/dqix-vita-v095-soundpace.patch
git apply ../dq9-vita/patches/dqix-vita-v096-evictfix.patch
git apply ../dq9-vita/patches/dqix-vita-v097-soundblock.patch
git apply ../dq9-vita/patches/dqix-vita-v098-vramfix.patch
git apply ../dq9-vita/patches/dqix-vita-v099-soundhigh.patch
git apply ../dq9-vita/patches/dqix-vita-v100-sortadpcm.patch
git apply ../dq9-vita/patches/dqix-vita-v101-p1lines.patch
git apply ../dq9-vita/patches/dqix-vita-v102-defaults.patch
bash vita/build.sh /path/to/your/dq9.nds
```

The game code is built at `-O2`; `make -f vita/build.mk GENOPT=-O1` builds the earlier `-O1` variant (`build/dq9-vita-m5-v102-o1.vpk`).

Optional LiveArea (bubble icon, background, start gate; not kept in git): put `icon0.png`, `bg.png`,
`startup.png` and `template.xml` in a folder and rebuild the package with
`make -f vita/build.mk LIVEAREA=/path/to/folder`.

Install `build/dq9-vita-m5-v102.vpk` with VitaShell. Copy the same ROM to
`ux0:data/dq9/dq9.nds`. The game writes `dq9.sav` and `dq9.log` in that directory.
An existing `boot-test.sav` is renamed on first launch if `dq9.sav` is absent.

## Controls

- Left stick for directional game input.
- D-pad Right + Square opens the display options, including optional 3D texture smoothing.
- D-pad Left + Circle opens the experience and gold multipliers.
- Start + Select exits.

The display options also hold "Cambio rápido de hilos" (v015, on by default; applied at the next start). See [NOTES.md](NOTES.md) for the current state, measurements and plan.

The experimental GPU renderer rasterizes 3D at the selected resolution and mixes both screens’ layers through VitaGL. The CPU still decodes DS tile and sprite data and handles framebuffer captures. Fog, edge marking, wireframe and shadow polygons are pending in the GPU backend. The software renderer draws at DS resolution.

The GPU path uses the console’s `libshacccg.suprx`. Hold L during startup to force the software graphics path. The log records sampled CPU, audio and graphics timings, GPU upload sizes and the core running the audio output thread. Start at 1x for performance comparisons.

The [Vita patch](patches/dqix-vita-v008.patch) is provided under the upstream
[GPLv3 license](LICENSES/GPL-3.0.txt). This repository carries the source patch
and build instructions. The build generates the ROM-derived files locally.


Desde la v093, vitaGL (commit 7635e3c) lleva `patches/vitagl-no-cache-on-failed-compile.patch`: compílalo con `HAVE_SHARK_LOG=1 HAVE_SHADER_CACHE=1 NO_DEBUG=1` y pasa su prefijo en `VITA_GL_PREFIX`.
