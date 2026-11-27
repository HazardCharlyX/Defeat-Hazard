# Defeat-Hazard: One-click build, AOT DXIL Wave32 / PSO precompilation & launch script
# Reference profile: NVIDIA GeForce RTX 3080 (10 GB GDDR6X, Ampere Wave32) + Intel i7-12700F (20T) + 32 GB RAM.
#
# Usage:
#   .\Defeat-RTX3080.cmd
#   .\Defeat-RTX3080.cmd -Res 2560x1440      # Internal & display output at 1440p (default: 1920x1080)
#   .\Defeat-RTX3080.cmd -RenderScale 1.0    # Native 1:1 internal render scale (Series X; default: 2/3 upscaled)
#   .\Defeat-RTX3080.cmd -WarmExtra 3000     # Precompile +3000 extra unseen world PSOs
#   .\Defeat-RTX3080.cmd -WarmAll            # Precompile ALL 88k+ known PSOs
#   .\Defeat-RTX3080.cmd -OnlyWarm           # Precompile shaders + PSOs and exit without launching
#   .\Defeat-RTX3080.cmd -NoWarm             # Skip precompilation step before launch
#   .\Defeat-RTX3080.cmd -ResetSave          # Delete savegames while keeping all shaders/PSOs
#   .\Defeat-RTX3080.cmd -Console series-s   # Series S profile (default, optimal for 10 GB VRAM)
#   .\Defeat-RTX3080.cmd -Console series-x   # Series X profile (higher G-buffer/RT VRAM footprint)
#   .\Defeat-RTX3080.cmd -RayTracing         # Enable GPU BVH ray-traced indirect lighting
#   .\Defeat-RTX3080.cmd -Safe               # Conservative diagnostic fallback mode
#   .\Defeat-RTX3080.cmd -Accounting         # Enable VRAM/texture residency accounting
#   .\Defeat-RTX3080.cmd -NoLog              # Disable automatic saving to last-run.log
#   .\Defeat-RTX3080.cmd -Kbm                # GTA V PC-style keyboard + mouse (F2 or ~ locks mouse look)
#   .\Defeat-RTX3080.cmd -Timeline 180       # Trace 3 frames from second 180 (diag build): timeline.json + .txt next to last-run.log
#   .\Defeat-RTX3080.cmd -ForceBuild         # Force cargo build even if Rust sources did not change
#   .\Defeat-RTX3080.cmd VICTORY_FOO=1       # Pass any runtime switch override from CMD or PowerShell
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$Exe = '',
    [string]$Res = '1920x1080',
    [string]$RenderScale = '',
    [ValidateSet('series-s', 'series-x')][string]$Console = 'series-s',
    [switch]$Safe,
    [switch]$RayTracing,
    [switch]$Warm,
    [switch]$NoWarm,
    [switch]$WarmAll,
    [int]$WarmExtra = 0,
    [switch]$OnlyWarm,
    [switch]$ResetSave,
    [switch]$Accounting,
    [switch]$SaveLog,
    [switch]$NoLog,
    [int]$Timeline = 0,
    [switch]$Kbm,
    [switch]$NoBuild,
    [switch]$ForceBuild,
    [ValidateSet('diag', 'release')][string]$Build = 'diag',
    [object]$More = $null,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs = @()
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

# Ensure Rust/Cargo is on PATH even when double-clicked from Explorer.
$cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if ((Test-Path $cargoBin) -and ($env:Path -notlike "*$cargoBin*")) {
    $env:Path = "$cargoBin;$env:Path"
}

