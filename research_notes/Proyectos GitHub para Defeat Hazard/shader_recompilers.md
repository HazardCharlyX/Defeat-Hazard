# Recompiladores de shaders AMD GCN/RDNA (GFX9/GFX10/GFX10.3) a formatos de PC (SPIR-V/DXIL/HLSL): qué puede aprender o tomar Defeat-Hazard

Notas de investigación del 2026-11-29. El objetivo es Defeat-Hazard (Rust, D3D12), que traduce binarios de shaders de Xbox Series (RDNA2, GFX10.3) a DXIL. No se ha descargado ni ejecutado ningún binario. No se ha usado material del GDK.

Leyenda: lo **verificado** viene de fuentes leídas en esta sesión. Lo marcado **(sin verificar en esta sesión)** viene de conocimiento previo y debe confirmarse antes de citarlo como hecho.

## 1. Proyectos candidatos: URL, licencia, compatibilidad con GPL-3.0 y actividad

### Takeaway
Los dos proyectos más avanzados y útiles son shadPS4 (GCN de PS4 a SPIR-V, **GPL-2.0-or-later**, por tanto compatible con GPL-3.0, muy activo en 2026) y AnyPS5 (RDNA2/PS5 a SPIR-V, **GPL-2.0-only**, por tanto NO compatible con GPL-3.0: solo se pueden tomar ideas, no código). No se ha encontrado ningún emulador público de Xbox One/Series con recompilador de shaders RDNA.

