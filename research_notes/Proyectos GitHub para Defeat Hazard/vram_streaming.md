# Gestión de VRAM bajo presión en capas de traducción D3D12/Vulkan y emuladores (aplicable a Defeat-Hazard, RTX 3080 10 GB)

Nota de método: el código de DXVK, vkd3d-proton, Xenia, shadPS4, Cemu, D3D12MA y D3DX12Residency se descargó de `raw.githubusercontent.com` (rama master/main, 29-11-2026) y se leyó localmente; las líneas citadas son de esas copias. Los enlaces apuntan al archivo en GitHub (las líneas pueden moverse).

## 1. ¿Cómo gestionan los límites de VRAM DXVK, vkd3d-proton, Xenia, shadPS4, yuzu/derivados, Ryujinx, Cemu, RPCS3?

### Takeaway
Hay dos estrategias que funcionan: (a) **la caché de texturas propia actúa como GC con LRU y umbrales derivados del presupuesto real** (shadPS4, yuzu, Xenia con límites fijos, Cemu por tiempo), y (b) **el asignador lleva su propia contabilidad frente a `heapBudget`, deja un margen libre, y desaloja *él mismo* a memoria de sistema los recursos fríos** en lugar de dejar que el SO degrade cualquier cosa (DXVK 2.5+). Nadie de estos proyectos confía en la degradación automática de WDDM; yuzu midió que lo correcto es mantener todo en VRAM dedicada con margen libre y no desbordar a memoria compartida.

### Cited Findings