# Resolve executable from parameter, DEFEAT_GAME_EXE / VICTORY_GAME_EXE, or game_dir in defeat.toml / victory.toml.
if (-not $OnlyWarm -and [string]::IsNullOrWhiteSpace($Exe)) {
    if (-not [string]::IsNullOrWhiteSpace($env:DEFEAT_GAME_EXE)) {
        $Exe = $env:DEFEAT_GAME_EXE
    } elseif (-not [string]::IsNullOrWhiteSpace($env:VICTORY_GAME_EXE)) {
        $Exe = $env:VICTORY_GAME_EXE
    } else {
        foreach ($cfgName in 'defeat.toml', 'victory.toml') {
            $tomlPath = Join-Path $repoRoot $cfgName
            if (Test-Path $tomlPath) {
                $match = Select-String -Path $tomlPath -Pattern '^\s*game_dir\s*=\s*["'']([^"'']+)["'']' | Select-Object -First 1
                if ($match) {
                    $gameDir = $match.Matches[0].Groups[1].Value.Replace('/', '\')
                    if (Test-Path $gameDir) {
                        $found = Get-ChildItem -Path $gameDir -Filter '*.exe' -File |
                            Sort-Object Length -Descending |
                            Select-Object -First 1
                        if ($found) {
                            $Exe = $found.FullName
                            break
                        }
                    }
                }
            }
        }
    }
}

if (-not $OnlyWarm) {
    if ([string]::IsNullOrWhiteSpace($Exe) -or -not (Test-Path $Exe)) {
        throw "No se encontro el ejecutable del juego. Revisa game_dir en defeat.toml o pasa -Exe <ruta>."
    }
    $Exe = (Resolve-Path $Exe).Path
}

# 1. Smart incremental compilation (skips Cargo in ~50 ms when no Rust source changed).
$defeat = Join-Path $repoRoot "target\$Build\defeat.exe"
$needsBuild = -not (Test-Path $defeat) -or $ForceBuild.IsPresent
if (-not $NoBuild -and -not $needsBuild) {
    $binTime = (Get-Item -LiteralPath $defeat).LastWriteTimeUtc
    foreach ($watchFile in 'Cargo.toml', 'Cargo.lock') {
        $wf = Join-Path $repoRoot $watchFile
        if ((Test-Path -LiteralPath $wf) -and (Get-Item -LiteralPath $wf).LastWriteTimeUtc -gt $binTime) {
            $needsBuild = $true
            break
        }
    }
    if (-not $needsBuild) {
        foreach ($sub in 'crates', 'apps') {
            $dir = Join-Path $repoRoot $sub
            if (Test-Path -LiteralPath $dir) {
                $newer = Get-ChildItem -LiteralPath $dir -Recurse -File -Include '*.rs', '*.toml', '*.bin' |
                    Where-Object { $_.LastWriteTimeUtc -gt $binTime } |
                    Select-Object -First 1
                if ($newer) {
                    $needsBuild = $true
                    break
                }
            }
        }
    }
}

if (-not $NoBuild -and $needsBuild) {
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host " [1/4] Compilando Defeat-Hazard ($Build, NVIDIA Wave32 / 10GB VRAM)" -ForegroundColor Cyan
    Write-Host "================================================================" -ForegroundColor Cyan
    Push-Location $repoRoot
    try {
        if ($Build -eq 'diag') {
            & cargo build --locked --profile diag -p defeat --features diagnostics --bin defeat
        } else {
            & cargo build --locked --release -p defeat --bin defeat
        }
        if ($LASTEXITCODE -ne 0) {
            throw "Fallo la compilacion de cargo (codigo $LASTEXITCODE)."
        }
    } finally {
        Pop-Location
    }
} else {
    Write-Host " [1/4] Binario al dia: target\$Build\defeat.exe" -ForegroundColor DarkGray
}

if (-not (Test-Path $defeat)) {
    throw "No existe $defeat tras compilar."
}

# 2. Configure RTX 3080 (10 GB GDDR6X) + i7-12700F (20T) + 32 GB RAM profile
# BEFORE precompiling shaders/PSOs so cache fingerprints match 100% at runtime.
$logicalCpus = [Environment]::ProcessorCount
$thinThreads  = if ($logicalCpus -ge 24) { '16' } elseif ($logicalCpus -ge 16) { '12' } else { '8' }
$underThreads = if ($logicalCpus -ge 24) { '10' } elseif ($logicalCpus -ge 16) { '8'  } else { '6' }
$landThreads  = if ($logicalCpus -ge 24) { '8'  } elseif ($logicalCpus -ge 16) { '6'  } else { '4' }

$settings = @{
    VICTORY_DISPLAY_MODE          = $Res
    VICTORY_FRAME_INTERVAL_MS     = '16.667'
    VICTORY_RESIDENCY             = '1'
    VICTORY_LOCAL_VRAM_MIB        = '8106'
    VICTORY_CARD_BUFFERS_MIN_KB   = '64'
    VICTORY_CARD_BUFFERS_MB       = '1408'
    VICTORY_CARD_REHASH_RUNS      = '1'
    VICTORY_CARD_STEPS            = '2'
    VICTORY_PLACED_ORDER          = '1'
    VICTORY_UP_QUEUE              = '1'
    VICTORY_CARD_AWAKE            = '1'
    VICTORY_RIPE_BLOCKS           = '2'
    VICTORY_TEXTURE_NO_WAIT       = '1'
    VICTORY_SHOW_AFTER            = '1'
    VICTORY_WAIT_RESIDENT         = '1'
    VICTORY_RELAY                 = '2'
    VICTORY_RELAY_COPY            = '1'
    VICTORY_WIDE_BACK             = '1'
    VICTORY_JOIN_COPIES           = '1'
    VICTORY_INDIRECT_WINDOW       = '1'
    VICTORY_INDIRECT_BATCH        = '2'
    VICTORY_FAST_CORES            = '2'
    VICTORY_CACHE_CORES           = '1'
    VICTORY_PIPELINE_WORKERS      = '6'
    VICTORY_MAP_THREADS           = '1'
    VICTORY_TITLE_PRIORITIES      = '0'
    VICTORY_AMBIENT               = '0.75'
    VICTORY_AMBIENT_SETTLE        = '250,3'
    VICTORY_AMBIENT_AIR           = '1.5'
    VICTORY_D3D12_DRED            = 'light'
    VICTORY_PIPELINE_BOOK         = '1'
    VICTORY_WAVE_WIDE_ONLY        = '5dc3b25986622949,6f225b641c5b0708,17af85f170e66f30,477b52e73ddeb6f2,8b437ab61d8008fe,a10179ab7eda0dc3'
}

if ($Console -eq 'series-x' -or $Res -ne '1920x1080') {
    $settings.VICTORY_OUTPUT = $Res
}

if (-not [string]::IsNullOrWhiteSpace($RenderScale)) {
    $settings.VICTORY_RENDER_SCALE = $RenderScale
}

if ($Safe) {
    $settings.VICTORY_UNDER_WIDE = '0'
    $settings.VICTORY_LAND_ECHO  = '0'
} else {
    $settings.VICTORY_THIN             = '1'
    $settings.VICTORY_THIN_THREADS     = $thinThreads
    $settings.VICTORY_UNDER_THREADS    = $underThreads
    $settings.VICTORY_LAND_THREADS     = $landThreads
    $settings.VICTORY_JOIN_PARTS       = '8'
    $settings.VICTORY_UPLOAD_AHEAD     = '1'
    $settings.VICTORY_PORT_CONSTANTS   = '1'
    $settings.VICTORY_PORT_DESCRIPTORS = '1'
    $settings.VICTORY_PORT_CBV         = '1'
    $settings.VICTORY_PORT_GUARD       = '1'
    $settings.VICTORY_PORT_JOURNAL     = '1'
}

if ($RayTracing) {
    $settings.VICTORY_BVH_BUILDER = '1'
}

if ($Accounting) {
    $settings.VICTORY_CARD_ACCOUNTING = '1'
}

if ($Kbm) {
    $settings.VICTORY_KBM_GTA = '1'
}

if ($Timeline -gt 0) {
    if ($Build -ne 'diag') {
        Write-Host " [WARN] -Timeline necesita el build diag (diagnostics); se ignora." -ForegroundColor DarkYellow
    } else {
        $traceDir = Join-Path $env:LOCALAPPDATA 'defeat'
        if (-not (Test-Path -LiteralPath $traceDir)) { New-Item -ItemType Directory -Path $traceDir -Force | Out-Null }
        # <from s>,<frames>,<file>: a Chrome/Perfetto trace plus a .txt summary of each frame's waits.
        $settings.VICTORY_TIMELINE = "$Timeline,3,$(Join-Path $traceDir 'timeline.json')"
    }
}

if ($More -is [System.Collections.IDictionary]) {
    foreach ($k in $More.Keys) {
        $settings[[string]$k] = [string]$More[$k]
    }
} elseif ($null -ne $More) {
    $ExtraArgs = @([string]$More) + $ExtraArgs
}

if ($ExtraArgs.Count -gt 0) {
    $joined = ($ExtraArgs -join ' ')
    $matchesList = [regex]::Matches($joined, '([A-Za-z_][A-Za-z0-9_]*)\s*=\s*[''"]?([^\s''";\}]+)[''"]?')
    foreach ($m in $matchesList) {
        $settings[$m.Groups[1].Value] = $m.Groups[2].Value
    }
}

$keepEnv = @(
    'DEFEAT_CONFIG', 'DEFEAT_GAME_DIR', 'DEFEAT_CACHE_DIR', 'DEFEAT_DATA_DIR', 'DEFEAT_FIDELITYFX_DIR', 'DEFEAT_GAME_EXE',
    'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_FIDELITYFX_DIR', 'VICTORY_GAME_EXE'
)
Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin $keepEnv } | ForEach-Object {
    Remove-Item "Env:$($_.Name)"
}
foreach ($k in $settings.Keys) {
    Set-Item "Env:$k" $settings[$k]
}

