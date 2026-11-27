# Defeat-Hazard

**Defeat-Hazard** es un runtime de compatibilidad nativo para Windows x64 y motor de traducción gráfica Direct3D 12 escrito en Rust, diseñado desde sus cimientos para ejecutar binarios de Xbox Series directamente sobre hardware de PC con arquitecturas **NVIDIA GeForce (Ampere, Ada Lovelace y Blackwell)**.

En lugar de emular una CPU o copiar memoria compartida cuadro a cuadro, Defeat-Hazard mapea el ejecutable x86-64 nativo en el espacio de direcciones del proceso anfitrión, resuelve las APIs del sistema operativo mediante una capa HLE de baja latencia, parchea en memoria los puntos críticos del renderizador para operar sin copias intermedias (*Zero-Copy Porting*) y compila de forma anticipada (*Ahead-of-Time*) el código máquina RDNA2 hacia **DXIL Shader Model 6.6+** nativo para **Wave32**.

> **Política estricta de activos:** Este repositorio contiene exclusivamente código fuente original y herramientas de ingeniería propias. No incluye ni admite ejecutables, bibliotecas, shaders, volcados ni activos pertenecientes a terceros (`cargo run -p xtask -- policy`). Se requiere una copia legítima propia del título ubicada fuera del árbol del repositorio.

---

## 1. Rendimiento Actual, Benchmarks y Telemetría

### Equipo de Referencia

| Componente | Especificación |
|---|---|
| **GPU** | **NVIDIA GeForce RTX 3080 (10 GB GDDR6X)** — Arquitectura Ampere GA102, Warp Size = 32, Resource Binding Tier 3 |
| **CPU** | **Intel Core i7-12700F** — 12 núcleos / 20 hilos lógicos (8 P-cores + 4 E-cores, AVX2) |
| **RAM / SO** | **32 GB RAM** — Windows 11 x64 |

### Métricas Reales en Ejecución (`target\release\defeat.exe`, 1080p, Ray Tracing Off)

| Escenario / Métrica | Resultado Medido en RTX 3080 (10 GB) + i7-12700F |
|---|---|
| **Menús, pantallas de carga y secuencias de vídeo** | **60 FPS constantes (`16,67 ms/frame`)** con cadencia desbloqueada (`VICTORY_FRAME_INTERVAL_MS=16.667`) |
| **Interiores complejos y escenas acotadas** | **14 – 25 FPS** estables con iluminación indirecta por sondas en espacio de pantalla (`VICTORY_AMBIENT=0.75`) |
| **Mundo abierto, vegetación densa y navegación en agua** | **9 – 16+ FPS** sostenidos sin *stutter* de compilación tras sellado AOT de PSOs |
| **Cobertura del traductor AOT DXIL SM 6.6 (Wave32)** | **99,2 %** (`25.787` shaders traducidos en caché; los restantes son *geometry shaders* sin uso en runtime) |
| **Tuberías D3D12 precalentadas (`host-pipelines.bin`)** | **5.707 PSOs** (*early + slow + compute*) sellados en disco (~1,11 GB) y cargados por `mmap` en **< 0,1 ms/PSO** (`0` draws descartados) |
| **Ahorro de ancho de banda en *Constant Buffers*** | **6.500 – 12.500 CBVs/frame (`2,5 – 4,3 MiB/frame`)** leídos *in-place* cero-copia + heap de constantes de `174 MiB` directo en GPU |
| **Uso activo de VRAM en tarjeta de 10 GB** | **7,4 – 8,6 GB GDDR6X** (presupuesto Pareto acotado bajo el umbral de paginación WDDM) |
| **Memoria privada / Commit del sistema** | **~26 – 30 GB** (estable en sistemas de 32 GB de RAM gracias a la admisión adaptativa `VICTORY_RESIDENCY=1`) |

### Escalado Multihilo en CPUs Híbridas (`P-cores` / `E-cores`)

En arquitecturas híbridas de 16 a 24+ hilos lógicos, el cuello de botella principal reside en traducir entre `35.000` y `65.000` llamadas D3D12.X por frame y reconciliar escrituras GPU->CPU sin bloquear el hilo de envío. Defeat-Hazard particiona automáticamente el trabajo según la topología del procesador:

