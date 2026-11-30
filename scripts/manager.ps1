# Defeat-Hazard Manager: una ventana para compilar, precargar shaders, cambiar la configuración, elegir la copia
# del juego y jugar. No instala nada: PowerShell 5.1 y Windows Forms, que vienen con Windows.
#
#   Defeat-Hazard-Manager.cmd
#
# Dónde guarda cada cosa (los mismos archivos que ya usan el lanzador y el juego):
#   defeat.toml          game_dir: la carpeta del juego (git no lo sigue)
#   defeat-settings.txt  perfil, resolución, DLSS, generación de frames y fps (lo mismo que el menú F1)
#   defeat-manager.txt   experimentos marcados, interruptores extra y carpeta de partidas (solo del gestor)
# Juega y precarga a través de scripts\play-defeat.ps1, así que todo lo que hace el lanzador sigue igual.

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$repo = Split-Path -Parent $PSScriptRoot
$play = Join-Path $PSScriptRoot 'play-defeat.ps1'
$toml = Join-Path $repo 'defeat.toml'
$menuFile = Join-Path $repo 'defeat-settings.txt'
$mine = Join-Path $repo 'defeat-manager.txt'
$exe = Join-Path $repo 'target\release\defeat-hazard.exe'
$dataDir = Join-Path $env:LOCALAPPDATA 'defeat'
$lastRun = Join-Path $dataDir 'last-run.log'
New-Item -ItemType Directory -Force $dataDir | Out-Null

# --- Experimentos (docs/experimentos.md): nombre, interruptores, qué hace -----------------------------------
$experiments = @(
    @{ Key = 'propias';  Switches = 'DEFEAT_POOL_MOST_KB=1024'; Text = 'propias: texturas grandes fuera de los bloques del pool (la VRAM que se suelta vuelve a Windows)' }
    @{ Key = 'askfirst'; Switches = 'DEFEAT_ASK_FIRST=1'; Text = 'askfirst: la consulta del write watch empieza en otro hilo (CPU)' }
    @{ Key = 'split';    Switches = 'DEFEAT_SUBMIT_SPLIT=1'; Text = 'split: preparar un envío mientras otro se manda (CPU)' }
    @{ Key = 'clases';   Switches = 'DEFEAT_UNIFIED_BACK=wc,coherent,cpu-only,unknown DEFEAT_WC_PIECES=2 DEFEAT_WC_NO_BACK_PC=1 DEFEAT_WC_NO_BACK_MIN_BYTES=1024'; Text = 'clases: copiar de vuelta solo lo que el juego lee, por clase de memoria (CPU)' }
    @{ Key = 'pack';     Switches = 'DEFEAT_POOL_PACK=1'; Text = 'pack: el pool llena primero el bloque más lleno' }
    @{ Key = 'mitad';    Switches = 'DEFEAT_TEXTURE_DROP_MIN=2048'; Text = 'mitad: texturas de 2048 o más empiezan en su segundo nivel (menos VRAM, menos nitidez)' }
    @{ Key = 'niveles';  Switches = 'DEFEAT_LEVELS_ON_DEMAND=1 DEFEAT_LEVELS_XOR=1 DEFEAT_LEVELS_FREE=1'; Text = 'nivelesliberar: memoria por niveles de textura, devuelta al soltarlos (riesgo)' }
    @{ Key = 'driver';   Switches = 'DEFEAT_D3D12_BACKGROUND=1'; Text = 'driver: compilación de shaders del driver en segundo plano (RTX 50 lentas)' }
)