**DXVK (zlib)** — `src/dxvk/dxvk_memory.cpp`
- DXVK 2.5 (11-11-2024) reescribió la gestión de recursos/memoria "in order to use allocated video memory more efficiently"; menos fragmentación reduce el pico de uso en God of War hasta 1 GiB en casos extremos; desfragmentación periódica conservadora, activada bajo presión de memoria de sistema o cuando hay mucha memoria asignada sin usar; la meta "is not to reduce VRAM usage at all costs"; funciona mejor con `VK_EXT_memory_budget` + `VK_KHR_maintenance5`, y usa `VK_EXT_pageable_device_local_memory` si existe; opción `dxvk.enableMemoryDefrag` — [DXVK v2.5 release](https://github.com/doitsujin/dxvk/releases/tag/v2.5)
- La reescritura puede reducir rendimiento CPU-bound en algunos juegos (p. ej. Shadow Warrior 2); 2.5.1 corrigió una regresión mayor — [Linuxiac](https://linuxiac.com/dxvk-2-5-released/); [Phoronix](https://phoronix.com/news/DXVK-2.5.1-Released)
- `updateMemoryHeapBudgets()`: lee `heapBudget`/`heapUsage` por heap; descuenta lo que el driver usa internamente (`internal = max(heapUsage, allocated) - allocated`); presupuesto = `min(heapBudget - internal, heapSize)`; en heaps device-local **reserva ~1 % del tamaño del heap (clamp entre 4 MiB y 256 MiB)** "avoids problematic behaviour in some drivers when maxing out the budget… giving us time to evict more resources"; `dxvk.maxMemoryBudget` (MB) permite fijar un tope menor — [dxvk_memory.cpp](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_memory.cpp), [dxvk_options.cpp](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_options.cpp), [dxvk.conf](https://github.com/doitsujin/dxvk/blob/master/dxvk.conf)
- El presupuesto sólo se impone en GPU discreta no-UMA (`enforceBudget`). Al asignar: si `memoryAllocated + size > memoryBudget` en un heap con presupuesto → **devuelve fallo y la asignación cae a memoria de sistema** (fallback explícito, no deja que el SO decida) — [dxvk_memory.cpp](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_memory.cpp)
- Prioridades `VK_EXT_memory_priority`: asignaciones dedicadas (RTs, descriptor heaps) 1.0; HVV/ReBAR 0.1 ("useful when placed in system memory"); resto 0.5 — [dxvk_memory.cpp](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_memory.cpp)
- `evictResources()` (tarea periódica): sólo si `allocated + maxChunkSize >= budget` y no hay chunk vacío de tamaño máximo; recorre un chunk por pasada (round-robin) y "If a demoted resource hasn't been reactivated, evict it to system memory"; luego marca el chunk para reubicar el resto (desfragmentación). La lista de reubicación prioriza evicción/residencia sobre desfragmentación pura. Chunks 4–256 MiB — [dxvk_memory.cpp](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_memory.cpp), [dxvk_memory.h](https://github.com/doitsujin/dxvk/blob/master/src/dxvk/dxvk_memory.h)
- `dxgi.maxDeviceMemory` sólo cambia la VRAM que se *informa* al juego (MB) — [dxvk.conf](https://github.com/doitsujin/dxvk/blob/master/dxvk.conf)

**vkd3d-proton (LGPL-2.1-or-later)** — `libs/vkd3d/memory.c`, `libs/vkd3d/device.c`
- `MakeResident`/`Evict`/`SetResidencyPriority` sólo hacen algo si existe `pageableDeviceLocalMemory`; entonces se traducen a cambios de prioridad del `VkDeviceMemory` (contador de residencia por heap), no a paginado real; `EnqueueMakeResident` señala el fence de inmediato ("we don't block anyway") — [device.c](https://github.com/HansKristian-Work/vkd3d-proton/blob/master/libs/vkd3d/device.c)
- El único presupuesto duro propio es el de ReBAR (`rebar_budget`); prueba los tipos de memoria en orden de prioridad y cae a los siguientes (sysmem) si falla o se excede el budget de ReBAR; `VKD3D_CONFIG=no_upload_hvv` impide usar VRAM host-visible para UPLOAD "to free VRAM in critical situations" a costa de rendimiento GPU; flag `LOG_MEMORY_BUDGET` para registrar budget/uso por heap — [memory.c](https://github.com/HansKristian-Work/vkd3d-proton/blob/master/libs/vkd3d/memory.c), [README](https://github.com/HansKristian-Work/vkd3d-proton/blob/master/README.md)

**Xenia (BSD-3-Clause)** — `src/xenia/gpu/texture_cache.cc`, `src/xenia/gpu/d3d12/d3d12_shared_memory.cc`
- Cvars `texture_cache_memory_limit_soft` = 384 MB, `…_soft_lifetime` = 30 s, `…_hard` = 768 MB, `…_render_to_texture` = 24 MB (escalado por resolution scale). En `CompletedSubmissionUpdated` recorre la lista LRU: por encima del límite blando borra texturas no usadas en 30 s; por encima del duro borra en cuanto la GPU terminó de usarlas (`last_usage_submission_index <= completed`), y resetea bindings si borró algo — [texture_cache.cc](https://github.com/xenia-project/xenia/blob/master/src/xenia/gpu/texture_cache.cc)
- La memoria unificada de 512 MiB del Xbox 360 se emula con **un buffer reservado (tiled) de `1<<29` bytes**; los heaps físicos se crean bajo demanda en bloques de 4 MiB (`kHostGpuMemoryOptimalSparseAllocationLog2 = 22`) con `D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS | CREATE_NOT_ZEROED` y se mapean con `UpdateTileMappings`; cvar `d3d12_tiled_shared_memory` (se desactiva con PIX) — [d3d12_shared_memory.cc](https://github.com/xenia-project/xenia/blob/master/src/xenia/gpu/d3d12/d3d12_shared_memory.cc), [shared_memory.h](https://github.com/xenia-project/xenia/blob/master/src/xenia/gpu/shared_memory.h)
- Xenia descomprime DXT1/3/5 a RGBA8 sólo cuando el formato host no es usable (shaders `texture_load_dxt*_rgba8_cs`); en el resto mantiene BCn — [d3d12_texture_cache.cc](https://github.com/xenia-project/xenia/blob/master/src/xenia/gpu/d3d12/d3d12_texture_cache.cc)

**shadPS4 (GPL-2.0-or-later, compatible con GPL-3)** — `src/video_core/texture_cache/texture_cache.{h,cpp}`
- Umbrales derivados de `GetTotalMemoryBudget()` (VK_EXT_memory_budget): `TARGET_GC_THRESHOLD = 8 GB`, `mem_threshold = min(budget, 8 GB)`; `pressure = max(min(budget - 0.6·thr, budget - 1 GB), clamp(budget/4, 256 MB, 1.5 GB))`; `critical = max(min(budget - 0.2·thr, budget - 512 MB), clamp(budget/2, 512 MB, 3 GB))`; `trigger = (budget - thr)/2`. Sin informe de uso: pressure 1.5 GB, critical 3 GB — [texture_cache.cpp](https://github.com/shadps4-emu/shadPS4/blob/main/src/video_core/texture_cache/texture_cache.cpp)
- `GarbageCollectImages()` lee el uso real del dispositivo cada vez; LRU por tick; normal: edad ≥16 ticks, 10 borrados; presión: ≥80 ticks, 20 borrados; agresivo (sólo en 2.ª pasada si sigue sobre critical): ≥160 ticks, 40 borrados. Las imágenes con datos válidos de GPU sólo se borran bajo presión y si pueden descargarse (readback a memoria guest antes de liberar); reduce el ritmo a la mitad/un cuarto al bajar de los umbrales. Mismo esquema para samplers (3/4, 7/8, 15/16 del máximo) — [texture_cache.cpp](https://github.com/shadps4-emu/shadPS4/blob/main/src/video_core/texture_cache/texture_cache.cpp), [texture_cache.h](https://github.com/shadps4-emu/shadPS4/blob/main/src/video_core/texture_cache/texture_cache.h)

**yuzu y derivados (Sudachi/suyu/Citron/Eden heredan este código; licencia GPL, ver Gaps)**
- "Reaper" (GC de caché GPU) libera las texturas/buffers menos usados — [yuzu progress report jun-2021](https://yuzu-mirror.github.io/entry/yuzu-progress-report-jun-2021)
- Tears of the Kingdom desbordó el GC. PR #10288 (Maide/byte[]): el Reaper mantiene todo en VRAM dedicada dejando margen libre (≥2 GB siempre libres intencionadamente) en lugar de desbordar a memoria compartida, porque eso causaba ralentizaciones; también reduce uso de RAM. PR #10422 gestor más agresivo; PR #10452 no recolectar durante configuración (evitaba device loss); PR #10411 tope duro de 4 GB en iGPU — [yuzu progress report may-2023](https://yuzu-mirror.github.io/entry/yuzu-progress-report-may-2023)
- EA 4136 (feb-2024): GC sólo cuando la VRAM está a 7/8; modos normal/alta/agresivo = 10/20/40 iteraciones y 50/25/10 ticks antes de destruir; GC en dos pasadas para recursos caros de recargar; opción "VRAM usage mode" — [Wccftech](https://wccftech.com/yuzu-switch-better-vram-fixing-stuttering/amp/) (fuente secundaria; el commit estaba en [git.morozoff.pro](https://git.morozoff.pro/aiden/yuzu/commit/9bc85dda5fce187e90cbca4644ebea17cc058d7f), no accesible por certificado)
- En NVIDIA, al llenarse la VRAM yuzu vio corrupción/bloqueos del escritorio; en AMD degradación progresiva hasta crash — [yuzu may-2023](https://yuzu-mirror.github.io/entry/yuzu-progress-report-may-2023)

**Ryujinx (MIT)**
- `AutoDeleteCache` (snapshot 1.1.726) limita por número de texturas (mín. 32 para borrar, capacidad 2048), no por bytes; al expulsar una textura modificada por GPU se hace flush primero — [AutoDeleteCache.cs 1.1.726](https://git.dawidpotocki.com/mirror/ryujinx/plain/Ryujinx.Graphics.Gpu/Image/AutoDeleteCache.cs?h=1.1.726)

**Cemu (MPL-2.0, ver Gaps)** — `src/Cafe/HW/Latte/Core/LatteTextureCache.cpp`
- GC por tiempo, no por presupuesto: cada fin de frame escanea 25 texturas round-robin, máx. 10 borrados/frame ("dont delete too many at once to avoid micro stutter"); texturas sólo-RAM se borran tras 120 s y 2000 frames sin uso; texturas cuyos datos guest se sobrescribieron se borran tras 100 ms; vistas sin uso >5 s/30 frames se liberan — [LatteTextureCache.cpp](https://github.com/cemu-project/Cemu/blob/main/src/Cafe/HW/Latte/Core/LatteTextureCache.cpp)

### Inferences
- Para Defeat-Hazard, el modelo más directo es el de **shadPS4** (misma situación: memoria unificada de consola, caché de imágenes con readback, umbrales a partir del budget real). Traducido a D3D12 con `QueryVideoMemoryInfo(LOCAL).Budget` ≈ 8,9 GB y thr = 8 GB: pressure = max(min(8,9−4,8; 8,9−1); 1,5) = 4,1 GB; critical = max(min(8,9−1,6; 8,9−0,5); 3) = 7,3 GB; trigger = (8,9−8)/2 = 0,45 GB (cálculo propio con las fórmulas del código). Es decir, shadPS4 empezaría a recolectar mucho antes de los 9,7 GB observados.
- Combinarlo con la idea de **DXVK**: contabilidad propia + margen (~1 % del heap, o más como yuzu) + que el propio emulador decida qué va a sysmem (p. ej. buffers de subida/readback, texturas frías) en vez de que WDDM degrade heaps enteros.
- La memoria guest de 13,5 GB no tiene por qué ser un buffer comprometido: el patrón de **Xenia** (buffer reservado + heaps de 4 MiB bajo demanda) sólo consume VRAM de lo que realmente toca la GPU.

### Gaps
- RPCS3: no se investigó en esta pasada (y su licencia es GPL-2.0-only, por lo que su código no sería reutilizable de todos modos).
- Ryujinx actual (fork Ryubing): no se pudo descargar el `AutoDeleteCache.cs` vigente ni confirmar si ya limita por bytes/VRAM.
- yuzu: no se pudo leer el commit del GC de 2024 directamente; las cifras (7/8, 10/20/40, 50/25/10) vienen de prensa y del resumen del buscador. Licencia: los archivos de yuzu usan SPDX GPL-2.0-or-later y el proyecto se declara GPLv3+ (no verificado en esta sesión); en ambos casos es compatible con GPL-3.
- Cemu: la licencia MPL-2.0 es compatible con GPL-3 salvo marca "Incompatible With Secondary Licenses"; no verificado en esta sesión.
- No hay cifras medidas de MB ahorrados para Xenia ni para shadPS4.

## 2. Microsoft D3D12 Residency Starter Library y D3D12MemoryAllocator: uso real del budget, MakeResident/Evict, SetVideoMemoryReservation

### Takeaway
Microsoft dice explícitamente que **no hay que depender del comportamiento del kernel por encima del budget** y que destruir heaps es más fiable que `Evict`. El reparto por defecto ya pone RT/DS/UAV en el bucket HIGH, así que subir unos pocos a MAXIMUM apenas cambia el orden relativo; eso encaja con que el experimento de Defeat-Hazard empeorara. Lo eficaz es mantener `Usage <= Budget` (D3D12MA `GetBudget` / `ALLOCATION_FLAG_WITHIN_BUDGET`) y fijar una reserva mínima.

### Cited Findings
- Si una aplicación no se mantiene dentro del budget, "the process will be intermittently frozen to allow other applications to run and/or the creation APIs will return failure"; el budget fluctúa; usar `QueryVideoMemoryInfo` y `RegisterVideoMemoryBudgetChangeNotificationEvent` — [MS Learn: Residency](https://learn.microsoft.com/en-us/windows/win32/direct3d12/residency)
- Reserva (`SetVideoMemoryReservation`): debe indicar la memoria imprescindible (ajustes "low" o menos); nunca da más budget, pero ayuda al kernel en situaciones de mucha presión — [MS Learn: Residency](https://learn.microsoft.com/en-us/windows/win32/direct3d12/residency)
- El kernel mueve heaps de VRAM a sysmem "only as an extreme last resort. Applications should not rely on the over-budget behavior of the kernel"; los heaps no pueden ser parcialmente residentes (sí los reserved resources); destruir heaps es más fiable que `Evict`; crear heaps es lento, conviene hacerlo en hilos de fondo — [MS Learn: Residency](https://learn.microsoft.com/en-us/windows/win32/direct3d12/residency)
- Prioridad por defecto: RT, DS y UAV van al bucket desde `D3D12_RESIDENCY_PRIORITY_HIGH`, con los 16 bits bajos = tamaño/10 MB (los grandes van primero); el resto es NORMAL. Se espera subir la prioridad de "a few exceptional heaps" o aplicar un esquema propio a casi todos los heaps — [MS Learn: Residency](https://learn.microsoft.com/en-us/windows/win32/direct3d12/residency)
- D3DX12Residency.h (MIT): LRU de `ManagedObject`, periodo de gracia de evicción de 1–60 s, `TrimToSyncPoint` desaloja objetos cuyo último uso ya completó en GPU hasta quedar bajo el budget (`GetCurrentBudget` LOCAL+NON_LOCAL); divide lotes de command lists que no caben en el budget; atiende `D3D12_TRIM_NOTIFICATION_FLAG_TRIM_TO_BUDGET`; usa `EnqueueMakeResident` si existe, o un hilo asíncrono — [d3dx12Residency.h](https://github.com/microsoft/DirectX-Graphics-Samples/blob/master/Libraries/D3DX12Residency/d3dx12Residency.h)
- D3D12MA (MIT, v3.x, © 2019-2026): sobrepasar el budget puede causar fallos, asignaciones lentas, demotion a sysmem "degrading the app performance" o device removal; recomendación: que `Budget::UsageBytes` no supere `BudgetBytes` (`Allocator::GetBudget`); `ALLOCATION_FLAG_WITHIN_BUDGET` hace fallar la asignación en vez de superar el budget — [D3D12MemAlloc.h](https://github.com/GPUOpen-LibrariesAndSDKs/D3D12MemoryAllocator/blob/master/include/D3D12MemAlloc.h)
- D3D12MA sobre prioridad: pool propio con `ResidencyPriority = D3D12_RESIDENCY_PRIORITY_HIGH` (no MAXIMUM) para RT/DS/UAV, y crearlos como committed para que cada uno tenga su heap implícito: "minimize the chance that an entire large heap is demoted to system memory" — [D3D12MemAlloc.h](https://github.com/GPUOpen-LibrariesAndSDKs/D3D12MemoryAllocator/blob/master/include/D3D12MemAlloc.h)
- D3D12MA usa automáticamente tight alignment cuando el driver lo soporta (flags `ALLOCATOR_FLAG_DONT_USE_TIGHT_ALIGNMENT` / `POOL_FLAG_DONT_USE_TIGHT_ALIGNMENT` para desactivarlo); se añadió en v3.1.0 con Agility SDK 1.618 — [D3D12MemAlloc.h](https://github.com/GPUOpen-LibrariesAndSDKs/D3D12MemoryAllocator/blob/master/include/D3D12MemAlloc.h); [GPUOpen D3D12MA](https://gpuopen.com/d3d12-memory-allocator/)

### Inferences
- El resultado del experimento (MAXIMUM en RTs/buffers empeoró la mediana) es coherente con la documentación: los RT ya estaban en HIGH+tamaño, y llevar muchos objetos a MAXIMUM obliga al SO a degradar en su lugar las texturas que se muestrean cada frame. Con 9,7 GB de uso frente a 8,9 GB de budget, **ninguna prioridad evita la demotion**; sólo bajar el uso por debajo del budget la evita.
- Si se usa placed resources en heaps grandes, la demotion se hace por heap entero: un heap de 256 MB con una textura caliente y muchas frías puede degradarse completo. Las asignaciones committed (o heaps pequeños) para lo caliente limitan el daño.
- Pasos baratos en Rust: llamar a `SetVideoMemoryReservation(LOCAL, ~uso mínimo)`, sondear `QueryVideoMemoryInfo` cada frame (o con el evento de cambio de budget) y lanzar el GC de la caché de texturas cuando `CurrentUsage > Budget − margen`. El crate `gpu-allocator` (Traverse Research, MIT/Apache-2.0) es una alternativa en Rust a D3D12MA (no verificado en esta sesión).

### Gaps
- No encontré informes públicos con cifras (MB/fps) de proyectos reales que adoptaran la Residency Starter Library.
- No se verificó qué valor concreto de reserva usan proyectos reales.

## 3. Trucos de compresión, aliasing y mips para ahorrar VRAM

### Takeaway
La mayor ganancia medida viene de **no descomprimir a RGBA8**: mantener BCn nativo (las texturas de Xbox Series ya son BCn) ahorra 4–8x frente a RGBA8, y yuzu midió reducciones de 4x (BC3) y 8x (BC1) al recomprimir. Después vienen la residencia sparse por bloques o mips (Xenia, el modo reserved de Defeat-Hazard) y el tight alignment para buffers pequeños (25–50 %).

### Cited Findings
- yuzu PR #10398, recompresión ASTC→RGBA8→BC1/BC3 en CPU: BC3 ≈ 4x menos VRAM en texturas ASTC (ligeramente más suave), BC1 ≈ 8x (pérdida notable). TotK: 10–12 GB sin comprimir frente a 6–8 GB con BC3 frente a 4 GB con BC1 — [yuzu may-2023](https://yuzu-mirror.github.io/entry/yuzu-progress-report-may-2023)
- Tight alignment (D3D12, `D3D12_RESOURCE_FLAG_USE_TIGHT_ALIGNMENT`): buffers placed alineados hasta 8 B (máx. 256 B), committed hasta 4 KiB; 25–50 % de ahorro incluso con tamaños de 64–128 KiB que no son múltiplos de 64 KiB; retail en Agility SDK 1.618 — [DirectX devblog 1.716 preview](https://devblogs.microsoft.com/directx/agility-sdk-1-716-0-preview-tight-alignment/); [Spec](https://microsoft.github.io/DirectX-Specs/d3d/D3D12TightPlacedResourceAlignment.html)
- Placed resources: 64 KB de alineación, 4 KB para texturas pequeñas ("small resource"), 4 MB para MSAA; los reserved resources permiten residencia parcial por mip y remapeo sin regenerar descriptores — [MS Learn: Residency](https://learn.microsoft.com/en-us/windows/win32/direct3d12/residency); [Sawicki: secrets of D3D12 resource alignment](https://asawicki.info/news_1726_secrets_of_direct3d_12_resource_alignment)
- La especificación de `VK_EXT_memory_budget` sugiere, si el uso supera el budget, liberar memoria, moverla a host o bajar niveles de mip — [Khronos VK_EXT_memory_budget](https://registry.khronos.org/vulkan/specs/1.3-extensions/man/html/VK_EXT_memory_budget.html)
- D3D12MA ofrece `ALLOCATION_FLAG_CAN_ALIAS` para aliasing de recursos transitorios en el mismo heap — [D3D12MemAlloc.h](https://github.com/GPUOpen-LibrariesAndSDKs/D3D12MemoryAllocator/blob/master/include/D3D12MemAlloc.h)

### Inferences
- Revisar en Defeat-Hazard: (1) que ninguna ruta del detiler convierta BCn a RGBA8 (con la opción GPU o CPU); (2) que no haya copias duplicadas (staging, imagen linealizada y textura final vivas a la vez); (3) que los buffers de subida sean un ring reutilizado y no allocations por textura. Cada uno puede costar cientos de MB.
- Bajo presión crítica, descartar el mip 0 de las texturas grandes muestreadas (las que el modo reserved ya separa por mip) reduce ~75 % de su tamaño. Es el "lower mip levels" de la especificación de Vulkan.
- Render targets transitorios con vida no solapada pueden compartir memoria con placed resources aliasados.

### Gaps
- No encontré cifras publicadas de ahorro por descartar mips en emuladores.
- No encontré proyectos open-source que transcodifiquen a BC7 en GPU dentro de un emulador con cifras medidas (yuzu sólo lo planeaba).

## 4. Resultados medidos disponibles (MB, fps)

### Takeaway
Hay pocas cifras duras públicas: DXVK 2.5 (hasta −1 GiB de pico en God of War), yuzu (BC3 4x, BC1 8x; 10–12 GB → 6–8 GB → 4 GB en TotK; dejar ≥2 GB libres eliminó las ralentizaciones por memoria compartida), tight alignment (25–50 % en buffers pequeños). Ninguna fuente da fps medidos de forma controlada para el GC.

### Cited Findings
- DXVK 2.5: hasta 1 GiB menos de pico en God of War por menos fragmentación — [DXVK v2.5](https://github.com/doitsujin/dxvk/releases/tag/v2.5)
- yuzu: VRAM de TotK 10–12 GB (RGBA8) frente a 6–8 GB (BC3) frente a 4 GB (BC1); ≥2 GB de VRAM siempre libres de forma deliberada para evitar desbordar a memoria compartida — [yuzu may-2023](https://yuzu-mirror.github.io/entry/yuzu-progress-report-may-2023)
- yuzu EA 4136: GC sólo al llegar a 7/8 de la VRAM; menos stutter con mods de alta resolución — [Wccftech](https://wccftech.com/yuzu-switch-better-vram-fixing-stuttering/amp/)
- Tight alignment: 25–50 % de ahorro en buffers de 64–128 KiB — [DirectX devblog](https://devblogs.microsoft.com/directx/agility-sdk-1-716-0-preview-tight-alignment/)

### Inferences
- La variación de 8 ms a 26–50 ms de Defeat-Hazard entre runs encaja con lo que describen yuzu y Microsoft para el uso por encima del budget (demotion o congelación intermitente). La métrica clave que hay que registrar es `CurrentUsage - Budget` por frame junto al tiempo de GPU.

### Gaps
- No hay datos de fps controlados (A/B) publicados para el GC de shadPS4/Xenia/Cemu.