- **Afinidad de núcleos rápidos (`VICTORY_FAST_CORES=2`, `VICTORY_CACHE_CORES=1`):** Los hilos críticos de latencia (`defeat-submit`, `defeat-late-wait`, `defeat-relay` y `defeat-heap-sync`) quedan anclados a los núcleos de alto rendimiento (*P-cores*).
- **Traducción paralela de listas (`VICTORY_THIN=1`, `VICTORY_THIN_THREADS=12`):** Las listas de comandos del título se graban en búferes ligeros sin contención y se traducen simultáneamente sobre 12 trabajadores en un procesador de 20 hilos (`16` en CPUs de 24+ hilos).
- **Aterrizaje y protección de páginas en paralelo (`VICTORY_UNDER_THREADS=8`, `VICTORY_LAND_THREADS=6`):** La fusión por bloques de 64 KiB de resultados escritos por *Compute Shaders* y el refresco bajo páginas de guarda se reparten en *pools* dedicados, recortando el tiempo de `copying back` en escenas de agua y física.
- **Cola de copia asíncrona (`VICTORY_RELAY=2`, `VICTORY_RELAY_COPY=1`):** Un hilo independiente extrae los resultados de GPU por el motor DMA de copia mientras `defeat-submit` (`VICTORY_ASYNC_SUBMIT`) alimenta sin pausas la cola gráfica principal.

---

## 2. Modos de Ejecución y Máximo Rendimiento

El lanzador [`Defeat-RTX3080.cmd`](Defeat-RTX3080.cmd) automatiza la compilación incremental (~50 ms si no hay cambios), la configuración del driver NVIDIA (`DXCache` ampliado a 10 GiB sin purga automática) y el perfil óptimo de memoria e hilos.

### Comando de Máximo Rendimiento Puro (Recomendado para Jugar)

Una vez completado el primer precalentado de shaders y PSOs, ejecuta:

```powershell
.\Defeat-RTX3080.cmd -Build release -NoWarm -NoLog VICTORY_D3D12_DRED=0
```

Por qué este comando ofrece el **techo máximo de FPS y menor latencia por frame**:
1. **`-Build release`**: Ejecuta `target\release\defeat.exe` compilado con optimización global **`opt-level = 3`**, **`lto = "thin"`** y **`codegen-units = 1`**, eliminando por completo la instrumentación `diagnostics` (`copystat`, contadores atómicos de tráfico por cada draw y trazas de tiempo).
2. **`-NoWarm`**: Omite el reescaneo previo de archivos en disco y arranca el motor de inmediato leyendo directamente `host-pipelines.bin` mapeado en memoria.
3. **`-NoLog`**: Suprime la tubería de redirección de texto en vivo de PowerShell (`StreamWriter`), evitando bloqueos de E/S en consola.
4. **`VICTORY_D3D12_DRED=0`**: Desactiva los *breadcrumbs* de rastreo *Device Removed Extended Data* en las listas de comandos Direct3D 12 del controlador NVIDIA.

### Tabla Comparativa de Perfiles de Lanzamiento

| Objetivo | Comando | Cuándo utilizarlo |
|---|---|---|
| **Máximo Rendimiento (1080p)** | `.\Defeat-RTX3080.cmd -Build release -NoWarm -NoLog VICTORY_D3D12_DRED=0` | Juego diario a máxima velocidad y menor consumo de CPU/VRAM (~7,8 GB VRAM). |
| **Primer Arranque / Tras Actualizar Driver** | `.\Defeat-RTX3080.cmd` | Compila, traduce los ~25.800 shaders DXIL Wave32, sella los PSOs en `host-pipelines.bin` e inicia. |
| **Release con Registro de Log** | `.\Defeat-RTX3080.cmd -Build release -NoWarm` | Medir FPS reales manteniendo el registro en `%LOCALAPPDATA%\defeat\last-run.log`. |
| **Alta Nitidez 1440p** | `.\Defeat-RTX3080.cmd -Build release -Res 2560x1440 -NoWarm -NoLog VICTORY_D3D12_DRED=0` | Mayor resolución interna y de ventana (parchea `VICTORY_OUTPUT=2560x1440` automáticamente). |
| **1080p Escala Nativa 1:1 (Series X)** | `.\Defeat-RTX3080.cmd -Build release -Console series-x -Res 1920x1080 -RenderScale 1.0 -NoWarm` | Desactiva el reescalado interno 2/3 en el perfil Series X para nitidez 1:1 en 1080p. |
| **Precalentado Extendido en Frío** | `.\Defeat-RTX3080.cmd -OnlyWarm -WarmExtra 3000` | Precompila en segundo plano +3.000 PSOs adicionales del mundo abierto y cierra al terminar. |
| **Iluminación Global por Ray Tracing** | `.\Defeat-RTX3080.cmd -Build release -RayTracing -NoWarm` | Activa el constructor y trazador BVH en GPU (`VICTORY_BVH_BUILDER=1`; ~30–35 % más carga GPU). |
| **Diagnóstico y Auditoría de VRAM** | `.\Defeat-RTX3080.cmd -Build diag -Accounting` | Activa contabilidad detallada de texturas/buffers (`VICTORY_CARD_ACCOUNTING=1`) y DRED ligero. |
| **Modo Seguro de Depuración** | `.\Defeat-RTX3080.cmd -Build diag -Safe` | Desactiva los caminos experimentales rápidos para aislar regresiones. |