# --- Archivos de ajustes: líneas NOMBRE=valor, se conservan las que no tocamos ------------------------------
function Read-Pairs([string]$path) {
    $pairs = [ordered]@{}
    if (Test-Path -LiteralPath $path) {
        foreach ($line in Get-Content -LiteralPath $path -Encoding UTF8) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') { $pairs[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    $pairs
}

function Write-Pairs([string]$path, $pairs, [string]$header) {
    $lines = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    if (Test-Path -LiteralPath $path) {
        foreach ($line in Get-Content -LiteralPath $path -Encoding UTF8) {
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=') {
                $k = $Matches[1]
                if ($pairs.Contains($k)) { $lines.Add("$k=$($pairs[$k])"); $seen[$k] = $true } else { $lines.Add($line) }
            } else { $lines.Add($line) }
        }
    } elseif ($header) { $lines.Add($header) }
    foreach ($k in $pairs.Keys) { if (-not $seen.Contains($k)) { $lines.Add("$k=$($pairs[$k])") } }
    [IO.File]::WriteAllLines($path, $lines, [Text.UTF8Encoding]::new($false))
}

function Get-GameDir {
    if (-not (Test-Path -LiteralPath $toml)) { return '' }
    $m = Select-String -LiteralPath $toml -Pattern '^\s*game_dir\s*=\s*["'']([^"'']+)["'']' | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { '' }
}

function Set-GameDir([string]$dir) {
    $line = "game_dir = '$dir'"
    if (Test-Path -LiteralPath $toml) {
        $text = [IO.File]::ReadAllText($toml)
        if ($text -match '(?m)^\s*game_dir\s*=.*$') {
            $text = [regex]::Replace($text, '(?m)^\s*game_dir\s*=.*$', [System.Text.RegularExpressions.MatchEvaluator] { param($x) $line })
        } elseif ($text -match '(?m)^\[paths\]\s*$') {
            $text = [regex]::Replace($text, '(?m)^\[paths\]\s*$', "[paths]`r`n$line")
        } else {
            $text = "[paths]`r`n$line`r`n`r`n" + $text
        }
    } else {
        $text = "[paths]`r`n# La copia del juego que pasa por la capa (la eligió el gestor).`r`n$line`r`n`r`ntest_titles = []`r`n"
    }
    [IO.File]::WriteAllText($toml, $text, [Text.UTF8Encoding]::new($false))
}

# --- Ventana -------------------------------------------------------------------------------------------------
$font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$bold = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Defeat-Hazard Manager'
$form.Size = New-Object System.Drawing.Size(860, 720)
$form.MinimumSize = New-Object System.Drawing.Size(760, 600)
$form.StartPosition = 'CenterScreen'
$form.Font = $font

$status = New-Object System.Windows.Forms.Label
$status.Dock = 'Top'; $status.Height = 54; $status.Padding = New-Object System.Windows.Forms.Padding(10, 8, 10, 4)
$status.Font = $bold

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Top'; $tabs.Height = 330

$buttons = New-Object System.Windows.Forms.FlowLayoutPanel
$buttons.Dock = 'Top'; $buttons.Height = 48; $buttons.Padding = New-Object System.Windows.Forms.Padding(8, 6, 8, 0)

$output = New-Object System.Windows.Forms.TextBox
$output.Multiline = $true; $output.ReadOnly = $true; $output.ScrollBars = 'Vertical'; $output.Dock = 'Fill'
$output.Font = New-Object System.Drawing.Font('Consolas', 9); $output.BackColor = [System.Drawing.Color]::FromArgb(24, 24, 24)
$output.ForeColor = [System.Drawing.Color]::FromArgb(220, 220, 220); $output.WordWrap = $false

function Add-Row($panel, [string]$label, $control) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $label; $l.AutoSize = $true; $l.Margin = New-Object System.Windows.Forms.Padding(3, 8, 3, 3)
    $panel.Controls.Add($l)
    $panel.Controls.Add($control)
}

function New-Combo([string[]]$items) {
    $c = New-Object System.Windows.Forms.ComboBox
    $c.DropDownStyle = 'DropDownList'; $c.Width = 330
    [void]$c.Items.AddRange($items)
    $c
}

function New-Grid {
    $g = New-Object System.Windows.Forms.TableLayoutPanel
    $g.Dock = 'Fill'; $g.ColumnCount = 2; $g.Padding = New-Object System.Windows.Forms.Padding(10)
    [void]$g.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 230)))
    [void]$g.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
    $g
}

