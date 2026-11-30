# Experimentos de rendimiento (Series X, 2560x1440, DLSS Calidad, sin generación de frames)

Método: 3 partidas hasta la segunda cinemática de la cárcel sin el experimento (`run_1_base`, `run_2_base`, `run_3_base`) y 3 con él
(`run_1_<nombre>`…). Mismo tramo, Wallpaper Engine cerrado. Cada grupo de 3 se resume con la **mediana**, no la media: una partida rara (como la run 1 base, 17 fps frente a 23 y 21,8) no mueve el resultado. Si dos de tres salen raras, se repite. Todos los experimentos van detrás de un
interruptor, apagados por defecto: una sola compilación sirve para todas las partidas.

## Lista, de más a menos prometedor

| # | Nombre | Interruptor (`-More`) | Origen | Por qué puede ayudar |
|---|---|---|---|---|
| 1 | `residencia` | `DEFEAT_RESIDENCY_HIGH=1` | VIctory-NVIDIA (portado) | Con la VRAM llena, Windows saca a la RAM del PC primero las texturas y no los render targets ni los buffers que se leen cada frame. Ellos vieron partidas que "a los 3-4 minutos caen un 40 % y no se recuperan": es lo que nos pasa en la 2ª mitad (31,9 → 12 fps en Series X). |
| 2 | `envio` | `DEFEAT_SEND_FREE_FIRST=1` | VIctory-NVIDIA (portado) | La tarjeta se queda parada mientras una tanda espera a que vuelvan datos de la anterior; esto manda antes lo que no depende de ellos. Ellos midieron 37 ms por frame de tarjeta parada. |
| 3 | `drivercache` | `DEFEAT_D3D12_BACKGROUND=0` | Ya en la v3 | El driver recompila shaders en segundo plano durante minutos y quita CPU; en su medición, 1.000-1.200 ms frente a 830-950 ms por frame en la misma escena. Sin código nuevo. |
| 4 | `detile` | `DEFEAT_GPU_DETILE=1` | Ya en la v3 | Pasa a la tarjeta el desentrelazado de texturas que hoy hace la CPU. En Series X la CPU tarda ~28 ms por frame en preparar. |
| 5 | `colacopia` | `DEFEAT_UPLOAD_QUEUE=4` | Ya en la v3 | Las subidas grandes (≥4 MB) van por la cola de copia de la tarjeta, en paralelo al dibujo. |
| 6 | `readback` | `DEFEAT_READ_BACK_POOL=1` | VIctory-NVIDIA (portado) | Reutiliza los buffers de lectura de vuelta en vez de crear ~2 nuevos por frame. Ganancia pequeña pero barata. |
| 7 | `texturas88` | `DEFEAT_TEXTURE_ROOM_PERCENT=88` | Ya en la v3 | En Series X la VRAM se desborda: dejar un 12 % libre puede evitar que Windows mueva memoria a la RAM. Puede costar algo de nitidez. |
| 8 | `nivelesxor` | `DEFEAT_LEVELS_ON_DEMAND=1 DEFEAT_LEVELS_XOR=1` | Copia de Ramonsin (portado) | Hoy "niveles bajo demanda" no se aplica a ninguna textura del juego porque casi todas están en modo XOR. Esto deja subir texturas XOR desde la CPU, y así ese modo por fin puede darles memoria nivel a nivel. Riesgo: texturas revueltas si el XOR de algún formato se calcula mal; y sin HELD_LEVELS (ese modo lo apaga) la VRAM subió +3 GB la otra vez. |
| 9 | `nivelesliberar` | `DEFEAT_LEVELS_ON_DEMAND=1 DEFEAT_LEVELS_XOR=1 DEFEAT_LEVELS_FREE=1` | Copia de Ramonsin (portado) | Lo mismo que `nivelesxor` y, además, cuando el juego suelta un nivel de una textura, su memoria vuelve al pool en vez de quedarse ocupada hasta que se borra la textura. Va directo a la VRAM llena del barco (vegetación blanca). Riesgo: un nivel negro si se suelta antes de tiempo. Se compara con `nivelesxor`, no solo con la base. |
| 10 | `bury` | `DEFEAT_BURY_ASIDE=1` | Peppacodes (portado) | Los objetos que ya no usa la tarjeta se liberan en un hilo aparte, no en el hilo que recoge los resultados. Allí ahorraba 2 ms por frame de ese hilo. |
| 11 | `landaside` | `DEFEAT_LAND_ASIDE=1` | Peppacodes (portado) | El reinicio de las listas de comandos ya usadas pasa a un hilo aparte, fuera del hilo que envía. Allí era una décima parte del tiempo del hilo de envío en una CPU de 6 hilos. |
| 12 | `merge` | `DEFEAT_MERGE_SUBMISSIONS=1` | Peppacodes (portado) | Junta en un solo envío a la tarjeta lo que mandan varias colas del juego. En AnyXboxX: de 28 a ~10,5 envíos por frame y preparar de 48-52 a 40-46 ms. Respeta nuestras marcas de heap. |
| 13 | `pack` | `DEFEAT_POOL_PACK=1` (con `DEFEAT_TEXTURE_ROOM_PERCENT=88`) | Propio | El pool de texturas pone cada textura nueva en el bloque de 64 MB **más lleno** que tenga sitio, no en el primero. Así los bloques casi vacíos se terminan de vaciar y vuelven a Windows. Sin esto, la tanda C dejó 2 GB de huecos y la VRAM no bajó. Solo sirve junto con un límite de texturas más bajo. |
| 14 | `mitad` | `DEFEAT_TEXTURE_DROP_MIN=2048` | Propio | Las texturas de 2048 o más de ancho/alto se suben empezando en su segundo nivel (la mitad de lado, un cuarto de bytes); las vistas del nivel 0 enseñan el 1. Usa la misma maquinaria que "niveles que se ven" (`HELD_LEVELS`). Las texturas son ~5 GB de los ~10 de VRAM. Riesgo: menos nitidez de cerca y shaders que leen texeles por coordenada (texto, atlas de la interfaz) podrían verse mal; si pasa, se sube a 4096. |
| 15 | `propias` | `DEFEAT_POOL_MOST_KB=1024` | Propio | Las texturas de más de 1 MB no van a los bloques de 64 MB del pool sino a una asignación propia: al soltarlas, su memoria vuelve a Windows en el acto en vez de dejar un hueco. Coste: más asignaciones (algo de CPU al cargar zonas). |
| 16 | `split` | `DEFEAT_SUBMIT_SPLIT=1` | VIctory-NVIDIA (Biskwit, portado vía foxhound) | El hilo que envía prepara el envío siguiente mientras un hilo aparte (`defeat-send`) graba lo que sube a las copias de la tarjeta, espera los registros de los heaps y manda las listas. Hoy ese hilo gasta 25,7 ms por frame. Ellos: frame de 53,1 a 50,5 ms (i9-12900K + RTX 4090, Series S). Log: "the sending thread's part of the preparing per frame" |
| 17 | `askfirst` | `DEFEAT_ASK_FIRST=1` | Ya en la v3 (de VIctory-NVIDIA) | La consulta del write watch (3,4 ms por frame del hilo de envío) empieza en otro hilo a la vez que los primeros pasos del envío |
| 18 | `clases` | `DEFEAT_UNIFIED_BACK=wc,coherent,cpu-only,unknown DEFEAT_WC_PIECES=2 DEFEAT_WC_NO_BACK_PC=1 DEFEAT_WC_NO_BACK_MIN_BYTES=1024` | VIctory-NVIDIA #3838 (x86), portado | Lo que escriben los shaders solo se copia de vuelta a la memoria del juego según la protección con que el juego reservó cada zona (bits observados en el log: 0x2404, 0x22004, 0x2004, 0x4…). Ellos: copia de vuelta de 12,9 a 10 ms, +1 fps (5070 Ti, 5090, 4080 SUPER). Por defecto en su versión, salvo con ray tracing por hardware. **Descartado tal cual: rompe las caras** (tanda E con él: cara y pelo de Lucía en picos; tanda F, igual pero sin él: bien) |
| 19 | `hash64` | `DEFEAT_TEXTURE_HASH_EVERY=64` | Leslie-d-a/VIctory-NVIDIA-HWRT d7a926d, portado | Las texturas vigiladas sin escrituras se copian y comprueban cada 64 frames, no cada 8 (por si cambian por otra vista de sus páginas). Ellos: 35 MB por frame comprobados con 0,4 MB cambiados; refrescos de texturas de 18,5 a 4,6 ms por frame y frames de ~42/47/59 a 39,5/44/53 ms. Coste: una textura que solo cambia por otra vista se ve hasta 64 frames tarde la primera vez |
| 20 | `offline` | `DEFEAT_OFF_LINE=1` (con `split`) | VIctory-NVIDIA 680586d2 + 5b091e7c (Biskwit), portado | Los huecos de descriptores que rellenan los pasos hechos en la tarjeta (~11.000 por frame) los escribe el hilo `defeat-send` en vez del hilo que prepara. Ellos: ~1,7 ms menos por frame (i9-12900K + RTX 4090). Sin `split` no hace nada |
| 21 | `insertq` | `DEFEAT_PATCH_INSERTQ=1` | Propio (Defeat-Recomp, fase 1) | El `insertq` del juego que provoca casi todas las ~2.200 excepciones por segundo se cambia la primera vez por un salto a código equivalente con registros normales (BMI2) |
| 22 | `largos` | `DEFEAT_LONG_FRAMES=100` | Idea de Zetsukae/Northstar 2ec4d36 | Solo medición: cada frame de más de 100 ms sale en el log ("long frame", con el segundo). Allí los tirones coincidían con Windows leyendo páginas del disco (falta de RAM) |
| 23 | `medidores` | `DEFEAT_SIDE_METERS=1` | Propio | Solo medición, en el lanzador: `nvidia-smi` cada 0,5 s (uso real de la tarjeta, reloj, consumo) y `typeperf` cada segundo (páginas leídas del disco, RAM libre, CPU) junto al log: `last-run-gpu.csv` y `last-run-ram.csv` |
| 24 | `hdr` | `DEFEAT_HDR=1` | Propio | HDR: a `XDisplayTryEnableHdrMode` (documentación pública del GDK) se contesta "activado" con el brillo del monitor que da Windows (mínimo, pico, pico a pantalla completa), si Windows tiene "Usar HDR"; la ventana muestra HDR10 (ST 2084, BT.2020) si el juego presenta en 10 bits, o scRGB si en medios floats. El menú F1, el panel y el contador se dibujan a 203 nits (blanco de referencia BT.2408). Log: "HDR mode: enabled", "swap chain: colour space shown" y "its colour space word changed" (el espacio que dice el juego). Sin probar |
| — | `portguard` | `DEFEAT_PORT_GUARD=1` | Peppacodes (sin portar) | −3/4 ms medidos allí, pero cambia el candado central de la vigilancia de memoria en todo `watch.rs`, que difiere mucho del nuestro. Se porta solo si las tandas de CPU dan resultado. |