# Expand NVIDIA driver disk shader cache quota to 10 GiB and disable cleanup
# eviction so compiled DX12/DXIL SASS binaries persist across sessions.
$env:__GL_SHADER_DISK_CACHE              = '1'
$env:__GL_SHADER_DISK_CACHE_SIZE         = '10737418240'
$env:__GL_SHADER_DISK_CACHE_SKIP_CLEANUP = '1'

# Optional save reset (never touches shader/PSO caches).
if ($ResetSave) {
    $dataRoot = if ($env:DEFEAT_DATA_DIR) {
        $env:DEFEAT_DATA_DIR
    } elseif ($env:VICTORY_DATA_DIR) {
        $env:VICTORY_DATA_DIR
    } else {
        $defeatData = Join-Path $env:LOCALAPPDATA 'defeat\data'
        if (Test-Path -LiteralPath $defeatData) { $defeatData } else { Join-Path $env:LOCALAPPDATA 'victory\data' }
    }
    if (Test-Path -LiteralPath $dataRoot) {
        Get-ChildItem -LiteralPath $dataRoot -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
            $saveDir = Join-Path $_.FullName 'saves'
            if (Test-Path -LiteralPath $saveDir) {
                Remove-Item -LiteralPath $saveDir -Recurse -Force
                Write-Host " [SAVE] Partida borrada (shaders conservados): $saveDir" -ForegroundColor Magenta
            }
        }
    }
}