# Pestaña Juego
$tabGame = New-Object System.Windows.Forms.TabPage; $tabGame.Text = 'Juego'
$gGame = New-Grid
$gamePath = New-Object System.Windows.Forms.TextBox; $gamePath.Width = 470; $gamePath.ReadOnly = $true
$browse = New-Object System.Windows.Forms.Button; $browse.Text = 'Elegir game_scarlett_master.exe...'; $browse.AutoSize = $true
$gameRow = New-Object System.Windows.Forms.FlowLayoutPanel; $gameRow.AutoSize = $true
$gameRow.Controls.Add($gamePath); $gameRow.Controls.Add($browse)
Add-Row $gGame 'Copia del juego (carpeta):' $gameRow
$gameInfo = New-Object System.Windows.Forms.Label; $gameInfo.AutoSize = $true; $gameInfo.MaximumSize = New-Object System.Drawing.Size(560, 0)
Add-Row $gGame '' $gameInfo
$runsDir = New-Object System.Windows.Forms.TextBox; $runsDir.Width = 470
$browseRuns = New-Object System.Windows.Forms.Button; $browseRuns.Text = 'Elegir...'; $browseRuns.AutoSize = $true
$runsRow = New-Object System.Windows.Forms.FlowLayoutPanel; $runsRow.AutoSize = $true
$runsRow.Controls.Add($runsDir); $runsRow.Controls.Add($browseRuns)
Add-Row $gGame 'Carpeta de partidas (logs):' $runsRow
$tabGame.Controls.Add($gGame)

# Pestaña Configuración
$tabCfg = New-Object System.Windows.Forms.TabPage; $tabCfg.Text = 'Configuración'
$gCfg = New-Grid
$console = New-Combo @('Series X', 'Series S (menos VRAM, más fps)')
$res = New-Combo @('1440 (2560x1440 nativo)', '1080to1440 (escena a 1080, salida 1440)', '4k')
$dlss = New-Combo @('quality', 'balanced', 'performance', 'dlaa', 'off')
$fg = New-Combo @('Sin generación de frames', '2x', '3x (RTX 50)', '4x (RTX 50)')
$fps = New-Object System.Windows.Forms.NumericUpDown; $fps.Minimum = 1; $fps.Maximum = 1000; $fps.Width = 100
$fpsLine = New-Object System.Windows.Forms.CheckBox; $fpsLine.Text = 'Contador de fps en pantalla'; $fpsLine.AutoSize = $true
$fullscreen = New-Object System.Windows.Forms.CheckBox; $fullscreen.Text = 'Pantalla completa'; $fullscreen.AutoSize = $true
Add-Row $gCfg 'Perfil de consola:' $console
Add-Row $gCfg 'Resolución (Series X):' $res
Add-Row $gCfg 'DLSS:' $dlss
Add-Row $gCfg 'Generación de frames:' $fg
Add-Row $gCfg 'Límite de fps:' $fps
Add-Row $gCfg '' $fpsLine
Add-Row $gCfg '' $fullscreen
$cfgNote = New-Object System.Windows.Forms.Label; $cfgNote.AutoSize = $true; $cfgNote.MaximumSize = New-Object System.Drawing.Size(560, 0)
$cfgNote.Text = 'Se guarda en defeat-settings.txt, el mismo archivo que el menú F1 del juego. En Series S la escena va a 720 con DLSS Calidad. La generación de frames baja los fps reales y gasta VRAM.'
Add-Row $gCfg '' $cfgNote
$tabCfg.Controls.Add($gCfg)

# Pestaña Experimentos
$tabExp = New-Object System.Windows.Forms.TabPage; $tabExp.Text = 'Experimentos'
$expPanel = New-Object System.Windows.Forms.FlowLayoutPanel
$expPanel.Dock = 'Fill'; $expPanel.FlowDirection = 'TopDown'; $expPanel.WrapContents = $false; $expPanel.AutoScroll = $true
$expPanel.Padding = New-Object System.Windows.Forms.Padding(10)
$expBoxes = @{}
foreach ($e in $experiments) {
    $cb = New-Object System.Windows.Forms.CheckBox
    $cb.Text = $e.Text; $cb.AutoSize = $true; $cb.Tag = $e.Key
    $expBoxes[$e.Key] = $cb
    $expPanel.Controls.Add($cb)
}
$extraLabel = New-Object System.Windows.Forms.Label
$extraLabel.Text = 'Otros interruptores (NOMBRE=valor separados por espacios):'; $extraLabel.AutoSize = $true
$extraLabel.Margin = New-Object System.Windows.Forms.Padding(3, 12, 3, 3)
$extra = New-Object System.Windows.Forms.TextBox; $extra.Width = 780
$expPanel.Controls.Add($extraLabel); $expPanel.Controls.Add($extra)
$tabExp.Controls.Add($expPanel)

