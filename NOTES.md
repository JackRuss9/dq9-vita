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

### v016 — 2D en el núcleo 2, imágenes dibujadas (como DQ4), hash por línea y -O2

Resultados de la v015c en el título: 23.6 fps (antes 15).
- **Cambio rápido:** activo, con una pila de 32 MB (57 pilas de 512 KB). El ARM7 bajó de 11 ms a
  1.4 ms.
- **Comparación de capas:** de 32 ms a 0.06 ms. La presentación bajó de 40 a 6 ms.
- **2D:** subió de 15 a 35 ms, porque comparar cada línea con la anterior lee memoria fuera de la
  caché. En escenas de juego llega a 49-56 ms, y el resto a 30-40 ms.

Cambios:
- **CAMBIOS EN CAPAS 2D** (opción): `Hash por línea` (por defecto), `Comparar línea` (v015c) o
  `Comparar todo` (v014). El hash de 64 bits de cada línea de capa evita leer memoria antigua, y una
  línea solo se escribe si cambia.
- **DIBUJO 2D EN NÚCLEO 2** (opción, Sí por defecto): cada línea se dibuja en un hilo del núcleo 2
  con una copia de los registros de los dos motores y los contadores de línea. El hilo del juego
  sigue y espera en VBlank a las últimas líneas.
  - VRAM, paletas y OAM se leen en directo; el juego las cambia en VBlank.
  - No se usa con captura de pantalla ni con el renderizador por software.
  - Log: `v016 2D core 2: N lines, game thread waited N us at VBlank`.
- **IMÁGENES DIBUJADAS** (opción): Auto (por defecto), Todas, 1 de cada 2 o 1 de cada 3.
  - Se emulan todos los fotogramas de la DS, pero solo se dibujan (2D y presentación) algunos, como
    en DQ4. Los fotogramas con captura siempre se dibujan.
  - Auto ajusta dos veces por segundo según la duración media del fotograma.
  - Los fotogramas sin dibujar se limitan a 60 por segundo.
  - El contador muestra "emulados/dibujados", y el log
    `Frame N: X FPS, drawn Y (frame skip ..., level L)`.
- **Código generado a `-O2 -fno-strict-aliasing`** (`GENOPT`, sin opción de menú). Se entrega
  también una VPK `-o1` con el código anterior para comparar.

### v016b

- **Ajustes:** las opciones guardadas por versiones anteriores a la v016 (menos de 11 campos) pasan a
  "Hash por línea".
- **Primera prueba de la v016:** no fue representativa. El usuario tenía L pulsado al arrancar, lo
  que fuerza el renderizador por software a resolución DS y sin el 2D en el núcleo 2.

### v017 — memoria rápida y perfil del juego

Resultados de la v016b:
- **Título:** 40 fps emulados (antes 23.6), 13.5 dibujados.
- **En juego:** 20-32 emulados, 7-11 dibujados. Con "Todas", 14 fps.
- **2D:** en el hilo del juego cuesta 0.8 ms, pero el juego espera al núcleo 2 entre 13 y 42 ms en
  VBlank. Seguía con `line_marks=1`: la v016 guardó el valor antiguo con el formato nuevo.
- **Fotogramas sin dibujar en juego:** 54-62 ms. El código del juego (ARM9) es ya el cuello de
  botella; el sonido se lleva 6-7.6 ms.

Cambios:
- **MEMORIA RÁPIDA** (opción, Sí por defecto): las lecturas y escrituras del juego a la RAM principal
  y a la DTCM (sus pilas) se hacen en línea (`runtime/cpu.h`).
  - El resto (E/S, VRAM, etc.) y cualquier caso con vigilancia de depuración o etiquetas de texto HD
    pasa por `mem.c` como antes, con las mismas reglas que `resolve()`.
- **PERFIL DEL JUEGO (LOG)** (opción, No por defecto): un hilo en el núcleo 1 muestrea cada 500 us
  la última función recompilada en la que entró el juego (`g_vita_cur_fn`, en `RECOMP_ENTER`). El
  log lista las 12 más vistas cada 300 fotogramas (`vita/prof.c`).
- **Ajustes:** campo de versión (17). Los ajustes de versiones anteriores pasan a "Hash por línea".

### v018 — perfil por categorías y mezcla de sonido rápida

Resultados de la v017:
- **Título:** 49.6 fps emulados (antes 40), 16.5 dibujados.
- **En juego:** 20-30 emulados. Con "Todas", 16.6-17.9 (antes 14).
- **Espera al 2D:** 6-8 ms en juego (antes 13-42), con el hash por línea.
- **Sonido:** 6-8 ms por fotograma en juego.
- **Perfil v017:**
  - ~60 % en `DisableIRQInterrupts`, `037fb90c`/`037fc7a4` (ARM7, desactivar IME y buscar hilo
    listo), `020ca440` (copia de palabras) y `020c9c00` (WFI de CP15, la ARM9 en espera).
  - Las funciones del ARM7 estaban mal atribuidas: tras `arm7_run`, la ARM9 sigue en su función sin
    entrar en otra, y el perfil seguía apuntando a la última función del ARM7.

Cambios:
- **Perfil:** `arm7_run` guarda y restaura la función de la ARM9. Una categoría `g_vita_where`
  (código ARM9, código ARM7, sonido, líneas, frontend) muestra en qué se va el tiempo, y se listan
  aparte las funciones de la ARM9 y del ARM7.
- **MEZCLA DE SONIDO RÁPIDA** (opción, Sí por defecto): los canales 4-15 parados no se procesan. El
  resultado es exactamente el mismo, porque un canal parado suma 0.

### v019 — texturas en anillo y perfil por punto de llamada

Resultados de la v018 en juego (perfil por categorías):

| Categoría | Peso |
|---|---|
| Código ARM9 | 40-47 % |
| Líneas (2D, temporizadores, 3D y espera al núcleo 2) | 26-32 % |
| Sonido | 12-16 % |
| Frontend | 6-10 % |
| ARM7 | 4 % |

- **`DisableIRQInterrupts`:** 14-16 % de todas las muestras. Es la sección crítica genérica del SO
  del juego, con más de 200 llamadores; el tiempo es del código que sigue a la llamada.
- **Subida de una capa 2D cambiada:** 15-18 ms. La causa está en vitaGL: `glTexSubImage2D` sobre una
  textura usada en los últimos 4 fotogramas reserva una nueva y copia la vieja entera (1.2 MB),
  leyendo de memoria de GPU.
- **Sonido:** con la mezcla rápida, 1.0 ms en el título; en juego sigue en 6-8 ms porque hay muchos
  canales sonando.

Cambios:
- **TEXTURAS EN ANILLO** (opción, Sí por defecto): 4 texturas por pantalla para las capas y otras 4
  para la pantalla completa por software. Un fotograma con cambios usa la siguiente, y la CPU escribe
  directamente en su memoria las capas que le faltan (por versión de capa), sin `glTexSubImage2D` ni
  copias desde la GPU.
- **Perfil:** `RECOMP_ENTER` guarda también la dirección de retorno (`g_vita_cur_lr`). El log lista
  los 12 puntos de llamada del ARM9 más vistos, con la función que los contiene, para saber qué
  código sigue a `DisableIRQInterrupts` y similares.
- **Descartado por ahora:** dividir el 2D de las dos pantallas en dos núcleos. El renderizador comparte
  búferes estáticos y tablas de texto HD entre motores, y habría que separarlos con cuidado.

### v020 — DMA rápido

Resultados de la v019 en juego:
- **Velocidad:** 21-25 fps emulados.
- **Subidas de capa:** 1.7-6 ms (antes 15-18).
- **Resolución:** subir a nativa de Vita apenas cambia los fps; el límite es la CPU.

Perfil por punto de llamada:
- **`ConfigureDMATransferAtomic+0x18`:** 10-16 % de todo el tiempo. Ahí se arranca una DMA, y el
  emulador hace la copia entera palabra a palabra, con dos llamadas indirectas y la decodificación
  completa de la dirección.
- **`SubmitCommandToGeometryFifo+0xd8`:** 4-6 %. Son DMA a la FIFO de geometría.
- **`ReadBlocksFromCartridge`:** hasta 5.7 % mientras carga.

Cambios:
- **DMA RÁPIDO** (opción, Sí por defecto). Solo para las DMA del ARM9:
  - Entre memoria normal (RAM, VRAM, paletas, OAM), copia con `memcpy` en bloques que no cruzan una
    página de 1 KB (sin cambios de banco ni espejo dentro de un bloque).
  - Hacia la FIFO de geometría, pasa cada palabra directamente a `gx_write`.
  - Se descartan los solapamientos, las etiquetas de texto HD, las vigilancias de depuración, las
    direcciones desalineadas y las direcciones no mapeadas; esos casos siguen el camino de siempre.
  - Log: `v020 fast DMA`, con los bloques y palabras de cada informe.

### v021 — geometría 3D en el núcleo 1

Resultados de la v020:
- **DMA rápido:** funciona, con miles de bloques y hasta 1.8 millones de palabras a la FIFO por
  informe.
- **`ConfigureDMATransferAtomic+0x18`:** se queda en 10-15 % con la opción en Sí y en No. Tras
  desactivar interrupciones, esa función escribe los registros de DMA. Si el destino es la FIFO de
  geometría, el emulador ejecuta en ese momento todos los comandos 3D: matrices, luces, recorte y
  lista de polígonos (`gpu3d.c`, `exec`). Ese 15 %, más el 5 % de `SubmitCommandToGeometryFifo`, es
  el motor de geometría de la DS.

Cambios:
- **GEOMETRÍA 3D EN NÚCLEO 1** (opción, Sí por defecto). Los comandos a la FIFO y a los puertos
  (0x400-0x5FF) van a una cola de 64K entradas que ejecuta un hilo en el núcleo 1, mientras el juego
  sigue.
- **Esperas a la cola (`vita_gx_sync`):** el hilo del juego espera a que se vacíe antes de:
  - cualquier lectura de registros del motor (GXSTAT, resultados, matrices);
  - escrituras a GXSTAT;
  - etiquetas de texto HD (`gx_tag_begin`/`end`);
  - VBlank (cambio de lista), la línea 215 (dibujo 3D) y las capturas del 3D.
- **Doble búfer:** la lista que se dibuja es el otro banco.
- **Log:** `v021 geometry core 1`, con las palabras en cola, las esperas y el tiempo esperando en el
  fotograma de muestra.

### v022 — GXSTAT sin esperas

Resultados de la v021:
- **Geometría en el núcleo 1:** funciona y baja `ConfigureDMATransferAtomic` del 15 % al 4-5 %. Los
  fps no se mueven (22-23 en juego): unas 100 esperas por fotograma, unos 8 ms.
- **Nuevos puntos calientes:**
  - `func_020ca25c+0xc` (8-10 %): el manejador de la IRQ de la FIFO 3D, que lee y escribe GXSTAT
    solo para el modo de IRQ (bits 30-31).
  - `func_020c56c0` (4 %): sondeo del bit "test ocupado" de GXSTAT.
  - `TestVisible` (3 %): tests de caja.

Cambios:
- **Bits 30-31 de GXSTAT:** pasan a ser solo del hilo del juego (`gx_irqmode`). Escribir GXSTAT sin
  el bit 15 (confirmar error de pila) ya no espera a la cola.
- **Lectura de GXSTAT con comandos pendientes:** responde "ocupado" (bit 0, bit 27, FIFO no vacía)
  sin esperar, como una DS real, y el juego vuelve a preguntar. Con la cola vacía, el valor es exacto.
- **Log:** `v022 geometry waits` desglosa las esperas por causa (lectura, GXSTAT ack, etiquetas,
  VBlank, línea 215, captura, otra) y cuenta las respuestas "ocupado".

### v023 — núcleos siempre despiertos y su tiempo real de trabajo

Resultados de la v022:
- **Esperas a la geometría:** casi desaparecen (0-2 por fotograma), pero hay hasta 4000 respuestas
  "ocupado" por fotograma.
- **Fps sin cambios:** 23-25 en juego, igual con la opción en Sí que en No. Cada test de caja
  (`TestVisible`) necesita toda la geometría anterior procesada: es un límite del propio juego.
- **Nuevo cuello de botella:** la espera al 2D del núcleo 2 en VBlank, de 10-31 ms por fotograma
  dibujado. Incluso en el título espera 18-20 ms, cuando en el hilo principal el 2D costaba 15 ms.
- **Sospecha:** los hilos auxiliares se dormían tras 4000 vueltas en vacío
  (`sceKernelDelayThread(100)`) y tardaban más en despertar.

Cambios:
- **NÚCLEOS SIEMPRE DESPIERTOS** (opción, Sí por defecto): los hilos del 2D (núcleo 2) y de la
  geometría (núcleo 1) giran en vacío unos 2 ms antes de dormir. El hilo de geometría procesa de una
  vez todo lo encolado.
- **Log:** `v023 workers` muestra el tiempo real de trabajo de cada núcleo auxiliar y cuántas veces
  durmió.
- **Descartado:** repartir el 2D de las dos pantallas en dos núcleos. Con el texto HD activo (siempre
  en juego), el renderizador escribe tablas compartidas desde el dibujo.

### v024 — reparto de núcleos como Wind Waker y sonido en el núcleo 3

Resultados de la v023:
- **2D del núcleo 2:** tarda unos 37 ms por imagen dibujada (unos 3.7 s de trabajo en 300
  fotogramas, de los que se dibujan ~100). En el hilo principal costaba 15 ms. Despertar antes no
  cambia nada (Sí y No dan lo mismo).
- **Geometría del núcleo 1:** 8-9 ms por fotograma.
- **"Presentación" del log (9-12 ms):** el fotograma de muestra incluye escribir el log en la tarjeta.
  La presentación real es de 1-2.5 ms (`GPU timing`). Llevarla a otro hilo no compensa el riesgo,
  porque vitaGL no admite dos hilos.

Cambios:
- **REPARTO DE NÚCLEOS** (opción, "Wind Waker" por defecto; se aplica al momento con
  `sceKernelChangeThreadCpuAffinityMask`):

  | Núcleo | Wind Waker | v023 |
  |---|---|---|
  | 0 | Juego | Juego |
  | 1 | Gráficos (dibujo 2D) | Geometría |
  | 2 | Geometría | Dibujo 2D |
  | 3 | Sonido | Solo salida de audio |

- **SONIDO EN NÚCLEO 3** (opción, Sí por defecto):
  - El mezclador lee su propia copia de los registros de sonido del ARM7 (0x400-0x51F).
  - El hilo del juego encola en orden los avances de tiempo y las escrituras a esos registros, y un
    hilo en el núcleo 3 (con menos prioridad que la salida de audio) los ejecuta.
  - Solo se espera al leer el bit "canal ocupado" y al descartar el audio.
  - Mientras una unidad de captura está activa (escribe en memoria), el sonido vuelve al hilo del
    juego.
- **Log:** `v024 layout`, con el tiempo de trabajo del núcleo de sonido y las esperas.

### v025 — fases del 2D en el perfil

Resultados de la v024:
- **En juego:** 27-31 fps emulados (antes 22-25), 9-11 dibujados.
- **Sonido:** en el hilo del juego baja de 6-7 ms a 0.6 ms; el núcleo 3 lo hace en unos 7 ms por
  fotograma. Unas 15 esperas por fotograma, por las lecturas de "canal ocupado".
- **2D:** unos 37 ms por imagen dibujada, igual en el núcleo 1 que en el 2. Es el propio dibujo,
  caro en juego, y no el núcleo. El juego le espera 10-24 ms en VBlank.

Cambios:
- **Perfil:** el muestreador mira también la fase del hilo del 2D (`g_vita_2d_phase`): fondos,
  sprites, ventanas, salida de capas, hash de línea y resto. El informe da el % de tiempo ocupado y su
  reparto.
- **Capas apagadas:** usan un hash precalculado de línea vacía, sin calcularlo cada vez.

### v026 — hash NEON y "canal ocupado" sin esperas

Resultados de la v025:
- **Geometría en otro núcleo:** activada da 28-34 fps emulados; desactivada, 24-27.
- **Hilo del 2D:** fondos 48 %, sprites 18 %, salida de capas 17 %, hash de línea 16 %. La salida y
  el hash son trabajo propio del port.
- **ARM7:** sube al 8-10 % porque espera al núcleo de sonido en las lecturas de "canal ocupado"
  (~15 por fotograma).

Cambios:
- **CAMBIOS EN CAPAS 2D:** nuevo modo "Hash NEON" (por defecto), con 4 carriles por 2 cadenas de
  multiplicar-sumar, 8 píxeles por paso. "Hash por línea" sigue disponible. Los ajustes anteriores a
  la v026 pasan a NEON.
- **CANAL OCUPADO SIN ESPERAS** (opción, Sí por defecto). Si la última escritura de control del canal
  sigue en cola, se responde con su bit 31; si no, con el estado actual del núcleo de sonido, sin
  esperar.
- **Menú:** la opción se renombra a "Geometría 3D en otro núcleo" (con el reparto Wind Waker va en el
  núcleo 2).

### v027 — "Solo inferior" y borde del 3D

Resultados de la v026:
- **Velocidad:** título a 56 fps emulados; en juego, 28-36 emulados con picos de 40.
- **Esperas del juego al sonido:** 0.
- **Hilo del 2D:** el hash de línea baja del 16 % al 8 % de su trabajo.
- **Avisos del usuario:**
  - Una línea lila de un píxel en el borde derecho.
  - Pide la disposición "Solo inferior".

Cambios:
- **Pantallas:** nueva disposición "Solo inferior". El táctil sigue la pantalla 1, como antes.
- **RELLENAR BORDE DEL 3D** (opción, Sí por defecto):
  - El viewport de la DS acaba en 255/191 y rellena ese último píxel.
  - Al escalar, la geometría que llegaba al borde dejaba sin cubrir la última columna y la última
    fila, y se veía el color de fondo del 3D (magenta en DQIX).
  - Ahora los vértices que están en el borde (`x >= ancho-1`, `y >= 191`) se llevan al borde exacto
    (`append_vertex`).

### v028 — Panorámica 16:9 en los modos "Solo"

