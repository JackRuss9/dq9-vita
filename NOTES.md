# Estado, mediciones y plan (DQ9 Vita)

Objetivo: fps como en una DS real (30/60 según la escena) a resolución de Vita, como en Super Mario 64 DS.

## Arquitectura (resumen)

- **Juego:** recompilación estática de DQIX Enhanced. El código ARM9 y el ARM7 se generan desde la ROM
  europea (YDQP) en `build/recomp*`; ese código se compila a `-O1` (`vita/build.mk`).
- **Hilo principal:** todo corre en un solo hilo, salvo el audio, que va en CPU3.
  - La emulación avanza por scanlines (`time_advance_lines`, `runtime/io.c`): 263 por fotograma.
  - En cada línea: 2D (`gpu_render_line`, en CPU), sonido y ARM7 (`arm7_run`).
  - En la línea 192 se hace la presentación (`frontend_frame` → `vita_gpu_present`).
- **Hilos emulados:** los hilos del juego y el ARM7 son corrutinas (`vita/coro.h`).

## Versiones

### v014 (base)

Medido en la pantalla de título con la v0.13:
- **Velocidad:** 13.6 fps.
- **Profile:** 2D 14.1 ms, ARM7 11.2 ms, sonido 1.6 ms.
- **Presentación:** 56.8 ms, de los que `prepare` (comparar y subir capas) son 41 ms.

### v015 — CAMBIO RÁPIDO DE HILOS

Hasta la v014, cada corrutina era un hilo del kernel con semáforo. El ARM9 pasa al ARM7 en cada
scanline, así que eran más de 500 cambios de hilo del kernel por fotograma.
- **Ahora:** cambio de contexto en espacio de usuario, con el mismo esquema que SM64DS.
- **Opción:** "Cambio rápido de hilos" en el menú de opciones; se guarda en el 8.º campo de
  `dq9-options.cfg` y se aplica al reiniciar.
- **Log nuevo:** `v015 settings: fast_switch=N` y, cada 300 fotogramas,
  `v015 frame N: total, rest (ARM9 + presentación), switches (fast)`.

Pruebas:
1. Título y partida con la opción en Sí: comparar los fps con el log de la v014.
2. Si hay cuelgue o cierre, poner la opción en No y reiniciar.

### v015b — arreglo del cierre de la v015 y bubble

La v015 se cerraba al arrancar, en `sceIoLseek32`, la primera lectura de fichero desde una corrutina.
El kernel de la Vita solo acepta llamadas al sistema con el puntero de pila dentro de la pila del
hilo que las hace, y la v015 sacaba las pilas de las corrutinas de memoria normal.
- **Arreglo:** el juego corre en su propio hilo (`dq9_game`, núcleo 0) con una pila de 40 MB. De su
  parte baja salen las pilas de las corrutinas: 32 de 1 MB.
- **Si ese hilo no se puede crear:** el cambio rápido se desactiva solo y el juego funciona como en
  la v014.
- **Log:** `Fiber pool: ...`, `Fiber stack n/32` y `v015 settings: fast_switch=N active=N`.
- **Nombre del bubble:** "Dragon Quest IX".
- **LiveArea:** las imágenes del usuario van aparte, fuera de git.

### v015c — tamaño de pila aceptado y MARCAR CAMBIOS POR LÍNEA

Resultados de la v015b (título y comienzo, 10-15 fps):
- **Pila:** la Vita rechazó la pila de 40 MB (80028024, tamaño de pila no válido), así que el cambio
  rápido no llegó a activarse.
- **Desglose del fotograma (77-140 ms):**
  - Comparación de capas: 32 ms en todos los fotogramas, aunque no cambie nada.
  - 2D: 12-34 ms.
  - ARM7: 11 ms, con 550 cambios de hilo por fotograma.
  - Resto (código del juego + presentación): 48-87 ms.
  - Hay cortes de audio constantes.

Cambios:
- **Pila:** se prueban 32, 24, 16, 12 y 8 MB hasta que una se acepte. Las pilas de las corrutinas
  son ahora de 512 KB, y caben tantas como permita el tamaño aceptado (mínimo 6).
- **MARCAR CAMBIOS POR LÍNEA** (opción, Sí por defecto): cada línea de capa 2D se compara con lo que
  tenía al escribirla, cuando aún está en caché, y marca su capa. La presentación sube las capas
  marcadas sin comparar 2.3 MB al final del fotograma (`runtime/gpu2d.c`, `vita/gpu.c`).
  - Con la opción en No se vuelve a la comparación anterior, que en el log sale como `compare`.

## Plan (siguientes pasos, por orden de lo medido)

1. **Presentación:** la comparación y la subida de capas (`prepare`, 41 ms) se lleva casi toda la
   presentación. Usar marcas de "capa modificada" en vez de comparar 2.3 MB por fotograma, y llevar
   la composición y presentación a otro núcleo (como `sm64ds_draw` en SM64DS).
2. **2D en otro núcleo:** dibujar las líneas 2D en un hilo auxiliar a partir de una copia de los
   registros, la VRAM y la OAM.
3. **Código generado a `-O2`:** decidir según la parte "rest" que quede para el ARM9.
4. **3D:** ver el coste en escenas 3D (mapa y combate) con los logs nuevos.

## Compilar en el entorno de Claude

```sh
export VITASDK=/opt/vitasdk VITA_GL_PREFIX=<sm64ds-vita>/build/vita-deps/prefix
bash vita/build.sh dq9.nds
```

- `VITA_GL_PREFIX` sale de `port/vita/deps.sh` en sm64ds-vita.
- La compilación completa tarda ~25 min con 2 núcleos (60 MB de C generado). Después basta
  `make -f vita/build.mk -j2`.
- Nada derivado de la ROM va a GitHub: solo los parches.