## Predicción y tandas (con 4 bases y 3 partidas de residencia)

Lo que dicen las bases: la CPU tarda ~22 ms en preparar cada frame en todas las partidas (de eso ~7 ms son copias de memoria del juego y solo ~0,5 ms texturas); la tarjeta va de 8 a 26 ms según cómo esté la VRAM, siempre ~0,7 GB por encima del presupuesto. Subir prioridades de memoria empeora (residencia).

| Experimento | Predicción | Por qué |
|---|---|---|
| `drivercache` | Mejora poco o algo | Con `-Preload` el driver tiene menos que recompilar, pero sus hilos compiten con los nuestros en los núcleos rápidos. Sin riesgo visual. |
| `envio` | Mejora poco | Manda antes lo que no espera resultados; ayuda cuando la tarjeta se queda parada esperando, que en las partidas buenas es poco. Sin riesgo visual. |
| `readback` | Neutro o mejora muy poco | Ahorra crear ~2 buffers por frame. Sin riesgo. |
| `bury` | Neutro o mejora poco | Quita trabajo de un hilo que no siempre es el que limita. Sin riesgo. |
| `landaside` | Mejora poco | Quita trabajo del hilo de envío, que sí está en el camino de cada frame. Sin riesgo. |
| `merge` | Mejora (la mayor apuesta de CPU) | Menos envíos a la tarjeta, menos coste fijo por envío. Riesgo: cambia el orden de envío entre colas (se respeta lo que el juego pide); si algo parpadea o se cuelga, es este. |
| `texturas88` | Mejora la tarjeta, texturas algo menos nítidas | Deja más margen de VRAM: va justo a lo que hace bailar la tarjeta. |
| `detile` | Neutro o peor | Las texturas solo cuestan ~0,5 ms de CPU por frame; pasarlas a la tarjeta gasta VRAM y tiempo de tarjeta. Baja prioridad. |
| `colacopia` | Neutro | Las subidas grandes (≥4 MB) son pocas por frame. Baja prioridad. |
| `nivelesxor` | Peor | La otra vez el modo de niveles bajo demanda subió la VRAM +3 GB al apagar "niveles que se ven". Riesgo de texturas revueltas. Al final. |
| `nivelesliberar` | Peor o neutro | Puede recuperar parte de lo anterior, pero parte de la misma base. Al final. |