Resultado de la v027: la línea del borde derecho sigue viéndose, a veces blanca y a veces lila. El
usuario pide 16:9 real (no estirado) en "Solo superior" / "Solo inferior". En DQIX el juego va en la
pantalla inferior y el mapa en la superior.

Cambios:
- **PANORÁMICA 16:9 (MODOS SOLO)** (opción 1 del menú, Sí por defecto). Usa la panorámica que DQIX
  Enhanced ya trae en el runtime compartido:
  - `g_wide_side = 41`: 338 píxeles DS de ancho = 960×544 a la escala de 544/192.
  - `g_wide_cull`: el box test del juego cuenta como visible lo que cae en los laterales.
  - El frontend lo pone en `configure_gpu()` solo con GPU y con una disposición de una pantalla.
- **GPU:**
  - El render 3D mide `ancho pedido × frame->width / 256`.
  - `rt_side` guarda el lateral con el que se hizo.
  - La pantalla del motor A con 3D se compone directamente sobre los 960×544.
  - Una pantalla sin 3D sigue en 4:3 con bandas.
- **Compositor (`u_view`):**
  - En el centro, el 2D de la DS. El 3D se muestrea en su posición ancha.
  - En los laterales, las capas 2D de la columna 1 o 254 (no la 0/255). El 3D se ve si la BG0 está
    en la ventana y por encima de toda capa 2D opaca de esa columna. Si no, negro con el brillo
    maestro de la línea.
- **Log:**
  - `v028 widescreen: on/off`.
  - `v028 wide: N frames wide, M frames 4:3`.
  - **Diagnóstico de la línea**, por motor: líneas con distinta ventana en las columnas 254 y 255,
    líneas con el 3D desplazado (BG0HOFS), líneas en modo 3D y líneas con distinta presencia de capas
    en 254/255.
- El menú pasa a 21 filas, con 21 px entre filas.

### v029 — Arreglos de la panorámica

