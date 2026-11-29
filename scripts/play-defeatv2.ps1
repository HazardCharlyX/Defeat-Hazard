# Defeatv2-Hazard: builds (only what changed) and starts your own copy of the title, tuned for a
# GeForce RTX 3080 (10 GB). Based on the foxhound / VIctory-NVIDIA launcher (scripts\play-foxhound.ps1).
#
#   .\Defeatv2-RTX3080.cmd                          Series X profile, 2560x1440, DLSS Quality
#   .\Defeatv2-RTX3080.cmd -Dlss off                 the title's own upscaling, no DLSS
#   .\Defeatv2-RTX3080.cmd -Dlss performance         DLSS Performance (more frames, softer)
#   .\Defeatv2-RTX3080.cmd -Res 1080to1440           scene at 1920x1080, upscaled to 2560x1440
#   .\Defeatv2-RTX3080.cmd -SeriesS                  Series S profile (1280x720 inside, faster, softer)
#   .\Defeatv2-RTX3080.cmd -FrameGen                 frame generation: DLSS Frame Generation on an RTX 40/50,
#                                                    AMD FSR 3 (2x) elsewhere (Get-AMD-FSR.cmd once for it)
#   .\Defeatv2-RTX3080.cmd -FrameGen -FgType dlss -FrameGenX 4   DLSS Frame Generation, 4x (RTX 50)
#   .\Defeatv2-RTX3080.cmd -TextureRoom 88           the card's whole use kept under that share of its budget
#                                                    (unset: the layer's own line; 90 with frame generation)
#   .\Defeatv2-RTX3080.cmd -Preload                  every shader made before the game starts (long, once
#                                                    per version; the F1 menu's PRELOAD SHADERS does the same)
#   .\Defeatv2-RTX3080.cmd -Fast                     lazy sweep of buffer views' own copies (VICTORY_EXACT_FAST
#                                                    and VICTORY_REFRESH_WAIT_ALL; no gain measured on this base)
#   .\Defeatv2-RTX3080.cmd -Build diag -Timeline 180 trace 3 frames from second 180 (timeline.json + .txt)
#   .\Defeatv2-RTX3080.cmd -Exe 'D:\...\game_scarlett_master.exe'   another copy than game_dir in the .toml
#   .\Defeatv2-RTX3080.cmd -More @{VICTORY_AMBIENT='0.6'}            add or override switches
#
# DLSS needs NVIDIA's files once: Get-NVIDIA-DLSS.cmd. Frame generation (-FrameGen, or FRAME GENERATION in
# F1) is DLSS Frame Generation where the card has it (RTX 40: 2x, RTX 50: up to 6x) and AMD's FSR 3 (2x at most)
# elsewhere, as on an RTX 3080; FSR 3 needs AMD's files once: Get-AMD-FSR.cmd. -FgType (or FRAME GEN TYPE in
# F1) picks one by hand. Without frame generation nothing is made ready and the whole texture budget stays the
# title's; with it, the card's whole use is kept under 90 % of its budget (-TextureRoom changes it).
#
# Measured and left out (2026-11-28, RTX 3080 with Resizable BAR): VICTORY_WC_BAR=1 flickered and broke
# textures (18.8 fps against 24.6), VICTORY_WINDOWS_BAR_MB=512 did not move the copies (25.4 fps, noise).
#
# In the game: F1 settings menu, F3 stats panel. What the menu saves goes to victory-settings.txt in the
# repository's folder and is applied at every start over the options above; delete it to go back to them.
# Each run writes a log to %LOCALAPPDATA%\victory\logs and a copy to %LOCALAPPDATA%\defeat\last-run.log.
param(
    [string]$Exe = '',
    [ValidateSet('diag', 'release')][string]$Build = 'release',
    [switch]$SeriesS,
    # 1440: output and scene 2560x1440 (Series X); 1080to1440: scene 1920x1080 upscaled by the title;
    # 4k: the stock Series X output (3840x2160).
    [ValidateSet('1440', '1080to1440', '4k')][string]$Res = '1440',
    [ValidateSet('off', 'dlaa', 'quality', 'balanced', 'performance')][string]$Dlss = 'quality',
    # Frames begin every 1/Fps s whatever the title asks (it asks 1/30). 1000: no cap.
    [ValidateRange(1, 1000)][int]$Fps = 1000,
    # Frame generation; which one: auto (DLSS Frame Generation on an RTX 40/50, else FSR 3), dlss or fsr.
    [switch]$FrameGen,
    [ValidateSet('auto', 'dlss', 'fsr')][string]$FgType = 'auto',
    # Frames shown for each one rendered: 2 to 6 with DLSS Frame Generation (more than 2 needs an RTX 50; the
    # layer gives no more than the card does), always 2 with FSR 3.
    [ValidateRange(2, 6)][int]$FrameGenX = 2,
    # Share of the card's budget (percent) its whole use, as Windows counts it, is kept under; 0: the layer's own
    # line without frame generation, 90 with it.
    [ValidateRange(0, 97)][int]$TextureRoom = 0,
    [switch]$Preload,
    [switch]$Fast,
    [int]$Timeline = 0,
    [switch]$NoBuild,
    # Switches to add or override: a hashtable from PowerShell, or, through Defeatv2-RTX3080.cmd (where it
    # arrives as text), NAME=VALUE pairs such as "VICTORY_PORT_CONSTANTS=1" or "@{VICTORY_PORT_CONSTANTS='1'}".
    [object]$More = @{}
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
# The F1 menu's PRELOAD SHADERS restarts this with VICTORY_PRELOAD=1 (read before the switches are cleared).
$preload = $Preload -or $env:VICTORY_PRELOAD -eq '1'

# Rust/Cargo on PATH even when started from Explorer.
$cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if ((Test-Path $cargoBin) -and ($env:Path -notlike "*$cargoBin*")) { $env:Path = "$cargoBin;$env:Path" }

# The title's executable: -Exe, else DEFEAT_GAME_EXE / VICTORY_GAME_EXE, else game_dir in defeat.toml / victory.toml.
if ([string]::IsNullOrWhiteSpace($Exe)) {
    $Exe = @($env:DEFEAT_GAME_EXE, $env:VICTORY_GAME_EXE) | Where-Object { $_ } | Select-Object -First 1
}
if ([string]::IsNullOrWhiteSpace($Exe)) {
    foreach ($cfg in 'defeat.toml', 'victory.toml') {
        $toml = Join-Path $repo $cfg
        if (-not (Test-Path $toml)) { continue }
        $m = Select-String -Path $toml -Pattern '^\s*game_dir\s*=\s*["'']([^"'']+)["'']' | Select-Object -First 1
        if (-not $m) { continue }
        $candidate = Join-Path ($m.Matches[0].Groups[1].Value.Replace('/', '\')) 'game_scarlett_master.exe'
        if (Test-Path -LiteralPath $candidate) { $Exe = $candidate; break }
    }
}
if ([string]::IsNullOrWhiteSpace($Exe) -or -not (Test-Path -LiteralPath $Exe)) {
    Write-Host "No se encontro game_scarlett_master.exe. Pon game_dir en victory.toml o pasa -Exe <ruta>." -ForegroundColor Red
    return
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path

# What the F1 menu saved: its own choices (VICTORY_MENU_...) stand in for this script's options, and its
# switches go over the settings below. An empty value unsets a switch.
$menuFile = Join-Path $repo 'victory-settings.txt'
$menu = [ordered]@{}
if (Test-Path -LiteralPath $menuFile) {
    foreach ($line in Get-Content -LiteralPath $menuFile) {
        if ($line -match '^\s*(VICTORY_[A-Z0-9_]+)\s*=(.*)$') { $menu[$Matches[1]] = $Matches[2].Trim() }
    }
}
$fpsWanted = $Fps
if ($menu.Contains('VICTORY_MENU_CONSOLE')) { $SeriesS = $menu['VICTORY_MENU_CONSOLE'] -eq 'series-s' }
if ($menu['VICTORY_MENU_RES'] -in '1440', '1080to1440', '4k') { $Res = $menu['VICTORY_MENU_RES'] }
if ($menu['VICTORY_MENU_DLSS'] -in 'off', 'dlaa', 'quality', 'balanced', 'performance') { $Dlss = $menu['VICTORY_MENU_DLSS'] }
# Series S picture (F1 > SERIES S PICTURE): the scene's size, which with DLSS on is DLSS's mode, as defeatv2.exe's
# own play does. This launcher neither read it nor gave it to the menu, so the menu's row started blank and a 720
# picked there put DLSS back to Quality while Balanced looked chosen (2026-11-28). Only 1080 (DLAA) and the game's
# 720 (Quality): at 1113x626 (Balanced) the picture flickered all the time and the card took 28 to 33 ms a frame
# against some 17 at 720 (RTX 3080, 2026-11-28); Balanced or Performance on Series S start at 720 with Quality.
$sSizes = [ordered]@{ '1080' = 'dlaa'; '720' = 'quality' }
$sRes = [string]$menu['VICTORY_MENU_S_RES']
if (-not $sSizes.Contains($sRes)) { $sRes = @($sSizes.Keys | Where-Object { $sSizes[$_] -eq $Dlss }) + '720' | Select-Object -First 1 }
if ($SeriesS -and $Dlss -ne 'off') { $Dlss = $sSizes[$sRes] }
# 0: off; 2 to 6: that many frames shown for each one rendered (1, from an older file: 2).
if ($menu.Contains('VICTORY_MENU_FRAMEGEN')) {
    $FrameGen = $menu['VICTORY_MENU_FRAMEGEN'] -match '^[1-6]$'
    if ($menu['VICTORY_MENU_FRAMEGEN'] -match '^[2-6]$') { $FrameGenX = [int]$menu['VICTORY_MENU_FRAMEGEN'] }
}
if ($menu['VICTORY_MENU_FG_TYPE'] -in 'auto', 'dlss', 'fsr') { $FgType = $menu['VICTORY_MENU_FG_TYPE'] }
# Which frame generation runs: auto takes DLSS Frame Generation on a GeForce RTX 40 or 50, which have it.
$gpu = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA' } |
    Select-Object -First 1 -ExpandProperty Name)
$dlssFgCard = $gpu -match 'RTX\s*(40|50)\d\d'
$fg = if ($FgType -ne 'auto') { $FgType } elseif ($dlssFgCard) { 'dlss' } else { 'fsr' }
if ($menu['VICTORY_MENU_FPS'] -match '^\d+$' -and [int]$menu['VICTORY_MENU_FPS'] -ge 1 -and [int]$menu['VICTORY_MENU_FPS'] -le 1000) { $fpsWanted = [int]$menu['VICTORY_MENU_FPS'] }

$settings = @{
    # Submission and copy machinery
    VICTORY_THIN = '1'; VICTORY_JOIN_PARTS = '8'; VICTORY_RELAY = '2'; VICTORY_RELAY_COPY = '1'; VICTORY_WIDE_BACK = '1'
    VICTORY_CARD_REHASH_RUNS = '1'; VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'
    # (Not VICTORY_CARD_AWAKE, as VIctory-NVIDIA's play: slower in the game, 17.4 fps against 19.0 on an RTX 4070
    # Ti SUPER, and it held a menu back.)
    VICTORY_CARD_BUFFERS_MIN_KB = '64'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'
    VICTORY_UPLOAD_AHEAD = '1'; VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'
    # From VIctory-NVIDIA (2026-11-29), as its own play sets them: textures picked by index get up to 8 ms
    # a pass, helper threads stay hot and run at their priorities
    VICTORY_TEXSPK_PASS_MS = '8'; VICTORY_PASSES_HOT = '1'; VICTORY_HELPER_PRIORITY = '1'
    # Shader writes into big write-combined copies stay on the card (-5 ms a frame)
    VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'
    # The title's page-mapping copies kept without Windows views (no cutscene freezes at scene cuts)
    VICTORY_SOFT_VIEWS = 'copies'
    # Textures: pool with no blocks made ahead, 16 ms a pass, no catch-up, levels not on demand (sharp)
    VICTORY_TEXTURE_POOL = '1'; VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '1'
    VICTORY_TEXTURE_STAGE_MS = '24'; VICTORY_LEVELS_ON_DEMAND = '0'
    VICTORY_PRELUDE_UPLOADS = '1'; VICTORY_SHOW_NEW_LATER = '1'; VICTORY_POOL_SMALL = '0'; VICTORY_TABLED_REREAD = '1'
    VICTORY_QUEUE_HOST_TEXTURES = '0'
    # Descriptor heaps' records
    VICTORY_HEAP_SYNC_FIRST = '1'; VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
    VICTORY_HEAP_SYNC_AT_SUBMIT = '1'
    # Light without the title's ray tracing: an estimate of indirect light (not of reflections, as VIctory-NVIDIA's
    # play: VICTORY_AMBIENT_SPECULAR painted whole vehicles green or purple; F1 REFLECTION ESTIMATE turns it on)
    VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1'
    # Ray walks over structures the title never built miss (no purple light on plants); NaN or infinite colours
    # are written as 0 (no black patches in bloom and DLSS's history). Both change the shaders: -Preload.
    VICTORY_BVH_MISS = '1'; VICTORY_NAN_SCRUB = '1'
    # Pixel programs keep the console's early depth test
    VICTORY_EARLY_DEPTH = '1'
    # Left out: the decal heap's defragmentation (5.6 ms of GPU a frame) and the heat-haze pass (smeared blocks)
    VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'
    # Pipelines the title makes are written down, so `defeatv2 warm` can make them ahead
    VICTORY_PIPELINE_BOOK = '1'
    # Memory stack (skornuta): unused texture slots given back, old allocators taken anew, small buffers packed
    VICTORY_SLOT_EVICT = '1'
    VICTORY_ALLOCATOR_TRIM = '1'
    VICTORY_BUDGET_PACK = '1'
    # Renderer port #1: the title's 185 MB 32-bit graphics heap read and written by the card where the title
    # writes it, with no host copy in the card's memory (2026-11-28, RTX 3080, the same stretch: 18.9 to
    # 21.1 fps, preparing 29.0 to 26.2 ms, ~550 MB less of the card). -More VICTORY_PORT_CONSTANTS=0: off.
    VICTORY_PORT_CONSTANTS = '1'
    # Renderer port #5, on port #1's memory: shaders read the title's constant buffers there as raw bytes, so
    # ~7,000 tables a frame (3.2 MB) are no longer copied to 256-byte-aligned upload memory (2026-11-28, RTX
    # 3080, the same stretch: preparing 26.2 to 22.1 ms, copies 9.7 to 8.8 ms). It changes the translated
    # shaders, so the shader cache is keyed on it: run -Preload once after turning it on or off.
    # -More VICTORY_PORT_CBV=0: off.
    VICTORY_PORT_CBV = '1'
}
if (-not $SeriesS) {
    if ($Res -eq '1440') { $settings.VICTORY_NATIVE_1440P = '1' }
    elseif ($Res -eq '1080to1440') { $settings.VICTORY_RENDER_1080P = '1' }
}
if ($Dlss -ne 'off') {
    $sl = if ($env:VICTORY_STREAMLINE_DIR) { $env:VICTORY_STREAMLINE_DIR } else { Join-Path $repo 'nvidia-sdk\Streamline\bin\x64' }
    if (Test-Path (Join-Path $sl 'sl.interposer.dll')) {
        $settings.VICTORY_DLSS = '1'; $settings.VICTORY_DLSS_MODE = $Dlss; $settings.VICTORY_STREAMLINE_DIR = $sl
        if ($FrameGen -and $fg -eq 'dlss') { $settings.VICTORY_FRAMEGEN = '1'; $settings.VICTORY_FRAMEGEN_X = [string]$FrameGenX }
    } else {
        Write-Host "Sin los archivos de NVIDIA en ${sl}: se juega sin DLSS. Ejecuta Get-NVIDIA-DLSS.cmd una vez (unos 70 MB)." -ForegroundColor DarkYellow
    }
}
if ($FrameGen -and $fg -eq 'dlss' -and $settings.VICTORY_FRAMEGEN -ne '1') {
    Write-Host 'DLSS Frame Generation necesita DLSS (Get-NVIDIA-DLSS.cmd y sin -Dlss off): se juega sin generacion de frames.' -ForegroundColor DarkYellow
}
if ($FrameGen -and $fg -eq 'dlss') {
}
if ($FrameGen -and $fg -eq 'fsr') {
    # AMD FSR 3 frame generation (2x). Asked whatever is here: the layer checks the files and the card, and the
    # start's notice (on the picture for its first 30 s, and in this window) says what runs and why not. On
    # Series X without DLSS it stays off: the title's own upscaling, which it needs, takes Series S sizes only.
    $fx = if ($env:VICTORY_FIDELITYFX_DIR) { $env:VICTORY_FIDELITYFX_DIR } else { Join-Path $repo 'amd-sdk\FidelityFX\bin' }
    $settings.VICTORY_FSR_FRAMEGEN = '1'; $settings.VICTORY_FIDELITYFX_DIR = $fx; $settings.VICTORY_FRAMEGEN_X = '2'
    if (-not (Test-Path (Join-Path $fx 'amd_fidelityfx_framegeneration_dx12.dll'))) {
        Write-Host "Sin los archivos de FSR 3 de AMD en ${fx}: ejecuta Get-AMD-FSR.cmd una vez (unos 30 MB)." -ForegroundColor DarkYellow
    }
}
# Textures' room (2026-11-28). Set, VICTORY_TEXTURE_ROOM_PERCENT weighs the card's whole use as Windows counts it,
# frame generation's own 1.5 to 2 GB included, against that share of the budget: the 80 this launcher set with
# frame generation held that memory back twice. On an RTX 5070 (12 GB) with DLSS Frame Generation the card then
# used at most 8,490 MB of a 10,578 MB budget while 10,600 textures waited in line (6,200 without it). 90 keeps
# a tenth of the budget free by its own measure. Without frame generation it is left unset: the layer's own line.
if ($TextureRoom -ge 50) { $settings.VICTORY_TEXTURE_ROOM_PERCENT = [string]$TextureRoom }
elseif ($FrameGen -and ($settings.VICTORY_FRAMEGEN -eq '1' -or $settings.VICTORY_FSR_FRAMEGEN -eq '1')) { $settings.VICTORY_TEXTURE_ROOM_PERCENT = '90' }
if ($Fast) { $settings.VICTORY_EXACT_FAST = '1'; $settings.VICTORY_REFRESH_WAIT_ALL = '1' }
if ($Timeline -gt 0) {
    if ($Build -ne 'diag') {
        Write-Host "-Timeline necesita -Build diag; se ignora." -ForegroundColor DarkYellow
    } else {
        $traceDir = Join-Path $env:LOCALAPPDATA 'defeat'
        New-Item -ItemType Directory -Force $traceDir | Out-Null
        $settings.VICTORY_TIMELINE = "$Timeline,3,$(Join-Path $traceDir 'timeline.json')"
    }
}
if ($fpsWanted -gt 0) { $settings.VICTORY_FRAME_INTERVAL_US = [string][int][math]::Round(1000000 / $fpsWanted) }
foreach ($k in $menu.Keys) {
    if ($k -like 'VICTORY_MENU_*') { continue }
    if ($menu[$k]) { $settings[$k] = $menu[$k] } else { $settings.Remove($k) }
}
# Control prompts: the gamepad's buttons, as on the console; key caps only with MOUSE AND KEYBOARD on (F1,
# VICTORY_MNK=1). The base draws key caps unless VICTORY_PROMPTS says otherwise (2026-11-29: PC keys showed
# while playing with a pad). -More VICTORY_PROMPTS=keys forces them.
if (-not $settings.Contains('VICTORY_PROMPTS')) {
    $settings.VICTORY_PROMPTS = if ($settings.VICTORY_MNK -eq '1') { 'keys' } else { 'pad' }
}
# Only the frame generation chosen above, whatever else the menu saved.
if (-not $FrameGen) { foreach ($k in 'VICTORY_FRAMEGEN', 'VICTORY_FSR_FRAMEGEN', 'VICTORY_FRAMEGEN_X') { $settings.Remove($k) } }
elseif ($fg -eq 'fsr') { $settings.Remove('VICTORY_FRAMEGEN') }
else { $settings.Remove('VICTORY_FSR_FRAMEGEN') }
if ($More -is [System.Collections.IDictionary]) {
    foreach ($k in $More.Keys) { $settings[[string]$k] = [string]$More[$k] }
} elseif ([string]$More -eq 'System.Collections.Hashtable') {
    Write-Host '-More @{...} no llega a traves del .cmd: usa -More VICTORY_X=1 (o llama a scripts\play-defeatv2.ps1 directamente).' -ForegroundColor Red
    return
} elseif ($null -ne $More) {
    foreach ($m in [regex]::Matches(([string[]]$More) -join ' ', '([A-Za-z_][A-Za-z0-9_]*)\s*=\s*[''"]?([^\s''";}]*)[''"]?')) {
        $settings[$m.Groups[1].Value] = $m.Groups[2].Value
    }
}
$console = if ($SeriesS) { 'series-s' } else { 'series-x' }
# For the menu: the current choices, where it saves, and how it starts the game again.
$settings.VICTORY_MENU_CONSOLE = $console
$settings.VICTORY_MENU_RES = $Res
$settings.VICTORY_MENU_DLSS = if ($settings.VICTORY_DLSS -eq '1') { $Dlss } else { 'off' }
$settings.VICTORY_MENU_S_RES = if ($settings.VICTORY_DLSS -eq '1') { $sRes } else { '720' }
$settings.VICTORY_MENU_FRAMEGEN = if (-not $FrameGen) { '0' } elseif ($fg -eq 'dlss') { [string]$FrameGenX } else { '2' }
$settings.VICTORY_MENU_FG_TYPE = $FgType
$settings.VICTORY_MENU_FPS = [string]$fpsWanted
$settings.VICTORY_MENU_FILE = $menuFile
$settings.VICTORY_MENU_PLAY = $MyInvocation.MyCommand.Path
$settings.VICTORY_MENU_ARGS = "-Exe '$($Exe -replace "'", "''")' -Build $Build$(if ($Fast) { ' -Fast' })"

# Build: cargo itself skips the work when nothing changed.
$defeat = Join-Path $repo "target\$Build\defeatv2.exe"
if (-not $NoBuild) {
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        if (-not (Test-Path $defeat)) { Write-Host "No hay $defeat ni cargo para compilarlo: instala Rust (README)." -ForegroundColor Red; return }
    } else {
        Write-Host "Compilando Defeatv2-Hazard ($Build) si hace falta ..." -ForegroundColor Cyan
        Push-Location $repo
        try {
            if ($Build -eq 'diag') { cargo build --locked --profile diag -p defeatv2 --features diagnostics }
            else { cargo build --release --locked -p defeatv2 }
            if ($LASTEXITCODE -ne 0) { Write-Host "Fallo la compilacion (codigo $LASTEXITCODE)." -ForegroundColor Red; return }
        } finally { Pop-Location }
    }
}
if (-not (Test-Path $defeat)) { Write-Host "La compilacion no genero $defeat." -ForegroundColor Red; return }

# Switches left over in this window are cleared; path settings stay (victory.toml gives them otherwise).
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_STREAMLINE_DIR', 'VICTORY_FIDELITYFX_DIR'
Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }

$logs = Join-Path $env:LOCALAPPDATA 'victory\logs'; New-Item -ItemType Directory -Force $logs | Out-Null
$log = Join-Path $logs ('defeatv2-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
$lastDir = Join-Path $env:LOCALAPPDATA 'defeat'; New-Item -ItemType Directory -Force $lastDir | Out-Null
$last = Join-Path $lastDir 'last-run.log'
$writer = [IO.StreamWriter]::new($log, $false, [Text.UTF8Encoding]::new($false)); $writer.AutoFlush = $true
$header = "# Defeatv2-Hazard console=$console build=$Build switches: " + (($settings.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' ')
$writer.WriteLine($header)
$fgText = if (-not $FrameGen) { 'off' } elseif ($fg -eq 'dlss') { "DLSS ${FrameGenX}x" } else { 'FSR 3 2x' }
Write-Host "Defeatv2-Hazard | $gpu | $console | $Res | DLSS $($settings.VICTORY_MENU_DLSS) | Frame Gen $fgText | Fast=$($Fast.IsPresent)" -ForegroundColor Cyan
Write-Host "Log: $log (copia en $last)" -ForegroundColor Yellow
$ErrorActionPreference = 'Continue'
Push-Location $repo   # victory.toml is read from here
try {
    if ($preload) {
        # With this start's switches (the translations depend on them); its lines go to the log too.
        Write-Host 'Precargando shaders antes de arrancar el juego. Tarda un rato (ver las lineas de abajo).' -ForegroundColor Yellow
        $began = Get-Date
        & $defeat preload ([IO.Path]::GetDirectoryName($Exe)) 2>&1 | ForEach-Object { $line = "$_"; $writer.WriteLine("# preload: $line"); $line }
        $said = 'Precarga terminada (codigo {0}) en {1:N1} min. Arrancando el juego.' -f $LASTEXITCODE, ((Get-Date) - $began).TotalMinutes
        $writer.WriteLine("# $said"); Write-Host $said -ForegroundColor Yellow
    }
    & $defeat run $Exe --console $console --execute 2>&1 | ForEach-Object {
        $line = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
        $writer.WriteLine(($line -replace '\x1b\[[0-9;]*m', ''))
        $line
    }
} finally {
    Pop-Location
    $writer.Dispose()
    Copy-Item -LiteralPath $log -Destination $last -Force
}