# Pestaña Herramientas
$tabTools = New-Object System.Windows.Forms.TabPage; $tabTools.Text = 'Herramientas'
$toolsPanel = New-Object System.Windows.Forms.FlowLayoutPanel
$toolsPanel.Dock = 'Fill'; $toolsPanel.Padding = New-Object System.Windows.Forms.Padding(10)
function New-Tool([string]$text) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.AutoSize = $true; $b.Padding = New-Object System.Windows.Forms.Padding(6, 3, 6, 3)
    $toolsPanel.Controls.Add($b)
    $b
}
$btnOpenLast = New-Tool 'Abrir el último log'
$btnSaveLast = New-Tool 'Guardar el último log en la carpeta de partidas...'
$btnOpenRuns = New-Tool 'Abrir la carpeta de partidas'
$btnOpenRepo = New-Tool 'Abrir la carpeta de Defeat-Hazard'
$btnDlss = New-Tool 'Descargar DLSS de NVIDIA (una vez)'
$btnFsr = New-Tool 'Descargar FSR 3 de AMD (una vez)'
$btnAgility = New-Tool 'Instalar Direct3D 12 Agility (Windows 10 / SM 6.6)'
$tabTools.Controls.Add($toolsPanel)

[void]$tabs.TabPages.Add($tabGame); [void]$tabs.TabPages.Add($tabCfg)
[void]$tabs.TabPages.Add($tabExp); [void]$tabs.TabPages.Add($tabTools)

# Botones principales
function New-Main([string]$text, [System.Drawing.Color]$color) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.Width = 160; $b.Height = 34; $b.Font = $bold
    $b.BackColor = $color; $b.FlatStyle = 'Flat'
    $buttons.Controls.Add($b)
    $b
}
$btnSave = New-Main 'Guardar' ([System.Drawing.Color]::FromArgb(230, 230, 230))
$btnBuild = New-Main 'Compilar' ([System.Drawing.Color]::FromArgb(200, 220, 245))
$btnPreload = New-Main 'Precargar shaders' ([System.Drawing.Color]::FromArgb(245, 230, 190))
$btnPlay = New-Main 'Jugar' ([System.Drawing.Color]::FromArgb(190, 235, 190))
$btnStop = New-Main 'Parar tarea' ([System.Drawing.Color]::FromArgb(245, 200, 200))
$btnStop.Enabled = $false

$form.Controls.Add($output)
$form.Controls.Add($buttons)
$form.Controls.Add($tabs)
$form.Controls.Add($status)

# --- Cargar y guardar ------------------------------------------------------------------------------------------
function Load-All {
    $gamePath.Text = Get-GameDir
    $m = Read-Pairs $menuFile
    $console.SelectedIndex = if ($m['DEFEAT_MENU_CONSOLE'] -eq 'series-s') { 1 } else { 0 }
    $res.SelectedIndex = switch ($m['DEFEAT_MENU_RES']) { '1080to1440' { 1 } '4k' { 2 } default { 0 } }
    $d = if ($m['DEFEAT_MENU_DLSS']) { $m['DEFEAT_MENU_DLSS'] } else { 'quality' }
    $dlss.SelectedIndex = [Math]::Max(0, $dlss.Items.IndexOf($d))
    $fg.SelectedIndex = switch ($m['DEFEAT_MENU_FRAMEGEN']) { '2' { 1 } '1' { 1 } '3' { 2 } '4' { 3 } default { 0 } }
    $f = 1000; if ($m['DEFEAT_MENU_FPS'] -match '^\d+$') { $f = [Math]::Min(1000, [Math]::Max(1, [int]$m['DEFEAT_MENU_FPS'])) }
    $fps.Value = $f
    $fpsLine.Checked = $m['DEFEAT_FPS_LINE'] -eq '1'
    $fullscreen.Checked = $m['DEFEAT_FULLSCREEN'] -eq '1'
    $me = Read-Pairs $mine
    $on = @(([string]$me['EXPERIMENTS']) -split ',' | Where-Object { $_ })
    foreach ($k in $expBoxes.Keys) { $expBoxes[$k].Checked = $on -contains $k }
    $extra.Text = [string]$me['EXTRA']
    $runsDir.Text = if ($me['RUNS_DIR']) { $me['RUNS_DIR'] } else { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'RunsGTA' }
}

