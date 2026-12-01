# Defeat-Hazard

Capa de compatibilidad que ejecuta en Windows, de forma nativa, la versión de Xbox Series de un juego a
partir de **tu propia copia**. Traduce sus llamadas gráficas (D3D12 de consola) a D3D12 de PC y sus
shaders al lenguaje de tu tarjeta. Este repositorio no contiene archivos, código ni recursos del juego.

Pensado y medido sobre todo en **NVIDIA RTX** (3080 de 10 GB y 5070 de 12 GB).

## Requisitos

- Windows 10 u 11, una NVIDIA RTX y el driver al día.
- [Git](https://git-scm.com/download/win), [Rust](https://rustup.rs) (la versión exacta se instala sola)
  y [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) con
  "Desarrollo para el escritorio con C++".
- Tu copia del juego (la carpeta con `game_scarlett_master.exe`), **fuera** de este repositorio.

## Instalación

```powershell
git clone -b defeatv2-update https://github.com/HazardCharlyX/Defeat-Hazard.git
cd Defeat-Hazard
Set-Content -Path defeat.toml -Encoding ascii -Value "[paths]`ngame_dir = 'D:\RUTA\DE\TU\JUEGO'"
.\Get-NVIDIA-DLSS.cmd
.\Defeat-Hazard.cmd -Preload -SeriesS
```

- `defeat.toml` dice dónde está tu juego (no se sube a git).
- `Get-NVIDIA-DLSS.cmd` descarga una vez los archivos de DLSS de NVIDIA (unos 70 MB).
- `-Preload` traduce todos los shaders antes de jugar (5 a 20 minutos según el procesador). Hace falta
  la primera vez y después de cada actualización que cambie el traductor.

## Gestor (Defeat-Hazard Manager)

Doble clic en **`Defeat-Hazard-Manager.exe`** (o `Defeat-Hazard-Manager.cmd`) abre una ventana desde la que se
hace todo. El `.exe` se genera una vez con
`powershell -NoProfile -ExecutionPolicy Bypass -File scriptsuild-manager-exe.ps1` (usa el compilador de C#
que trae Windows; ni el `.exe` ni su icono se suben a git). En **Inicio** se elige un perfil con un clic:

| Perfil | Para qué |
|---|---|
| Recomendado | Series X a 1440, DLSS Calidad, sin generación de frames |
| Dani Test | Series S, DLSS Calidad con el modelo M (DLSS 4.5) y DLSS Frame Generation 4x (RTX 50), con los interruptores que han mejorado el rendimiento |
| Máximo rendimiento | Series S a 720 con DLSS Calidad: el más fluido |
| Mejores gráficos | Series X a 1440 con DLAA |
| Poca VRAM (8 GB) | Series S con texturas grandes a la mitad y pool compacto (RTX 4060, 5060...) |
| Fluidez visual | Series S con generación de frames 2x |
| Pruebas (tanda F) | Recomendado más los experimentos nuevos de CPU que no rompen nada |
| Propuesta de Claude | Sale la primera si existe `defeat-claude.txt` (git no lo sigue): lo que Claude propone probar en la siguiente partida, con el nombre del log ya puesto |

| Página / botón | Qué hace |
|---|---|
| Inicio | Perfiles, la copia del juego (`game_scarlett_master.exe`, en `defeat.toml`) y un resumen de con qué se jugará |
| Ajustes | Consola, resolución, DLSS, generación de frames, límite de fps, contador y pantalla completa (lo mismo que el menú F1, en `defeat-settings.txt`) |
| Experimentos | Interruptores en prueba (`docs/experimentos.md`) y otros `DEFEAT_*` a mano (en `defeat-manager.txt`) |
| Herramientas | Carpeta de partidas, guardar o abrir el último log, descargar DLSS o FSR 3, instalar Direct3D 12 Agility (Windows 10) |
| Consola | La salida de Compilar, Precargar shaders o Agility, en directo |
| Compilar / Precargar shaders / Jugar | `cargo build --release`; la precarga con la configuración elegida sin arrancar el juego; el juego en su propia ventana |

## Jugar

Doble clic en **`Defeat-Hazard.cmd`** (o **Jugar** en el gestor). Antes, cierra fondos animados como Wallpaper Engine: le quitan
memoria de vídeo al juego.

Recomendado: **Series S, DLSS Calidad, sin generación de frames**.

En el juego, **F1** abre el menú (los cambios se guardan solos en `defeat-settings.txt`):

| Opción | Qué hace |
|---|---|
| DLSS | Modo de DLSS (Calidad recomendado) |
| FRAME GENERATION | Generación de frames: DLSS en RTX 40/50, FSR 3 en las demás (se elige sola). Hoy empeora el rendimiento: mejor apagada |
| FRAME RATE CAP | Límite de fps |
| FPS AT THE TOP / STATS PANEL | Contador de fps y panel de estadísticas (F3) |
| FULLSCREEN | Pantalla completa sin bordes |
| CONSOLE | Series S (más fluido) o Series X (más nítido) |
| SERIES X / S PICTURE | Resolución. En Series S solo 1280x720 con DLSS Calidad: los tamaños menores parpadean y 1080 cuelga el juego |
| DLSS MODEL | Modelo de DLSS (K recomendado) |

**HDR** (experimento, en el gestor): con "Usar HDR" activado en Windows, el juego recibe el brillo de tu
monitor y se ve en HDR10. Probado en Series S y en Series X a 4K. La primera vez el juego puede enseñar una
pantalla de HDR que pide pulsar A.

El resto de ajustes los fija el lanzador (`scripts/play-defeat.ps1`); para pruebas se puede cambiar
cualquiera con `-More "DEFEAT_NOMBRE=valor"`.

## Actualizar

```powershell
git pull
```

Si la actualización cambia el traductor de shaders, arranca una vez con `-Preload`.

## Dónde guarda cada cosa

- `%LOCALAPPDATA%\defeat`: cachés de shaders y pipelines, partidas guardadas y logs.
  `last-run.log` es el log de la última partida: es lo que hay que pasar si algo falla.
- Al actualizar desde versiones anteriores, el lanzador mueve solo lo que hubiera en
  `%LOCALAPPDATA%\victory` y renombra `victory.toml` y `victory-settings.txt`.

## Créditos y licencia

GPL-3.0 o posterior ([`LICENSE`](LICENSE)). Defeat-Hazard parte de otros proyectos libres; quiénes son y
qué aporta cada uno está en [`CREDITS.md`](CREDITS.md).