### Cited Findings
- **shadPS4** (https://github.com/shadps4-emu/shadPS4). Las cabeceras de los ficheros del recompilador dicen `SPDX-License-Identifier: GPL-2.0-or-later`. Ejemplos: `src/shader_recompiler/frontend/translate/scalar_alu.cpp` ([fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/frontend/translate/scalar_alu.cpp)) y `lower_wave64_pass.cpp`, que lleva "Copyright 2026", lo que indica desarrollo activo en 2026 ([fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/lower_wave64_pass.cpp)).
- Actividad de shadPS4: la versión v0.18.0 "UltraPersona" es de agosto de 2026 y hay una pre-release del 23 de agosto de 2026 ([releases](https://github.com/shadps4-emu/shadPS4/releases), según resultados de búsqueda).
- Estructura de shadPS4. El frontend está en `src/shader_recompiler/frontend/translate/`, con `data_share.cpp`, `export.cpp`, `scalar_alu.cpp`, `scalar_flow.cpp`, `scalar_memory.cpp`, `translate.cpp`, `vector_alu.cpp`, `vector_interpolation.cpp` y `vector_memory.cpp` ([fuente](https://github.com/shadps4-emu/shadPS4/tree/main/src/shader_recompiler/frontend/translate)). Los pases de IR están en `src/shader_recompiler/ir/passes/`: `resource_discover_pass.cpp`, `resource_patching_pass.cpp`, `flatten_extended_userdata_pass.cpp`, `srt.h`, `lower_wave64_pass.cpp`, `shared_memory_to_storage_pass.cpp`, `shared_memory_simplify_pass.cpp`, `shared_memory_barrier_pass.cpp`, `readlane_elimination_pass.cpp`, `inverse_ballot_elimination_pass.cpp`, `lower_buffer_format_to_raw.cpp`, `lower_fp64_to_fp32.cpp`, `ring_access_elimination.cpp`, `constant_propagation_pass.cpp`, `ssa_rewrite_pass.cpp` y otros ([fuente](https://github.com/shadps4-emu/shadPS4/tree/main/src/shader_recompiler/ir/passes)).
- **AnyPS5** (https://github.com/boykopovar/AnyPS5). El README dice que el proyecto está "licensed under the GNU General Public License version 2 only". Se presenta como una herramienta de "porting" de ejecutables de PS5 a Linux/Windows, con relinker y sin emulación ni proceso de runtime separado. Su recompilador produce SPIR-V. La página muestra unos 53.320 commits y "© 2026" ([fuente](https://github.com/boykopovar/AnyPS5)).
- AnyPS5 afirma haber alcanzado el 100% de decodificación de las 1.166 instrucciones RDNA1/RDNA2 que rastrea, el 18 de octubre de 2026. Su propia documentación aclara que una instrucción cuenta como implementada cuando el decodificador la reconoce y existe una traducción, lo cual no garantiza que la semántica sea correcta ([tech-insider](https://tech-insider.org/ca/anyps5-100-percent-gpu-shader-coverage-2026/), [TechPowerUp](https://www.techpowerup.com/353547/anyps5-achieves-full-ps5-gpu-shader-instruction-translation)).
- Pipeline de AnyPS5, según `core/shader/recompiler/Recompiler.cpp`: decodificador RDNA, luego CFG estructurado, luego IR, luego optimización (SSA, análisis de recursos y bindings), luego backend SPIR-V, con validación opcional mediante SPIRV-Tools ([ARCHITECTURE.md](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)).
- **KytyPS5 / Kyty**. El wiki de GameTechWiki lista KytyPS5 bajo GPLv2. La PS5 es RDNA2 y el renderer apunta a Vulkan 1.3 con traducción a SPIR-V. Hay forks como Prosperismo ([GameTechWiki PS5](https://emulation.gametechwiki.com/index.php/PS5_emulators), [KytyPS5 wiki](https://github.com/Jetsku/KytyPS5/wiki)).
- **fpPS4** es de código cerrado desde diciembre de 2024, según GameTechWiki ([fuente](https://emulation.gametechwiki.com/index.php/PS4)).
- **Mesa ACO** (`src/amd/compiler/`, con `aco_opcodes.py`, `aco_lower_to_hw_instr.cpp` y `README-ISA.md` con errata de RDNA) ([árbol](https://fuchsia.googlesource.com/third_party/mesa/+/main/src/amd/compiler/aco_lower_to_hw_instr.cpp)). Sirve como referencia de la semántica de la ISA, no como traductor.
- **Novedad relevante de 2026**: el GDK de Xbox de octubre de 2026 añade un compilador de shaders experimental basado en ACO de Mesa, con mejoras del 2% al 16% frente al compilador estándar de Xbox ([overclock3d](https://overclock3d.net/?p=316920), [xenospectrum](https://xenospectrum.com/en/xbox-aco-shader-compiler/), [TechSpot](https://techspot.com/news/114617-microsoft-experimenting-open-source-amd-code-give-xbox.html)).
- **Xenia** (Xbox 360, Xenos, no GCN). Su backend D3D12 está en `src/xenia/gpu/d3d12/`, con `pipeline_cache.cc/.h`, `d3d12_shader.cc/.h`, `d3d12_shared_memory.cc/.h`, `d3d12_texture_cache.cc/.h` y `deferred_command_list.cc/.h` ([fuente](https://github.com/xenia-project/xenia/tree/master/src/xenia/gpu/d3d12)). Proyectos relacionados: hedge-dev/XenosRecomp, que pasa shaders de Xbox 360 a HLSL ([fuente](https://github.com/hedge-dev/XenosRecomp)), y rexglue-sdk ([fuente](https://github.com/rexglue/rexglue-sdk)).
- No se encontró ningún emulador ni proyecto de investigación público de Xbox Series con recompilador RDNA. La búsqueda solo devolvió proyectos de PS5, herramientas de Xbox 360 y el tooling oficial de Microsoft ([búsqueda; ver resultados arriba](https://github.com/boykopovar/AnyPS5)).

### Inferences
- **Compatibilidad con GPL-3.0**:
  - shadPS4 (GPL-2.0-or-later): el código puede incorporarse a un proyecto GPL-3.0 relicenciándolo como GPL-3.0. Es el mejor candidato para tomar código o hacer un port directo de pases a Rust.
  - AnyPS5 (GPL-2.0-only): **incompatible** con GPL-3.0. No se puede copiar ni portar código literal. Solo sirve como referencia de diseño, con reimplementación limpia.
  - KytyPS5: "GPLv2" sin aclarar si es "only" u "or-later". Hay que comprobar las cabeceras SPDX antes de reutilizar nada.
  - Mesa ACO (MIT) y Xenia (BSD-3-Clause), ambas **sin verificar en esta sesión**: las dos son compatibles con GPL-3.0.
  - Ryujinx (MIT, **sin verificar en esta sesión**; el repo original se retiró en 2024 y sigue en forks como Ryubing): solo es útil para comparar arquitecturas (IR propio, caché de shaders en disco por título).
- Como el GDK de octubre de 2026 introduce un compilador basado en ACO, es probable que los títulos nuevos de Xbox Series lleven patrones de código típicos de ACO. Por ejemplo, ACO usa `s_pack_ll_b32_b16` para materializar constantes (ver sección 5). Leer cómo ACO genera código (`aco_lower_to_hw_instr.cpp`, `aco_instruction_selection*.cpp`) ayuda a anticipar los patrones que verá el traductor.
- AnyPS5 es lo más cercano al problema de Defeat-Hazard: misma generación (GFX10.3) y mismos retos (descriptores, LDS, NaN de f16). Hay que tratar sus afirmaciones con cautela: el número de commits es anómalo y la cobertura del 100% es de decodificación, no de corrección.

### Gaps
- No se verificaron las licencias exactas de Mesa ACO, Xenia, Ryujinx ni la variante GPLv2 de KytyPS5.
- No se midió la actividad de commits de Xenia, Kyty ni Mesa en 2026.
- No se encontró ningún proyecto abierto que genere **DXIL** (en vez de SPIR-V) a partir de ISA de AMD. El camino más cercano para D3D12 sería SPIR-V seguido de DXIL, o la arquitectura DXBC/DXIL directa de Xenia (que no es GCN).

## 2. Descriptores leídos como datos (V#/T#/S# en SGPRs o en memoria): "a constant buffer's descriptor read as data is not supported"

### Takeaway
shadPS4 resuelve el caso con tres piezas. Primero, rastrea hasta su origen cada dword de un descriptor (sharp): user data, `ReadConst` o `ReadConstBuffer`. Segundo, reconoce patrones de "parcheo" del descriptor (OR/AND con inmediatos y similares). Tercero, para descriptores cargados desde tablas en memoria (SRT, Shader Resource Table) genera en tiempo de traducción un **walker JIT x86-64 (Xbyak)** que copia las dwords necesarias a un "flatbuf" que se sube como user data extendida. AnyPS5 va más allá y convierte las tablas de descriptores con índice dinámico en "columnas" de tabla materializadas en cada invocación, sin que eso cambie la clave del SPIR-V.

### Cited Findings
- shadPS4, `resource_discover_pass.cpp`:
  - `IsSharpSource` solo admite `GetUserData`, `ReadConst` y `ReadConstBuffer` como origen de las dwords de un sharp. Cualquier otro productor dispara un `ASSERT`; no hay plan B.
  - Patrones de V# reconocidos:
    - `CheckInlineCbufPattern`: `s_getpc_b64` + `s_add_u32` (un buffer de constantes inline dentro del código), que se convierte en `OffsetByProgramBase`.
    - `CheckStridePatchPattern`: `s_or_b32` sobre la dword 1, que se convierte en `BitwiseOrDw1WithImm`.
    - `CheckClearStrideAndPatchRecordsPattern`.
  - Patrones de T#: `CheckCubeTo2DArrayPattern` y AND sobre la dword 1 para limpiar NUM_FORMAT.
  - Patrones de S#: `DisableAnisoIfSingleLod`, `ForceRepeatXyzClamp` y otros.
  - Si ningún patrón encaja, se conservan las dwords tal cual (`found = false`).
  - `MarkReadConstBufferSharpSources` marca los `ReadConstBuffer` para que el pase de aplanado los incluya (bindless).
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/resource_discover_pass.cpp)
- shadPS4, `flatten_extended_userdata_pass.cpp`:
  - Recoge los `ReadConst` y `ReadConstBuffer`. Las expresiones de offset deben estar en una lista blanca (`IsAllowedOffsetInstruction`: `IAdd32`, `IMul32`, `BitFieldUExtract`).
  - Deduplica con value numbering (`SrtGvnTable`) y construye un árbol de punteros (`pointer_uses`, `srt_roots` por SGPR base de user data).
  - `GenerateSrtProgram` emite código x86-64 en un `Xbyak::CodeGenerator g_srt_codegen(32_MB)`. `VisitPointer` copia dwords desde la SRT del juego (`rdi`) al buffer aplanado (`rsi`).
  - `SetFlatbufOffset` reescribe los offsets de las lecturas para que apunten al flatbuf, empezando en `NUM_USER_DATA_REGS`.
  - `SrtWalkerSignalHandler` captura los fallos de acceso: parchea el `mov` que falla por un `xor` (el valor queda a 0) y registra "Patched SRT walker at {}, fault address {}".
  - El resultado se guarda en `info.srt_info.walker_func` y `flattened_bufsize_dw`.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/flatten_extended_userdata_pass.cpp)
- shadPS4, `resource_patching_pass.cpp`:
  - `SharpLocationFromSource` toma la ubicación de `flatbuf_off_dw`. Si es 0, registra "Sharp source was not flatenned" y el sharp queda `Invalid`.
  - `Descriptors::Add` deduplica recursos (por `sharp_fetch`, `post_op` y `buffer_type`) y asigna índices de binding.
  - El handle de buffer se sustituye por el índice de binding. En las muestras de imagen se empaqueta `image_binding | sampler_binding << 16`.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/resource_patching_pass.cpp)
- shadPS4, backend SPIR-V: `EmitGetUserData` lee el registro de user data del flatbuf (`EmitFlatbufferLoad(ctx.ConstU32(reg))`) ([fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/backend/spirv/emit_spirv_context_get_set.cpp)). Es decir, las SGPR de user data no son constantes de raíz fijas: viven en un buffer que también puede contener datos leídos de la SRT.
- AnyPS5:
  - `core/shader/recompiler/Optimization/src/ResourceTracker.cpp` planifica como "columnas" de tabla los descriptores cargados en offsets de runtime. Los accesos que comparten heap y forma de registro comparten columna.
  - `ResourceMaterializer.cpp` hace una instantánea de cada columna desde la memoria del juego en cada invocación. La instantánea **no forma parte de la variante compilada**: cambiar la tabla no cambia el SPIR-V ni su clave de disco.
  - `ResolveImageTables` crea un map buffer con el layout de `ImageTableAbi.hpp`. Las entradas que no decodifican quedan "poisoned" y solo dan fallo si un lane las selecciona.
  - Los dispositivos sin descriptor indexing rechazan estos shaders.
  - [Fuente](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)

### Inferences
- El error de Defeat-Hazard "a constant buffer's descriptor read as data" encaja con el caso en que un V# se carga con `s_load_dwordx4`/`s_buffer_load` y luego se usa como dato, o se parchea con ALU escalar. La receta de shadPS4 se puede trasladar a D3D12:
  1. Rastrear cada dword del descriptor hasta una fuente (root constant, lectura de memoria con offset constante o lectura de un CB).
  2. Reconocer los parcheos típicos (OR/AND de dword 1/3, stride, num_records) como "post-ops" que se aplican en la CPU.
  3. Al registrar el draw, ejecutar un walker en la CPU (en Rust: un intérprete de árbol de lecturas o una función cerrada generada, sin JIT) que copie las dwords a un CB de "user data extendida" ligado como root CBV.
- En D3D12, la alternativa equivalente al modelo "columnas" de AnyPS5 es construir en la CPU, por draw, un rango de descriptores del heap bindless (SM 6.6 `ResourceDescriptorHeap[]`) a partir de los descriptores del juego decodificados, y pasar al shader un índice. Así la tabla del juego no forma parte de la clave del PSO, lo que también ayuda con las ~5000 pipelines.

### Gaps
- No se leyó el código que invoca el walker en runtime ni cómo sube shadPS4 el flatbuf (está fuera de los ficheros revisados, probablemente en `src/video_core/renderer_vulkan/`).
- No se verificó cómo maneja AnyPS5 los V# que se leen como datos y se combinan aritméticamente; ARCHITECTURE.md solo trata las tablas.

## 3. Direcciones arbitrarias y aritmética de punteros: "an address not from a root parameter" y "an address with two computed terms"

### Takeaway
shadPS4 tiene dos caminos para `s_load` desde direcciones arbitrarias. El camino estático usa el flatbuf (offset resuelto en la traducción). El camino dinámico ("DMA", opcional) usa **buffer device address con una tabla de páginas GPU (`bda_pagetable`) y un `fault_buffer`** donde el shader marca las páginas que no están en caché de GPU para que la CPU las suba después. Para el direccionamiento de buffers, calcula `index*stride + inst_offset + soffset + voffset` de forma general. AnyPS5 menciona también un fault buffer de BDA para accesos inválidos.

### Cited Findings
- shadPS4, `EmitReadConst`:
  - Si DMA está desactivado o el dispositivo no soporta BDA, hace `EmitFlatbufferLoad(flatbuf_off_dw)`.
  - Con DMA+BDA y `flatbuf_off_dw == 0` (offset no resoluble en la traducción), llama a `read_const_dynamic(addr, offset)`.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/backend/spirv/emit_spirv_context_get_set.cpp)
- shadPS4, `spirv_emit_context.cpp`:
  - `DefineReadConst(dynamic)` combina la base de 64 bits (lo|hi) más `offset << 2` y llama a `EmitDwordMemoryRead(addr, fallback)`. El fallback es 0 en el caso dinámico y una lectura del flatbuf en el estático.
  - `DefineGetBdaPointer()` (solo si `info.uses_dma`) hace lo siguiente:
    - Calcula el índice de página como `addr >> sparse_page_shift` y lee una entrada U64 de `bda_pagetable`.
    - Una entrada a 0 cuenta como fallo ("Check if page is GPU cached"). En ese caso pone a 1 el bit de esa página en `fault_buffer` ("First time acces, mark as fault") y devuelve un puntero nulo.
    - Si la entrada existe, devuelve `entrada + (addr & caching_pagemask)`.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/backend/spirv/spirv_emit_context.cpp)
- shadPS4, `CalculateBufferAddress`:
  - Camino rápido `index*(stride>>shift) + (offset>>shift)`.
  - Camino general: `index = (idxen ? vgpr_index : 0) + (add_tid ? thread_id[5:0] : 0)` y `offset = inst_offset + soffset (+ voffset)`. Con swizzle usa `IDiv/IMod`.
  - El caso `add_tid` fuera de compute da assert.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/resource_patching_pass.cpp)
- Las notas de una release de shadPS4 incluyen "allow vector and scalar offset in buffer address arg to LoadBuffer/StoreBuffer" ([releases](https://github.com/shadps4-emu/shadps4/releases), según resultados de búsqueda).
- Según un post de desarrollo de shadPS4, pasar a buffer device address es posible pero "would probably result in performance degradation on NVIDIA hardware", por los puntos de binding fijos de UBO/SSBO ([shadps4.net](https://shadps4.net/index.php/category/developing)).
- AnyPS5 menciona descriptores "pointer-based or GPU-only", que obligan a leer la tabla entera, y un fault buffer de BDA para accesos inválidos ([ARCHITECTURE.md](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)).

### Inferences
- D3D12/DXIL no tiene BDA ni punteros físicos. El equivalente práctico al esquema de shadPS4 es:
  - Un `RWByteAddressBuffer`/`ByteAddressBuffer` grande (o varios) que represente un "espejo" de la memoria del juego.
  - Una tabla de páginas en un SRV estructurado que traduzca la página del juego al offset dentro de ese buffer.
  - Un UAV de bits de fallo que la CPU lea en el frame siguiente para subir esas páginas.
  - Con eso, "dirección no procedente de root parameter" y "dirección con dos términos computados" dejan de ser errores fatales: cualquier dirección de 64 bits se resuelve en runtime con un `Load` indirecto.
- Coste: menos rendimiento que los CBV/SRV dedicados. Conviene mantenerlo como camino de respaldo, activado con un switch, igual que el `IsDirectMemoryAccessEnabled()` de shadPS4. Encaja con la regla de "cada cambio detrás de un switch".
- Para "dos términos computados", el camino general de `CalculateBufferAddress` (sumar `voffset + soffset + inst_offset` y el índice por el stride) muestra que basta con aceptar el resultado como un offset dinámico en bytes dentro del mismo buffer, siempre que la base (el V#) sea rastreable.

### Gaps
- No se vio el cuerpo de `EmitDwordMemoryRead`, ni cómo se rellenan desde la CPU `bda_pagetable` y la lectura del `fault_buffer` (están en `video_core`).
- No se encontró el PR exacto que introdujo DMA/BDA en shadPS4.
- No se revisó cómo traduce shadPS4 las instrucciones `global_*`/`flat_*` (en GCN de PS4 son poco frecuentes; en RDNA2 son más comunes).

## 4. LDS y diferencia de tamaño de wave (wave32 frente a wave64; NVIDIA tiene 32 lanes)

### Takeaway
shadPS4 tiene un pase concreto, `lower_wave64_pass.cpp` (2026), que emula la semántica wave64 de ballot/readlane/mbcnt/WaveId sobre subgrupos de 32 usando LDS y barreras. Solo se aplica en flujo de control uniforme. Además, `shared_memory_to_storage_pass.cpp` mueve el LDS a un storage buffer indexado por workgroup cuando el host no tiene memoria compartida suficiente o no admite aliasing de tipos. AnyPS5 hace lo mismo con el LDS grande.

### Cited Findings
- shadPS4, `LowerWave64BallotPass`:
  - Solo se aplica en compute, cuando el tamaño de subgrupo del host no es 64 y el workgroup tiene más de 32 hilos.
  - Cada subgrupo escribe su resultado parcial en un slot de scratch en LDS (`subgroup_id`), luego hay una barrera, luego una relectura combinada y otra barrera.
  - Operaciones que reescribe:
    - Ballot desempaquetado en dos mitades de 32 bits.
    - `ReadLane` con lane constante (`lane >> 5` elige la mitad y `lane & 31` el lane dentro de ella).
    - `MaskedBitCount32` (prefijo tipo mbcnt).
    - `WaveId`, que se escala por `64/subgroup_size`.
  - `FindUniformBlocks` excluye los bloques bajo `if` divergentes y los bucles. `IsDivergentCondition` considera divergente lo que depende de `LaneId`/`LocalInvocationId`. En los bloques no uniformes registra "{} instruction in non uniform control flow".
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/lower_wave64_pass.cpp)
- shadPS4, `shared_memory_to_storage_pass.cpp`:
  - Solo se aplica en compute.
  - Se activa si el tamaño pedido supera `profile.max_shared_memory_size`, o si no hay workgroup explicit memory layout y se usan varios tipos (16, 32 o 64 bits).
  - Añade un `BufferResource` de tipo `SharedMemory` y reescribe loads, stores y atomics de LDS a operaciones de buffer, con `address = lds_addr + WorkgroupIndex * shared_memory_size`.
  - [Fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/ir/passes/shared_memory_to_storage_pass.cpp)
- shadPS4, `DefineSharedMemory()`: declara un array `Workgroup` por tipo (u8, u16, u32, f32, u64, f64), con aliasing (`Block` + `Aliased`) si hace falta, y comprueba `offset <= profile.max_shared_memory_size` ([fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/backend/spirv/spirv_emit_context.cpp)).
- AnyPS5: si el LDS más su dword de lock supera `maxComputeSharedMemorySize`, el LDS se direcciona mediante un storage buffer (set 1) indexado por workgroup ID. Su documentación no menciona el tamaño de wave ([ARCHITECTURE.md](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)).

### Inferences
- En D3D12, `[WaveSize(32)]`/`[WaveSize(64)]` (SM 6.6) solo funciona si el hardware admite ese tamaño. En NVIDIA es siempre 32. Para shaders del juego compilados en wave64 que dependen de `s_bcnt1`/`v_mbcnt_hi`/`v_readlane` con lanes de 32 a 63, o de máscaras EXEC de 64 bits, hay que portar la técnica de shadPS4: un scratch de `groupshared` de `numthreads/32` dwords, `GroupMemoryBarrierWithGroupSync` y combinar las dos mitades. En AMD (wave64 nativo) se puede usar `[WaveSize(64)]` y evitar el coste.
- La limitación de "solo flujo de control uniforme" es importante: las barreras dentro de flujo divergente son un comportamiento indefinido en DXIL igual que en SPIR-V. Se recomienda registrar los casos no soportados en vez de generar código incorrecto.
- El límite de `groupshared` en D3D12 es de 32 KB (**sin verificar en esta sesión**), mientras que el LDS de RDNA2 por workgroup llega a 64 KB. El fallback de LDS a UAV indexado por `SV_GroupID` aplanado de shadPS4/AnyPS5 se traslada directamente a D3D12.

### Gaps
- No se encontró cómo maneja shadPS4 los gráficos (VS/PS) en wave64 frente a wave32. El pase solo cubre compute.
- No se verificó el límite exacto de `groupshared` en D3D12 ni el soporte de `WaveSize` por fabricante.

## 5. `s_pack_*` y operaciones de 16 bits

### Takeaway
shadPS4 **no implementa** `s_pack_*`, porque son de GFX9+ y PS4 es GFX7/8. Su `scalar_alu.cpp` no tiene ningún caso `_B16`. AnyPS5 dice cubrir todo RDNA2 (incluidos los `v_pk_*_f16`) y documenta pruebas al arrancar para reproducir los NaN de f16 de RDNA. Mesa ACO usa `s_pack_ll_b32_b16` de forma rutinaria para materializar constantes de 32 bits, así que es de esperar que aparezca con frecuencia en shaders compilados con ACO (como el nuevo compilador del GDK).

### Cited Findings
- shadPS4 `scalar_alu.cpp` no tiene casos para `S_PACK_LL/LH/HH_B32_B16` ni para opcodes SOP2/SOP1 de 16 bits. Caerían en `LogMissingOpcode` ([fuente](https://raw.githubusercontent.com/shadps4-emu/shadPS4/main/src/shader_recompiler/frontend/translate/scalar_alu.cpp)).
- Mesa ACO, `aco_lower_to_hw_instr.cpp`: en GFX9+ usa `s_pack_ll_b32_b16` para copiar constantes de 32 bits cuando las dos mitades de 16 bits se pueden codificar sin literal (`Operand op_lo = Operand::c32(int32_t(int16_t(imm)))`). Si no, usa `s_mov_b32`. Lo introdujo el commit de Georg Lehmann "aco: use s_pack_ll_b32_b16 for constant copies" (enero/febrero de 2023) ([fuente](https://fuchsia.googlesource.com/third_party/mesa/+/main/src/amd/compiler/aco_lower_to_hw_instr.cpp)).
- AnyPS5:
  - Las conversiones f16 nativas reconstruyen los NaN de RDNA, porque Vulkan deja el payload de NaN al driver. Hay sondas al arrancar (`float16WidenNans`, `float16NarrowNans`).
  - Con `IEEE_MODE` desactivado, una sonda comprueba si los `v_pk_*_f16` y las fma escalares devuelven el mismo NaN que RDNA (`float16HostNans`).
  - Hay sondas de flush de denormales en f32 y en `v_log/v_sqrt/v_rcp/v_rsq/v_exp`.
  - Los bits de redondeo de MODE se respetan. Las lecturas y escrituras de otros campos de MODE lanzan excepción.
  - [ARCHITECTURE.md](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)

### Inferences
- Semántica de la ISA RDNA2 para el traductor (**sin verificar en esta sesión** contra el PDF de AMD; la usada por ACO es coherente con LL):
  - `s_pack_ll_b32_b16`: `D = (S0 & 0xFFFF) | (S1 << 16)`
  - `s_pack_lh_b32_b16`: `D = (S0 & 0xFFFF) | (S1 & 0xFFFF0000)`
  - `s_pack_hh_b32_b16`: `D = (S0 >> 16) | (S1 & 0xFFFF0000)`
  - En DXIL es aritmética entera de 32 bits pura (`and/or/shl/lshr`). No necesita tipos de 16 bits nativos ni depende del tamaño de wave.
  - Cuando S0 y S1 son inmediatos, conviene plegarlos a constante en la traducción: el uso de ACO es casi siempre de este tipo.
- Para `v_pk_*` y f16 en DXIL: o se usan tipos `half`/`min16float` nativos (SM 6.2 con `-enable-16bit-types`), o se emulan sobre f32 con `f32tof16`/`f16tof32`. Para que los NaN sean exactos, la idea de las sondas de AnyPS5 (solo como diseño, por la licencia) es aplicable.

### Gaps
- No se leyó `aco_opcodes.py` ni el PDF de la ISA de RDNA2 para confirmar `LH/HH` y si existe `s_pack_hl` en GFX10.3 (se cree que es de GFX11).
- No se pudo ver el código de AnyPS5 que traduce `s_pack_*`.

## 6. Caché de shaders y tiempo de compilación de pipelines (~5000 pipelines por sesión)

### Takeaway
Los proyectos maduros separan dos niveles de caché. El primero es una caché de traducción (ISA del juego a IR/SPIR-V), con clave que **excluye** los datos que cambian por draw (tablas de descriptores). El segundo es una caché o journal de pipelines del driver que se recompila al arrancar. AnyPS5 combina las variantes en disco, packs precompilados de solo lectura y un `pipelines.journal` que repite la creación de pipelines al crear el dispositivo. shadPS4 añadió una caché de pipelines a finales de 2025.

### Cited Findings
- AnyPS5:
  - `ShaderRecompiler::Recompile` guarda las variantes en memoria y `ShaderDiskCache` las guarda en disco. Rechaza las entradas con otro `FormatVersion` o con otra versión del código del compilador.
  - Antes de la caché escribible consulta packs precompilados de solo lectura (`shader_cache/prebuilt`), validados al mapearlos.
  - `pipelines.journal` registra las pipelines Vulkan construidas y las reproduce al crear el dispositivo. Se descarta si cambia la GPU o el driver. Se controla con `APS5_NO_PIPELINE_JOURNAL` y `APS5_PIPELINE_JOURNAL_MAX_MIB`.
  - La instantánea de las tablas de descriptores no forma parte de la variante, así que no cambia la clave de disco.
  - [ARCHITECTURE.md](https://github.com/boykopovar/AnyPS5/blob/main/docs/dev/ARCHITECTURE.md)
- shadPS4: la v0.13.0 incluye "video_core: Initial implementation of pipeline cache" ([newreleases](https://newreleases.io/project/github/shadps4-emu/shadPS4/release/v.0.13.0)). La v0.17.0 corrige la invalidación de la caché de shaders causada por el padding de structs en `memcmp` ([releases](https://github.com/shadps4-emu/shadPS4/releases), según búsqueda).
- Xenia D3D12 tiene `src/xenia/gpu/d3d12/pipeline_cache.cc/.h` ([fuente](https://github.com/xenia-project/xenia/tree/master/src/xenia/gpu/d3d12)).
- Microsoft amplió en mayo de 2026 la preview pública de "Advanced Shader Delivery" con AMD (distribución precompilada de shaders) ([DirectX devblog](https://devblogs.microsoft.com/directx/advanced-shader-delivery-expands-public-preview-with-amd/)).

### Inferences
- Para Defeat-Hazard (D3D12) hay varias acciones posibles:
  1. Separar la clave de traducción DXIL (hash de la ISA más el estado que de verdad cambia el código) del estado por draw. La lección de AnyPS5 y shadPS4 es mover los descriptores, el stride y el formato a datos de runtime (flatbuf/CB) en lugar de especializar el shader por ellos. Esto reduce las variantes.
  2. Guardar en disco el DXIL traducido, con versión del traductor en la clave (como `FormatVersion` de AnyPS5).
  3. Usar `ID3D12PipelineLibrary` (o la caché de PSO del driver) y un journal de descripciones de PSO que se recompile en hilos de fondo al arrancar, como el `pipelines.journal` de AnyPS5. Descartarlo al cambiar el adaptador o el driver.
  4. Cuidar el padding en las claves hash (el bug de `memcmp` de shadPS4 v0.17.0): con `#[repr(C)]` y bytes de relleno, hashear campo a campo o usar `bytemuck::Pod` sin padding.
- La compilación de PSO en D3D12 es asíncrona por hilo, así que se pueden crear las pipelines en paralelo en un pool de trabajo y usar un PSO de reserva mientras tanto. Es una técnica estándar (**sin verificar en esta sesión** para un emulador concreto).

### Gaps
- No se leyó el código de la caché de pipelines de shadPS4 (`src/video_core/renderer_vulkan/vk_pipeline_cache.cpp` es el nombre esperado, **sin verificar**) ni el `pipeline_cache.cc` de Xenia (que es conocido por su caché de pipelines en disco y su compilación en hilos de fondo, **sin verificar en esta sesión**).
- No hay datos de cuántas pipelines por sesión ven shadPS4 o AnyPS5, así que no se pueden comparar con las ~5000 de Defeat-Hazard.