function Save-All {
    $m = [ordered]@{}
    $m['DEFEAT_MENU_CONSOLE'] = if ($console.SelectedIndex -eq 1) { 'series-s' } else { 'series-x' }
    $m['DEFEAT_MENU_RES'] = @('1440', '1080to1440', '4k')[$res.SelectedIndex]
    $m['DEFEAT_MENU_DLSS'] = [string]$dlss.SelectedItem
    $m['DEFEAT_MENU_FRAMEGEN'] = @('0', '2', '3', '4')[$fg.SelectedIndex]
    $m['DEFEAT_MENU_FPS'] = [string][int]$fps.Value
    $m['DEFEAT_FPS_LINE'] = if ($fpsLine.Checked) { '1' } else { '' }
    $m['DEFEAT_FULLSCREEN'] = if ($fullscreen.Checked) { '1' } else { '' }
    Write-Pairs $menuFile $m '# Saved by the F1 menu; applied over the play settings at every start (an empty value: unset).'
    $me = [ordered]@{}
    $me['EXPERIMENTS'] = (@($expBoxes.Keys | Where-Object { $expBoxes[$_].Checked } | Sort-Object) -join ',')
    $me['EXTRA'] = $extra.Text.Trim()
    $me['RUNS_DIR'] = $runsDir.Text.Trim()
    Write-Pairs $mine $me '# Defeat-Hazard Manager: experimentos marcados, interruptores extra y carpeta de partidas.'
}

# Los interruptores que van a -More: los de los experimentos marcados y los extra.
function Get-More {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($e in $experiments) { if ($expBoxes[$e.Key].Checked) { $parts.Add($e.Switches) } }
    if ($extra.Text.Trim()) { $parts.Add($extra.Text.Trim()) }
    ($parts -join ' ').Trim()
}