Tandas (cada una 3 partidas; se compara la mediana con la base, 21,3 fps; si una tanda empeora, se parte en dos):

| Tanda | `-More` | Qué se busca |
|---|---|---|
| A `cpu` | `"DEFEAT_D3D12_BACKGROUND=0 DEFEAT_SEND_FREE_FIRST=1 DEFEAT_READ_BACK_POOL=1 DEFEAT_BURY_ASIDE=1 DEFEAT_LAND_ASIDE=1"` | Lo de CPU sin riesgo visual, todo junto |
| B `cpu+merge` | A + `" DEFEAT_MERGE_SUBMISSIONS=1"` | Si `merge` suma sobre A (se compara con A) |
| C `vram` | lo mejor de A/B + `" DEFEAT_TEXTURE_ROOM_PERCENT=88"` | Si dejar margen de VRAM estabiliza la tarjeta |
| D `niveles` | lo mejor + `" DEFEAT_LEVELS_ON_DEMAND=1 DEFEAT_LEVELS_XOR=1 DEFEAT_LEVELS_FREE=1"` | Solo si C deja la VRAM aún por encima del presupuesto |

`detile` y `colacopia` quedan para el final, sueltos, si sobra tiempo.

## Adoptado

**Expulsión que cuenta como la cola de texturas** (VIctory-NVIDIA #3829 y 2fb0d44d, portado el 30-11-2026): la expulsión de texturas suma las reservas para render targets y buffers, como la cola, y empieza justo en la línea de bytes de la cola. En tarjetas de 8 GB la cola decía "no room" y la expulsión no arrancaba nunca. Activo siempre que `DEFEAT_SLOT_EVICT=1` (el lanzador lo pone); `DEFEAT_SLOT_EVICT_KEPT=0` vuelve a lo de antes.

**Tanda B** (`merge`, `drivercache`, `envio`, `readback`, `bury`, `landaside`) va por defecto en el lanzador desde el 29-11-2026: 26,7 fps frente a 21,3 de la base, frame típico 37 ms frente a 47. Para volver a la base: `-More "DEFEAT_MERGE_SUBMISSIONS=0 DEFEAT_D3D12_BACKGROUND=1 DEFEAT_SEND_FREE_FIRST=0 DEFEAT_READ_BACK_POOL=0 DEFEAT_BURY_ASIDE=0 DEFEAT_LAND_ASIDE=0"`.

**Tanda C** (`texturas88`) descartada tal cual: las texturas ocupan menos pero el hueco se queda en bloques de 64 MB del pool a medio usar, y la VRAM no baja. Pendiente: arreglar el pool (bloques más pequeños o compactar).

## Objetivo: 30 fps estables en Series X y que carguen las texturas

Con la tanda B, Series X 2K hace 26,7 fps de media pero 30,7 en la segunda mitad: lo que falta está sobre todo en la primera mitad, mientras se cargan zonas y la VRAM se llena (9,8 GB de ~9 GB de presupuesto, con hasta 2 GB de huecos dentro de bloques de 64 MB del pool). Para 30 fps estables hace falta bajar de 37 ms a 33 ms el frame típico y que la VRAM no pase del presupuesto.

| Tanda | `-More` (sobre B, Series X 2K, sin generación de frames) | Qué se busca |
|---|---|---|
| D `mitad` | `"DEFEAT_TEXTURE_DROP_MIN=2048 DEFEAT_POOL_PACK=1"` | Texturas grandes a un cuarto de bytes: más texturas caben, menos subidas, la VRAM baja del presupuesto. Riesgo: texturas grandes algo menos nítidas de cerca |
| D2 `mitad1024` | `"DEFEAT_TEXTURE_DROP_MIN=1024 DEFEAT_POOL_PACK=1"` | Solo si D no basta para bajar del presupuesto |

Siguiente código si aún falta: para la CPU, portar `LAZY_NARROW` (−5,5 ms de planificación medidos por ellos); para la VRAM, compactar el pool (mover las texturas vivas de los bloques casi vacíos para devolverlos a Windows).

## Mediciones para los siguientes pasos (30-11-2026)

- **Después del envío** (siempre en el log): el hilo de envío gastaba 8-14 ms por frame "after the sending" sin esperar a la tarjeta (sus esperas salen a 0). La línea nueva "after the sending, per frame" lo parte en: tamaños pedidos, espera del candado de la línea, trabajo bajo él, publicar y despertar al relevo, asentar, soltar el candado del envío y el aterrizaje.
- **Refrescos por copia** (`DEFEAT_REFRESH_TOP=1`, cuesta algo de CPU): cada frame se miran unas 6.000 copias de memoria del juego y el 80 % no tiene nada nuevo (5 ms del hilo de envío). La línea "refreshes per frame by copy" da las 15 más miradas, con su tamaño, clase de memoria y si viven en la tarjeta. Son las candidatas a dejar en su sitio (enfoque 1): sin copia no hay nada que mirar.
- **Pasadas caras de la tarjeta** (enfoque 2): hoy la tarjeta tarda 6,7-9 ms de 37-49 ms por frame en Series X, así que recortar pasadas de GPU apenas sube los fps hasta que baje la CPU. Se deja para después.

### Ojo: "on the GPU" no es el tiempo de la tarjeta (30-11-2026, tras la tanda F)

El número "N on the GPU" de la línea de fps (y la columna "tarjeta" de los resultados de arriba) es lo que el hilo
que envía pasa **esperando** a la tarjeta (`SUBMISSION_US[1]`), no lo que la tarjeta trabaja. En la tanda F casi todo
es la espera por **"lists in the air"**: el tope de 256 listas en vuelo (`DEFEAT_LATE_WAIT_LISTS`) se alcanza 1-3
veces por frame y cada vez el hilo espera a que la tarjeta baje de 256 (11,3 ms por frame de mediana; 8,0 en
`propias`, 9,8 en la base). Con unas 190-220 listas por frame, son poco más de un frame por delante. El reloj de la
tarjeta dice que tiene algo nuestro en cola el ~97 % del tiempo. O sea: al preparar 3,3 ms más rápido, la CPU llega
antes al tope y espera más; **lo que frena ahora es la tarjeta**, o porque trabaja de verdad ~45 ms por frame o
porque se queda parada dentro de la cola esperando señales (17-18 por frame puestas detrás de los vuelos, 7-8
esperas de valores de memoria). Cuadra con que Series S a 720 dé +50 % de fps. `medidores` dice cuál de las dos es.

## Descartados, y por qué

| Experimento | Motivo |
|---|---|
| Fusión completa de la última VIctory-NVIDIA | Medida: 2 partidas, ~18 % más lenta (20,6-21,0 fps frente a 25,2). Por eso se prueba pieza a pieza (tabla de arriba). |
| Niveles bajo demanda (`LEVELS_ON_DEMAND`) solo | Medida: no se aplica a ninguna textura de este juego y desactiva "niveles que se ven"; +3 GB de VRAM. Vuelve en la lista (8 y 9) junto con la subida de texturas XOR, que es lo que le faltaba. |
| Aliasing de render targets (`ALIAS_TARGETS`) | Medida: rompe el cristal (ruido de colores) y el suelo (manchas azules). Ahorra 350 MB; habría que arreglarlo antes de probarlo. |
| Afinidad de hilos (`TITLE_AFFINITY`) | Medida: el juego no la usa nunca (0 llamadas en toda una partida). |
| Barreras redundantes (`BARRIER_TRIM`) | Medida: solo el 0,2 % de las barreras eran redundantes. |
| Generación de frames | Medida: hunde los fps reales y desborda la VRAM (tu 3080 y la 5070). |
| `CARD_AWAKE` | Medida por ellos: más lento (17,4 frente a 19,0 fps). |
| Pipelines de cómputo sueltas (`LOOSE_COMPUTE`) | Medida por ellos: se traducen peor que la vía normal (29 % de draws perdidos frente a 3 %). |
| `-Fast` (`EXACT_FAST`) | Medida: sin ganancia en esta base. |
| Núcleo propio para el hilo de envío (`SUBMIT_CORE_ALONE`) | No aplica a tu i7-12700F: en procesadores con núcleos P y E el código no hace nada (el hilo ya va a los rápidos), y ellos midieron 19,0 fps con él frente a 19,6 sin él. |
| `SAMPLED_EVICT` | Medida por ellos: hace parpadear la vegetación. |
| Esperar solo pipelines que se puedan hacer ya (`PIPELINE_WAIT_FREE`, `SCREEN_WAIT_ONCE`) | Solo ayuda con la caché vacía; con `-Preload` no aplica. |
| `LAZY_NARROW` (−5,5 ms de planificación) | Prometedor, pero necesita portar su módulo de copias perezosas entero; se deja para después de esta tanda. |
| `RANGE_LOCK`, `WINDOW_TAKE`, `KEEP_GUARD_LOCK` | Correcciones de bloqueos al cargar zonas (streaming); poco efecto esperado en fps y mucho código que portar. |
| Formas nuevas del traductor (`WAVE_PAIR`, `WAVE_FOLDED`) | Van ligadas al traductor nuevo, que forma parte de la fusión más lenta. |
| Resto de la copia de Ramonsin | Pipelines de cómputo deserializadas (0x218: dejan 342 shaders sin traducir y sin imagen), la descripción de PC en `create_graphics` (más dibujos perdidos), 0x1c8, 0x1e0, 0x220 y el tope de VRAM de Series S. |
| Resto de los 271 interruptores nuevos | Diagnóstico, mandos, ratón, compatibilidad con otras tarjetas o Linux. |

## Resultados

| Partida | fps media | 1ª / 2ª mitad | Frame típico | p95 | Notas |
|---|---|---|---|---|---|
| run_1_base | 17,0 | 17,0 / 16,3 | 61 ms | 70 ms | VRAM llena al minuto (9,6 GB usados de 8,9 GB de presupuesto); tarjeta hasta 50 ms por frame; 12 % de draws perdidos |
| run_2_base | 23,0 | 20,9 / 24,4 | 42 ms | 54 ms | Tras reiniciar el PC. Misma VRAM llena (9,6 GB de 9,0) pero tarjeta a 10,5 ms de media (22,4 en la run 1) |
| run_3_base | 21,8 | 19,2 / 23,1 | 46 ms | 55 ms | Sin reiniciar. VRAM 9,8 GB de 8,9; tarjeta a 12,9 ms de media |
| run_4_base | 20,7 | 19,7 / 20,4 | 47 ms | 59 ms | Sin compartir pantalla en Discord. VRAM 9,7 GB de 9,1; tarjeta 14,4 ms, CPU 22,0 ms |
| **base (mediana de 4)** | **21,3** | | **47 ms** | **57 ms** | La run 1 se sale (tarjeta al doble sin causa clara en el log); se compara por medianas |
| run_1_residencia | 18,2 | 17,9 / 17,1 | 56 ms | 64 ms | 29.000 asignaciones con prioridad máxima, 0 rechazadas. VRAM igual (9,8 GB de 8,9). CPU 24,3 ms y tarjeta 18,4 ms, ambas peor que la base |
| run_2_residencia | 23,6 | 21,7 / 24,6 | 41 ms | 53 ms | Tras reiniciar. 33.000 asignaciones, 0 rechazadas. CPU 21,3 ms, tarjeta 8,3 ms |
| run_3_residencia | 16,5 | 17,1 / 15,7 | 60 ms | 72 ms | Seguida de la 2, sin reiniciar. CPU 21,4 ms, tarjeta 26,2 ms |
| **residencia (mediana)** | **18,2** | | **56 ms** | **64 ms** | **Descartado**: 2 de 3 partidas muy por debajo de la base (21,8) |
| run_1_cpu (tanda A) | 21,4 | 22,2 / 21,1 | 49 ms | 55 ms | Los 5 interruptores activos (envio cortó 4 envíos por frame). CPU 20,3 ms (base ~22), tarjeta 11,4 ms; hilo de envío igual (32,4 ms) |
| run_1_merge (tanda B) | **26,7** | 21,3 / 30,7 | **37 ms** | **46 ms** | A + merge. Hilo de envío 27,2 ms (32,4 en A y base); 38 entradas de otras colas juntadas por frame; CPU 19,6 ms, tarjeta 7,5 ms |
| run_1_vram (tanda C) | 24,8 | 21,2 / 27,9 | 40 ms | 48 ms | B + texturas88, justo después de la B. Las texturas bajan de 4,7 a 2,8 GB, pero quedan 2,0 GB vacíos dentro de bloques del pool de 64 MB a medio usar: la VRAM ocupada no baja (9,8 GB) y las texturas cargan menos |
| run_1_seriesS_B | **36,4** | 27,3 / 42,2 | **29 ms** | 38 ms | **Series S** 720 DLSS Calidad, tanda B por defecto, tras reiniciar. Hilo de envío 20,6 ms, CPU 16,9 ms, tarjeta 3,0 ms. VRAM 9,06 GB de 9,17 (justo por debajo). Draws perdidos 25 %: ~540 por frame son pasadas de ray tracing dejadas fuera a propósito |
| run_1_seriesS_pack | 32,0 | 24,2 / 38,7 | 31 ms | 42 ms | Series S + `pack`. VRAM en uso 8,8 GB (9,0 sin pack) pero los huecos siguen en 1,6-2,0 GB: las texturas vivas de cada bloque son las que se usan cada frame y no se expulsan. Las texturas esperan porque la admisión queda justo por encima de su línea (8.157 frente a 8.145 MB) con ~4 GB que no son texturas + 1 GB de reservas |
| run_1_seriesS_room96 | — | — | 43 ms | 62 ms | Solo ~1 minuto de juego (primera cinemática), no comparable. Series S + `pack` + línea de texturas al 96 %: texturas 4,7 GB (3,2 con la línea por defecto), "carga todo", pero algunas esperan cientos o miles de frames porque la admisión sigue en "no room" por las reservas (render targets ~740 MB, buffers ~270 MB, margen de caras 256 MB). Móvil de Lucia en negro |
| run_movil_showafter0 | 23,9 | 26,3 / 23,2 | 42 ms | 59 ms | Series S + pack + `SHOW_AFTER=0`, hasta la cárcel. El móvil sigue negro: no es `SHOW_AFTER`. En la cinemática del bar se pierden 2.000-2.700 draws por frame por falta de pipeline (270-550 jugando) y el juego llama a 0x1c8 (pipelines gráficas deserializadas, sin implementar) más de 16.000 veces. Recuento de VRAM al final: texturas 5,2 GB en bloques (4,8 usados), render targets/depth/twins 1,35 GB, copias de memoria del juego 1,6 GB, resto 0,9 GB. El presupuesto de Windows bajó a 8,5-8,8 GB y la tarjeta subió a ~20 ms |
| run_mitad (tanda D) | 14,9 (mediana de las líneas de 5 s) | ~20 / 12-17 | 56-87 ms | — | Series X, DLSS Equilibrado, `DROP_MIN=2048` + `pack`. Limita la tarjeta (22-46 ms, 95-100 % ocupada): VRAM 9,5-9,7 GB de un presupuesto de solo 8,6 GB (antes 8,9-9,1). Las texturas llenan igual su línea (4,9 GB, 15.000-17.000 esperando): con texturas más pequeñas entran más, no baja la VRAM. Render targets/depth/twins 2,1 GB (1,35-1,6 antes), copias de memoria 1,5 GB, resto 1,07 GB. Aunque la tarjeta va un 12 % por encima del presupuesto, el pool de texturas no baja nada: la expulsión no se registraba (línea nueva "slot eviction" en el log). **Descartado tal cual** |
| run_1_evict | 15,7 (mediana de las líneas de 5 s) | — | 52-93 ms | — | Series X 2K, DLSS Calidad, tanda B, con la línea nueva de la expulsión. Limita la tarjeta: 9,6 GB de un presupuesto de 8,7 GB. La expulsión está activa pero solo soltó 5 texturas (4 MB): de 44.000-50.000 que ve inactivas, 18.000-24.000 no las puede tocar (se eligen por índice). A los 3,5 min el barrido normal soltó 2,1 GB de texturas (4,7 a 2,5 GB) y **la VRAM no bajó nada**: los bloques siguieron en 4,9 GB, todo huecos. Render targets/depth/twins siguen creciendo hasta 2,2 GB (1,35-1,6 en partidas anteriores). La tanda B ya no da sus 26,7 fps con este presupuesto |
| run_1_propias | 24,7 (media 26,7) | — | 37-54 ms | — | Series X 2K, DLSS Calidad, tanda B + `POOL_MOST_KB=1024`. Tarjeta **6,7 ms** de mediana (28,6 en run_1_evict), CPU preparando 17,2 ms (19,4). Bloques del pool 3,9 GB (4,9) con solo ~0,1-0,5 GB de huecos, texturas propias 0,8 GB; VRAM 9,5 GB de 9,1 (antes 9,6 de 8,7). Ojo: el presupuesto de Windows fue 400 MB mayor que en run_1_evict, así que parte de la mejora puede ser eso. Render targets/depth/twins siguen subiendo a 2,15 GB y siguen esperando texturas ("no room"). Falta repetir |
| run_1_base_sindiscord | 23,4 (mediana de las líneas de 5 s) | — | — | — | Series X 2K, DLSS Calidad, tanda B, **Discord cerrado** (run_1_evict lo tenía abierto: presupuesto 8,7 GB frente a 9,05 aquí). Tarjeta 9,0 ms de mediana (28,6 con Discord; 6,7 con `propias`), CPU 18,4 ms. Bloques 4,8 GB con 3,0 GB de texturas: 1,8 GB de huecos (con `propias`, ~0,1). VRAM 9,8 GB. Conclusión: casi toda la caída de run_1_evict era Discord; `propias` suma poco en fps (+1,3 de mediana) pero quita los huecos del pool |
| run_1_tandaE_cancelada | (13-22, 1 min) | — | — | — | Series X 2K, DLSS Calidad, `propias` + `askfirst` + `split` + `clases` + `REFRESH_TOP`. **Cancelada**: en la cinemática del bar la cara y el pelo de Lucía salen estirados en picos (vértices rotos). Sospechosa principal `clases`: en VIctory-NVIDIA las copias pequeñas bajo ventanas llevan con qué se deforman las caras. Medición: 6.005 refrescos por frame repartidos en 4.812 copias (como mucho 8 por copia, casi todas pequeñas, write-combined y en la tarjeta): no hay zonas calientes que dejar en su sitio. Con `split`, 13,9 envíos adelantados por frame y 11 ms esperando a la tarjeta en asentamientos ("after the sending": 9,5 ms al asentar) |
| run_1_tandaF | 21,7 (mediana de las líneas de 5 s con más de 2.000 draws; propias 21,4, base 20,8 con el mismo filtro) | p10 15,9 | 46 ms | — | Series X 2K, DLSS Calidad, `propias` + `askfirst` + `split` + `hash64` + `offline` + `insertq` + `largos` (sin `clases`). CPU preparando **14,0 ms** (propias 17,3, base 18,9); texturas refrescadas 5,4 MB y 0,5 ms por frame (20 MB y 1,0 ms); copias 5,9 ms (6,6). `insertq`: las instrucciones emuladas ya no llegan a 65.536 en toda la partida (antes, en el primer minuto). Pero el frame casi no baja (46,0 frente a 46,8 ms): la tarjeta sube a 12,5 ms y el hilo que prepara pasa 5,2 ms de mediana "settling or waking" esperando vuelos. 37 frames de más de 100 ms en ~4 min (casi todos 100-130, el peor 551). **La cara de Lucía sale bien**: la culpable de la tanda E era `clases` |
| run_hdr_diag | — | — | — | — | Series X 2K + `hdr` (y la tanda F), versión de diagnóstico. **Pantalla negra y el juego no pasa del arranque.** El juego acepta el HDR y presenta dos capas: interfaz 3840x2160 en 8 bits (espacio 0, SDR) y escena 2560x1440 en 10 bits (espacio 12, HDR10). Las dos están a cero desde el frame 1 (en SDR los primeros segundos también son negros). Hasta 20 s todo es igual que en SDR; luego en SDR se abre el vídeo de logos (Bink 3840x2160) y en HDR nunca. Sospecha: el parche de 1440p nativo, que solo conoce el modo de pantalla SDR del juego. Siguiente: HDR a 4K de serie (sin el parche) |
| run_hdr_4k | 12,6-16,3 (salida 4K) | — | — | — | Series X **4K de serie** (sin el parche de 1440p nativo) + `hdr`, versión de diagnóstico. **El HDR funciona**: una sola capa 3840x2160 en 10 bits (formato 24) con espacio 12 (HDR10), la ventana pasa a HDR10 y el juego carga y se juega. **La pantalla del móvil se ve** (lleva muchos días en negro; el vídeo del móvil, Bink 720x1280, se abre igual en SDR a 1440). Conclusión: el bloqueo de run_hdr_diag es el parche de 1440p nativo en modo HDR (solo conoce el modo SDR del juego). Falta saber si el móvil se ve por la salida 4K o por el HDR: prueba SDR a 4K. Las capturas de 10 bits no se guardan (la captura solo sabe 8 bits) |
| run_movil_sdr4k | — | — | — | — | Series X **4K de serie en SDR** (sin HDR, sin el parche de 1440p). **El móvil sale negro.** Con HDR a 4K se veía. Así que el móvil negro no es el parche de 1440p sino el camino SDR del juego (una sola capa de 8 bits, formato 28): el juego dibuja la pantalla del móvil de otra manera en SDR y algo de esa manera (un shader o una vista en otro formato) sale negro con nosotros |
| run_S_medidores | **30,5** (mediana de las líneas de 5 s con más de 2.000 draws) | p10 21,2 | 33 ms | — | **Series S** 720 DLSS Calidad, tanda F + `medidores` (sin HDR: el interruptor no estaba puesto). **La tarjeta está ocupada de verdad el 99 %** (nvidia-smi, mediana; p10 85 %) a 2.040 MHz y 248 W, incluso a 720. **Por PCIe suben a la tarjeta 8,0 GB/s de mediana** (p90 10,1, máximo 20,3) y bajan 2,2 GB/s. Lo que el log cuenta que mandamos es poco: 12,3 MB por frame a las copias, 13,1 MB de lo propio de los envíos, 6,2 MB de texturas, 6,9 MB traídos de vuelta: ~40 MB por frame, ~1,2 GB/s. **Faltan ~7 GB/s**: la tarjeta lee memoria del PC en su sitio, sobre todo el heap de 185 MB del juego que el renderer port #1 (`PORT_CONSTANTS`, encendido por defecto) deja en la RAM del PC (constantes y el buffer de 174 MB que escriben las pasadas de skinning). RAM: 174 páginas/s leídas del disco de mediana (p90 2.678), mínimo 4,2 GB libres: no hay falta de RAM en esta partida. Siguiente: lo mismo con `PORT_CONSTANTS=0 PORT_CBV=0` |
| run_S_hdr_negro | — | — | — | — | **Series S + `hdr`** (y `PORT_CONSTANTS=0 PORT_CBV=0`). **Pantalla negra y no pasa del arranque**, igual que Series X a 1440. Series S no usa el parche de 1440p: **la sospecha del parche era errónea**. Lo común a los dos casos que se cuelgan: el juego presenta **dos capas** (interfaz 3840x2160 en 8 bits, espacio 0; escena 1920x1080 o 2560x1440 en 10 bits, espacio 12). En Series X a 4K, que funciona, presenta **una sola** (3840x2160, 10 bits, espacio 12). Siguiente: `DEFEAT_STACKS` en ese modo para ver qué espera el juego |
| run_S_hdr_stacks | — | — | — | — | Series S + `hdr`, `DEFEAT_STACKS=30,50,70`. Los 51 hilos del juego esperan en sus propios eventos (ninguno dentro de código nuestro). El hilo principal, igual a los 30 y a los 70 s: la máquina de estados de arranque (imagen +0x1d83960, estado en +0x98f828c) está en el estado que llama a +0x21b7070, que cada 33 ms comprueba con +0x41e8c0 una marca de la estructura en +0x78ac9c8 (entradas de 0x50 bytes, campo +0x18) y vuelve a dormir. Esa marca no se activa nunca con HDR en dos capas. Siguiente: `DEFEAT_WATCH` sobre el estado y la estructura, con y sin HDR |
| run_S_hdr_watch (HDR y SDR) | — | — | — | — | `DEFEAT_WATCH` sobre la máquina de arranque (+0x98f828c) y la estructura de +0x78ac9c8 (entradas de 0x50 bytes; índice en +0x78acba0 = 4). En los dos casos el arranque pasa por los estados 0, 1 y 3; el estado 3 apunta la hora en la entrada 4 (+0x78acb08) y espera la marca de la entrada 4, campo +0x18 (**+0x78acb20**). **En SDR esa marca recibe una hora a los ~20 s, justo antes de abrir el vídeo de logos, y el arranque sigue (3 → 6 → 0xd → 0)**; en HDR con dos capas no la recibe nunca. Diez sitios del código usan la estructura (+0x41e810, +0x1d24df0, +0x220c9cf, +0x222db19, +0x22af7c0, +0x2355d62, +0x263c705, +0x27e905c, +0x58622b0, +0x1d67589). Siguiente: un punto de parada por hardware sobre +0x78acb20 en SDR para ver qué código lo escribe |
| run_larga_B | (18,5 reales) | 21,3 / 15,8 | 57 ms | 64 ms | Series S, ~20 min, **con generación de frames activada** (33,2 fps contados): no comparable. VRAM 10,1 GB de 8,8: texturas en bloques 5,7 GB (2,3-5,4 usados: hasta 3,4 GB de huecos sin `pack`), render targets/depth/twins 1,6 GB, copias de memoria 1,6 GB, resto 1,2 GB |
