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

## Jugar

Doble clic en **`Defeat-Hazard.cmd`**. Antes, cierra fondos animados como Wallpaper Engine: le quitan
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