# Los argumentos del lanzador (`flags`: -PreloadOnly u otros) con los interruptores de -More.
function Get-LaunchArgs([string[]]$flags) {
    $a = @($flags)
    $sw = Get-More
    if ($sw) { $a += @('-More', "`"$sw`"") }
    ($a -join ' ').Trim()
}

function Get-PlayArgs([string[]]$flags) {
    "-NoProfile -ExecutionPolicy Bypass -File `"$play`" " + (Get-LaunchArgs $flags)
}

function Update-Status {
    $dir = $gamePath.Text
    $gameOk = $dir -and (Test-Path -LiteralPath (Join-Path $dir 'game_scarlett_master.exe'))
    $built = if (Test-Path -LiteralPath $exe) { 'compilado ' + (Get-Item -LiteralPath $exe).LastWriteTime.ToString('dd/MM HH:mm') } else { 'sin compilar' }
    $head = try { (git -C $repo log -1 --format='%h %s' 2>$null) } catch { '' }
    $gpu = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA|AMD|Radeon|Intel' } | Select-Object -First 1 -ExpandProperty Name)
    $status.Text = "Juego: $(if ($gameOk) { 'encontrado' } else { 'NO encontrado' })   |   defeat-hazard.exe: $built   |   $gpu`r`n$head"
    $status.ForeColor = if ($gameOk) { [System.Drawing.Color]::FromArgb(20, 90, 20) } else { [System.Drawing.Color]::FromArgb(160, 30, 30) }
    $gameInfo.Text = if ($gameOk) { 'game_scarlett_master.exe está en esa carpeta. Se guarda en defeat.toml.' }
        elseif ($dir) { 'En esa carpeta no está game_scarlett_master.exe.' }
        else { 'Elige el game_scarlett_master.exe de tu copia del juego.' }
}

# --- Tareas en segundo plano: su salida va a un archivo que la ventana va leyendo -----------------------------
$script:task = $null
$script:taskLog = $null
$script:taskPos = 0
$script:taskName = ''
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 300

function Write-Out([string]$text) {
    $output.AppendText(($text -replace "`r?`n", "`r`n"))
}

function Start-Task([string]$name, [string]$file, [string]$arguments) {
    if ($script:task -and -not $script:task.HasExited) {
        [void][System.Windows.Forms.MessageBox]::Show('Ya hay una tarea en marcha.', 'Defeat-Hazard Manager')
        return
    }
    $script:taskLog = Join-Path $dataDir ("manager-{0}.log" -f ($name -replace '\W', ''))
    [IO.File]::WriteAllText($script:taskLog, '')
    $script:taskPos = 0
    $script:taskName = $name
    $cmd = "`"$file`" $arguments > `"$($script:taskLog)`" 2>&1"
    Write-Out "`r`n=== $name ===`r`n"
    $script:task = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/s', '/c', "`"$cmd`"" -WorkingDirectory $repo -WindowStyle Hidden -PassThru
    foreach ($b in $btnBuild, $btnPreload, $btnPlay) { $b.Enabled = $false }
    $btnStop.Enabled = $true
    $timer.Start()
}

function Read-TaskOutput {
    if (-not $script:taskLog -or -not (Test-Path -LiteralPath $script:taskLog)) { return }
    $fs = [IO.File]::Open($script:taskLog, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -gt $script:taskPos) {
            [void]$fs.Seek($script:taskPos, 'Begin')
            $buf = New-Object byte[] ($fs.Length - $script:taskPos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $script:taskPos += $n
            $text = [Text.Encoding]::UTF8.GetString($buf, 0, $n) -replace '\x1b\[[0-9;]*m', ''
            Write-Out $text
        }
    } finally { $fs.Dispose() }
}

$timer.Add_Tick({
    Read-TaskOutput
    if ($script:task -and $script:task.HasExited) {
        $timer.Stop()
        Read-TaskOutput
        $code = $script:task.ExitCode
        Write-Out "`r`n=== $($script:taskName): terminado (código $code) ===`r`n"
        foreach ($b in $btnBuild, $btnPreload, $btnPlay) { $b.Enabled = $true }
        $btnStop.Enabled = $false
        $script:task = $null
        Update-Status
    }
})

# --- Acciones ---------------------------------------------------------------------------------------------------
$browse.Add_Click({
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'El ejecutable del juego (game_scarlett_master.exe)'
    $dlg.Filter = 'game_scarlett_master.exe|game_scarlett_master.exe|Ejecutables (*.exe)|*.exe'
    if ($gamePath.Text -and (Test-Path -LiteralPath $gamePath.Text)) { $dlg.InitialDirectory = $gamePath.Text }
    if ($dlg.ShowDialog($form) -eq 'OK') {
        $dir = Split-Path -Parent $dlg.FileName
        if ($dir.StartsWith($repo, [StringComparison]::OrdinalIgnoreCase)) {
            [void][System.Windows.Forms.MessageBox]::Show('La copia del juego tiene que estar fuera de la carpeta de Defeat-Hazard (nada del juego entra en el repositorio).', 'Defeat-Hazard Manager')
            return
        }
        $gamePath.Text = $dir
        Set-GameDir $dir
        Update-Status
    }
})

$browseRuns.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Carpeta donde guardar los logs de las partidas'
    if ($dlg.ShowDialog($form) -eq 'OK') { $runsDir.Text = $dlg.SelectedPath }
})