Resultado de la v028:
- **El 16:9 funciona**, a 25-30 fps emulados en el campo.
- **El log se escribía en cada fotograma:** `configure_gpu()` corre en cada fotograma.
- **La línea sigue en el borde derecho del todo** (foto del usuario), y el diagnóstico no ve nada
  en las columnas 254/255 de la DS. Sale con objetivos de 725 y 957 de ancho y no con 480 ("Lado a
  lado"). Sospecha: vitaGL alinea las filas de las texturas a 8 píxeles (`VGL_ALIGN(w, 8)`).
- **Cuelgue al pasar de "Solo inferior" a "Lado a lado":** abort en `_free_r` (desde `draw_n`), con
  el heap corrupto (píxeles RGBA sobre la cabecera de un bloque). Justo antes se rehicieron dos
  objetivos 3D seguidos (633×360 y 480×360).

Cambios:
- **gpu3d.c, `gl_frame`:** la lista ancha admite hasta 6144 polígonos, pero `g_gl_polys` y
  `g_gl_order` solo 2048. Ahora se cortan en `POLY_MAX`. Antes se desbordaban sobre lo que les
  sigue en memoria (`g_ui_*`, `g_renderer3d`...).
- **Objetivo 3D:**
  - Con RELLENAR BORDE, el ancho se redondea a un múltiplo de 8 (725 → 728, 957 → 960).
  - Un tamaño nuevo solo se aplica si se mantiene 2 fotogramas, así se evitan los objetivos
    intermedios de un cambio de disposición.
- **Log:**
  - `v028 widescreen` solo cuando cambia.
  - `v029 3D`: máximo de polígonos anchos, polígonos cortados, objetivo, rehechos y fotogramas
    retenidos.

### v030 — Solo la pantalla visible y sonido a velocidad real

Situación (logs de la v028, "Solo inferior" 16:9):
- **Velocidad en el campo:** 24-30 fps emulados y 8-10 dibujados (Auto, nivel 2).
- **Fotograma de muestra:** 70-80 ms. El hilo del juego espera 12-25 ms al 2D en VBlank.
- **Sonido:** "Audio underruns" sube unas 64 veces cada ~4 s. El emulador produce el sonido al
  ritmo del juego (~45 % de la velocidad de una DS), así que la salida se queda vacía.
- **Bug encontrado en los ajustes:** el `fscanf` solo leía 14 campos, así que las opciones
  posteriores siempre volvían a su valor por defecto.

Cambios:
- **DIBUJAR SOLO LA PANTALLA VISIBLE** (opción, Sí por defecto):
  - Con "Solo superior" o "Solo inferior", el motor 2D de la pantalla que no se ve no se dibuja,
    ni en el hilo del 2D ni en el del juego.
  - Excepción: el motor A durante una captura de pantalla, porque el juego relee esa imagen.
  - Es la mitad del trabajo 2D, que antes eran unos 30 ms por imagen dibujada.
- **SONIDO A VELOCIDAD REAL** (opción, Sí por defecto):
  - El hardware de sonido avanza `ciclos × k`, donde k es el tiempo real por fotograma emulado
    (media móvil sobre 16.7 ms).
  - k se corrige con el nivel de la cola de salida (objetivo: 6 bloques) y se limita entre 1 y 4.
  - Los canales suenan a su tono sin vaciar la salida; el tempo de la música sigue al juego.
  - No se aplica mientras una unidad de captura escribe en memoria.
- **Log:** `v030 sound at real speed` cada 300 fotogramas, con k medio, la cola, los vacíos de la
  salida y las líneas 2D no dibujadas.
- **Ajustes:** versión 30, 25 campos.
- **Menú:** 23 filas, con 20 px entre filas, y ocupa los 544 px de alto.

### v031 — Optimizaciones generales: memoria, 2D y audio

Revisión del código (válida con una pantalla o con dos):
- **Accesos a memoria del juego:** en el código generado, `mem_read32_i`/`mem_write32_i` (las
  `static inline` de `cpu.h`) no se integraban a `-O2`.
  - Cada carga o guardado del ARM9 era una llamada a una copia por fichero de unas 25
    instrucciones, que leía 4-6 variables globales (`g_vita_fast_mem`, `g_mem_rwatch`,
    `g_dtcm_enabled`, `g_dtcm_base`, `g_overlay_area_*`), cada una con `movw`/`movt`.
  - Más de la mitad de todas las llamadas del código generado (6347 de 11320 en `main_05.c`) eran
    estos accesos.
- **Fondos 2D:** se hacían píxel a píxel, con una llamada a `vram_ptr` (en `mem.c`) por tile para
  el mapa y otra para la fila del tile, más varias ramas de texto HD por píxel. Los sprites y los
  fondos afines llamaban a `vram_ptr` **por píxel**.
- **Audio:** `vita_audio_push` (remuestrear a 48 kHz) corría en el hilo del juego. El log mide unos
  4 ms en el fotograma de muestra.

Cambios:
- **MEMORIA RÁPIDA 2** (la opción "Memoria rápida" sigue mandando):
  - Las comprobaciones se juntan en una estructura `g_fm`, recalculada cuando cambia algo (CP15,
    overlays, menú y una vez por fotograma). Una región que no puede ir por el camino rápido recibe
    un valor que ninguna dirección cumple.
  - Camino rápido: unas 13 instrucciones y 1-2 cargas.
  - Escrituras a la RAM principal: solo salen del camino rápido en una página de 4 KB con etiquetas
    de texto HD.
  - El código ARM7 nunca usa la DTCM del ARM9.
  - Se compila con `-DVITA_FM_CALL`: helpers pequeños llamados, no integrados. Integrarlos duplicaba
    el código (`main_05.o`: 1.0 MB frente a 0.33 MB).
  - El código total baja de 20.4 MB a 13.5 MB, así que entra más en caché.
- **FONDOS Y SPRITES 2D RÁPIDOS** (opción, Sí por defecto):
  - Una fila de tile sin texto HD se hace de una vez.
  - Si está toda transparente (la mayoría de capas de interfaz), solo se limpia.
  - Las lecturas de VRAM de fondos, fondos afines y sprites pasan por una caché de una página de
    16 KB.
- **SALIDA DE AUDIO EN NÚCLEO 3** (opción, Sí por defecto): el hilo de salida (núcleo 3) remuestrea
  las muestras él mismo antes de cada bloque. El hilo del juego ya no lo hace.
- **Log:** `v031 fast memory ...`, `fast BG: N tile rows, M empty` y `v031 audio output pulls`.
- **Ajustes:** versión 31, 27 campos.
- **Menú:** 25 filas, con 18 px entre filas y letra de 18.

### v032 — Test de visibilidad instantáneo y listas 3D de golpe

Resultados de la v029-v031, según el usuario y su log:
- **v029:** la línea lila ya no sale y el cambio de modo ya no cuelga.
- **v030:** el sonido ya no se entrecorta, o mucho menos.
- **v031, velocidad:** "Lado a lado" va a 34-38 fps en el campo (antes ~28-30) y a unos 57 en el
  título. "Solo inferior" 16:9 sigue en ~29.

Perfil de la v031 en "Solo inferior" 16:9:
- **Reparto del tiempo:** código ARM9 39-57 %, líneas 2D/temporizadores 25-30 %.
- **Lo más caro, con 10-13 %:** `func_020c56c0`, llamada desde `Model3D::TestVisible+0x90`. Es la
  espera del BOXTEST: escribe la caja en 0x5C0 y sondea GXSTAT hasta que el test acaba. Con la
  geometría en otro núcleo, el resultado necesita que el trabajador vacíe toda la cola anterior,
  así que el juego espera por cada modelo en cada fotograma.
- **`func_020ca440` (4-7 %):** es MI_CpuSend32, que copia palabra a palabra a 0x04000400 (las listas
  3D al GXFIFO). Cada palabra era una escritura de E/S lenta.
- **También aparecen:** ConfigureDMATransferAtomic+0x18 (~5 %) y SubmitCommandToGeometryFifo+0xd8
  (~5 %).

Cambios:
- **TEST DE VISIBILIDAD 3D INSTANTÁNEO** (opción, Sí por defecto):
  - Los tres parámetros de BOXTEST escritos en su puerto no se encolan.
  - Las lecturas de GXSTAT responden "test hecho, dentro" (bit 1) hasta el siguiente comando, sin
    esperar a la cola.
  - Se dibujan también los modelos fuera de pantalla; la GPU los recorta.
- **LISTAS 3D ENVIADAS DE GOLPE** (opción, Sí por defecto):
  - Nuevo `wrap.txt`: `main 020ca430 gx_send` (USA; en la europea es 020ca440).
  - `wrap_gx_send`: si el destino es el GXFIFO, las palabras pasan de la memoria a la cola de
    geometría en tramos de 1 KB.
- **Log:** `v032 instant box test ...` con los tests respondidos y las palabras enviadas.
- **Ajustes:** versión 32, 29 campos.
- **Menú:** 27 filas, con 17 px entre filas y letra de 17.

### v033 — Matemáticas nativas (la técnica de kh1-vita)

kh1-vita sustituye funciones calientes del juego por versiones a mano: cada una con su interruptor
y comprobada en PC contra la original. Aquí se prueba con las matemáticas de coma fija del NitroSDK,
que salían en el perfil de la v031 (`fix32_Divide+0x8`, `Vector3fix_Normalize`,
`fix32_QueueComputeQuotient`).
- **Por qué son lentas:** usan el divisor y la raíz cuadrada de la DS por registros. Cada una son de 4
  a 10 accesos de E/S lentos, y `math_div`/`math_sqrt` se recalculaban en cada escritura.
- **Qué se sustituye:** `wrap.txt` (direcciones USA; la europea +0x10): `fx_div` 020c2bf4, `fx_sqrt`
  020c2c04, `vec_len` 020c2eb8, `vec_norm` 020c2f18 y `vec_dist` 020c3030.
- **Implementación** en `runtime/io.c`: misma aritmética (pasan por `math_div`/`math_sqrt` una vez) y
  los registros quedan como los dejaría el código del juego.
- **Opción MATEMÁTICAS NATIVAS** (Sí por defecto).
- **Log:** `v033 native math` con las llamadas de cada función.
- **Prueba:** `tests/native_math_test.sh`, en PC, compila las funciones originales recompiladas junto a
  las nativas y compara r0, la memoria y los registros del divisor/raíz con 2 millones de entradas
  aleatorias por función (incluidos 0, ±1, extremos y destino igual a origen).
  Resultado: 0 diferencias de 10 000 000.

### v034 — Matrices en sombra y menú nuevo

Resultados de la v033, del log del usuario ("Solo inferior" 16:9, campo):
- **Matemáticas nativas:** ninguna ganancia medible: 28.9 fps con la opción en Sí y 28.5-31.9 con
  No. El log cuenta unas 40 divisiones y 20 normalizaciones por fotograma, muy poco.
  **Conclusión para SwitchWaker:** sustituir funciones solo compensa si la función pesa de verdad en
  el perfil (como CrrPos, con su 14 %), no por pasar por registros lentos.
- **Test de visibilidad instantáneo:** unos 29 por fotograma respondidos; TestVisible desaparece
  del perfil. Aun así los fps siguen en unos 29, porque ahora el juego espera en otro sitio.
- **Lo que queda arriba en el perfil:**
  - `func_020c550c`, con un 9-10 %. Es G3X_GetClipMtx: sondea el bit 27 de GXSTAT y luego lee
    la matriz de recorte de 0x640.
  - DisableIRQ, con un 8-9 %.
  - Las llamadas desde RenderCommand_7+0x11c (7-8 %) y ConfigureDMATransferAtomic+0x18 (8 %).
  - En total, más o menos una quinta parte del hilo del juego se va en esperar a que el núcleo de
    geometría vacíe la cola, para leer la matriz de recorte actual unas 37 veces por fotograma.
  - El núcleo de geometría está ocupado un ~46 % del tiempo: no es el límite.

Cambios:
- **MATRICES 3D EN SOMBRA** (opción "Shadow 3D matrices", On por defecto):
  - El hilo del juego mantiene su propia copia del estado de matrices: proyección, posición, vector,
    pilas y modo.
  - Un decodificador propio (empaquetado del FIFO y puertos) procesa cada comando que se escribe:
    ejecuta los de matrices (0x10-0x1C) y solo cuenta los parámetros del resto.
  - Las lecturas de 0x640 (recorte = posición × proyección) y 0x680 (vector) salen de la copia.
  - GXSTAT con la cola ocupada responde "no ocupado", con los niveles de pila de la copia. El resto
    de resultados (POSTEST, VECTEST, contadores) siguen esperando a la cola al leerlos.
  - En cada VBlank, con la cola vacía, la copia se compara con el estado real y se reemplaza por
    él. Las discrepancias se cuentan en el log (`v034 shadow 3D matrices ... mismatches`).
- **Menú:**
  - En inglés y con lista que se desplaza: 18 filas visibles, letra de 20 y barra de desplazamiento.
  - Primero Screen layout, 16:9 widescreen, Show FPS y Smooth 3D textures. El resto se ordena
    alfabéticamente con `qsort` al abrir el menú, así que las opciones futuras se colocan solas.
  - Trucos: "Battle cheats" (Experience, Gold). Las disposiciones y los valores también en inglés.
  - El menú usa una tabla (`item_name`, `item_value`, `item_change`) en lugar de índices fijos.
- **Diagnóstico** del botón "× Menu" del juego (petición: moverlo a la esquina en 16:9):
  `v034 corner A/B` cuenta los píxeles opacos por capa en x 176-255, y 0-39, para saber si es un
  sprite o un fondo antes de moverlo.
- **Ajustes:** versión 34, 31 campos.

### v035 — 3D en el núcleo 1, escenas planas en 4:3 y botones de esquina

Resultados de la v034, del log del usuario:
- **Matrices en sombra:** 0 discrepancias en todos los informes y hasta 145 000 lecturas respondidas
  sin esperar cada 300 fotogramas. Pero los fps no cambian: ~29 con On y con Off. Esas esperas no eran
  el límite: el juego encuentra otra cosa en la que esperar.
- **Esquina superior derecha:** en el campo no hay nada 2D en el motor A. Las notas de DQIX Enhanced
  (`ui_shift_classify`) explican por qué: el "X Menu" lo dibuja el motor 3D como piezas planas.
- **Problema nuevo:** con "Bottom only" en 16:9, la pantalla de elegir partida muestra los laterales
  con franjas. El fondo es un cuadro 3D ortográfico y su textura se estira hacia fuera.
- **Medida del 3D en el hilo del juego:** "Profile frame: 3D" da 5-8 ms por fotograma, entre
  `gl_frame` y las llamadas de dibujo de vitaGL.

Cambios:
- **3D RENDERING ON CORE 1** (opción, On por defecto):
  - Los polígonos del fotograma se copian (`job_polys`) y los dibuja un hilo `dq9_r3d` en el núcleo 1,
    junto al hilo del 2D, que está ocupado un ~10 %.
  - Todo uso de GL (este hilo y la presentación) va bajo el mutex `gl_lock`.
  - El fotograma siguiente espera a que termine el anterior.
  - Los registros que se fijan en VBlank (`vita_gpu_latch`) viajan con su fotograma.
  - `has_frame` ya no baja mientras se dibuja: el hilo del juego lo consulta y, si bajara, caería al
    renderizador por software.
- **FLAT 3D SCENES IN 4:3** (opción, On por defecto): si todos los vértices del fotograma tienen la
  misma w (3D ortográfico, como un dibujo plano), `gl_frame` usa la lista normal y el ancho 256, y
  la pantalla sale 4:3.
- **CORNER BUTTONS TO THE EDGES (16:9)** (opción, On por defecto):
  - Las piezas planas (`ui_flat`) se agrupan cuando se tocan.
  - Un grupo pequeño (como mucho 72×56) que llega a la esquina superior derecha o izquierda de la
    imagen DS se desplaza ±side hasta la esquina de la imagen ancha. Las ventanas no se mueven.
  - El táctil no se corrige: el botón se ve desplazado, pero el toque sigue en su sitio original.
- **Log:** `v035 3D render thread ...` y `v035 flat scenes ... corner buttons ...`.
- **Ajustes:** versión 35, 34 campos.

### v036 — swap en el núcleo 1 y fondos planos texturizados en 4:3

Resultados del log de la v035:
- **Hilo de dibujo 3D:** funciona y el juego no espera nunca (0 esperas). "Profile frame: 3D" baja de
  ~6,2 ms (Off) a ~1,8 ms (On). Sin embargo, los fps del campo siguen en ~29 con On y con Off.
- **Pantallas planas en 4:3:** casi nunca saltan (10 fotogramas en total), y la pantalla de elegir
  partida sigue estirada. Las piezas de esa pantalla no tienen todas la misma w. Además, el fondo
  que se ve "estirado" lo estira a propósito la regla 2 de la lista ancha: un cuadro plano a pantalla
  completa a una sola profundidad se ensancha, pensado para destellos y fundidos de color.
- **`vglSwapBuffers`:** tarda 9-35 ms en el hilo del juego (espera al VSync) en cada fotograma
  dibujado. Con Auto en nivel 2 (~10 dibujados por segundo), eso son ~200 ms por segundo.
- **Ojo:** "presentation" del frontend incluye el propio registro del log en el fotograma de muestra,
  así que está inflado.

Cambios:
- **SCREEN SWAP ON CORE 1** (opción, On por defecto):
  - La presentación entrega el swap al hilo `dq9_r3d`, que lo hace y luego suelta el candado de GL.
  - `gl_lock` pasa a ser un semáforo, porque lo suelta otro hilo.
  - El hilo se crea si está activa cualquiera de las dos opciones.
- **Escenas planas (v036):** se dibuja en 4:3 si:
  - ningún polígono está en perspectiva (su w varía más de 1/64 entre esquinas), o
  - la regla 2 estiró un fondo **texturizado**.
  Un fondo lejano texturizado (regla 1, el cielo) se sigue ensanchando. El log desglosa el motivo.
- **Log:** `v036 flat scenes ...` y `v036 screen swap on core 1 ...`.
- **Ajustes:** versión 36, 35 campos.

### v037 — solo el 3D de los fotogramas mostrados; laterales 16:9 solo con 3D

Resultados del log de la v036:
- **Fondo texturizado a pantalla completa:** el campo también tiene uno. Con la regla de la v036, la
  imagen pasaba de 16:9 a 4:3 durante el juego. Ahora esa regla **solo se cuenta**.
- **Pantalla de elegir partida:** no dibuja ningún polígono 3D (fotogramas anchos con `render_n` = 0;
  el contador plano no los ve). Las franjas eran del shader:
  - En los laterales, con el 3D transparente, se tomaba BG0 y las capas 2D de la columna 1/254, y se
    estiraban.
  - Ahora en los laterales solo cuenta un píxel 3D real (y el fondo de color debajo). Si no hay
    píxel 3D, se ve negro (con el brillo maestro).
- **Swap en el núcleo 1:**
  - En 16:9 cada swap espera ~29 ms (en 4:3 casi nada). La GPU va atrasada porque dibuja el 3D de
    los ~30 fotogramas por segundo y solo se muestran ~10.
  - Además, el juego esperaba al hilo (60-85 veces / 1,5-3 s cada 300 fotogramas), porque el hilo
    estaba atascado en el swap.

Cambios:
- **3D ONLY FOR SHOWN FRAMES** (opción, On por defecto):
  - Hay tres búferes de trabajo. El trabajo más nuevo sustituye al pendiente que aún no empezó
    ("replaced"), así que el juego ya no espera nunca al publicar.
  - Un trabajo solo se dibuja enseguida si el fotograma siguiente se va a mostrar, según el contador
    del salto de fotogramas (`vita_frame_next_drawn`). El 3D de la línea 215 del fotograma N se
    presenta en la línea 192 del N+1.
  - La presentación dibuja primero el pendiente si no estaba hecho ("drawn at the presentation").
- **Flat scenes:** solo "sin perspectiva" pasa a 4:3. El fondo texturizado se cuenta como "kept wide".
- **Log:** `v037 3D render thread ...` y `v037 flat scenes ...`.
- **Ajustes:** versión 37, 36 campos.

### v038 — no construir el 3D de fotogramas no mostrados; tiempos de GPU

Resultados del log de la v037:
- **Pantalla de elegir partida:** el usuario confirma que se ve bien.
- **"3D only for shown frames":**
  - En el campo, 200 de cada 300 trabajos se descartan y no hay ninguno forzado: la predicción acierta.
  - La espera del swap en el campo baja de ~6 s a 17 ms por informe. El juego no espera al hilo.
  - Los fps apenas cambian: 31-35 con On frente a 31-33 con Off. La GPU ya no es el límite.
- **Título (16:9):** el swap sigue esperando ~55 ms por fotograma, aunque casi no hay 3D. Falta
  medir el tiempo de GPU de la composición ancha (960×544, todo el shader de mezcla por píxel).
- **Velocidad real:** el estiramiento del sonido es de ~1.8-1.9 y hay ~32 VBlanks por segundo de 60,
  así que el juego va a algo más de la mitad de la velocidad de una DS. El resto del coste está en el
  hilo del juego: código ARM9 y trabajo por línea.

Cambios:
- **Sin construir el 3D de los fotogramas no mostrados** (con la misma opción, "3D only for shown
  frames"):
  - En la línea 215, si el fotograma siguiente no se va a dibujar, no se llama a `gl_frame`
    (2-3 ms en el hilo del juego).
  - Si al final sí se dibuja, se construye en el VBlank del fotograma siguiente, antes de que la
    lista nueva sustituya a la vieja ("built late").
- **Log `v038 GPU time`** (una vez por informe):
  - `glFinish` tras el 3D en el hilo de dibujo: tiempo de envío y de GPU.
  - `glFinish` tras la composición en la presentación.
  - Conteo de listas no construidas y construidas tarde.
- **Siguiente:** con el perfil del juego ("Game profile (log)") en el campo, buscar las funciones ARM9
  más pesadas ahora que las esperas de geometría y GPU han desaparecido.

### v039 — Resolution fija en el menú; perfil del juego con v038

Cambio: "Resolution" pasa a ser la 5.ª opción fija (tras Screen layout, 16:9, Show FPS y Smooth 3D
textures); el resto sigue en orden alfabético.

Resultados del log de la v038, en el campo con "Game profile (log)":
- **3D solo de fotogramas mostrados:** 200 de cada 300 listas no se construyen, 0 tarde. El "3D" del
  hilo del juego baja de 2-3 ms a ~0.
- **Fps:** 31-38; el juego sigue a ~0.55 de la velocidad de la DS (estiramiento de sonido ~1.8).
- **Reparto de las muestras del hilo del juego:**

  | Categoría | Peso |
  |---|---|
  | Código ARM9 | 50-60 % |
  | Líneas | ~20 % |
  | Frontend | 13-25 % |
  | ARM7 | 5 % |

- **Envío de geometría (~25 % del hilo del juego):**
  - `ConfigureDMATransferAtomic+0x18` (10-12 %): lo que sigue a DisableIRQ es la escritura de los
    registros DMA, o sea, el DMA rápido a la FIFO 3D, unas 7700 palabras por fotograma.
  - `SubmitCommandToGeometryFifo` (6-9 %).
  - `SendRawDataToGeometryFifo` y `RenderConfig::SubmitToFifo` (2-4 %).
  - Cada palabra pasa por `gx_write`: decodificador en sombra más la cola al núcleo de geometría.
    **Siguiente objetivo:** un camino por bloques.
- **`SendGamecardBusCommand` / `ReadBlocksFromCartridge`:** 2-11 %, son las lecturas de cartucho.
  Pesan sobre todo al cargar o cambiar de zona.
- **`func_020c52f8`** (2-6 %) y **`func_ov017_021960b8+0x68`** (1-6 %): sin identificar.
- **GPU (v038):**
  - El 3D de un fotograma a 960×544 tarda 12-29 ms de GPU.
  - El `glFinish` de la composición ancha da 120-260 ms, también en el título sin 3D, frente a
    1.5 ms en 4:3 con caché. Hay algo muy caro o una sincronización mala en la composición ancha
    directa; queda por investigar.

### v040 — cola de geometría por lotes; toque trasero cambia la disposición

Resultados del log de la v039 (prueba de resolución en el campo, 16:9):

| Objetivo del 3D | fps |
|---|---|
| 344×192 | 33.4-33.8 |
| 680×384 | 33.3-33.7 |
| 960×544 | 32.6-33.0 |
| 1016×576 | 31.5-32.5 |
| 1352×768 | 29.9 |

- **Conclusión:** la resolución apenas cambia los fps. El límite es la CPU del hilo del juego, no la
  GPU.
- El "3D GPU" de `glFinish` da ~27 ms también a 344×192, así que no depende de los píxeles (quizá
  cambios de estado o texturas). Por ahora no limita.

Investigación del envío de geometría (~20-25 % del hilo del juego en el perfil de la v038):
- Cada palabra hacia la FIFO 3D (~7700 por fotograma) pasa por `gx_write`, que:
  - decodifica la palabra en sombra;
  - lee `gxq_r`;
  - escribe el comando en la cola;
  - publica `gxq_w` con release.
- **Fallo de diseño:** `gxq_w` y `gxq_r` estaban en la misma línea de caché y los escribían dos
  núcleos a la vez, uno por palabra y el otro por comando. La línea rebotaba entre los núcleos 0 y 2
  en cada palabra.

Cambios:
- **GEOMETRY QUEUE IN BATCHES** (opción, On por defecto):
  - Cada contador tiene su propia línea de 64 bytes.
  - El hilo del juego lleva su propio índice de escritura (`gxq_wl`) y una copia del índice de
    lectura. Publica cada 32 palabras, y antes de cualquier espera o consulta de la cola
    (`vita_gx_sync_r` y `gx_queue_busy`).
  - El núcleo de geometría publica lo hecho cada 32 comandos y al vaciarse.
  - Con la opción en Off se publica en cada palabra, como antes, pero con las líneas separadas.
- **DMA rápido a la FIFO:** busca el puntero una sola vez por página de 1 KB, no por palabra.
- **REAR TOUCH CHANGES LAYOUT** (opción, On por defecto): un toque corto (< 0.4 s y poco
  movimiento) en la mitad derecha del panel trasero pasa a la disposición siguiente; en la izquierda,
  a la anterior. Guarda los ajustes y lo anota en el log.
- **Log:** `v040 geometry queue in batches` (palabras y publicaciones del fotograma de muestra) y
  `v040 rear touch`.
- **Ajustes:** versión 40, 38 campos.

### v041 — sin espera al empezar cada escena 3D

Resultados del log de la v040 (campo, 16:9):
- **Toque trasero:** funciona en los dos sentidos y recorre todas las disposiciones.
- **Cola por lotes:**
  - Publica unas 880 veces por fotograma, frente a ~22 000 antes.
  - fps 32.5-33.8 con On y 31.8-32.8 con Off: ~+1 fps.
  - En el perfil, la llamada desde `ConfigureDMATransferAtomic` baja de 10-11 % a 7-8 %, y
    DisableIRQ de 11 % a 8 %.
- **Lo que sube al primer puesto:** `func_020c52f8` (6-10 %) y su llamada desde
  `func_ov017_021960b8+0x68` (6-10 %).
  - `func_020c52f8` es G3X_Reset: sondea GXSTAT hasta que el bit 27 (geometría ocupada) se apaga y
    luego escribe GXSTAT con el bit 15 (reconocer el error de pila y reiniciar la pila de
    proyección).
  - `func_ov017_021960b8` empieza cada escena 3D llamándola.
  - El sondeo pasaba por la rama del test de caja instantáneo, que sí decía "ocupado". Además, la
    escritura con el bit 15 esperaba a vaciar toda la cola.
  - En total, ~20 % del hilo del juego esperando al núcleo de geometría.

Cambios:
- **NO WAIT AT 3D SCENE START** (opción, On por defecto):
  - Con las matrices en sombra activas, GXSTAT tras un test de caja ya no dice "ocupado" (bit 27).
    Cualquier lectura de resultados lee la copia o espera allí mismo.
  - La escritura de GXSTAT con el bit 15 entra en la cola, en orden, como la pseudo-orden 0x601:
    solo el reconocimiento, que borra el bit 15 y pone a cero `sp_proj`/`sp_tex`.
  - Los bits del modo de IRQ y la IRQ se tratan en el hilo del juego, como en la v022.
  - Mientras el reconocimiento está en cola, la lectura en sombra de GXSTAT da el bit 15 a 0.
  - La copia en sombra ya ponía `sp_proj` a 0.
- **Log:** `v041 no wait at 3D scene start` (reconocimientos en cola por fotograma).
- **Ajustes:** versión 41, 39 campos.

### v042 — no esperar a una GPU ocupada al presentar

Resultados del log de la v041 (campo, 16:9):
- **"No wait at 3D scene start":**
  - Funciona sin fallos visibles: el usuario no informa de ninguno.
  - Las esperas de "GXSTAT ack" pasan de 1-6 ms por fotograma a 0. Se ponen en cola unos 4.5
    reconocimientos por fotograma.
  - Los fps no cambian: 32.9-33.7 con On y 32.8-33.3 con Off.
  - Conclusión: el sondeo y la espera de G3X_Reset no eran tiempo perdido neto. El núcleo de
    geometría tiene que terminar igualmente antes del VBlank, y ese trabajo está en el camino
    crítico.
- **Lo que sí sigue costando en el hilo del juego:**
  - La espera al hilo del núcleo 1 al presentar: 36-80 veces cada 300 fotogramas, 0.24-0.68 s, es
    decir ~1-2 ms por fotograma.
  - El motivo es que en 16:9 cada swap espera ~65 ms a la GPU (6.5 s cada 100 swaps).
  - El `glFinish` de la composición da ~240 ms en 16:9 a 960×544; en la prueba de la v039 daba
    ~88 ms con el 3D a 344×192.

Cambios:
- **NO WAIT FOR A BUSY GPU** (opción, On por defecto): si el hilo del núcleo 1 sigue haciendo swap o
  dibujando, ese fotograma no se presenta y el juego continúa. El siguiente fotograma dibujado
  muestra la imagen más nueva. Nunca se salta el fotograma del informe del log.
- **Log:** `v042 no wait for a busy GPU` (presentaciones saltadas).
- **Ajustes:** versión 42, 40 campos.
- **Pendiente:** perfil del juego con la v041/v042 para ver el reparto real ahora que las esperas de
  geometría ya no existen. Investigar por qué la composición ancha cuesta tanto a la GPU.

### v043 — perfil por pasos del hilo del juego

Resultados del log de la v042 (16:9, con el perfil del juego):
- **"No wait for a busy GPU":**
  - Se saltan 5-30 presentaciones de cada ~100 y el juego ya no espera al hilo del núcleo 1 (0 veces,
    frente a 60-81 veces y ~0.4-0.8 s con Off).
  - Título: 64-67 fps, antes 37-38.
  - Campo: 33.5-37.2 con On frente a 33.2-33.6 con Off.
- **Perfil nuevo (campo):**

  | Categoría | Peso |
  |---|---|
  | Código ARM9 | 42-47 % |
  | Líneas | 25-30 % (ahora la segunda categoría) |
  | Frontend | 18-25 % |
  | ARM7 | 5 % |

  - DisableIRQ 8-9 %; desde `ConfigureDMATransferAtomic` (DMA a la FIFO) 7.5-8 %.
  - `SubmitCommandToGeometryFifo` 6 %.
  - G3X_Reset ya no aparece.
- **Lo que falta saber:** "líneas" y "frontend" suman casi la mitad del hilo del juego y no se sabe en
  qué.

Cambios (solo diagnóstico):
- **`g_vita_sub`:** paso fino del hilo del juego, muestreado con el perfil. Pasos: 2D de la línea, fin
  del 2D en VBlank, 3D en VBlank, entrada, envío de audio, presentación, resto del frontend, 3D de la
  línea 215, eventos de línea, temporizadores, sonido, wifi, ARM7, y la espera que sujeta a 60 fps
  los fotogramas no dibujados.
- **Log:**
  - `v043 game thread steps` en el informe del perfil.
  - `60 fps hold: sleeps, us` en la línea "Frontend".

### v044 — tope de 60 fps inteligente y 2D antes que 3D en el núcleo 1

Resultados del log de la v043, en el campo (16:9) con el perfil por pasos:

| Paso | Peso |
|---|---|
| Código del juego (ARM9) | 46-56 % |
| VBlank: esperar a que el 2D termine | 12-14 % (13-22 % en "Lado a lado") |
| Tope de 60 fps (dormir) | 11-13 % |
| VBlank: 3D | 2-9 % |
| ARM7 | 5-6 % |
| Frontend (otros) | 5-6 % |
| Línea 215: 3D | 2-6 % |
| Presentación | 3-5 % |
| Temporizadores | 3-4 % |
| Envío de audio | 0 % |

- **Tope de 60 fps:** la espera de la v016 dormía cada fotograma no dibujado hasta 16.6 ms desde el
  final del anterior. Unas 100 veces cada 300 fotogramas, ~1 s en total, aunque la media fuera de
  ~34 fps: los fotogramas rápidos se frenaban y los lentos nunca se recuperaban.
- **Espera al 2D en VBlank:** el hilo del 2D comparte el núcleo 1 con el hilo de dibujo 3D, con la misma
  prioridad. Un fotograma 3D (5-6 ms de CPU) retrasa las líneas 2D, y el juego las espera en VBlank.

Cambios:
- **SMART 60 FPS CAP** (opción, On por defecto):
  - Funciona con un presupuesto de tiempo: cada fotograma puede terminar de media 16.67 ms después
    del anterior.
  - Solo se duerme si el juego va adelantado. Se guardan hasta 50 ms de crédito.
  - Vale para los fotogramas dibujados y los no dibujados.
  - Con Off se vuelve a la espera de la v016.
- **2D BEFORE 3D ON CORE 1** (opción, On por defecto): el hilo de dibujo 3D se crea con prioridad
  `0x10000108`, más baja que la del hilo del 2D (`0x10000100`). El 2D se queda el núcleo en cuanto
  tiene líneas. Al cambiar la opción se llama a `sceKernelChangeThreadPriority` (resultado en el log).
- **Ajustes:** versión 44, 42 campos.

### v045 — el 2D termina durante el fotograma siguiente

Resultados del log de la v044 (campo, 16:9):
- **Smart 60 FPS cap:**
  - Con On, la espera de "60 fps hold" en el campo baja a 0 %.
  - El usuario lo comparó con Off: 37.4-41.6 fps con On frente a 34.6-37.5 con Off, unos +3-4 fps.
  - El título queda fijo en 60.
- **2D before 3D on core 1:** la espera al 2D baja a ~10.5 % con On, frente a 13-14 % con Off: ~3
  puntos. El usuario la dejó en Off desde f6360 (log `v044 ... same as the 2D worker`).
- **El 2D sigue en 10-14 %.** El juego hace su fotograma y luego espera al VBlank. El emulador corre
  de golpe las líneas que faltan, así que sus líneas 2D llegan todas juntas al hilo del 2D y el
  juego las espera en el VBlank.

Cambios:
- **2D FINISHES DURING THE NEXT FRAME** (opción, On por defecto):
  - Si el fotograma siguiente no se va a dibujar (salto de fotogramas), `gpu_frame_done` no espera
    al 2D (`g_vita_2d_deferred`).
  - El frontend presenta ese fotograma en el VBlank siguiente, tras `vita_2d_finish_deferred()`,
    que espera a todas las líneas publicadas sin mirar `s_worker_frame`.
  - Nada toca las capas de un fotograma hasta el siguiente fotograma dibujado: los fotogramas no
    dibujados no dibujan 2D y la lista 3D no se construye para ellos.
  - Si el siguiente sí se dibuja (cambio de nivel del salto o una captura), la línea 0 espera y esa
    presentación se descarta.
- **Log:** `v045 2D finishes during the next frame` (fotogramas aplazados, presentaciones
  descartadas, espera que queda un fotograma después).
- **Ajustes:** versión 45, 43 campos.

### v046 — salto de fotogramas automático más suave

El usuario nota la imagen a trompicones desde hace varias versiones y caídas o paradas. Log de la
v045 (campo, 16:9):
- **"2D finishes during the next frame":**
  - Funciona: 100 de cada 100 fotogramas dibujados se aplazan, sin descartes.
  - La espera al 2D en VBlank baja de 11-12 % a 6.5-7 %.
  - Campo: 40.8-46.8 fps con On y 40.7-42.6 con Off.
- **Por qué va a trompicones:**
  - El salto automático de la v016 pasa a "1 de cada 3" en cuanto un fotograma tarda más de
    17.5 ms. A 40-45 fotogramas por segundo del juego solo se muestran 13-15.
  - Además, en 16:9 nativo la GPU no da abasto: se saltan ~50 de cada 100 presentaciones
    (`v042 ... 49-51 skipped`), así que se llega a ~7 imágenes por segundo y con ritmo irregular.
  - En la prueba de la v039, con el 3D a 680×384 ("2x") los swaps no esperaban (17 ms cada 100),
    mientras que a 960×544 esperaban 2.5-7 s cada 100. El salto está entre 680×384 y 960×544.
- **Paradas:**
  - En f1500-1800 (apertura o carga, overlay 16) hay un 66 % en `func_ov016_0218f088`, un decodificador
    que llama por puntero. No es una espera nuestra.
  - En el campo, las caídas aisladas a 17-41 fps coinciden con el menú abierto. El menú se contaba
    como "VBlank: 3D" en el perfil (55-79 %), porque `settings_menu` se llama antes de cambiar
    `g_vita_sub`.

Cambios:
- **SMOOTHER AUTO FRAME SKIP** (opción, On por defecto), con histéresis:
  - Todos los fotogramas hasta ~15.5-18.5 ms.
  - "1 de cada 2" hasta ~28.5-32 ms, es decir, a partir de ~31 fotogramas por segundo del juego.
  - "1 de cada 3" solo por debajo de eso.
  - Con Off se vuelve al de la v016.
- **Perfil:** el menú abierto es ahora su propio paso ("menu open").
- **Log de GPU:** también se muestrea en el fotograma 61, porque con el 2D aplazado el 60 se presenta
  un fotograma después. Así vuelven a salir las líneas `v036-v042` y `GPU timing`.
- **Recomendación al usuario:** Resolution "2x" en 16:9.
- **Ajustes:** versión 46, 44 campos.

## v047: composición 16:9 al tamaño del 3D

Log de v046: el salto suave funciona (nivel 1, 20-23 cuadros dibujados/s a 40-45 fps), pero
en el campo la mitad de las presentaciones se saltaban (v042: 70-82 de 150) y cada swap
esperaba ~62 ms; la GPU sólo mostraba ~11 cuadros/s, a destiempo (los "trompicones").
`glFinish` tras la composición: 85-92 ms, igual con el 3D a 960x544 que a 680x384 (Resolution
2x no cambió nada), y aunque ese cuadro no tuviera 3D nuevo (3D: 3 us de GPU). El 3D solo
tarda 6-13 ms. Causa: en 16:9 (y con el 3D por encima de 256x192) el shader compositor
(diez lecturas de textura y los efectos de color del DS por píxel) se ejecutaba sobre toda la
pantalla de 960x544, sea cual sea la resolución del 3D.

Cambio: la imagen se compone en una textura al tamaño del 3D (opción "16:9 composition size":
Full display = antes, 3D size, 3D size max 384 lines = por defecto) y se escala a la pantalla
con una sola lectura por píxel (filtro lineal). Log "v047 16:9 composition at the 3D's size":
imágenes compuestas así y su tamaño, y en el cuadro de muestra la GPU pendiente antes
(`glFinish` previo) y la composición sola.

## v048: composición en dos pasadas, dos destinos 3D, caché de estado 3D

Log de v047: con "3D size, max 384 lines" se muestran 110-118 de cada 150 imágenes (antes
70-77), pero el compositor tarda 44-47 ms de GPU a 677x384 (el `glFinish` tras un FBO sí
espera; en "Full display" marca 2 us porque la escena de pantalla aún no se ha cerrado: falso).
El hilo de render tarda ~30 ms "enviando" cada 3D, la mayor parte esperando a la GPU.

- **Two-pass composition** (On): pasada 1 a resolución DS (256+lados x 192), sólo cuando cambia
  el 2D o sus registros de línea, a dos texturas: N (color sin píxel 3D, + si el alfa del 3D
  mezcla con lo de debajo) y K/M (color con un 3D opaco P = K + M*P, evaluado con P negro y
  blanco). Pasada 2 sobre la pantalla: 5 lecturas (N, K/M, scroll de la línea, 3D).
  Aproximación: la mezcla del 3D translúcido se hace como lerp(N, K+M*P, alfa).
- **Two 3D targets** (On): el 3D se dibuja alternando dos texturas (comparten depth), para no
  esperar a que la composición termine de leer la anterior.
- **3D state cache** (On): no repetir glTexParameteri/uniform/depth/stencil iguales entre lotes;
  cuenta lotes, tiempo en glDrawArrays, texturas hasheadas/decodificadas.
- Logs: "v048 two-pass composition", "v048 3D state cache", "v048 two-pass composition
  shaders" (al arrancar), "GPU target ... second target".

## v049: arreglo del crash de v048, hash de texturas rápido

v048 funcionó (shaders OK; en el campo a 960x544 Full display: 146 imágenes mostradas de 150,
4 descartadas, espera de swap 164 ms por informe frente a ~4,8 s antes) pero crasheó:
dq9_r3d, data abort en `_malloc_r` desde `init_depth_stencil_buffer` de vitaGL (heap corrupto)
justo cuando la escena alternaba 728x544 <-> 960x544 (4:3 plano / 16:9). Cada cambio borraba
y creaba 2 texturas de color, 2 framebuffers y sus depth buffers (más las texturas de la pasada
1); vitaGL los libera 4 swaps después, el pool de VRAM (32 MB) se agotaba y vitaGL caía al heap
de C.

- Destinos 3D guardados por tamaño (los dos últimos tamaños) y texturas de la pasada 1 por
  ancho (256 y 338): cambiar 4:3 <-> 16:9 ya no crea ni borra nada. Log "v049 3D targets made /
  reused" y memoria libre de vitaGL (VRAM/RAM) en cada informe y al crear un destino.
- Pool de VRAM de vitaGL 32 -> 64 MB.
- "Fast texture check" (On): el hash de texturas (usado una vez por textura y cuadro 3D) pasa a
  NEON, 4 carriles de 32 bits, 16 bytes por paso. En v048: 7828 hashes = 1,04 s del hilo 3D por
  informe (~7 ms por cuadro 3D).
- Otros datos v048: ~135 lotes por cuadro 3D, glDrawArrays ~4,6 ms por cuadro 3D.

## v050: el tirón cada ~7 s era el propio log

v049: sin crash. Campo 16:9 nativo Full display: 0-1 presentaciones descartadas por informe,
espera de swap ~29 ms por informe; fps del juego 42-47 (CPU). El usuario nota un tirón cada
~7 s = cada informe (300 cuadros a ~45 fps). En ese cuadro: ~35 `sceIoWrite` síncronos a la
tarjeta desde el hilo del juego, más dos `glFinish` (cola GPU ~9 ms) y otro en el hilo 3D.

- "Log written in background" (On): vita_log copia a un buffer doble de 64 KB; un hilo de baja
  prioridad lo escribe (cada 0,5 s o al pasar la mitad). Log "v050 log in the background: lines
  dropped".
- "GPU timing in log" (Off por defecto): los glFinish de las mediciones GPU sólo si se activa.
- Otros datos v049: 3D state cache Off -> glDrawArrays 1,0-1,5 s/informe vs 0,65-1,0 s On;
  hilo 3D ocupado ~4,6 s de ~6,6 s por informe (envío ~30 ms por cuadro 3D: siguiente cuello);
  VRAM libre de vitaGL ~1,5 MB y RAM ~0,8 MB (justo).

## v051: el decodificador del vídeo, recompilado (antes interpretado)

Log de v050: sin tirones; campo 42-47 fps. El vídeo inicial (f~1600-2700): 15-25 fps, el juego
dibuja 5-9 cuadros/s, sonido con underruns (estiramiento 1,9). Causa (encontrada con un build
headless de PC de dqix-enhanced, `make -f build.mk FRONTEND=none`): `func_ov016_0218f088` llama
por puntero a 0x02195f78, el decodificador de vídeo (26 KB de ARM a mano que el mapa de
símbolos marca como datos). El juego lo copia a ITCM si hay sitio; aquí no lo hay y lo llama en
su sitio -> `dispatch_call` no lo encuentra -> **intérprete**. Era el 66 % del hilo del juego.

- `recomp/build.py --code code.txt`: código marcado como datos que se recompila. Modo `flat`
  para código a mano: llamadas, retornos y saltos calculados dentro de la función son `goto`
  (un único `switch` compartido al final: con uno por salto GCC no terminaba); sólo un salto al
  lr de entrada vuelve. Las etiquetas: constantes pc±n dentro de la función y tablas de
  offsets desde ellas (281 encontradas solas) + las de `code.txt` (vistas en ejecución).
- Verificación en PC: comparación de 380 llamadas intérprete vs recompilado (registros + RAM +
  DTCM + VRAM idénticos) y volcado de cuadros 100-2700: **idénticos bit a bit** al original.
  0 saltos fuera (`flat_escape`) en 4500 cuadros.
- Opción "Recompiled video decoder" (On; Off = intérprete). Log "v051 recompiled video
  decoder: calls, us".

## v052: funciones calientes nativas, DMA al GXFIFO en bloque, hilo 3D al núcleo 3

Log de v051 (partida nueva hasta bajar del cielo, perfil activado, 238 informes): el vídeo ya
va a 60 (decodificador recompilado, ~60 llamadas/informe). Media de funciones ARM9 (% de todas
las muestras): DisableIRQInterrupts 8,3 (en realidad lo que sigue tras ella: sitio
ConfigureDMATransferAtomic+0x18 6,9 = DMA de listas al GXFIFO, y el manejador IRQ GXFIFO),
SubmitCommandToGeometryFifo 4,3, func_0204e1d8 3,4 (hasta 11 % con texto), SendGamecardBus
2,4 (cargas), func_020ca578 1,6, memcmp 02001aec 0,65 (hasta 19 % en cargas). "VBlank: 2D
finish" hasta 16 % en el campo: el worker 2D comparte el núcleo 1 con el hilo de render 3D.

- "Native hot functions" (On, runtime/native_hot.c, wrap.txt): func_0204e1c8 USA / 0204e1d8
  EUR (dibuja un glifo, 2 píxeles por byte, en un lienzo 4 bpp por tiles) y memcmp 02001aec.
  Verificado en PC: glifo 5000 casos aleatorios (recorte, coordenadas negativas) idénticos al
  código del juego; memcmp 13000 llamadas en el arranque, igual resultado (1 diferencia de RAM
  por una IRQ durante el original).
- "GXFIFO DMA in one go" (On): `gx_write_fifo_block` (shadow + cola del worker en un bucle,
  una publicación al final) en lugar de gx_write palabra a palabra.
- "3D render thread on core 3" (On): afinidad 0x80000 (por debajo del worker de sonido);
  `sceKernelChangeThreadCpuAffinityMask` al cambiarlo.
- Log "v052 native hot functions / GXFIFO DMA in one go", "v052 3D render thread on core".

## v053: creación de personaje, bordes de texturas suavizadas, toque trasero

- Log v052: en la creación de personaje (33–40 fps) tres búsquedas lineales sobre una lista de tablas
  (USA 020424e4 / 0204254c / 020425e4, EUR +0x10) llegaban al 13 % + otros. Ahora son nativas
  (`wrap_find_named_index`, `wrap_find_named`, `wrap_find_key16` en `runtime/native_hot.c`), bajo el mismo
  interruptor "Native hot functions". Prueba en PC (`DQIX_FINDTEST`): 1111 llamadas, 0 diferencias.
- "Smooth 3D textures": los texels transparentes toman el RGB medio de sus vecinos opacos (alpha bleed), así
  el filtro bilineal ya no mezcla el color "clave" (rojo/rosa) en los bordes de las letras. Cambiar la opción
  descarta la caché de texturas.
- Medición: tiempo de los manejadores de IRQ del ARM9 y de los bloques GXFIFO por DMA (línea "v053" del log),
  para separar el coste de DisableIRQ/ConfigureDMATransferAtomic.
- "Game profile (log)" pasa a estar arriba del menú (6º, tras Resolution).
- Toque trasero: se leen todas las muestras guardadas desde el último frame (un toque rápido entre dos
  frames se perdía) y se permite 600 ms y algo más de movimiento.

## v054: guardado en segundo plano, listas 3D de golpe, memcpy nativo, 2D en dos núcleos

Log de la v053 (partida nueva hasta el primer vídeo, perfil activado):
- **Partida guardada:** al final del log (f24600-24960, 25 fps) el ARM7 ocupa el 43-48 % del hilo del
  juego en `arm7_03802ffc`, el bucle que manda un byte al chip de guardado por SPI. Cada página
  escrita (128 bytes, ~500 por guardado; comprobado en PC: 506 escrituras `cmd 02`) reescribía el
  fichero de 64 KB entero en la tarjeta de memoria desde el hilo del juego.
- **Interrupciones:** ~115 manejadores de IRQ del ARM9 por fotograma, 1.1-1.3 s cada ~7 s (16 %),
  y dentro van los 0.8 s de bloques GXFIFO. En PC (`DQIX_IRQSTAT=1`), en el campo hay ~43 IRQ de
  GXFIFO y ~12 de DMA0 por fotograma. La causa es `MI_SendGXCommandAsync` (EUR 020ca0b8): manda cada
  lista de 118 en 118 palabras, una por interrupción "FIFO a menos de la mitad", y el juego espera en
  `WaitForFifoProcessingDone` (lo que salía como `SubmitCommandToGeometryFifo`, 7-9 %).
- **memcpy (02001a40):** 4-7 %. Ya estaba envuelto (texto HD), pero copiaba byte a byte.
- **"VBlank: 2D finish":** 5-44 %. El hilo 2D está ocupado el 44-70 % del tiempo en pueblos.
- **Líneas lilas:** el usuario confirma que salen con "2D finishes during the next frame". Las líneas
  que quedan por dibujar leían en vivo las paletas, la OAM y la VRAM que el siguiente fotograma ya
  estaba cambiando.

Cambios:
- **SAVE FILE WRITTEN IN BACKGROUND** (`runtime/card.c`): una página solo marca el guardado como
  cambiado. Cuando el juego lleva medio segundo sin tocar el chip, un hilo de baja prioridad
  escribe una copia. Al abrir el menú y al salir se escribe en el acto.
- **3D LISTS SENT AT ONCE** (`wrap_gx_async`, `runtime/native_hot.c`): la lista entera va a la cola
  de geometría de una vez (`gx_send_list` en `io.c`, mismo camino que el DMA rápido). Luego se hace
  lo que hacía la interrupción del último DMA: GXFIFO desactivada, no ocupado, `callback(arg)`.
  La dirección de `MIi_GXDmaParams` se lee del literal de la función. En PC (`DQIX_GXHLE=1`) se
  pasa de ~15000 a ~1900 IRQ cada 300 fotogramas. Las imágenes son iguales salvo la fase de alguna
  animación, y la partida guardada sale idéntica.
- **NATIVE MEMCPY:** entre rangos de RAM principal o DTCM contiguos, un `memmove` con los mismos
  registros finales. Si el destino solapa por delante del origen, se usa el bucle del juego. En PC
  (`DQIX_MEMCPYCMP=1`): 20000 copias con registros idénticos. Las únicas diferencias de memoria
  están fuera del destino (interrupciones que corren durante el bucle original).
- **2D ON TWO CORES:** un segundo hilo, en el núcleo 3 (prioridad +30), dibuja el motor B de cada
  línea y el primero dibuja el A. `bgl`/`objl`/`line6` pasan a ser uno por motor. Una línea está
  hecha cuando los dos la han hecho.
- **Arreglo de "2D finishes during the next frame":**
  - Al aplazar, se copian paletas y OAM. Cada hilo las toma al empezar una línea (época
    `s_frz_epoch`), y el juego espera a que todos hayan empezado una línea con la copia.
  - La primera escritura a VRAM (`resolve` en `mem.c`) o a VRAMCNT (`io.c`) espera a que terminen
    las líneas pendientes.
  - La paleta va ahora por `Engine.palp`/`oamp`.
- **Log:** líneas `v054 save in background ...` y `v054 2D on two cores ...`.
- **Ajustes:** versión 54, 4 campos nuevos.

## v055: VRAM copy-on-write, polígonos más rápidos, temporizadores, lecturas de cartucho al instante

Log de la v054 (unos 22000 fotogramas, partida en marcha):
- El hilo del juego sigue al 100 % (sin "60 fps hold"). El hilo de render 3D dibuja 0.3-1 s cada
  ~7 s: la GPU va sobrada.
- Con "2D on two cores" desactivado, las esperas a VRAM salen como `DisableIRQInterrupts` /
  `ConfigureDMATransferSafeAtomic+0x18` (10-21 %). Son la protección de la v054: 100-150 esperas
  por informe y 0.3-1.4 s, porque el juego escribe VRAM por DMA justo en el VBlank. El aplazamiento
  del 2D no ganaba nada.
- Con "2D on two cores" activado y una pantalla oculta (hidden engine 1), "frozen palettes/OAM"
  marca 0.6-2.3 s y "VBlank: 2D finish" un 15-33 %. Las líneas iban partidas igualmente, y el hilo
  B (prioridad baja en el núcleo 3, con el sonido al ~45 %) tardaba en pasarlas.
- `SendQueuedDataToGeometryFifo` + `SubmitCommandToGeometryFifo` suman un ~13 %, que es el tiempo
  de alimentar la cola de geometría (bloques GXFIFO de 0.4-0.56 s por informe).
- "VBlank: 3D" + "line 215 3D" suman un 10-35 %, esperando al hilo de geometría (ocupado 2.6-5 s de
  cada 7 s).
- "timers" está en un 4-5 %, `SendGamecardBusCommand` en un 10-12 % durante las cargas, y las
  copias de matrices `func_020ca578` / `020ca538` en un ~2.4 %.

Cambios:
- **2D VRAM COPY-ON-WRITE:** con la protección activa, la primera escritura a un trozo de 16 KB
  de VRAM que lean los motores 2D lo copia antes. El trozo se elige por banco: habilitado, MST no
  LCDC, ni textura/paleta de textura, ni ARM7. El dibujo lee la copia (`vx()` en todos los
  punteros a VRAM del render). Tras publicar la copia se espera a que cada hilo empiece una línea
  (`frz_epoch_wait`). Solo VRAMCNT sigue esperando.
- **2D en dos núcleos:** las líneas solo se parten si se ven las dos pantallas.
- **FASTER POLYGON SETUP:**
  - Las divisiones de 64 bits (sin divisor entero en el A9) pasan a doble precisión si
    |a|,|b| < 2^52. El cociente truncado es el mismo: la distancia al entero es ≥ 1/|a|. Prueba
    aparte: 3·10^8 casos, 0 diferencias. En PC (`DQIX_GXFAST=1`), las imágenes son idénticas.
  - Los polígonos enteros dentro de la vista no se recortan.
  - Además, un tope en `clip_plane` para no pasar de 10 vértices.
- **NATIVE MATRIX COPIES** (`wrap_mtx_copy64`/`48`):
  - 020ca578 copia 64 bytes y 020ca538 copia 36 (3x3).
  - En PC (`DQIX_MTXCMP=1`): 100000 + 20000 copias con 0 diferencias.
  - La matriz de recorte de la sombra se guarda con las dos matrices de las que sale. Antes,
    cada una de las 16 palabras la volvía a multiplicar entera.
- **Listas por CPU en bloques:** `wrap_gx_send` usa `gx_write_fifo_block`.
- **FAST TIMERS:**
  - La próxima desbordada se guarda con el estado del que sale, así que cada línea solo compara.
  - El preescalado pasa a ser un desplazamiento.
  - En PC, imágenes y partida guardada idénticas.
- **INSTANT CARD READS:** como en DeSmuME. En PC la partida carga y juega igual.
- **Perfil:** línea "v055 geometry thread" con lo que hace el hilo de geometría (matrices,
  vértices, polígonos, luz, otros, cola).
- **Ajustes:** versión 55, 5 campos.

## v056: disposiciones 16:9 con la pantalla pequeña superpuesta

Lo pide el usuario, como el "WIDESCREEN 16:9" de SM64DS.
- **Dos disposiciones nuevas** al final de la lista (los índices guardados no cambian): "Large top
  16:9" y "Large touch screen 16:9". La grande va a 725x544 en el centro. La pequeña, a 195x146,
  se dibuja encima en la esquina elegida en "Small screen corner" (7º en el menú, por defecto
  arriba a la derecha).
- **16:9:** el 3D ensanchado (`g_wide_side`) cubre toda la pantalla cuando el motor A (el del 3D)
  está en la pantalla grande. El 2D solo sigue en 4:3 en el centro.
- **Orden de dibujo:** en `vita_gpu_present` y en el camino por CPU se dibuja primero la pantalla
  de mayor tamaño.
- **Toque:** dentro de la pantalla pequeña superior no cuenta como toque en la táctil grande.
- **Ajustes:** versión 56, campo `small_corner`.

## v057: motor 2D B en el hilo de geometría, pantalla pequeña a media velocidad

Log de la v055: el usuario dice que va más lenta y que el sonido (también el del vídeo de la
introducción) se oye más lento.
- **Causa:** con las dos pantallas visibles (vídeo de la intro, luego "Large touch screen",
  hidden engine -1) "2D on two cores" partía las líneas. El hilo B, en el núcleo 3 detrás del
  trabajador de sonido (3-6 s ocupado por informe), tardó 3-5.5 s por informe en dibujar la
  pantalla de abajo.
  - El juego lo esperaba: "frozen palettes/OAM" 1-2 s, "still waited a frame later" 1.7-3.7 s y
    "VBlank: 2D finish" 40-66 %.
  - Las copias de VRAM salían a ~2 ms cada una por la misma espera.
  - Bajó a 30-35 fps. "Sound at real speed" estira el audio (stretch 1.7-2.0), de ahí que se oiga
    lento.
  - En la v054 se jugaba casi siempre con una sola pantalla, así que no se notaba.
- **Lo que sí funcionó:**
  - "timers" pasa del 4-6 % al 0.8-1 %.
  - El hilo de geometría está ocupado un 25 %: polígonos 45-58 %, cola ~20 %, vértices ~17 %.
- **Fase del 2D:** el hilo B escribía la misma variable de fase, así que la "rest of the line" del
  2D salía falseada.

Cambios:
- **"2D engine B on":** Off / Geometry core (por defecto) / Core 3 thread.
  - Las líneas partidas van a una cola propia (`s_bq`, `s_b_posted`, `s_done_b`) y cada línea
    dice quién la dibuja.
  - El hilo de geometría la vacía cuando no tiene geometría (`vita_2d_b_work(1)` en el reposo de
    `gx_worker`).
  - Solo se parte si el hilo de geometría ya funciona.
- **SMALL SCREEN AT HALF RATE** (por defecto activado): en las disposiciones con una pantalla
  pequeña (campo `minor`), su motor se dibuja en uno de cada dos fotogramas dibujados
  (`s_frame_hidden`). Los otros conservan la imagen anterior.
- **Fases 2D por motor** (`g_vita_2d_phase_e[2]`): el perfil da una línea por motor.
- **Log:** línea `v057 2D engine B on ...`.
- **Ajustes:** versión 57.
- **Incluye** las disposiciones 16:9 de la v056.

## v058: comandos de geometría nativos, la espera del VBlank no espera a quien no dibuja

Log de la v057 (pueblo con "Large touch screen", el usuario mide ~50 fps sin log y 60 en las
casas):
- "VBlank: 2D finish" 12-20 %, del que "frozen palettes/OAM" son 0.1-0.3 s por informe.
  `frz_epoch_wait` esperaba a que el motor B empezase una línea aunque no estuviese dibujando:
  el hilo de geometría solo dibuja 2D cuando no tiene geometría.
- `SendQueuedDataToGeometryFifo` 9 % (listas por DMA de una vez) + `SubmitCommandToGeometryFifo`
  8.6 %. Este último pone el comando en un búfer solo mientras hay un DMA en curso; con las listas
  de una vez (v054) nunca lo hay, así que cada comando era una escritura de E/S a 0x04000400 más
  un `MI_CpuSend32`.
- El hilo de geometría está ocupado un 54 % (con el 2D del motor B): polígonos 60 %.
- ARM7 7-13 %, "frontend other" 4-6 %, "line 215 3D" 5-11 %.

Cambios:
- **NATIVE GEOMETRY COMMANDS** (`wrap_gx_cmd`, USA 020b6acc / EUR 020b6adc): el comando y sus
  parámetros van a la cola en un solo bloque. La dirección del estado (0x0210CF78 en EUR) se lee
  del literal. Con un búfer activo o pendiente se usa el código del juego. En PC: partida guardada
  idéntica e imágenes iguales salvo la fase de animación (texto que se escribe, llamas).
- **`s_inline_a` / `s_inline_b`:** el aplazamiento solo espera a un lado que esté dentro de una
  línea. Va con barreras seq_cst a los dos lados (`line_view` / `frz_epoch_wait`).
- **Ajustes:** versión 58.

## v059: alimentación rápida de geometría y caché de llamadas

- `gx_feed_block` (runtime/gpu3d.c): las listas GX que manda el juego por FIFO ya no pasan palabra a palabra por la sombra y la cola. La sombra solo procesa cabeceras y comandos de matriz (0x10-0x1C); el resto de parámetros se salta en bloque. La cola se llena por tramos hasta el límite de lote. Opción "Fast geometry feed".
- Caché de llamadas (runtime/dispatch.c): `dispatch_find` guarda en una tabla de 2x1024 entradas la dirección y la función recompilada (solo funciones fuera de overlays). Opción "Call cache".
- Log: línea v059 con palabras alimentadas, parámetros saltados y aciertos/fallos de la caché.
- Host: partida guardada idéntica y fotogramas idénticos a la v058.

## v060: caché de ROM, menú estilo Wind Waker, vídeos suavizados

- Log v059 (vídeo dentro del juego a 26 fps): 36 % del hilo del juego en la lectura del cartucho (ReadBlocksFromCartridge) y 7,6 % en func_020cd5e4. La ventana de ROM de 32 KB se rellenaba con fseek+fread casi cada 512 bytes (vídeo y cargador en segundo plano leyendo por turnos).
- Caché de ROM (runtime/main.c): 24 líneas de 64 KB, LRU, sceIoPread y un hilo que lee por adelantado la línea siguiente. Opción "ROM cache + read-ahead".
- func_020cd5e4 (USA 020cd5d4, wrap `math_restore`): restaura los registros del divisor y la raíz cuadrada en cada cambio de hilo (~570 por fotograma). Antes eran 4 divisiones de 64 bits y 3 raíces; ahora es una de cada. Opción "Native math at thread switch". En el host, la partida guardada y los fotogramas son idénticos.
- "Smooth movies" (vita/gpu.c): bicúbico Catmull-Rom (9 lecturas bilineales) sobre la pantalla 2D mientras corre el decodificador de vídeo; opciones Off / Movies / All 2D screens.
- Menú: "Settings" con las opciones de jugador y una fila "Advanced settings" con el resto en orden alfabético. Controles y colores como en TWW: Cruz/Derecha cambia, Izquierda cambia hacia atrás, Círculo vuelve o cierra, L/R pasan página; verde si cambió del valor por defecto, gris si no.
- Panel trasero: seguimiento por dedo (id); un dedo apoyado ya no bloquea los toques. Los toques descartados se registran en el log con su motivo.
- Log v060: aciertos y fallos de la caché de ROM, lecturas anticipadas, us leyendo la ROM, imágenes suavizadas, restauraciones de math; desglose de "VBlank: 3D" y "line 215 3D" (espera a geometría, ordenación, construcción del fotograma GPU).

## v061: sin lista 4:3 en panorámico, cola de geometría empaquetada, menú más grande

- Log v060 en el mapa del mundo (~32 fps): el núcleo de geometría al 71 %, la mitad en polígonos, y el hilo del juego esperándolo en VBlank un 26 % de su tiempo (2,46 s de cada informe). 8,3 M de palabras de geometría por informe (3 veces el pueblo).
- Cada polígono se recortaba y preparaba dos veces: para la imagen panorámica y para la 4:3 del DS. Ahora, en panorámico con renderizador GPU, de la 4:3 solo se guarda un registro (vértices y estado), y la lista se construye desde él cuando hace falta: fotograma no panorámico o mixto, escena plana dibujada en 4:3, o captura de pantalla dibujada en la CPU (`gpu3d_capture_needs_3d`). Tras una reconstrucción se vuelve a construir siempre durante 120 o 600 fotogramas. Opción "4:3 polygons only when needed".
- Cola de geometría empaquetada: una entrada marcador y dos palabras FIFO por entrada (la mitad de bytes entre núcleos). Opción "Packed geometry queue".
- Menú: Smooth 3D textures, Smooth movies, Small screen at half rate, Frame skip y Rear touch pasan a Advanced; letra 25 px, filas de 31 px, panel de 912 px.
- Log v061: polígonos sin preparar, listas reconstruidas, bloques empaquetados, y en qué pantalla y a qué ancho se suaviza el vídeo.
- Host: `normal_polygon` separado de `submit_polygon_`; partida guardada y fotogramas idénticos.

## v062: banda de guarda en la lista panorámica, búsqueda de rectángulos nativa

- Log v061: el mapa del mundo a ~40 fps. El núcleo de geometría sigue al 70 % (polígonos 42 %); 366798 polígonos recortados frente a 38190 sin recortar. 97788 polígonos no registrados: el registro 4:3 tenía POLY_MAX entradas y ahora tiene WPOLY_MAX.
- Banda de guarda (`wide_submit`): si w > 0, z está en -w..w y x, y en ±4w, el polígono va entero a la GPU, sin recortarlo en la CPU. Si queda entero fuera por un lado, se descarta. El ybot de la ordenación se limita en vez de marcarlo degenerado. Opción "GPU clips wide polygons".
- El pueblo cae a ~45 fps: func_0205b1bc (32 % del hilo del juego) es la búsqueda del rectángulo que contiene un píxel, llamada por cada píxel del texto y los rellenos de los cuadros (0205b540, 0205b744). Ahora es nativa (wrap `rect_find`, USA 0205b1ac). En el host, 10240 llamadas comparadas con DQIX_RECTCHK: 0 diferencias. La partida guardada es idéntica; 9 fotogramas difieren solo por el tiempo emulado. Opción "Native text box search".
- Log v062: polígonos enteros y descartados, búsquedas nativas, y el tiempo de la alimentación de geometría dividido entre la sombra y la cola.

## v063: preparación de polígonos en un segundo núcleo; banda de guarda apagada

- El usuario: "GPU clips wide polygons" causa efectos raros que marean. Ahora está apagada por defecto y se apaga una vez en los ajustes anteriores a v63.
- Log v062 en el mapa del mundo (~40 fps), por informe: 7,5 M de palabras de geometría. El núcleo de geometría está al 66–71 %, la mitad en polígonos. El juego espera a la geometría en VBlank 0,4–0,86 s (5–11 %). La alimentación figuraba con 1,2 s de sombra + 0,39 s de cola, pero esa medida estaba inflada: las tres lecturas de reloj por llamada (más de 200 mil llamadas por informe, cada una una llamada al sistema) costaban más que lo medido. Ahora se mide una llamada de cada 16.
- Preparación de polígonos en un segundo núcleo: con la lista 4:3 registrada (v061), el núcleo de geometría solo culla y registra cada polígono. Un hilo en el núcleo del 2D, con más prioridad y dormido cuando no tiene trabajo (semáforo y espera activa de 60 us), recorta y prepara la lista panorámica desde los registros, en orden. En VBlank el juego también lo espera (`ps_drain`). `wide_submit` pasa a `wide_submit_in(WIn*)`, sin globales. Opción "Polygon setup on second core".
- Log v063: polígonos, tiempo ocupado, veces que se durmió y espera del juego en VBlank.

## v064: escaneo rápido de la copia de matrices, núcleo de la preparación de polígonos, sin 10 s lentos tras las batallas

- Log v063 en el mapa del mundo (~47 fps): el hilo del juego es ahora el límite (código del juego 68 %). La geometría está al 58 %, el hilo de preparación al 46 % del núcleo 2D, y la espera en VBlank es de solo ~17 ms. La alimentación de geometría, ya bien medida, es 1,3 s de sombra + 0,46 s de cola por informe (~28 % del hilo del juego).
- Escaneo rápido de la sombra: palabra de cabecera entera, suma de los cuatro números de parámetros desde la tabla, y salto en un paso salvo que haya un comando de matriz (que se ejecuta en la copia). Si un comando sigue en el bloque siguiente, pasa a la ruta normal. Opción "Fast matrix copy scan". La comprobación de VBlank (v034, mismatches) lo valida en la consola.
- Cola empaquetada: con paso 4, las palabras se copian tal cual sobre las entradas (memcpy).
- Tras una batalla (su captura de pantalla), la lista 4:3 se construía en el núcleo de geometría durante 600 fotogramas, sin el segundo núcleo: el juego esperaba 1–1,5 s por informe (30 fps al salir). Ahora son 30 fotogramas, igual que en las escenas planas.
- "Polygon setup on second core": Off / 2D core / Core 3. En el núcleo 3 va con menos prioridad que el sonido y el dibujo 3D. En el log v063, con el núcleo 2D ocupado 5–6 s por informe, "VBlank: 2D finish" subía al 15 %.

## v065: escaneo rápido continuo y listas de geometría enteras

- Log v064 en el mapa (~50 fps): mismatches 0, así que el escaneo rápido es correcto. La sombra baja de 1,3 a 0,9 s por informe, pero SendQueuedDataToGeometryFifo sigue en el 17 % del hilo del juego.
- Dos motivos. Las listas se entregaban en trozos de 1 KB, y un comando partido entre dos trozos hacía que el resto del trozo siguiente fuera por la ruta lenta: la ruta lenta no volvía a la rápida. Ahora vuelve en cuanto queda en un límite de comando, y las listas se entregan enteras cuando están en una sola pieza de memoria (hasta 64 KB en `gx_send_list` y `wrap_gx_send`).
- La medida de tiempo por bloque (dos llamadas al sistema por KB) pasa a ser 1 de cada 16.
- Log v064: añade las cabeceras que van por la ruta lenta.
- "Polygon setup on second core" en Core 3 baja los fps y corta el sonido. Queda en el núcleo 2D.

### Pendiente: paredes que ondulan en el mapa
El usuario ve en algunas paredes del mapa del mundo (montañas) un movimiento ondulante, como aire caliente. No es del juego. No desaparece apagando Polygon setup on second core, Smooth 3D textures, 4:3 polygons only when needed, Packed geometry queue, Fast geometry feed ni Native geometry commands. Hay que analizarlo más adelante. Ideas: precisión de w o z en polígonos grandes (división de perspectiva, z por vértice con gdiv), o interpolación de texturas en polígonos muy recortados.

## v066: líneas 2D también en el núcleo de geometría, guardado de math nativo, copia de ficheros nativa

Análisis de los dos logs de v065 (102 y 85 informes por debajo de 56 fps), por tipo de caída:
- Conversaciones y menús (44–50 fps, la de Stella incluida): "VBlank: 2D finish" en el 10–21 % del hilo del juego. Las últimas líneas del fotograma llegan de golpe y el hilo 2D las dibuja solo, mientras el núcleo de geometría está casi parado (15–30 %). Ahora el núcleo de geometría, sin trabajo propio, toma líneas enteras desde el extremo más nuevo de la cola, mientras el hilo 2D va desde el más antiguo. Cada línea se reclama con CAS. Hay un tercer lado (c) en la congelación de paletas y en `lines_done`. Opción "2D lines on geometry core".
- Escenas con muchos cambios de hilo (~190 por fotograma): func_020cd5a4, el guardado del divisor y la raíz en cada cambio, llegaba al 10 %. Ahora es nativo (wrap `math_save`, USA 020cd594). En el host, 61440 llamadas comparadas con DQIX_MSCHK: 0 diferencias. Usa el interruptor "Native math at thread switch".
- Carga de partida: VectorizedInvertedMemcpy llegaba al 21 %. Ahora es nativo (wrap `vimemcpy`, USA 020ca650) con la copia v054 (solo de RAM a RAM; si no, el original).
- Mapa (~50 fps): lo limita el código del juego (dibujo de modelos, BackgroundLoader de Ov33). El usuario prefiere no hacer nativo el dibujo de modelos.
- Texto de los cuadros (func_0206b38c, func_020444a4): el juego analiza el mensaje carácter a carácter con copias de 2 bytes. Es lógica del juego y se queda como está.
- Log v066: líneas tomadas por la geometría, guardados de math y copias de fichero.

## v067: líneas 2D en el núcleo de geometría, apagado

- El usuario, con la v066: imagen revuelta, "como un canal de pago sin contratar". La causa: el dibujo de una línea usa memoria temporal por motor (line6_e, bgl_e, objl_e, la línea 3D, la lista de texto HD, tab de tx_occurrence). Con v066, dos hilos dibujaban a la vez líneas del mismo motor y se pisaban.
- "2D lines on geometry core" queda apagado para todos y fuera del menú. Para recuperarlo, la memoria temporal tiene que ser por hilo (índice 2 para el hilo que ayuda) y g_tx/g_3d_line32 tienen que ser seguros.
- El guardado de math y la copia de ficheros nativos de v066 se mantienen.

## v068: preparación de polígonos compartida

- Log v067 con cuatro personajes en el grupo: 88 de 202 informes por debajo de 56 fps (el 39 %). Las peores caídas, de 31 a 37 fps, son en el mapa y en el pueblo. En ellas el hilo del juego reparte su tiempo así: código del juego 53–61 %, espera al 2D en VBlank 15–17 % (hilo 2D ocupado 64–73 %), espera a la geometría 5–11 %, línea 215 5–9 %. El núcleo de geometría está al 44–55 %.
- Causa de la espera al 2D: el hilo de preparación de polígonos (v063) tenía más prioridad que el hilo 2D en su mismo núcleo y le quitaba tiempo.
- Ahora la preparación va con un candado (`ps_lock`) y una posición compartida (`ps_rc`). Prepara quien tenga el candado, siempre en orden: el núcleo de geometría cuando no tiene trabajo propio (32 registros por turno), el hilo de preparación (ahora con MENOS prioridad que el 2D) y el hilo del juego en VBlank en lugar de esperar.
- Log v068: polígonos preparados por cada uno.
- Lo que queda es código del juego, sobre todo el dibujo de modelos (MaterialBindProc, matrices de huesos, intérprete de comandos de render, ~20–25 % del hilo del juego). Es el siguiente candidato si hace falta.

## v069: el hilo 2D prepara polígonos cuando no tiene líneas

- Log v068: "VBlank: 2D finish" baja del 15–17 % al 6–8 %, pero "VBlank: 3D" sube al 7–16 % y la media queda en 52,7 fps. El hilo de preparación, con poca prioridad, casi no llegaba a ejecutarse: el hilo 2D espera activamente unos 2 ms antes de dormir. El trabajo se acumulaba hasta VBlank y lo acababa haciendo el hilo del juego.
- Ahora el propio hilo 2D, cuando no tiene líneas que dibujar, prepara polígonos de 16 en 16 (`vita_ps_help2`). El núcleo de geometría sigue ayudando de 32 en 32, y el juego solo hace lo que quede en VBlank.

## v070: comandos de geometría enteros y vértices con NEON

- Log v069: la preparación de polígonos la hace ya casi toda el núcleo 2D. Con el grupo completo en el mapa, el límite es el núcleo de geometría: ocupado ~64 %, el juego lo espera un 12 % en VBlank y hay ~9 M palabras por informe. En ese núcleo, ~30 % son vértices y ~19 % iluminación.
- Comandos enteros (`fifo_feed`): un bloque empaquetado es la lista de palabras seguidas en el anillo. El núcleo lee la cabecera y ejecuta cada comando directamente sobre sus parámetros, sin una llamada por palabra. Un comando que se pasa del final del bloque sigue palabra a palabra. En el host (DQIX_FEEDTEST, en `gx_send_list`, 14,7 M palabras) los fotogramas y la partida guardada son idénticos. Opción "Whole geometry commands".
- Transformación de vértices con NEON en `submit_vertex`: vshll/vmlal/vshrn, las mismas sumas de 64 bits y el mismo truncado. Opción "NEON vertices".
- Glitch del monte con la textura del agua (foto del usuario en el mapa): aún sin diagnosticar. El hash rápido recorre todos los bytes, así que una colisión es poco probable. Hay que comprobarlo apagando, una a una, Fast texture check, Polygon setup on second core y 4:3 polygons only when needed.

## v071: polígonos construidos en su sitio y texturas 3D de su propio fotograma

- Log v070: 69 informes, media 51,4 fps. En el mapa, el núcleo de geometría baja al 52–57 % (antes ~64 %). La GPU no es el freno: el hilo de dibujo 3D dibuja ~1,4 s por informe (~20 % del núcleo 3), sin presentaciones saltadas y con esperas de VSync pequeñas. El freno es el hilo del juego: código del juego ~61 % (dibujo de modelos ~25–30 %), "building the GPU frame" ~8 % (0,64 s por informe), espera a la geometría ~7 %, espera al 2D ~7 %.
- Polígonos construidos en su sitio: gl_frame construía los polígonos en g_gl_polys y render() los copiaba todos (~2000 × ~400 bytes) a un búfer de trabajo. Ahora gl_frame reserva antes el búfer (`vita_r3d_reserve`) y los construye directamente allí. Opción "Polygons built in place".
- El río en la ladera: con el renderizador por software no sale, así que es cosa de la ruta GPU. Hipótesis: el hilo 3D dibuja el fotograma N (y lee sus texturas de la VRAM) mientras el juego ya corre el N+1. El campo carga texturas por streaming: el juego cambia VRAMCNT de un banco de textura o paleta de textura (MST 3) y escribe las nuevas, y el fotograma N lee las del N+1. Ahora, antes de que cambie VRAMCNT de un banco que es o pasa a ser de textura (A–G, MST 3), se dibuja el 3D pendiente (`render_flush(0)`). Opción "3D textures of their own frame". Falta que el usuario lo confirme.
- Log v071: fotogramas construidos en su sitio, y esperas y tiempo por cambios de banco de textura.

## v072: profundidad exacta con w-buffer y matrices con NEON

- El usuario: "3D textures of their own frame" no arregla el río; solo lo quita el renderizador por software. Más concretamente, es el río que se cuela por encima de la ladera, así que parece un problema de profundidad, no de textura.
- Hipótesis: con w-buffer, la profundidad era w, y la GPU interpola la profundidad linealmente en pantalla, cosa que w no es (1/w sí). En un polígono grande, la profundidad se hunde y se ve lo que hay detrás. Ahora, en fotogramas con w-buffer, zn = 1 - wmin/w: lineal en pantalla como 1/w y en el mismo orden que w (wmin es el mínimo del fotograma). Opción "Exact w-buffer depth". El log cuenta los fotogramas con w-buffer: si el campo no usa w-buffer, la causa es otra.
- MaterialBindProc y BoneMatrixDataSubmissionProc_Type2 son envoltorios finos de SubmitCommandToGeometryFifo, que ya es nativo. Su tiempo estaba en los productos de matrices de la copia del hilo del juego (y del núcleo de geometría). Hacer nativas las dos funciones no daría casi nada. Ahora mult4x4/4x3/3x3/translate van con NEON (vmull/vmlal/vshrn, mismas sumas de 64 bits y mismo truncado), en los dos hilos. Opción "NEON matrices".

## v073: orden DS de los translúcidos y lecturas de cartucho nativas

- **DS order for translucent** (`g_vita_tsort`, on): en el modo panorámico los polígonos translúcidos
  se ordenaban por la Y de la lista ancha, que no coincide con la de la lista 4:3 de la DS (la que usa
  el renderer por software, el único que quitaba el "río en la ladera" del mapa). Ahora la clave de orden
  se calcula con la Y que tendría el polígono en la lista 4:3 (recorte y proyección como la DS).
  Log: polígonos reordenados así. El v072 confirmó 0 cuadros con w-buffer: no era la profundidad.
- **Native card reads** (`g_vita_card_native`, on): ReadBlocksFromCartridge (EUR 020d0bf8) leía cada
  bloque de 512 bytes del puerto de datos palabra a palabra (4-5 % del hilo del juego en el mapa,
  más al cargar). Con el cartucho instantáneo, el bloque va directo del buffer a su sitio; comando,
  arranque y contabilidad como el juego; el caso desalineado sigue por func_020d085c.
  Host: mismas imágenes salvo animaciones desplazadas por tiempo, save igual salvo tiempo de juego.

## v074: plano lejano por polígono y caché de listas

- Log v073: "DS order for translucent" reordenó 0 polígonos (no era eso). Foto del río: es el
  río *detrás* de la colina, lejos, dibujado encima. Causa probable: desde v063 los polígonos de la
  lista ancha se montan en otro núcleo a partir de registros, pero el recorte del plano lejano leía
  los atributos ACTUALES del núcleo de geometría (`cur_poly_attr`), no los del polígono: polígonos
  lejanos que la DS descarta (bit 12 "render far" a 0) se dibujaban. **Far plane per polygon**
  (`g_vita_farfix`): el recorte usa los atributos del propio registro. Log: polígonos cuyo bit difería.
- **Display list cache** (`g_vita_gx_lcache`): el 10.8 % de "SendQueuedDataToGeometryFifo" era en
  realidad el envío de listas (gx_async nativo, cargado a la última función entrada): escaneo de
  matrices sombra + copia a la cola, 5 M palabras por informe. Ahora una lista ya vista (mismo
  puntero, longitud y palabras, memcmp) repite sólo sus comandos de matriz sobre la sombra y la
  cola recibe una referencia a la copia de la caché (entrada 0xFFFE0000|n, puntero). Una copia sólo
  se sustituye cuando el núcleo de geometría ya pasó su último uso. Listas que cambian se dejan.
- Medido en PC (mapa): 13 % de los comandos son de matriz; el juego lee la matriz de vectores
  (0x680) ~24k veces por cada 600k palabras de clip: la sombra de vec sigue siendo necesaria.
- Arreglado el formato del fprintf de ajustes de v073 (salto de línea en medio).

## v075: niebla de la DS en el renderer GPU; caché de listas con comprobación muestreada

- Log v074: el río sigue. "Far plane per polygon" sí corregía un fallo real (miles de polígonos
  por informe con el bit distinto), pero no era el río.
- Causa encontrada: **el renderer GPU de la Vita no tenía niebla**. En el mapa la DS usa niebla
  (DISP3DCNT 0x31b9: bit 7, color, shift 1; FOG_COLOR 0x001f7ff9, FOG_OFFSET 0x5500, medido en PC
  con la partida del usuario). El renderer software (el único que "arreglaba" el río) la aplica.
  **DS fog** (`g_vita_fog`): en el shader de polígonos, densidad por la tabla de la DS (textura
  34x1 lineal) con la profundidad del fragmento, para polígonos con bit 15; modo sólo alfa (bit 6);
  niebla del plano trasero (bit 15 del color de borrado) en el color de borrado. El bit de niebla
  entra en la clave de lote.
- Caché de listas v074: 44000 listas/informe desde la caché pero el tiempo del envío igual
  (GXFIFO DMA blocks ~600 ms): el coste es la latencia de memoria (listas frías en la RAM de la
  DS), y el memcmp completo leía la lista y la copia. **Sampled** (por defecto): compara 4 trozos
  de 32 bytes; parámetros de las matrices guardados aparte, contiguos. Cualquier desajuste de las
  matrices sombra en VBlank invalida la caché.

## v076: píxeles opacos de polígonos translúcidos; montaje de polígonos en el hilo 3D

- Log v075: niebla funcionando (hasta 66000 lotes con niebla por informe) pero el río sigue.
- Diferencias software vs GPU revisadas (lista en la respuesta al usuario). La más probable:
  el software decide opaco/translúcido **por píxel** (alfa final 31 = opaco: escribe profundidad),
  la GPU por lote: un polígono con textura A3I5/A5I3 (o con texeles semitransparentes) no
  escribía profundidad en ningún píxel, y lo que venía después detrás se veía encima.
  **Opaque pixels write depth** (`g_vita_opaque_split`): esos lotes (alfa de polígono 31, sin
  bit 11) se dibujan en dos pasadas: píxeles alfa>=0.998 con profundidad, luego el resto. El alfa
  del polígono entra en la clave de lote.
- **Polygons built on the 3D thread** (`g_vita_defer_build`): "building the GPU frame" era 0.4-0.5 s
  por informe (12-15 % del hilo del juego). El hilo del juego pasa sólo los punteros de la lista;
  el hilo 3D construye. Contador de generación de bancos (FLUSH): si la lista se reutilizó antes de
  construir, se descarta el cuadro.
- El bajón a ~35 fps del log v075 (f6019): "waiting for geometry" 1.37 s en VBlank: el núcleo de
  geometría al 63 % con 549k polígonos recortados; coincidió con cambios de disposición de pantallas.

## v077: sin cuadros perdidos; orden en el hilo 3D; primeras piezas nativas del 3D

- v076: río resuelto (confirmado por el usuario: "Opaque pixels write depth").
- Microcortes del v076: "dropped (list reused)" 10-45 cuadros por informe (el hilo 3D llegaba tarde
  y la lista ya se había reutilizado). Ahora en el FLUSH que la reutiliza el hilo del juego construye
  él mismo cualquier cuadro pendiente (CAS 1->2 sobre `deferred`), o espera al hilo 3D si lo está
  construyendo. Log: "frames built by the game thread at the swap".
- **Polygons sorted on the 3D thread** (`g_vita_defer_sort`): el qsort de la lista ancha en VBlank
  (~100-160 ms por informe) se hace sobre la copia de punteros del trabajo.
- **Native 3D helpers** (`g_vita_native3d`), wrap.txt (USA): 020c54fc clip_read (matriz de recorte en una
  lectura: `gx_clip16`), 020c6914 mtx_copy12 (4x3), 020ca458 fill32 (MI_CpuFill32). PC con
  DQIX_MTXCMP=1 (`n3_chk`): registros iguales; diferencias de memoria sólo por IRQ/hilos durante el
  original (contadores fuera del destino).
- Sobre "dibujo nativo": el código recompilado ya es C; MaterialBindProc/BoneMatrix son lógica con
  llamadas indirectas cuyo coste real es la sombra de matrices y la cola de geometría. Pendiente:
  ARM7 fuera del hilo del juego (6-9 %), esperas al 2D en VBlank (7-14 %).

## v078: reparto de núcleos

- Log v077 (peor informe, ~37-39 fps): el juego esperó en VBlank 410 ms a la geometría y 636 ms al
  montaje de polígonos; el núcleo 2 (geometría) ~100 %; el núcleo 3: sonido "busy" 3.2 s + hilo 3D
  1.4 s + 2D motor B 0.95 s (más de lo que cabe): 15-25 cuadros 3D "not drawn (replaced)" y ~30
  presentaciones saltadas por informe (los tirones).
- Causa en el núcleo 3: el hilo de sonido recibe trabajo cada línea (~60 us) y nunca llegaba a sus
  2 ms de inactividad para dormir: giraba siempre. **Sound worker sleeps when idle**: duerme 400 us
  en cuanto la cola está vacía. (PC: mezcla ~0.2-0.4 us por muestra a 32768 Hz.)
- **3D thread helps polygon setup**: el hilo 3D, mientras espera un cuadro, monta polígonos anchos
  (sceKernelWaitSema con 300 us de tiempo límite + vita_ps_help).
- ps_drain: si el cerrojo del montaje lleva >50 us cogido (hilo de montaje parado por el 2D en su
  núcleo), se sube la prioridad del hilo de montaje hasta vaciar la lista.
- Pendiente: ARM7 en otro núcleo (4-10 % del hilo del juego; sincronización delicada), iluminación
  en NEON (20 % del núcleo de geometría en el mapa).

## v079: sin espera al hilo 3D en VRAMCNT

- Log v078: en ciudad/mapa "InternalMapVRAMBanksToLCDC" 11 % del hilo del juego (call site
  ResetAssignedVRAMBanksByUsage+0x28). Es la opción de v071 "3D textures of their own frame": en
  cada cambio de bancos de texturas el juego esperaba a que el hilo 3D terminase el cuadro pendiente
  (incluido su swap con VSync): hasta 32 esperas y ~1 s por informe. No arreglaba el río (era la
  profundidad de los píxeles opacos, v076). Ahora apagada por defecto (migración: versión < 79 -> off).
- Pendiente: ARM7 en otro hilo (fibras y estado compartido: refactor grande), "VBlank: 2D finish"
  7-8 %, 30-48 cuadros 3D "replaced" por informe (el hilo 3D hace también el swap).

## v080: VBlank sin esperar a la geometría (como la DS)

- Log v079: esperas de v071 a 0. Las peores bajadas (35 fps) ahora son "waiting for geometry" en VBlank
  (~0.47 s por informe) aunque el núcleo de geometría estaba sólo al ~60 %: el trabajo de un cuadro le
  llega tarde y el juego lo esperaba entero en cada VBlank.
- **VBlank without waiting for 3D** (`g_vita_vb_nowait`): el núcleo de geometría se para dentro de
  SWAP_BUFFERS (exec 0x50, `gx_flush_block`; ayuda al montaje de polígonos y al 2D B mientras espera)
  hasta que el VBlank del hilo del juego intercambia las listas (`gx_flush_release` al final de
  gpu3d_vblank). Un VBlank que encuentra la geometría ocupada y sin llegar al SWAP no espera: el 3D se
  queda como estaba (comportamiento de la DS). vita_gx_sync_r no espera si la geometría está retenida;
  sin sh_resync en ese caso (la sombra va por delante); sin espera en la línea 215. Cola llena con la
  geometría retenida: intercambio forzado (gpu3d_vblank) para no bloquearse.

## v081 (vbwatchdog): la v080 se quedaba en el logo de Nintendo

- Síntoma: con "VBlank sin esperar al 3D" (v080) el juego no pasaba del logo; el log se corta hacia el frame 168, después de 30 retenciones en SWAP_BUFFERS.
- Sospecha: el hilo del juego espera algo de la geometría (p. ej. GXSTAT ocupado) mientras el worker está retenido en SWAP_BUFFERS esperando el VBlank, que nunca llega: bloqueo mutuo.
- Arreglo de seguridad: `gx_flush_block` tiene ahora un vigilante. Si la retención pasa de 100 ms, escribe en el log el frame, la línea, dónde estaba el hilo del juego (`g_vita_where.g_vita_sub`) y la cola pendiente, cuenta `g_vita_vb_timeouts` y sigue como antes de la v080.
- La opción vuelve a estar desactivada por defecto (migración de ajustes a la versión 81). Activarla en Ajustes avanzados para probar; la línea "v080 ..." del informe muestra "held too long".

## v082 (hangreport): informe de cuelgues

- El log de la v081 arranca bien, pero con "VBlank sin esperar al 3D" apagado (0 retenciones), así que aún no sabemos dónde se bloqueaba la v080.
- Rendimiento del log (opción apagada, igual que la v079): 44-49 fps en mapa y ciudad. Por frame (~22 ms): código del juego ~14 ms, espera a la geometría en el VBlank 2-3,5 ms, "VBlank: 2D finish" ~2 ms, ARM7 ~1,6 ms, frontend ~1 ms. Para 60 fps hay que bajar a 16,7 ms: quitar la espera del 3D (v080) es la pieza mayor.
- Nuevo: el hilo de muestreo (vita/prof.c) avisa si no termina ningún frame en 1,5 s (no con el menú abierto): dónde está el hilo del juego, la última función ARM9 y el estado de la geometría (`vita_gx_state`: cola escrita/publicada/leída, retención en SWAP_BUFFERS, petición de flush, polygon setup). Hasta 4 avisos por parón.
- `gx_flush_release` ya no espera sin límite a que la geometría salga de SWAP_BUFFERS (20 ms, aviso "v082 ... slow to leave").

## v083 (follow3d): el 3D de 30 fps y el salto de frames, en fase

- Log de la v082 con "VBlank sin esperar al 3D" activado en juego: no se cuelga. La espera a la geometría en el VBlank baja de 200-530 ms por informe a ~0,4 ms.
- El aviso "HANG?" del log fue falso: el menú abierto 9 s (el contador no se reiniciaba al cerrar el menú). Corregido.
- Problema nuevo: el 3D del juego va a 30 fps y, sin la espera, cambia de lista en los frames que el salto de frames ("1 de 2") no dibuja. La lista quedaba en espera (show 0) hasta la presentación, y allí el hilo del juego la dibujaba: "150 drawn at the presentation, the game waited 150 times / 1,7 s" (11 ms por frame; "presentation" 20-23 %, 35-37 fps). Además se construía en el hilo del juego al swap ("frames built by the game thread at the swap 150").
- Arreglos (con opción cada uno):
  - "3D of drawn frames early": al empezar un frame que se va a dibujar, la lista en espera pasa al hilo 3D en ese momento (`vita_r3d_frame_drawn`, desde la línea 0).
  - "Frame skip follows the 3D": si hay una lista nueva esperando y el siguiente frame dibujado tocaba dentro de uno, se dibuja ya; así los frames dibujados se enganchan a los del 3D. Sólo cuando el 3D hace una lista cada 2 frames o menos (si no, anularía el salto de frames).
- "VBlank sin esperar al 3D" se guarda y se aplica a partir del frame 600 (después de los logos), por si el cuelgue de la v080 en el arranque vuelve.

## v084 (relfast): cuello de botella tras la v083, y liberación sin espera

- Log de la v083: el 3D ya no se dibuja en la presentación (0-2 por informe, antes 150). La espera a la geometría en el VBlank sigue en ~0,4 ms por informe. Arranque con la opción activada: sin cuelgue.
- Cuello de botella ahora, escena pesada (f9617, 45,7 fps, ~21,9 ms por frame) en el hilo del juego (núcleo 0):
  - código del juego 66 % (~14,5 ms): el render del juego (SendQueuedDataToGeometryFifo 6,7 %, MaterialBindProc 5,8 %, BoneMatrix 4,4 %, SendRawDataToGeometryFifo 2,7 %, RenderCommand_6/11, GetMatrixFromIndex...). Dentro, la alimentación de la geometría (copia sombra + cola) son 670 ms por informe = ~1,8 ms por frame.
  - VBlank: 2D finish 9 % (en la ciudad 14-22 %, ~2-3,5 ms).
  - ARM7 7-10 % (~1,7 ms). Frontend other ~5 %. VBlank 3D 1-3 %. Presentación ~2-3 %.
  - Los otros núcleos no limitan: geometría ~50 % de trabajo real (el resto, retenida en SWAP_BUFFERS ayudando), 2D/PS en el núcleo 1, sonido/3D/2D-B en el 3.
- 38 esperas de 20 ms ("slow to leave"): el hilo del juego esperaba a que el núcleo de geometría saliera del bucle de retención (ocupado con un lote de polygon setup o de 2D B): tirones.
- Arreglo (opción "Geometry released without waiting"): la liberación pone at_flush 0 y después go, y vuelve; el núcleo sigue cuando acaba su lote. El núcleo sólo vuelve a retenerse (go 0, at_flush 1) después de ver ese go. at_flush ya no lo borra el núcleo al salir (sólo en su vigilante de 100 ms).
- Siguientes: alimentación de la geometría más barata (efecto neto de las listas de la caché sobre las matrices), ARM7 en otro hilo, 2D finish (polygon setup fuera del núcleo 1 o líneas 2D A en el núcleo de geometría mientras está retenido; "2D lines on geometry core" sigue desactivado por la imagen rota de la v067).

## v085 (localregs): el código del juego con sus registros en variables locales

- Pregunta: el código del juego (14,5 ms por frame en escenas pesadas) es lo que más pesa; ¿se puede acelerar? Sí, el propio código recompilado: es el programa ARM9 traducido a C, y cómo está escrito ese C decide cuánto trabajo hace la Vita por cada instrucción del DS.
- Problema: los registros ARM y los flags vivían en la estructura `Cpu` en memoria. Cada `cmp` escribía 4 flags en memoria, y muchos registros se guardaban y releían alrededor de cada acceso a memoria (el compilador no puede saber que una escritura en la RAM del DS no toca la estructura).
- Cambio (generador, `recomp/build.py --local-regs`, función `localize`): cada función copia la `Cpu` a una variable local `L_` al entrar; GCC la reparte en registros de la Vita y elimina los flags que nadie lee. La `Cpu` real se actualiza:
  - en llamadas a código del juego (funciones recompiladas, dispatch, wrap, HLE): sólo lo que el convenio de llamada ARM deja ver o cambiar (r0-r3, sp, lr; vuelven r0-r3 y flags). r4-r11 se quedan en las locales del que llama: el llamado los guarda y restaura, y cada función confía en su propia copia;
  - saltos de cola, BIOS, CP15, cambios de modo y la comprobación de tiempo: todo, en los dos sentidos;
  - al volver: r0-r3 y sp.
  - La función "flat" (decodificador de vídeo) no se toca.
- Verificación en PC: 3600 frames con la partida del usuario (iglesia de Stornway hasta el mapa, 73.333 cambios de hilo): huella de cada frame idéntica a la de antes (también con la versión que guardaba todo).
- Código ARM de las funciones más usadas (main_11, -O2): MaterialBindProc 1554 → 981 instrucciones (stores 290 → 98), RenderCommand_6 1558 → 999, GetMatrixFromIndex 344 → 244, BoneMatrix 338 → 300. El código total crece un 9 % (13,7 → 14,9 MB: el guardado alrededor de cada llamada); hay que ver en la consola si la caché de instrucciones lo nota.
- Sin opción de menú: es cómo se genera el código (haría falta el doble de código para elegir). La comparación es v084 frente a v085 en el mismo sitio. El log dice "v085 game code with its registers in locals: 1".
- Para construirla: generar con `--local-regs` a `build/recomp_rl` y `make -f vita/build.mk GEN=build/recomp_rl GENDIR=genrl ...`.

## v086 (gamehelp2d): el hilo del juego dibuja líneas 2D mientras espera

- Log de la v085 (registros en locales): funciona sin fallos. En las escenas pesadas del mapa (~9 M palabras de geometría por informe), tiempo por frame de las funciones más usadas, v084 → v085: MaterialBindProc 1,24 → 1,03 ms, SendQueuedDataToGeometryFifo 1,37 → 1,16, BoneMatrix 0,83 → 0,76, RenderCommand_6 0,44 → 0,37, RenderCommand_11 0,39 → 0,32: el código recompilado va un ~15 % más rápido.
- Pero los fps no suben: lo ganado se va en "VBlank: 2D finish" (2,4 → 2,9 ms por frame; 14-17 % del hilo del juego). El juego llega antes al VBlank y espera más a las últimas líneas 2D: llegan todas de golpe al final del frame, y las mitades del motor B asignadas al núcleo de geometría esperan a que acabe su lote de comandos 3D (el hilo 2D sólo está ocupado ~25 %).
- Cambio (opción "Game thread helps the 2D"): mientras espera, el hilo del juego coge líneas por el final más nuevo: primero mitades del motor B, luego líneas enteras que el hilo 2D aún no ha alcanzado. Cada mitad se reclama con CAS (`claim_b`, nuevo; `claim` ya existía), y "B terminadas" se cuenta aparte (`s_b_fin`) porque ya no acaban en orden.
- Para poder dibujar varias líneas del mismo motor a la vez, cada hilo tiene su propio espacio de trabajo (NSLOT2D = 4: hilo 2D, hilo del motor B, núcleo de geometría, hilo del juego): línea compuesta, capas BG y sprites, `synth`/`osynth` del texto HD, tinta. Las listas compartidas del texto HD van tras un cerrojo (`TXLOCK`). (Esto también arregla la carrera que hizo desactivar "2D lines on geometry core" en la v067; esa opción sigue apagada.)
- PC: los 3600 frames de prueba siguen idénticos (allí no hay hilos 2D: sólo comprueba que el dibujo no cambia).
- Log: "v086 game thread helps the 2D 1: N whole lines, N engine B halves, N us drawing".

## v087 (2dwatchdog): la v086 se congeló en el mapa

- Log de la v086: tras ~80 s de juego (frame 4833) se congela imagen y música. Informe de cuelgue: el hilo del juego en código del juego, última función InternalMapVRAMBanksToLCDC (llamada desde ResetAssignedVRAMBanksByUsage), geometría vacía y sin retener. Es decir: una escritura a VRAMCNT con las líneas 2D del frame anterior aún dibujándose ("2D finishes during the next frame"), que espera a esas líneas (`vita_2d_guard_hit` → `vita_2d_wait_all`) y nunca termina. En la v086 esa espera ya ayudaba a dibujar (nuevo) y sus contadores de "terminado" son nuevos (`s_b_fin`, `s_steal3_*`): sospechosos. Causa exacta sin confirmar.
- Rendimiento antes del cuelgue: el "2D finish" baja de 14-17 % (v085) a ~8,5 %; la línea v086 muestra hasta ~3000 mitades del motor B y ~1200 líneas enteras por informe dibujadas por el hilo del juego. Pero "InternalMapVRAMBanksToLCDC" vuelve a costar 4-7 % (esperas de VRAMCNT: hasta 370 ms por informe).
- Cambios:
  - Toda espera de líneas 2D tiene un límite de 200 ms: después escribe en el log qué contador no ha terminado (líneas publicadas/terminadas, mitades B publicadas/terminadas/en orden, la cabeza de la cola B, tomadas por el juego) y sigue.
  - Dentro de una escritura a VRAM o VRAMCNT ya no se ayuda (espera simple, como antes).
  - El cerrojo del texto HD no espera más de ~50 ms (y lo cuenta).
  - Log: "v087 2D waits given up after 200 ms: N; HD text lock taken by force: N".

## v088 (bclaims): la causa del cuelgue de la v086 / lentitud de la v087

- Log de la v087: al salir de una batalla (frame ~4074) cada VBlank espera 200 ms (11-20 fps, sonido entrecortado). La línea de diagnóstico lo dice: "engine B posted 195264 finished 195300": 36 mitades B terminadas de más, así que "todas terminadas" (finished == posted) no se cumple nunca. En la v086 eso era el cuelgue.
- Causa: la reclamación de la mitad B (`claim_b`) estaba en el trabajo de la línea (`s_jobs[seq % 192]`), que el siguiente frame dibujado reutiliza. El hilo B avanza en orden y puede ir por detrás de líneas que el juego ya dibujó; al llegar a esas entradas viejas encontraba el trabajo de una línea nueva con la reclamación a 0, la dibujaba otra vez y la contaba dos veces (y "head: two 0": la entrada apuntaba a una línea no partida).
- Arreglo: quién dibuja cada mitad B y su reclamación van por entrada de la cola B (`s_bwho[]`, `s_bclaim[]`), no por trabajo. Una entrada vieja ya reclamada se salta sin mirar el trabajo.
- Las líneas enteras (motor A) no tenían el problema: el hilo 2D tiene que pasar por todas (s_done == posted) antes de que el frame siga.

## v089 (shownpace): imágenes mostradas de verdad, ritmo y sonido

- Log de la v088: sin cuelgues ni esperas de 200 ms (el arreglo de la cola B funciona).
- El contador "60/30" era velocidad del juego / frames dibujados. Pero un frame dibujado se descarta si la GPU sigue ocupada (v042): en el mapa 40-80 de 150 por informe. Imágenes mostradas de verdad: ~15-20 por segundo en el mapa (hasta ~10 en lo peor), 29-30 en pueblo y menús, y a intervalos irregulares (2, 3, 4 refrescos): el "mareo" del usuario.
- El cambio de imagen (vglSwapBuffers) espera 2-3,5 s por informe en el mapa (~25-30 ms por imagen): la GPU no da para 30 imágenes por segundo ahí. Sin medida aún del tiempo de GPU (el muestreo v038 estaba apagado).
- Sonido: el sonido se estira cuando el juego va por debajo de 60 (stretch 1,1-1,6 en el mapa lento). Y dos veces el hilo de sonido (núcleo 3, prioridad +20, detrás del hilo 3D +8) no llegó a ejecutarse en todo un informe ("busy 0 ms", 21-38 cortes) y luego tenía 11-12 s de atraso. Su "busy" mide desde que hay trabajo hasta que la cola se vacía: incluye el tiempo que otros hilos lo tienen parado.
- Cambios:
  - Contador en pantalla "velocidad/dibujados/mostrados" (p. ej. "60/30/18"); la línea "Frame ..." del log añade "shown".
  - Log "v089 pictures shown N, refreshes between them: 1/2/3/4+": el ritmo real.
  - Opción "Present waits up to 8 ms": si la GPU está ocupada, espera hasta 8 ms antes de descartar la imagen.
  - Opción "Sound above the 3D thread": el hilo de sonido a +6 (por encima del 3D); cambia en caliente.
  - Muestreo del tiempo de GPU (v038, un frame de cada 300) activado por defecto.

## v090 (presentdiag): congelación en la presentación; la GPU es el límite de imágenes

- Log de la v089: congelado en el frame 2161 (línea 192), con el hilo del juego en la presentación (frontend, sub 6). 2161 es un frame muestreado (300·n + 61): con la medida de GPU activada, la presentación hace glFinish. Causa exacta sin confirmar.
- Datos nuevos de la GPU (mapa): el 3D de un frame tarda 34-43 ms de GPU (envío 19-33 ms de CPU) y la composición de pantallas 17 ms. Con eso no caben 30 imágenes por segundo: se muestran 15-20, con 3 o 4+ refrescos entre imágenes la mayoría de las veces (v089: "1: 1, 2: 9, 3: 23, 4+: 41").
- "Present waits up to 8 ms" costó al hilo del juego hasta un 19 % ("presentation") sin mejorar las imágenes mostradas: la GPU sigue siendo el límite.
- Cambios: medida de GPU y espera de 8 ms apagadas por defecto (la espera se apaga también en ajustes guardados). El informe de cuelgue dice ahora la fase de la presentación (1 inicio, 2 esperando al hilo 3D, 3 esperando el cerrojo GL, 4-5 composición / glFinish, 6 entrega del swap) y la del hilo 3D (1 esperando, 2-3 swap, 4 esperando la construcción, 5 cerrojo GL, 6 dibujo, 7 glFinish, 8 hecho), y los trabajos pendiente/en curso. Línea del log hasta 1024 caracteres.
- Siguiente: bajar el trabajo de la GPU (resolución del 3D como opción, composición, doble pasada de lo translúcido, niebla).

## v091 (res3d): lo que rompió la v089/v090, y la resolución del 3D

- Log de la v090: "va a trompicones": 10-37 imágenes mostradas por informe (2-7 por segundo), 110-140 descartadas. El hilo 3D tarda 4-5 s por informe "dibujando" (v088: ~1,4 s). Causa: "Sound above the 3D thread" (v089): en el núcleo 3 el hilo de sonido (+6) quitaba la CPU al hilo 3D (+8), que además hace los swaps; con el 3D casi siempre ocupado, la presentación descartaba casi todo. (En la v089 la espera de 8 ms lo tapaba en parte.) Los cortes de sonido sí desaparecieron.
- Arreglo: la opción vuelve a estar apagada por defecto (también en ajustes guardados). El sonido mantiene la prioridad de antes (+20).
- Nueva opción en Ajustes: "3D resolution" 100/85/75/67/50 %: el 3D se dibuja a esa parte de la resolución (mínimo la del DS) y se escala con filtro lineal. La línea "v029 3D ... target WxH" del log da el tamaño real.
- Pendiente de comprobar: la composición 2D+3D se hace al tamaño del 3D (v047/v048); si el texto se ve menos nítido con menos del 100 %, separar la composición del tamaño del 3D.

## v092 (gpufill): menos trabajo de GPU por píxel, para jugar al 100 %

- Log de la v091: el juego dibuja ~30 imágenes/s a cualquier resolución; al 100 % se muestran 11-18/s porque el hilo de presentación espera 2,3-3 s de cada 5 a la GPU (~40 ms por imagen). Al 67 % la espera es casi cero: la GPU está limitada por píxeles. vitaGL llegó a tener solo 80-340 KB de VRAM libre.
- "3D shader variants": un programa pequeño por tipo de lote (con/sin textura, modulate/decal/toon, con/sin niebla) y `discard` solo donde hace falta (téxeles transparentes, translúcidos, split). Sin `discard`, la GPU (PowerVR, por teselas) puede descartar los píxeles tapados de lo opaco. Se compilan al primer uso (caché de shaders en ux0).
- "Opaque 3D without blending": los lotes opacos se dibujan sin mezcla (mismo resultado con alfa 1), requisito para el paso opaco de la GPU.
- "3D half precision": color y alfa en `half`, que la GPU procesa al doble de velocidad; la profundidad de la niebla sigue en float.
- "16-bit 3D textures": las texturas sin alfa parcial van en RGBA5551 (el DS usa 5 bits por canal, sin pérdida).
- "Video memory guard": las texturas 3D se limitan a 5 MB y se liberan las más antiguas si quedan menos de 1,5 MB de VRAM libre.
- Log: línea "v092 ..." con lotes opacos con y sin `discard`, lotes sin mezcla, cambios de programa, texturas de 16 y 32 bits, VRAM libre mínima y desalojos.

## v093 (shaderfix): el cierre de la v092 y el toque trasero izquierdo

- Volcado de la v092: el hilo 3D cayó dentro de vitaGL (`serialize_shader`, custom_shaders.c:691) copiando un programa nulo. Una variante de shader no compiló, y vitaGL intentaba guardarla en la caché de shaders igualmente. El log solo llegó a mostrar 2 variantes compiladas y 0 fallidas antes del cierre.
- vitaGL parcheado (`patches/vitagl-no-cache-on-failed-compile.patch`): si un shader no compila, no se guarda en la caché. Una variante que falla usa el shader general y se registra en el log con su código y el error del compilador (buffer de 900 caracteres).
- Las 24 variantes se compilan al arrancar (línea "v093 3D shader variants built at start"): los fallos aparecen en el primer log y no hay pausas de compilación durante la partida.
- Toque trasero: el log mostró un toque izquierdo ignorado por "held 851 ms" (límite: 600 ms). Ahora se acepta hasta 1,5 s si el dedo apenas se mueve (entre 0,6 y 1,5 s, menos de 1/20 del panel).
- Compilación: hace falta el vitaGL parcheado (prefijo propio en /home/claude/dq9-deps/prefix).

## v094 (fogcast): las variantes con niebla y el segundo cierre

- Log de la v093: las variantes con niebla y media precisión no compilaban ("ambiguous call to 'lerp'": half3 con float3/float). Ahora los argumentos se convierten al tipo de la variante.
- Volcado de la v093: el hilo del juego cayó en `unserialize_shader` al leer de la caché un .gxp vacío. Ese archivo lo dejó el cierre de la v092 (vitaGL abre el archivo, lo vacía y luego cayó al copiar el programa nulo); al leerlo, vitaGL calculaba un tamaño negativo y la reserva de memoria fallaba.
- vitaGL parcheado (mismo .patch): un archivo de caché de menos de 64 bytes se borra y el shader se compila de nuevo.

## v095 (soundpace): el sonido

- Log de la v094: 30 imágenes/s reales al 100 % casi siempre (146-150 por informe). Las caídas (42-49 FPS en 5 informes) coinciden con "sound" al 15-33 % del hilo del juego: el juego esperaba en la cola de sonido llena.
- Diagnóstico: el hilo de sonido (núcleo 3, prioridad +20) va por debajo del hilo 3D (+8), que ahora dibuja 1,2-2,5 s de cada 5. A veces se quedaba atrás varios segundos ("busy 0 ms": no se puso al día en todo el informe). Consecuencias: el juego se paraba con la cola llena, la salida se vaciaba (hasta 72 underruns: petardeo) y luego salía todo de golpe (saltos: "acelera").
- Además, la salida estaba casi siempre llena (12-16 de 16 bloques). Con el factor de estiramiento limitado a ≥1, a 60,x FPS se genera algo más de lo que se reproduce, y el conversor tiraba lo que no cabía: más chasquidos.
- "Sound worker on cores 2-3": el hilo de sonido puede ejecutarse en el núcleo 2 o en el 3, donde haya hueco.
- "Audio output keeps every sample": el conversor solo lee lo que cabe; lo demás espera en el búfer de sonido.
- "Sound pacing below 1x": el estiramiento puede bajar hasta 0,94 para mantener la salida cerca de 6 bloques.
- Log: línea "v095 sound" (retraso máximo del hilo de sonido en ms, esperas del juego con la cola llena, muestras perdidas, rango de estiramiento) y "v095 thread CPU" (ms reales de CPU de cada hilo y sus núcleos).

## v096 (evictfix): el cuelgue en la pantalla de carga

- Log de la v095: "v082 HANG?" en la pantalla de carga (frame 1260). El juego estaba en la presentación esperando al hilo 3D (fase 2), y el hilo 3D seguía en la fase 6 (dibujando) con un trabajo en curso.
- Causa: el guardián de memoria de vídeo de la v092. Con poca VRAM libre, el presupuesto pasaba a ser `tex_bytes - bytes`. Con texturas de 16 bits, `tex_bytes` cuenta la mitad, así que ese presupuesto podía quedar por debajo de la propia textura nueva. El bucle de desalojo vaciaba todas las ranuras y seguía para siempre.
- Arreglo: el presupuesto nunca baja del tamaño de la textura, y el bucle termina cuando no queda nada que desalojar.
- Medidas de la v095 (pocas, por el cuelgue):
  - El hilo de sonido usa solo ~0,27 s de CPU cada 5 s (1,2 s en la carga de la ciudad).
  - El hilo de geometría (núcleo 2) gasta 2,3-4 s de CPU cada 5 s incluso en escenas 2D (espera activa). El núcleo 2 está más cargado que el 3.
  - Sonido: retraso máximo de 16-54 ms, ninguna espera del juego, 0 muestras perdidas.
- Pendiente: la línea blanca horizontal de la pantalla de carga (foto del usuario).

## v097 (soundblock): mezcla de sonido más barata

- Log de la v096 (ciudad, hablando con un NPC):
  - El hilo de sonido necesita 1,8-2,7 s de CPU cada 5 s (35-55 % de un núcleo).
  - Va hasta 2,8 s por detrás. La cola se llena y el juego espera en ella hasta 0,96 s por informe (caída a ~17 FPS).
  - La salida se vacía (hasta 55 underruns por informe) y luego desborda el búfer de sonido (hasta 19.049 muestras perdidas): petardeo y "acelera/frena".
  - Núcleos saturados en la ciudad: 0 (juego) ~100 %; 1 (2D + polígonos) ~85 %; 2 (geometría) ~100 %; 3 (3D ~2 s, sonido, audio) casi lleno.
- "Sound mixed in blocks":
  - el hilo de sonido junta los avances seguidos de la cola en uno solo;
  - mezcla muchos samples de golpe, canal por canal, sacando del bucle lo que no cambia (volumen, pan, recarga del temporizador);
  - la memoria principal se lee directamente, sin la llamada al bus.
  - Exacto: en el host, el hash de las 2 millones de muestras es idéntico con y sin bloques, y los CRC de imagen no cambian. En el host es ~1,85× más rápido.
- El hilo de sonido puede ir a los núcleos 1, 2 o 3 (antes 2-3).
- Prueba para la raya blanca de las pantallas de carga (no sale con el 3D por software): "3D vertices on DS pixels" (Off / Quarter / Whole) redondea los vértices a la rejilla de píxeles del DS. Por defecto, Off.

## v098 (vramfix): la imagen congelada de la v097

- Log de la v097, a partir del frame ~1500 en la ciudad:
  - vitaGL se queda sin memoria: VRAM 16 KB libres, RAM 0 KB.
  - El guardián desaloja 900-2000 texturas por informe y se vuelven a decodificar 2000-4000.
  - El hilo 3D tarda hasta 6,9 s por informe, "prepare" hasta 0,64 s, y se muestran 0-50 imágenes.
  - El sonido sufre de rebote: el hilo de sonido va hasta 2,9 s por detrás.
- Causa: en la v096 la VRAM libre ya rondaba 1,5-1,6 MB, justo el umbral del guardián. Al pasar por debajo, el guardián tiraba texturas del mismo fotograma que se estaba dibujando. vitaGL libera esa memoria solo unos fotogramas después, así que la basura llenó sus reservas. Además, cuando a vitaGL le falta memoria, espera 1 s entero antes de reintentar (hasta varias veces).
- Arreglo:
  - el guardián solo desaloja texturas sin usar desde hace más de 60 fotogramas, como mucho 4 por textura nueva;
  - vitaGL parcheado: esa espera pasa de 1 s a 4 ms (`patches/vitagl-no-cache-on-failed-compile.patch` incluye ya los tres cambios).

## v099 (soundhigh): el sonido por delante de los hilos 2D y de geometría

- Log de la v098: ya no hay congelones (0 imágenes perdidas por la VRAM; 130-150 mostradas por informe). En la ciudad, el hilo de sonido usa 1,6-2,3 s de CPU cada 5 s y aun así se retrasa hasta 1,3 s (14-16 underruns en algunos informes).
- Carga por núcleo en la ciudad (CPU real cada ~5,2 s):
  - 0: juego ~5 s (lleno).
  - 1: 2D ~3,7 s + polígonos ~0,4 s.
  - 2: geometría ~5 s (lleno, en parte espera activa).
  - 3: 3D ~2,2 s + audio 0,14 s, más el sistema.
  El sonido iba con prioridad +20, por debajo de todo, y solo recibía lo que sobraba.
- "Sound above 2D/geometry threads" (por defecto activada): el hilo de sonido pasa a prioridad base−1, solo en los núcleos 1-2. Se adelanta a los hilos 2D y de geometría, pero no al 3D del núcleo 3 (eso fue lo que frenó las imágenes en la v090).
- Perfil (con "Game profile" activado): línea "v099 sound thread", que reparte el tiempo del hilo de sonido entre cola, PCM8, PCM16, ADPCM, PSG/ruido y salida.
- Compilación: vita-elf-create falla ("segment 1 overlaps") si el código acaba a menos de ~3,5 KB del límite de 64 KB del segmento de datos. build.mk lo detecta y vuelve a enlazar con 16 KB de relleno.
- Raya blanca: "3D vertices on DS pixels" no la quita en ninguno de los tres modos, así que no son rendijas entre vértices. Siguiente sospecha: muestreo de textura en el borde del polígono a alta resolución.

## v0.100 (sortadpcm)

- **3D opaco ordenado por shader** (opción "Opaque 3D sorted by shader", activada): los polígonos opacos (alfa 31, no translúcidos, prueba de profundidad "menor", sin sombras) se dibujan agrupados por programa, textura y estado; el orden no importa porque se tapan por profundidad. Los de "depth equal" y los translúcidos mantienen el orden del DS, detrás. Objetivo: bajar de ~150 cambios de programa por imagen en el pueblo. Línea de log "v100 opaque 3D sorted".
- **ADPCM rápido** (opción "Fast ADPCM sound", activada): el log v099 mostraba que el ADPCM era el 96 % del hilo de sonido. Los canales ADPCM en RAM principal leen los bytes directamente (mismo orden: 0..fin y luego bucle..fin) y el bucle por bloques guarda el estado en registros. En el host: SNDHASH idéntico y CRC idéntico a la base; ~1,8× más rápido el mezclado.

## v0.101 (p1lines)

- Log v100: el orden por shader bajó los cambios de programa de ~25.000 a ~450 por informe. Las bajadas que quedan coinciden con el texto de los diálogos: en esos informes el paso 1 de la composición se repite unas 50 veces (0 en los buenos), y se saltan 20-29 presentaciones.
- **Composición por líneas cambiadas** (opción "Composition by changed lines", activada): el 2D marca qué líneas cambian (`g_vita_line_dirty`, también los registros de línea), y el paso 1 sólo redibuja esas franjas en las texturas que ya guarda. Si cambian más de 128 líneas, o el cambio no viene de las marcas de línea, se redibuja entero. Línea de log "v101 composition by changed lines".
- El ADPCM rápido sigue siendo ~93 % del hilo de sonido (~1 s por informe): pendiente mirar más.

## v0.102 (defaults) — DQ9 en pausa

- Valores por defecto nuevos (solo para ajustes nuevos; los guardados se respetan): "16:9 composition size" = Full display, "Smooth movies" = All 2D screens.
- Log v101: la composición por líneas funciona (en diálogos ~90-110 actualizaciones por franjas y 0 pasadas enteras por informe, 0 imágenes saltadas). Ninguna queja visual.

### Pendiente DQ9 (para cuando volvamos)
- **CPU del juego (core 0) al 100 % en el pueblo**: informes a 54-57 fps (27-28 mostrados) sin imágenes saltadas, "60 fps hold" 0 %. Funciones calientes: SendQueuedDataToGeometryFifo 020b69a8, MaterialBindProc 020b45f0, BoneMatrixDataSubmissionProc_Type2 020ba274, GetMatrixFromIndex 020b8d04, SendRawDataToGeometryFifo 020b6a28, RenderCommand_6/4/9, func_020435b8. Reescribirlas en nativo. Mover parte de "VBlank: 2D finish" (8-11 %) fuera del core 0.
- **Sonido**: el hilo de sonido gasta ~1 s por informe (ADPCM 90-96 %) aunque el decodificador rápido es bit-exacto; perfilar en la Vita qué parte cuesta (¿muchos canales a la vez?, ¿el avance por muestra?).
- **Cargas de zona**: bajadas puntuales (44 fps, 18 mostrados) en transiciones con lectura de ROM + LZ77 + polygon setup esperando (195 ms).
- **Spam de log "write16 to unmapped 06208000.."**: ~1.800 líneas por frame en algunos frames (VRAM de BG del motor B sin banco mapeado). Revisar qué mapeo falta y no registrar cada escritura.
- **Rayas blancas en pantallas de carga**: no salen con el renderizador 3D por software. No dependen de: Smooth 3D textures, Fill the 3D edge, 3D vertices on DS pixels, 16:9, resolución 3D (50 %). Sospecha siguiente: muestreo de textura en bordes de polígonos / costuras entre polígonos (T-junctions o coordenadas de polígonos adyacentes que no coinciden), o el fondo de la pantalla de carga siendo 3D con clear color blanco que asoma entre polígonos.

## v0.103 (autoscreens)

- **Auto-change screens** (activada): la pantalla grande sigue a los combates. Medido en el PC (compilación headless con `DQIX_INPUT` y un guardado):
  - Al entrar en combate la imagen se pone negra (fotograma 5800), el motor A (3D) pasa a la pantalla superior (5887) y la imagen vuelve en 5896. Al salir: negro 7437, motor A abajo 7451, imagen 7527. El cambio cae siempre dentro del negro.
  - El motor A arriba no basta: también lo está en Atributos, la lista de monstruos, la creación de personaje y los primeros logos. Solo los combates cargan los overlays 24, 25 y 26 (26 un fotograma después del cambio). `g_vita_battle` se activa con motor A arriba + uno de esos overlays, y se apaga cuando el motor A vuelve abajo.
  - Línea de log: "v103 auto-change screens".
- Valores por defecto: "Large touch screen 16:9" y esquina "Bottom left". El primer arranque escribe `dq9-options.cfg` con todo por defecto. "Game profile (log)" pasa a Advanced settings.
- `build.sh`, `deps.sh` y `patches/series`: la compilación entera con una orden.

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