---

## 3. Arquitectura del Motor y *Zero-Copy Porting*

El workspace está compuesto por nueve crates especializados y un único binario frontal (`defeat.exe`):

| Componente | Crate (`crates/*` / `apps/*`) | Responsabilidad Técnica |
|---|---|---|
| **CLI & Orquestador** | `defeat` (`apps/defeat`) | Ejecución (`run`), compilación AOT de shaders (`shaders`), precalentado multiproceso de PSOs (`warm`), inspección PE (`inspect`, `census`) y reproducción determinista de frames (`replay`). |
| **Cargador PE64 & Parches** | `defeat-pe`, `defeat-loader` | Mapeo de secciones ejecutables, relocalización TLS, resolución de importaciones, manejador vectorial de excepciones (VEH) y parches verificados byte a byte sobre constantes, descriptores, resolución y relojes. |
| **Subsistema OS / HLE** | `defeat-hle` | Memoria virtual unificada (`xmem` con páginas de guarda de 4 KiB / bloques de 64 KiB), `DirectStorage` multihilo, `GameInput` (pad XInput + teclado/ratón con acelerador/freno en `Espacio`/`Shift Izq.`) y audio `XMA2`. |
| **Compilador DXIL SM 6.6+** | `defeat-shader`, `defeat-pipeline` | Decodificador RDNA2, levantamiento a IR en forma SSA, estructuración sin máscara `EXEC` y emisión directa de bitcode LLVM/DXIL validado para Vertex, Pixel, Compute y **Mesh Shaders**. |
| **Backend Direct3D 12** | `defeat-gpu` | Traducción `D3D12.X` sobre `ID3D12Device8+`, heap global *bindless* de `1.000.000` de vistas, residencia Pareto de VRAM, listas ligeras multihilo, `ExecuteIndirect` en ventana y envío asíncrono. |
| **Formatos & Core** | `defeat-formats`, `defeat-core`, `defeat-game` | Decodificación `BCPack` y bloques `BCn`, destiling de superficies Xbox Series (`xg`), configuración (`defeat.toml`) y guardas de aislamiento del repositorio. |

### Cinco Puertos Directos del Renderizador

| Variable | Efecto Directo en Frametime y Ancho de Banda |
|---|---|
| `VICTORY_PORT_CONSTANTS=1` | Mapea el heap circular de constantes de 174 MiB directamente en memoria visible por la GPU sin subidas ni rellenos de CPU. |
| `VICTORY_PORT_DESCRIPTORS=1` | Parchea las 6 rutinas de escritura de descriptores del binario para notificar únicamente los slots tocados, eliminando el escaneo de ~600.000 slots/frame. |
| `VICTORY_PORT_CBV=1` | Rebaja las lecturas de *Constant Buffers* en tablas a cargas por dirección virtual cruda (`ByteAddressBuffer`) sobre el heap de 1M de vistas en NVIDIA (~4,7 ms menos de CPU/frame). |
| `VICTORY_PORT_GUARD=1` | Sustituye el candado global de páginas de guarda por reclamaciones atómicas por bloque de 64 KiB, reduciendo las esperas de hilos del juego de ~29 ms a <2 ms/frame. |
| `VICTORY_PORT_JOURNAL=1` | Fragmenta el diario de páginas modificadas en 64 particiones con cerrojos independientes libres de bloqueo durante el *submit*. |

---

## 4. Ingeniería Específica para GPU NVIDIA (Wave32, SM 6.6+ y 10 GB VRAM)

1. **Traducción Nativa a Warps de 32 Hilos (`WaveGetLaneCount() == 32`):**
   - Los shaders de consola operan sobre frentes de onda de 64 carriles (`Wave64`). El compilador de Defeat-Hazard rebaja máscaras de 64 bits, *ballots*, reducciones en árbol y lazos *waterfall* (`v_readfirstlane_b32`) a operaciones exactas sobre *warps* de 32 hilos sin depender de atributos `WaveSize(64)` incompatibles.
   - Los shaders volumétricos de agua con intercambio cruzado en LDS se resuelven mediante síntesis de barreras y ensanchamiento selectivo (`VICTORY_WAVE_WIDE_ONLY`), eliminando errores `E_INVALIDARG` (`0x80070057`) en el driver de NVIDIA.
