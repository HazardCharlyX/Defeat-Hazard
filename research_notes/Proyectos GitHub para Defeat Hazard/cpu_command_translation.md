# Reducir el coste de CPU al traducir listas de comandos (capas de traducción y emuladores de GPU de consola)

Contexto Defeat-Hazard: unos 21 ms/frame de "preparar" en CPU; 40.000 llamadas de lista; unas 350 páginas de heap cambiadas y 12.000 registros de descriptor nuevos por frame; unos 7 ms en copiar 20 MB/frame de memoria del título; pasadas de hash/comparación para detectar escrituras del título. Investigación hecha el 2026-11-29.

## P1. Detectar barato las escrituras de la CPU del invitado en memoria visible por la GPU (protección de página / write-watch / userfaultfd frente a hash)

### Takeaway
Ningún emulador maduro de los revisados (shadPS4, Xenia, yuzu, Ryujinx, RPCS3) usa hash como mecanismo principal. Todos usan protección de página a 4 KiB con bitmaps de "CPU-modificado" y "GPU-modificado" por página, y suben solo las páginas sucias. shadPS4 abandonó el texture cache basado en hash y pasó a uno basado en fallos de página. yuzu midió hasta +84 % (RTX 3070, OpenGL) al pasar a tracking por página.

### Cited Findings
- **shadPS4** (GPL-2.0-or-later, compatible con GPL-3). Su buffer cache es un espejo en GPU del espacio de direcciones del invitado. Usa protección contra escritura para detectar modificaciones y resincroniza los rangos bajo demanda. Su page tracker es un bitmap a 4 KiB, igual que la página del host. Los buffers se cachean a granularidad de página, así cada página tiene un solo dueño y se evitan los solapes — [shadPS4 blog](https://shadps4.net/index.php/category/developing) (fragmento de búsqueda; al pedir la página dio 404).
- shadPS4 tenía un texture cache "basado en hash" y lo cambió a "fault tracking". Ese cambio necesitó un manejador de excepciones propio, que chocaba con otro — [shadPS4 blog](https://shadps4.net/index.php/category/developing).
- Limitación conocida de shadPS4: si la CPU escribe en otra parte de la misma página, no se preservan las regiones modificadas por la GPU. El mismo texto propone VK_EXT_map_memory_placed para mapear memoria de GPU directamente en el espacio virtual del invitado, lo que "evita casi del todo" el dirty tracking — [shadPS4 blog](https://shadps4.net/index.php/category/developing).
- Código de shadPS4:
  - `src/video_core/page_manager.cpp` tiene dos backends. En Linux usa userfaultfd (`UFFDIO_REGISTER_MODE_WP` / `UFFDIO_WRITEPROTECT`, con un hilo propio que recibe los fallos y despierta al hilo con `UFFDIO_WAKE`). En Windows usa un manejador de access violation (`SignalImpl`) registrado con la prioridad más baja.
  - Lleva contadores de observadores de escritura y lectura por página.
  - Fusiona páginas contiguas cuyo permiso cambia a la vez en un solo `ProtectMapped`, para hacer menos syscalls.
  - Solo protege memoria mapeada en la GPU.
  - Fuente: [page_manager.cpp](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/video_core/page_manager.cpp).
- `src/video_core/buffer_cache/memory_tracker.h` (Copyright 2024-2026) usa `RegionManager` con estados separados CPU y GPU (`IsRegionCpuModified`, `MarkRegionAsGpuModified`, `UnmarkRegionAsGpuModified`). Lo comprobé en el código. Fuente: [memory_tracker.h](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/video_core/buffer_cache/memory_tracker.h).
- **Xenia** (licencia BSD de 3 cláusulas, compatible). `src/xenia/gpu/shared_memory.h` describe un buffer de 512 MB que espeja la memoria física del invitado con granularidad de página del sistema:
  - Bloques de 64 páginas con dos bitmasks, `valid` y `valid_and_gpu_written`, intercalados para extraer rangos con un bit-scan.
  - Cuando `exact_range` es false, `MemoryInvalidationCallback` extiende el rango invalidado para provocar menos access violations.
  - Hay que llamar a `MakeRangeValid` antes de cada memcpy, para no perder escrituras que lleguen durante la subida.
  - Los watches van en cubos de 4 MB y salen de pools de objetos.
  - Fuente: [shared_memory.h](https://raw.githubusercontent.com/xenia-project/xenia/master/src/xenia/gpu/shared_memory.h).
- Un parche de Xenia (PR 2232) hace que el callback de fallo consulte la protección y se aborte si otro hilo ya quitó el watch de esa página. Es una condición de carrera real con varios hilos — [xenia_PR2232.patch](https://build.opensuse.org/projects/home:X0F:branches:Emulators/packages/xenia-canary/files/xenia_PR2232.patch?expand=0).
- Las notas de arquitectura de Xenia avisan de que cambiar la protección de página es caro: son syscalls y pueden vaciar el TLB. Son de un mirror de terceros, así que es fuente secundaria — [mintlify Xenia memory](https://www.mintlify.com/emoose/xenia/architecture/memory).
- **yuzu** (licencia según su repositorio; ver Gaps). Buffer Cache Rewrite:
  - Buffers alineados a páginas de 4 KiB.
  - Un array plano de 32 MiB mapea cada página de CPU a su buffer.
  - El estado modificado va por página en arrays de bits que se recorren con `std::countr_zero` y `countr_one`.
  - Si se modifica 1 byte de un buffer de 512 KiB, solo se sube la página de 4 KiB que lo contiene.
  - Ganancias: hasta +84 % en RTX 3070 (OpenGL), +55 % en RX 550 (Vulkan) y +223 % en Vega integrada (Paper Mario).
  - Fuente: [yuzu BCR](https://yuzu-mirror.github.io/entry/yuzu-bcr).
- Una reescritura posterior de yuzu (abril de 2023) dio hasta +87 % y +50 % de media — [GamingOnLinux](https://www.gamingonlinux.com/2023/05/nintendo-switch-emulator-yuzu-gets-a-huge-performance-boost/page=1).
- **Ryujinx** (MIT, compatible):
  - `Ryujinx.Memory/Tracking/MemoryTracking.cs` alinea las regiones a página (`PageSize = 0x1000`).
  - `BeginGranularTracking` permite pedir una granularidad mayor.
  - `Buffer.cs` se salta las subregiones ya modificadas por la GPU al recargar.
  - Fuente: [MemoryTracking.cs (mirror)](https://git.dawidpotocki.com/mirror/ryujinx/plain/src/Ryujinx.Memory/Tracking/MemoryTracking.cs?h=1.1.1301), [Buffer.cs (mirror)](https://git.dawidpotocki.com/mirror/ryujinx/plain/src/Ryujinx.Graphics.Gpu/Memory/Buffer.cs?h=1.1.1235).
  - El PR que reescribió la migración de buffers informó de mejoras grandes en Hyrule Warriors: AoC y notables en TOTK — [Ryujinx PR (vía búsqueda)](https://github.com/Ryujinx/Ryujinx/pull/2971) (el número de PR del snippet no está verificado).
- **RPCS3** (GPL-2.0-only en la mayoría de ficheros, así que NO es compatible para copiar código). Protege con dos niveles, "Read-Only" y "No-Access", y el texture cache recibe aviso de cualquier escritura. Al quitar la protección "No-Access" hay riesgo de carrera — [RPCS3 Progress Report sep. 2018](https://rpcs3.net/blog/?p=1495). Licencia: [RPCS3 README](https://raw.githubusercontent.com/RPCS3/rpcs3/master/README.md).
- **GetWriteWatch / MEM_WRITE_WATCH**:
  - Hay que pedir `MEM_WRITE_WATCH` en `VirtualAlloc` al reservar o confirmar la memoria. No se puede activar después.
  - Devuelve la lista de páginas escritas y la granularidad.
  - `WRITE_WATCH_FLAG_RESET` hace la consulta y el reset de forma atómica. Con `ResetWriteWatch` por separado se pueden perder escrituras si alguien escribe entre las dos llamadas.
  - Fuente: [Microsoft Learn GetWriteWatch](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-getwritewatch).
- Write-watch no funciona sobre memoria de vídeo. Windows no deja que recursos o heaps con WRITE_WATCH vivan en memoria de vídeo discreta, así que los recursos GPU_UPLOAD con WRITE_WATCH acaban en memoria de sistema. Además, write-watch no detecta algunas escrituras a heaps GPU_UPLOAD. Por eso existe `D3D12_HEAP_FLAG_TOOLS_USE_MANUAL_WRITE_TRACKING` — [PIX blog, mar. 2023](https://devblogs.microsoft.com/pix/pix-and-id3d12manualwritetrackingresource/); [DirectX-Specs GPU Upload Heaps](https://microsoft.github.io/DirectX-Specs/d3d/D3D12GPUUploadHeaps.html).
- En Wine, que emula write-watch con fallos de página, el compromiso medido fue: escribir en páginas vigiladas sale barato de media, pero `GetWriteWatch()` sale caro. Los hilos se interrumpen mientras se atiende el segfault y se bloquean otras operaciones de VM — [wine-gitlab thread](https://list.winehq.org/hyperkitty/list/wine-gitlab@list.winehq.org/message/GF7R6WWUFVZKC4RO6ROGVCMRIB4ILVCF/).

### Inferences
- Para Defeat-Hazard, el título escribe en memoria que nosotros reservamos. Si esa reserva se hace con `MEM_WRITE_WATCH`, una llamada `GetWriteWatch(WRITE_WATCH_FLAG_RESET)` por frame sobre los rangos de buffers daría la lista de páginas de 4 KiB sucias:
  - sin fallos de página;
  - sin pasadas de hash;
  - sin el coste de VirtualProtect por página.
  Es lo más barato en Windows si la memoria del título es memoria nuestra de VirtualAlloc. No sirve si es memoria mapeada de fichero, memoria compartida o un heap de GPU.
- Si no se puede usar write-watch, el patrón probado es el de shadPS4 y Xenia: VirtualProtect a solo lectura, un manejador vectorizado de excepciones que marca la página sucia y la desprotege, y una nueva protección por lotes de rangos contiguos al subir. Ojo con dos cosas: la carrera entre hilos (el parche de Xenia) y el coste del TLB si se reprotegen muchas páginas cada frame.
- Combinar el bitmap CPU/GPU con subir solo las páginas sucias (yuzu) atacaría directamente los 20 MB/frame, si la mayor parte no cambia entre frames.
- El camino de shadPS4 con VK_EXT_map_memory_placed no tiene equivalente directo en D3D12. Lo más cercano es `OpenExistingHeapFromAddress`, que no está verificado en esta investigación.

### Gaps
- No encontré mediciones publicadas que comparen GetWriteWatch, VirtualProtect y hash en un emulador de Windows. El dato de Wine es cualitativo.
- No verifiqué el número exacto de PR de shadPS4 que introdujo el memory tracker ni sus cifras de ganancia. El blog dio 404.
- Licencia de yuzu: el mirror no devolvió metadatos. Los ficheros de yuzu suelen llevar `GPL-2.0-or-later` o `GPL-3.0-or-later`, sin verificar aquí. Conviene comprobar las cabeceras SPDX antes de copiar código.
- No investigué Dolphin a fondo (GPL-2.0-or-later, compatible, verificado en la cabecera de `VertexManagerBase.cpp`).

## P2. Traducir el heap de descriptores, agrupar copias y grabar en paralelo (vkd3d-proton, DXVK, Xenia)

### Takeaway
vkd3d-proton atribuye a VK_EXT_descriptor_buffer (desde la v2.8) la eliminación de "a ton of CPU overhead" en el manejo de descriptores. También se salta las copias de descriptores redundantes y quitó locks en CopyDescriptors. DXVK graba los comandos en chunks lineales de 16 KiB que reproduce un hilo CS, para no hacer asignaciones por comando. Las versiones 3.x de vkd3d-proton se centran en agrupar copias, barriers y ExecuteIndirect.

### Cited Findings
- vkd3d-proton (LGPL-2.1, compatible si se respeta la LGPL; licencia vía la API de GitHub) añadió VK_EXT_descriptor_buffer en la v2.8 para quitar mucho coste de CPU. La GPU también ganó un poco — [GamingOnLinux v2.8](https://www.gamingonlinux.com/2022/12/direct3d-12-to-vulkan-translator-vkd3d-proton-version-28-out-now/page=1/); [Phoronix](https://Phoronix.com/news/Intel-VK_EXT_descriptor_buffer).
- Saltarse copias de descriptores redundantes:
  - Parche de vkd3d-proton de Philip Rebohle, portado a vkd3d (Wine) por Conor McCarthy. Se dijo que ayudaba mucho en Control, pero no se dio una cifra — [wine-devel sep. 2021](https://www.winehq.org/pipermail/wine-devel/2021-September/195970.html); [wine-devel dic. 2021](https://list.winehq.org/pipermail/wine-devel/2021-December/203299.html).
  - Dejar de usar VkCopyDescriptorSet, porque obliga a leer memoria de GPU desde la CPU — [wine-devel](https://list.winehq.org/archives/list/wine-devel@list.winehq.org/thread/XCP2AJNDQV3Z74SYBMXTF5RO5BN3QSM4).
  - Quitar el lock de mutex por copia dio ganancias grandes en juegos que copian muchos descriptores por frame — [wine-devel](https://list.winehq.org/archives/list/wine-devel@list.winehq.org/thread/KQH7LF6SFUK5GDW7O5EI2MJKEJWZBFAC).
  - Un tester no vio efecto medible en vkoverhead (Ryzen 3700X) — [wine-gitlab](https://list.winehq.org/archives/list/wine-gitlab@list.winehq.org/message/AO7G4GGOFTQ7N4JWE5E337VXFIU66MZT).
- Notas de versión de vkd3d-proton — [Releases](https://github.com/HansKristian-Work/vkd3d-proton/releases):
  - v2.12 optimizó la ruta de copia de descriptores en Intel Arc con descriptor_buffer.
  - v2.14 reescribió el submit con menos submissions dummy de wait/signal, porque en amdgpu llegaban a costar más de 20 ms de CPU.
  - v3.0 rehízo el batching de copias de textura y usa unified_image_layouts para poner menos barriers.
  - v3.0.1 añadió un batching para ExecuteIndirect complejos.
  - v3.1 agrupó más builds de RTAS antes de poner barriers ("massively increases RT performance in some cases") y optimizó patrones de barrier COPY→RESOURCE→COPY.
- Con NVIDIA, emular el heap de D3D12 sobre descriptor sets o buffers añade indirecciones y es más lento que la ruta de AMD. Es una opinión de foro, no una medición. VK_EXT_descriptor_heap es el sucesor, y DXVK 3.0 ya lo usa por defecto: misma CPU y menos penalización de GPU en NVIDIA — [NVIDIA forums](https://forums.developer.nvidia.com/t/directx12-performance-is-terrible-on-linux/303207/495); [GamingOnLinux DXVK 3.0](https://www.gamingonlinux.com/2026/06/dxvk-3-0-brings-lots-of-improvements-for-windows-games-on-linux-steamos/page=1/).
- **DXVK** (zlib, compatible). `src/dxvk/dxvk_cs.h`:
  - Chunks de 16 KiB (`DxvkCsChunkSize = 16384`) donde los comandos son lambdas guardadas con placement new en un buffer lineal (`DxvkCsTypedCmd<T>`), sin asignación por comando.
  - `pushCmd<M>` añade arrays de datos empaquetados, con offsets relativos.
  - Los chunks se reciclan en `DxvkCsChunkPool`.
  - El hilo CS tiene dos colas (Ordered y HighPriority) con números de secuencia, lo que permite `synchronize(seq)` sin esperar a todo.
  - Mutex y atómicos alineados a línea de caché para evitar false sharing.
  - Fuente: [dxvk_cs.h](https://raw.githubusercontent.com/doitsujin/dxvk/master/src/dxvk/dxvk_cs.h).
  - Licencia zlib, vía la API de GitHub.
- DXVK 1.2 movió el submit de command buffers a un hilo aparte (mejora en casos limitados por CPU) y empezó a enviar command buffers más a menudo — [DXVK v1.2](https://github.com/doitsujin/dxvk/releases/tag/v1.2).
- Según un desarrollador de DXVK, el hilo CS se va sobre todo en coste del driver y en tracking de estado. El mayor problema es la manipulación constante de refcounts en el hilo CS y en el de fences (enero de 2024) — [DXVK issue #3796](https://github.com/doitsujin/dxvk/issues/3796).
- Wine copió la idea de enviar el command buffer cada 512 draws o dispatches — [wine-gitlab thread](https://list.winehq.org/archives/list/wine-gitlab@list.winehq.org/thread/63OBSDQTPJQ6YN7D7YJUXUJYZJO2F3NN).
- **Xenia**, `src/xenia/gpu/d3d12/d3d12_shared_memory.cc` (`UploadRanges`, BSD):
  1. Hace una sola transición a COPY_DEST y un solo `SubmitBarriers` por lote.
  2. Pide staging a un `upload_buffer_pool_` (`RequestPartial`), que se recicla cuando termina la submission.
  3. Hace un memcpy de la memoria del invitado y un `CopyBufferRegion` por chunk, todo en una sola lista diferida.
  4. Los rangos ya llegan ordenados y fusionados por páginas contiguas, gracias al bit-scan de `shared_memory`.
  - Fuente: [d3d12_shared_memory.cc](https://raw.githubusercontent.com/xenia-project/xenia/master/src/xenia/gpu/d3d12/d3d12_shared_memory.cc).

### Inferences
- Defeat-Hazard crea unos 12.000 registros de descriptor nuevos por frame. Lo que aplica directamente de vkd3d-proton es:
  - saltarse la copia si el descriptor de origen es idéntico al de destino (comparar un "cookie" o generación);
  - quitar locks por descriptor;
  - no leer nunca memoria del heap de GPU desde la CPU.
  Mirar solo páginas cambiadas ya va en esa línea. Además, con una "generación" por slot se evitaría reconstruir registros que no cambiaron.
- Las 40.000 llamadas de lista por frame podrían ir a chunks lineales tipo DXVK (lambdas y POD en arenas de 16 KiB recicladas). Eso quitaría asignaciones, refcounts y despachos dinámicos por llamada. El aviso de DXVK sobre los refcounts encaja con Rust: evitar `Arc::clone` por comando.
- Las copias de 20 MB/frame se pueden hacer como Xenia: fusionar páginas contiguas, una barrier por lote, staging en anillo y, en Defeat-Hazard, el memcpy repartido en varios hilos o hecho en la tarjeta como ya se plantea.

### Gaps
- No encontré la cifra exacta de reducción de CPU de descriptor_buffer en vkd3d-proton, solo "a ton".
- No pude leer el documento interno de diseño del heap de vkd3d-proton (la ruta `docs/descriptor_heap.md` dio 404).
- No miré cómo graba vkd3d-proton las command lists en paralelo (cada ID3D12GraphicsCommandList se graba en el hilo del juego). No es una técnica propia.

## P3. Windows: colocar hilos en núcleos híbridos P/E de Intel (i7-12700F)

### Takeaway
Intel recomienda usar CPU Sets (afinidad blanda) agrupados por `EfficiencyClass`, en lugar de máscaras de afinidad duras. También recomienda desactivar el power throttling (EcoQoS) en los hilos críticos, dimensionar el pool principal al número de P-cores con un pool secundario en E-cores, y evitar spins con PAUSE (unos 140 ciclos).

### Cited Findings
- Agrupar los procesadores lógicos por `EfficiencyClass` (con GetLogicalProcessorInformationEx o GetSystemCpuSetInformation); los P-cores tienen valores más altos. Usar `SetThreadSelectedCpuSets` (afinidad blanda, compatible con la gestión de energía) en lugar de `SetThreadAffinityMask`; no usar `SetThreadIdealProcessor` en trabajo de alto rendimiento. Fijar afinidades una sola vez al iniciar el hilo — [Intel 12th Gen Game Dev Guide](https://www.intel.com/content/www/us/en/developer/articles/guide/12th-gen-intel-core-processor-gamedev-guide.html).
- `SetThreadInformation` (power throttling): desactivado para el hilo principal y el de render, activado para el trabajo de fondo en E-cores. La prioridad sola no basta para separar el trabajo crítico — [Intel guide](https://www.intel.com/content/www/us/en/developer/articles/guide/12th-gen-intel-core-processor-gamedev-guide.html).
- Pool principal del tamaño de los P-cores, pool secundario en E-cores (compilar shaders, streaming, descompresión) y work stealing. Una instrucción PAUSE cuesta unos 140 ciclos; usar UMWAIT o TPAUSE — [Intel guide](https://www.intel.com/content/www/us/en/developer/articles/guide/12th-gen-intel-core-processor-gamedev-guide.html).
- oneMKL recomienda ejecutar solo en P-cores en Alder Lake — [Intel oneMKL docs](https://www.intel.com/content/www/us/en/docs/onemkl/developer-guide-windows/2026-2/managing-performance-with-heterogeneous-cores.html).

### Inferences
- El i7-12700F tiene 8 P-cores (16 hilos) y 4 E-cores. Las unas 320 piezas de traducción (unos 140 ms de tiempo de hilo) en un pool repartido entre P y E pueden quedar limitadas por la pieza más lenta, que cae en un E-core. Hay dos opciones a medir, cada una detrás de un interruptor:
  - pool de traducción en P-cores con CPU Sets;
  - piezas más pequeñas con work stealing.
- Verificar que los hilos de traducción y submit no esperan con spin-loops de PAUSE.

### Gaps
- No encontré ningún emulador (RPCS3, Dolphin, yuzu, shadPS4) con política documentada de CPU Sets o EcoQoS ni con cifras medidas en Alder Lake.

## Licencias (resumen)

### Takeaway
Se puede reutilizar código (o portar ideas) de DXVK (zlib), Xenia (BSD-3), Ryujinx (MIT), shadPS4 (GPL-2.0-or-later), Dolphin (GPL-2.0-or-later) y vkd3d-proton (LGPL-2.1). RPCS3 es GPL-2.0-only y no es compatible con GPL-3: solo se pueden tomar ideas, no código.

### Cited Findings
- API de GitHub: vkd3d-proton = LGPL-2.1, DXVK = Zlib, shadPS4 y RPCS3 = GPL-2.0 (detección automática). Las cabeceras de shadPS4 dicen `GPL-2.0-or-later` — [page_manager.cpp](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/video_core/page_manager.cpp).
- RPCS3: "Most files are licensed under the terms of GNU GPL-2.0-only" — [RPCS3 README](https://raw.githubusercontent.com/RPCS3/rpcs3/master/README.md).
- Dolphin: `SPDX-License-Identifier: GPL-2.0-or-later` — [VertexManagerBase.cpp](https://raw.githubusercontent.com/dolphin-emu/dolphin/master/Source/Core/VideoCommon/VertexManagerBase.cpp).
- Xenia: BSD ("Copyright (c) 2015, Ben Vanik") — [LICENSE](https://raw.githubusercontent.com/xenia-project/xenia/master/LICENSE).

### Inferences
- Hay que comprobar si vkd3d-proton es "LGPL-2.1" o "LGPL-2.1-or-later" en las cabeceras antes de copiar código. La LGPL-2.1 se puede combinar con GPL-3 por su cláusula de conversión a GPL.

### Gaps
- Ryujinx (el repositorio original fue retirado) y yuzu (mirror) no devolvieron metadatos de licencia en esta sesión. Ryujinx se conoce como MIT, pero no lo verifiqué aquí.