Push-Location $repoRoot
try {
    # 3. Automatic ahead-of-time Shader + PSO Precompilation (enabled by default).
    if (-not $NoWarm) {
        Write-Host "================================================================" -ForegroundColor Yellow
        Write-Host " [2/4] Precompilando Shaders DXIL -> Wave32 SM 6.6 (RTX 3080)..." -ForegroundColor Yellow
        Write-Host "================================================================" -ForegroundColor Yellow
        & $defeat shaders
        if ($LASTEXITCODE -ne 0) {
            Write-Host " [WARN] defeat shaders devolvio codigo $LASTEXITCODE; continuando..." -ForegroundColor DarkYellow
        }

        Write-Host "================================================================" -ForegroundColor Yellow
        if ($WarmAll) {
            Write-Host " [3/4] Precompilando TODOS los PSOs conocidos + sellando host-pipelines.bin..." -ForegroundColor Yellow
            Write-Host "================================================================" -ForegroundColor Yellow
            & $defeat warm
        } elseif ($WarmExtra -gt 0) {
            Write-Host " [3/4] Precompilando PSOs activos/lentos/computo + $WarmExtra extra + sellando host-pipelines.bin..." -ForegroundColor Yellow
            Write-Host "================================================================" -ForegroundColor Yellow
            & $defeat warm --used --extra $WarmExtra
        } else {
            Write-Host " [3/4] Precompilando PSOs activos/lentos/computo + sellando host-pipelines.bin..." -ForegroundColor Yellow
            Write-Host "================================================================" -ForegroundColor Yellow
            & $defeat warm --used
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Host " [WARN] defeat warm devolvio codigo $LASTEXITCODE; continuando..." -ForegroundColor DarkYellow
        }
    } else {
        Write-Host " [2-3/4] Precompilacion previa omitida (-NoWarm)." -ForegroundColor DarkGray
    }

    if ($OnlyWarm) {
        Write-Host "================================================================" -ForegroundColor Green
        Write-Host " Precompilacion completada (-OnlyWarm)." -ForegroundColor Green
        Write-Host "================================================================" -ForegroundColor Green
        exit 0
    }

    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host " [4/4] Iniciando Defeat-Hazard en RTX 3080 ($Console | $Res | Buffers=$($settings.VICTORY_CARD_BUFFERS_MB)MB | Thin=$($settings.VICTORY_THIN_THREADS)T | RT=$($RayTracing.IsPresent))" -ForegroundColor Cyan
    Write-Host "       $Exe" -ForegroundColor Gray
    if (-not $NoLog -or $Accounting -or $SaveLog) {
        $logDir = Join-Path $env:LOCALAPPDATA 'defeat'
        if (-not (Test-Path -LiteralPath $logDir)) {
            $legacyDir = Join-Path $env:LOCALAPPDATA 'victory'
            $logDir = if (Test-Path -LiteralPath $legacyDir) { $legacyDir } else { $logDir }
        }
        if (-not (Test-Path -LiteralPath $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }
        $logFile = Join-Path $logDir 'last-run.log'
        Write-Host "       Log guardado en: $logFile" -ForegroundColor Yellow
        Write-Host "================================================================" -ForegroundColor Cyan
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $writer = [System.IO.StreamWriter]::new($logFile, $false, [System.Text.UTF8Encoding]::new($false))
        $writer.AutoFlush = $true
        try {
            & $defeat run $Exe --console $Console --execute 2>&1 |
                ForEach-Object {
                    $line = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
                    Write-Host $line
                    $writer.WriteLine(($line -replace '\x1b\[[0-9;]*m', ''))
                }
            $code = $LASTEXITCODE
        } finally {
            $writer.Dispose()
            $ErrorActionPreference = $prevEap
        }
        exit $code
    }
    Write-Host "================================================================" -ForegroundColor Cyan
    & $defeat run $Exe --console $Console --execute
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