2. **Heap Bindless Completo de 1.000.000 de Descriptores:**
   - Explota el tope de Resource Binding Tier 3 en GeForce RTX (`views = 1000000`, `raw_twins = false`), indexando SRVs, UAVs y CBVs directamente en el mismo heap con recorte seguro al *null slot* final.
3. **Mesh Shaders y Compactación `ExecuteIndirect`:**
   - Ejecución directa de *Mesh Shaders* con recorte de *meshlets* en GPU y agrupación de comandos indirectos en ventana (`VICTORY_INDIRECT_WINDOW=1`, `VICTORY_INDIRECT_BATCH=2`).
4. **Presupuesto Pareto de VRAM para 10 GB GDDR6X:**
   - Promueve selectivamente buffers calientes a partir de 64 KiB (`VICTORY_CARD_BUFFERS_MIN_KB=64`) en GDDR6X hasta un límite estricto de `1.408 MiB` (`VICTORY_CARD_BUFFERS_MB=1408`).
   - Conserva texturas de hasta `2048 px` mientras el uso de VRAM permanece por debajo del 82 % del presupuesto DXGI, reduciendo mips de forma progresiva solo ante picos de presión para impedir tirones por paginación PCIe.
5. **Iluminación Indirecta Estimada y Resolución Interna Controlada:**
   - Sin trazado de rayos activo, `VICTORY_AMBIENT=0.75`, `VICTORY_AMBIENT_SETTLE=250,3` y `VICTORY_AMBIENT_AIR=1.5` reconstruyen iluminación difusa direccional a partir de la radiancia en pantalla del frame previo sin oscurecer interiores ni velar el aire.
   - `VICTORY_OUTPUT`, `VICTORY_RENDER_SCALE` y el puente opcional `VICTORY_FSR_4K` (`VICTORY_FIDELITYFX_DIR`) permiten controlar con exactitud la resolución interna de renderizado.

---

## 5. Instalación y Compilación Desde Cero

### Requisitos

- **SO:** Windows 10 (21H2+) o Windows 11 x64.
- **GPU:** NVIDIA GeForce RTX serie 20 / 30 / 40 / 50 con Direct3D 12 Ultimate (Shader Model 6.6+ y Mesh Shaders).
- **CPU y Memoria:** Procesador x86-64 con `AVX2` y **32 GB de RAM** (con archivo de paginación gestionado por el sistema).
- **Herramientas:** Rust (fijado por [`rust-toolchain.toml`](rust-toolchain.toml)) y *Visual Studio C++ Build Tools*.

### Puesta en Marcha

```powershell
git clone https://github.com/HazardCharlyX/Defeat-Hazard.git
cd Defeat-Hazard
copy defeat.example.toml defeat.toml
```

Configura la ruta externa de tu copia del título en `defeat.toml` (archivo ignorado por Git):

```toml
[paths]
game_dir = 'D:\Games\MyTitleDump'
```

### Compilación Manual con Cargo (`defeat.exe`)

```powershell
# Compilar binario de máximo rendimiento (LTO thin, sin diagnósticos)
cargo build --locked --release --bin defeat

# Compilar binario con telemetría y diagnósticos D3D12
cargo build --locked --profile diag --features diagnostics --bin defeat

# Comprobar configuración resuelta y aislamiento de rutas
.\target\release\defeat.exe config

# Precompilar shaders DXIL Wave32 y sellar PSOs manualmente
.\target\release\defeat.exe shaders
.\target\release\defeat.exe warm --used

# Seleccionar explícitamente adaptador en equipos con gráficos híbridos
$env:VICTORY_D3D12_ADAPTER = 'NVIDIA'
.\target\release\defeat.exe run <ruta-ejecutable> --console series-s --execute
```

### Documentación Técnica Adicional

- [Arquitectura de Crates, Resolución de Importaciones y Pipeline SSA/DXIL](docs/architecture.md)
- [Trazado de Rayos BVH en GPU e Iluminación Indirecta en Espacio de Pantalla](docs/ray-tracing.md)
- [Captura y Reproducción Determinista de Frames D3D12 (`defeat replay`)](docs/replay.md)
- [Política de Aislamiento de Activos (`xtask policy`)](docs/asset-policy.md)