$btnSave.Add_Click({ Save-All; Write-Out "Guardado: defeat-settings.txt y defeat-manager.txt.`r`n" })

$btnBuild.Add_Click({
    Save-All
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        [void][System.Windows.Forms.MessageBox]::Show('No se encuentra cargo: instala Rust (ver README).', 'Defeat-Hazard Manager')
        return
    }
    Start-Task 'Compilar' 'cargo' 'build --release --locked -p defeat-hazard'
})

$btnPreload.Add_Click({
    Save-All
    if (-not $gamePath.Text) { [void][System.Windows.Forms.MessageBox]::Show('Primero elige la copia del juego.', 'Defeat-Hazard Manager'); return }
    Start-Task 'Precargar shaders' 'powershell.exe' (Get-PlayArgs @('-PreloadOnly'))
})

$btnPlay.Add_Click({
    Save-All
    if (-not $gamePath.Text) { [void][System.Windows.Forms.MessageBox]::Show('Primero elige la copia del juego.', 'Defeat-Hazard Manager'); return }
    # En su propia ventana, por Defeat-Hazard.cmd: ahí se ven sus líneas, se cierra con el juego y se
    # queda abierta si algo falla.
    $launcher = Join-Path $repo 'Defeat-Hazard.cmd'
    $arguments = Get-LaunchArgs @()
    Write-Out "`r`n=== Jugar ===`r`nDefeat-Hazard.cmd $arguments`r`n"
    Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/s', '/c', "`"`"$launcher`" $arguments`"" -WorkingDirectory $repo | Out-Null
})

$btnStop.Add_Click({
    if ($script:task -and -not $script:task.HasExited) {
        # El árbol entero: cmd, cargo o powershell y lo que hayan arrancado.
        & taskkill.exe /PID $script:task.Id /T /F | Out-Null
        Write-Out "`r`n(parado)`r`n"
    }
})

$btnOpenLast.Add_Click({ if (Test-Path -LiteralPath $lastRun) { Start-Process notepad.exe -ArgumentList "`"$lastRun`"" } else { Write-Out "Todavía no hay last-run.log.`r`n" } })

$btnSaveLast.Add_Click({
    if (-not (Test-Path -LiteralPath $lastRun)) { Write-Out "Todavía no hay last-run.log.`r`n"; return }
    $dir = $runsDir.Text.Trim()
    if (-not $dir) { Write-Out "Elige antes la carpeta de partidas (pestaña Juego).`r`n"; return }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.InitialDirectory = $dir; $dlg.Filter = 'Log (*.log)|*.log'; $dlg.FileName = 'run_1_.log'
    if ($dlg.ShowDialog($form) -eq 'OK') {
        Copy-Item -LiteralPath $lastRun -Destination $dlg.FileName -Force
        Write-Out "Guardado: $($dlg.FileName)`r`n"
    }
})

$btnOpenRuns.Add_Click({ $d = $runsDir.Text.Trim(); if ($d) { New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe -ArgumentList "`"$d`"" } })
$btnOpenRepo.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$repo`"" })
$btnDlss.Add_Click({ Start-Process -FilePath (Join-Path $repo 'Get-NVIDIA-DLSS.cmd') -WorkingDirectory $repo })
$btnFsr.Add_Click({ Start-Process -FilePath (Join-Path $repo 'Get-AMD-FSR.cmd') -WorkingDirectory $repo })
$btnAgility.Add_Click({
    Start-Task 'Instalar Agility' 'powershell.exe' ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $PSScriptRoot 'get-d3d12.ps1'))
})

$form.Add_FormClosing({
    if ($script:task -and -not $script:task.HasExited) {
        $r = [System.Windows.Forms.MessageBox]::Show('Hay una tarea en marcha. ¿Pararla y salir?', 'Defeat-Hazard Manager', 'YesNo')
        if ($r -ne 'Yes') { $_.Cancel = $true; return }
        & taskkill.exe /PID $script:task.Id /T /F | Out-Null
    }
    Save-All
})

Load-All
Update-Status
Write-Out "Defeat-Hazard Manager. Repositorio: $repo`r`n"
[void]$form.ShowDialog()
