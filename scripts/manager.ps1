# Defeat-Hazard Manager: una ventana para elegir perfil, compilar, precargar shaders, cambiar ajustes, elegir la
# copia del juego y jugar. PowerShell 5.1 y WPF, que vienen con Windows: no hay nada que instalar.
#
#   Defeat-Hazard-Manager.cmd
#
# Dónde guarda cada cosa (los mismos archivos que ya usan el lanzador y el juego):
#   defeat.toml          game_dir: la carpeta del juego (git no lo sigue)
#   defeat-settings.txt  consola, resolución, DLSS, generación de frames, fps (lo mismo que el menú F1)
#   defeat-manager.txt   perfil elegido, experimentos, interruptores extra y carpeta de partidas (solo del gestor)
#   defeat-claude.txt    el perfil que propone Claude para la próxima partida (si existe, sale el primero)
# Juega y precarga a través de scripts\play-defeat.ps1: todo lo que hace el lanzador sigue igual.
#
# DEFEAT_MANAGER_SHOT=<archivo.png> (y DEFEAT_MANAGER_PAGE=NavHome|NavSettings|NavExp|NavTools|NavLog): dibuja la
# ventana en ese archivo y se cierra, sin guardar nada (para revisarla sin verla).

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

$repo = Split-Path -Parent $PSScriptRoot
$play = Join-Path $PSScriptRoot 'play-defeat.ps1'
$toml = Join-Path $repo 'defeat.toml'
$menuFile = Join-Path $repo 'defeat-settings.txt'
$mine = Join-Path $repo 'defeat-manager.txt'
$claudeFile = Join-Path $repo 'defeat-claude.txt'
$exe = Join-Path $repo 'target\release\defeat-hazard.exe'
$dataDir = Join-Path $env:LOCALAPPDATA 'defeat'
$lastRun = Join-Path $dataDir 'last-run.log'
$shot = $env:DEFEAT_MANAGER_SHOT
New-Item -ItemType Directory -Force $dataDir | Out-Null

# --- Experimentos (docs/experimentos.md) ---------------------------------------------------------------------
$experiments = [ordered]@{
    propias  = @{ Name = 'Texturas fuera del pool'; Switches = 'DEFEAT_POOL_MOST_KB=1024'; Text = 'Las texturas grandes van aparte: la VRAM que se suelta vuelve a Windows. Medido: tarjeta de 9,0 a 6,7 ms por frame.' }
    askfirst = @{ Name = 'Write watch adelantado'; Switches = 'DEFEAT_ASK_FIRST=1'; Text = 'La consulta de memoria cambiada empieza en otro hilo (unos 3 ms de CPU por frame). Sin probar.' }
    split    = @{ Name = 'Envío en dos hilos'; Switches = 'DEFEAT_SUBMIT_SPLIT=1'; Text = 'Prepara un envío a la tarjeta mientras se manda el anterior. Sin probar: si algo parpadea, es este.' }
    clases   = @{ Name = 'Copia de vuelta por clases'; Switches = 'DEFEAT_UNIFIED_BACK=wc,coherent,cpu-only,unknown DEFEAT_WC_PIECES=2 DEFEAT_WC_NO_BACK_PC=1 DEFEAT_WC_NO_BACK_MIN_BYTES=1024'; Text = 'NO USAR: rompe las caras (tanda E). Solo copia al PC lo que la GPU escribe en memoria que el juego lee.' }
    hash64   = @{ Name = 'Texturas revisadas cada 64 frames'; Switches = 'DEFEAT_TEXTURE_HASH_EVERY=64'; Text = 'Las texturas que nadie ha tocado se comprueban cada 64 frames, no cada 8. En otra versión: refrescos de texturas de 18,5 a 4,6 ms por frame.' }
    offline  = @{ Name = 'Huecos en el hilo de envío'; Switches = 'DEFEAT_OFF_LINE=1'; Text = 'Con el envío en dos hilos, el hilo que manda rellena los huecos de los pasos de la tarjeta (unas 11.000 por frame). Solo hace algo junto a "Envío en dos hilos".' }
    insertq  = @{ Name = 'Parche de insertq'; Switches = 'DEFEAT_PATCH_INSERTQ=1'; Text = 'La instrucción de consola que salta unas 2.200 veces por segundo se cambia por un salto a código equivalente, en vez de emularla cada vez.' }
    precomp  = @{ Name = 'Pipelines precompiladas'; Switches = 'DEFEAT_PRECOMPILED=1'; Text = 'Las pipelines que el juego pide como código de consola ya compilado (0x1c8 gráficas y 0x218 de cálculo) se crean con los shaders de su propio paquete, en vez de quedarse sin ellas: dibujos que antes faltaban. De Whiplash-NVIDIA. La primera vez se construye un índice (~20 s).' }
    precompcs = @{ Name = 'Pipelines precompiladas (solo cálculo)'; Switches = 'DEFEAT_PRECOMPILED=compute'; Text = 'Lo mismo pero solo las de cálculo (0x218): para aislar un fallo de imagen de las gráficas. No combinar con la anterior.' }
    huecos   = @{ Name = 'Texturas en los huecos de VRAM'; Switches = 'DEFEAT_TEXTURE_HOLES=1'; Text = 'Cuando no hay sitio para más texturas, las que caben en un hueco libre de los bloques ya hechos se cargan igualmente: no suben la VRAM usada (en Series S había ~1,7 GB de huecos mientras las texturas esperaban). De foxhound. Sin probar.' }
    vramscratch = @{ Name = 'Constantes en la VRAM'; Switches = 'DEFEAT_SCRATCH_VRAM=1'; Text = 'Las constantes y datos de dibujo que los shaders leen cada frame van a la VRAM (GPU upload heaps, necesita Resizable BAR) en vez de a la RAM del PC: la tarjeta no las lee por PCIe.' }
    hdr      = @{ Name = 'HDR'; Switches = 'DEFEAT_HDR=1'; Text = 'Le dice al juego que hay HDR (con el brillo de tu monitor) y la ventana lo muestra en HDR10, con los menús encima a 203 nits. Necesita "Usar HDR" activado en Windows. Probado en Series S y en Series X a 4K. Al empezar, el juego puede pedir pulsar A en una pantalla de HDR.' }
    medidores = @{ Name = 'Medir tarjeta y RAM'; Switches = 'DEFEAT_SIDE_METERS=1'; Text = 'Solo medición: mientras juegas, nvidia-smi apunta lo ocupada que está la tarjeta de verdad typeperf si Windows lee memoria del disco y nvidia-smi dmon el tráfico por PCIe (last-run-gpu.csv, last-run-ram.csv y last-run-pcie.txt).' }
    largos   = @{ Name = 'Apuntar frames largos'; Switches = 'DEFEAT_LONG_FRAMES=100'; Text = 'Solo medición: deja en el log cada frame de más de 100 ms, para saber si los tirones son falta de RAM.' }
    pack     = @{ Name = 'Pool compacto'; Switches = 'DEFEAT_POOL_PACK=1'; Text = 'Las texturas nuevas van al bloque más lleno, para que los vacíos vuelvan a Windows.' }
    mitad    = @{ Name = 'Texturas grandes a la mitad'; Switches = 'DEFEAT_TEXTURE_DROP_MIN=2048'; Text = 'Las de 2048 o más empiezan en su segundo nivel: una cuarta parte de memoria, algo menos nítidas.' }
    niveles  = @{ Name = 'Niveles bajo demanda'; Switches = 'DEFEAT_LEVELS_ON_DEMAND=1 DEFEAT_LEVELS_XOR=1 DEFEAT_LEVELS_FREE=1'; Text = 'Memoria por niveles de textura, devuelta al soltarlos. Arriesgado: puede gastar más.' }
    driver   = @{ Name = 'Shaders del driver en segundo plano'; Switches = 'DEFEAT_D3D12_BACKGROUND=1'; Text = 'Para RTX 50 que van muy lentas: deja al driver optimizar shaders mientras juegas.' }
}

# --- Perfiles ---------------------------------------------------------------------------------------------------
# Console: x | s.  Res: 1440 | 1080to1440 | 4k.  Dlss: dlaa | quality | balanced | performance | off.
# Fg: 0 | 2 | 3 | 4.  Fps: 30 | 40 | 60 | 1000 (sin límite).
$presets = [ordered]@{
    recomendado = @{ Title = 'Recomendado'; Badge = 'EL TUYO'; Icon = [string][char]0x2605
        Text = 'Series X a 1440 con DLSS Calidad, sin generación de frames. El equilibrio de siempre.'
        Console = 'x'; Res = '1440'; Dlss = 'quality'; Fg = '0'; Fps = '1000'; Exp = @('propias') }
    dani = @{ Title = 'Dani Test'; Badge = 'RTX 50'; Icon = [string][char]0x2605
        Text = 'Series S con DLSS Calidad, modelo M (DLSS 4.5) y DLSS Frame Generation 4x (RTX 50, Streamline 2.14.16), con todo lo que ha mejorado el rendimiento: texturas fuera del pool, write watch adelantado, envío en dos hilos, texturas cada 64 frames, huecos en el hilo de envío, insertq. Con expulsión de slots: sin ella las texturas no paran de crecer (12,4 GB a los 20 min) y la generación de frames muere al pasarse de VRAM. Sin HDR y sin el renderer port (en la RTX 5070 de Dani la tarjeta se quedaba esperando a la RAM del PC: de 5 a ~30 fps). Las texturas se quedan en el 85 % del presupuesto de VRAM (no el 90): en la ciudad la VRAM se llenaba y la generación de frames dejaba de dar frames. Precarga los shaders antes.'
        Console = 's'; Res = '1440'; Dlss = 'quality'; Fg = '4'; Fps = '1000'; Exp = @('propias', 'askfirst', 'split', 'hash64', 'offline', 'insertq')
        Extra = 'DEFEAT_DLSS_PRESET=m DEFEAT_PORT_CONSTANTS=0 DEFEAT_PORT_CBV=0 DEFEAT_TEXTURE_ROOM_PERCENT=85' }
    rendimiento = @{ Title = 'Máximo rendimiento'; Badge = 'MÁS FPS'; Icon = [string][char]0x26A1
        Text = 'Series S a 720 con DLSS Calidad. El más fluido: 36 fps medidos en una RTX 3080.'
        Console = 's'; Res = '1440'; Dlss = 'quality'; Fg = '0'; Fps = '1000'; Exp = @('propias') }
    graficos = @{ Title = 'Mejores gráficos'; Badge = 'NITIDEZ'; Icon = [string][char]0x25C6
        Text = 'Series X a 1440 con DLAA: la imagen más limpia, a cambio de unos cuantos fps.'
        Console = 'x'; Res = '1440'; Dlss = 'dlaa'; Fg = '0'; Fps = '1000'; Exp = @('propias') }
    vram = @{ Title = 'Poca VRAM (8 GB)'; Badge = '8 GB'; Icon = [string][char]0x25A3
        Text = 'Series S, texturas grandes a la mitad y pool compacto. Para RTX 4060, 5060 y parecidas.'
        Console = 's'; Res = '1440'; Dlss = 'quality'; Fg = '0'; Fps = '1000'; Exp = @('propias', 'pack', 'mitad') }
    fluidez = @{ Title = 'Fluidez visual'; Badge = 'FRAME GEN'; Icon = [string][char]0x224B
        Text = 'Series S con generación de frames 2x: más imágenes por segundo, pero más latencia y VRAM.'
        Console = 's'; Res = '1440'; Dlss = 'quality'; Fg = '2'; Fps = '1000'; Exp = @('propias') }
    pruebas = @{ Title = 'Pruebas (tanda F)'; Badge = 'EXPERIMENTAL'; Icon = [string][char]0x2697
        Text = 'Recomendado con lo nuevo de CPU (tanda F): envío en dos hilos, write watch adelantado, texturas cada 64 frames, huecos en el hilo de envío y parche de insertq.'
        Console = 'x'; Res = '1440'; Dlss = 'quality'; Fg = '0'; Fps = '1000'; Exp = @('propias', 'askfirst', 'split', 'hash64', 'offline', 'insertq') }
}

# --- Archivos de ajustes: líneas NOMBRE=valor; se conservan las que no tocamos ----------------------------------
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
    if ($shot) { return }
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

# El perfil "Propuesta de Claude": defeat-claude.txt, líneas NOMBRE=valor (TITLE, TEXT, CONSOLE x|s, RES,
# DLSS, FG, FPS, EXPERIMENTS separados por comas, EXTRA con otros DEFEAT_*, RUN con el nombre del log).
if (Test-Path -LiteralPath $claudeFile) {
    $c = Read-Pairs $claudeFile
    $val = { param($k, $d) if ($c.Contains($k) -and $c[$k]) { [string]$c[$k] } else { $d } }
    $presets.Insert(0, 'claude', @{
            Title = & $val 'TITLE' 'Propuesta de Claude'; Badge = 'CLAUDE'; Icon = [string][char]0x2726
            Text = & $val 'TEXT' 'Lo que Claude propone probar en la próxima partida.'
            Console = & $val 'CONSOLE' 'x'; Res = & $val 'RES' '1440'; Dlss = & $val 'DLSS' 'quality'; Fg = & $val 'FG' '0'; Fps = & $val 'FPS' '1000'
            Exp = @((& $val 'EXPERIMENTS' '') -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $experiments.Contains($_) })
            Build = & $val 'BUILD' ''
            Extra = & $val 'EXTRA' ''; Run = & $val 'RUN' ''
        })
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

# --- Interfaz -----------------------------------------------------------------------------------------------------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Defeat-Hazard Manager" Width="1100" Height="780" MinWidth="960" MinHeight="680"
        WindowStartupLocation="CenterScreen" Background="#0E1015" Foreground="#E8EAF0"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#E8EAF0"/>
      <Setter Property="Background" Value="#1E222C"/>
      <Setter Property="BorderBrush" Value="#2E3442"/>
      <Setter Property="Padding" Value="16,9"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.7"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#AEB6C6"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" CornerRadius="8" Padding="12,10">
              <StackPanel Orientation="Horizontal">
                <Border x:Name="bar" Width="3" Height="16" CornerRadius="2" Background="Transparent" Margin="0,0,12,0"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#151820"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="#1A1E27"/>
                <Setter TargetName="bar" Property="Background" Value="#FF5A36"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Pill" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#C9CFDC"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="#171A22" BorderBrush="#2A303C" BorderThickness="1" CornerRadius="17" Padding="16,7">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#4A5263"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="#2A1A17"/>
                <Setter TargetName="b" Property="BorderBrush" Value="#FF5A36"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Foreground" Value="#E8EAF0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Border x:Name="track" Width="40" Height="22" CornerRadius="11" Background="#2A303C" VerticalAlignment="Top" Margin="0,1,14,0">
                <Ellipse x:Name="knob" Width="16" Height="16" Fill="#8A93A6" HorizontalAlignment="Left" Margin="3,0"/>
              </Border>
              <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="track" Property="Background" Value="#FF5A36"/>
                <Setter TargetName="knob" Property="Fill" Value="#FFFFFF"/>
                <Setter TargetName="knob" Property="HorizontalAlignment" Value="Right"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="#2E3442" Margin="1"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="8"/>
          <Setter Property="MinHeight" Value="8"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Track x:Name="PART_Track" IsDirectionReversed="False">
                  <Track.Thumb>
                    <Thumb>
                      <Thumb.Template>
                        <ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="#2E3442" Margin="1"/></ControlTemplate>
                      </Thumb.Template>
                    </Thumb>
                  </Track.Thumb>
                </Track>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>

    <Style x:Key="H1" TargetType="TextBlock"><Setter Property="FontSize" Value="24"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="0,0,0,4"/></Style>
    <Style x:Key="Sub" TargetType="TextBlock"><Setter Property="Foreground" Value="#8A93A6"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,0,0,18"/></Style>
    <Style x:Key="Label" TargetType="TextBlock"><Setter Property="Foreground" Value="#8A93A6"/><Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Margin" Value="0,16,0,8"/></Style>
    <Style x:Key="Box" TargetType="TextBox">
      <Setter Property="Background" Value="#11141A"/><Setter Property="Foreground" Value="#E8EAF0"/>
      <Setter Property="BorderBrush" Value="#2A303C"/><Setter Property="Padding" Value="8,7"/><Setter Property="CaretBrush" Value="#E8EAF0"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="220"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <!-- Barra lateral -->
    <Border Grid.RowSpan="2" Background="#0A0C10" BorderBrush="#1A1E26" BorderThickness="0,0,1,0">
      <DockPanel Margin="16,24,16,18">
        <StackPanel DockPanel.Dock="Top" Margin="8,0,0,30">
          <TextBlock Text="DEFEAT" FontSize="28" FontWeight="Black" Foreground="#FF5A36"/>
          <TextBlock Text="HAZARD" FontSize="28" FontWeight="Black" Margin="0,-10,0,0"/>
          <TextBlock Text="MANAGER" Foreground="#5D6577" FontSize="11" FontWeight="Bold" Margin="2,2,0,0"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="4,0">
          <Border x:Name="ChipGame" CornerRadius="8" Padding="10,6" Margin="0,0,0,6"><TextBlock x:Name="ChipGameText" FontSize="12" FontWeight="SemiBold"/></Border>
          <Border x:Name="ChipBuild" CornerRadius="8" Padding="10,6" Margin="0,0,0,6"><TextBlock x:Name="ChipBuildText" FontSize="12" FontWeight="SemiBold"/></Border>
          <Border CornerRadius="8" Padding="10,6" Background="#151820" Margin="0,0,0,10"><TextBlock x:Name="ChipGpu" FontSize="12" Foreground="#AEB6C6" TextTrimming="CharacterEllipsis"/></Border>
          <TextBlock x:Name="Version" Foreground="#4C5466" FontSize="11" Margin="4,0"/>
        </StackPanel>
        <StackPanel>
          <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" GroupName="nav" Content="Inicio" IsChecked="True"/>
          <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" GroupName="nav" Content="Ajustes"/>
          <RadioButton x:Name="NavExp" Style="{StaticResource Nav}" GroupName="nav" Content="Experimentos"/>
          <RadioButton x:Name="NavTools" Style="{StaticResource Nav}" GroupName="nav" Content="Herramientas"/>
          <RadioButton x:Name="NavLog" Style="{StaticResource Nav}" GroupName="nav" Content="Consola"/>
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- Páginas -->
    <Grid Grid.Column="1" Margin="32,26,24,8">
      <ScrollViewer x:Name="PageHome" VerticalScrollBarVisibility="Auto">
        <StackPanel Margin="0,0,8,0">
          <TextBlock Style="{StaticResource H1}" Text="¿Cómo quieres jugar?"/>
          <TextBlock Style="{StaticResource Sub}" Text="Un clic aplica el perfil. Después puedes retocarlo en Ajustes y Experimentos."/>
          <UniformGrid x:Name="Presets" Columns="3"/>
          <Grid Margin="0,8,8,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border Background="#171A22" CornerRadius="12" Padding="18">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <StackPanel>
                  <TextBlock Text="COPIA DEL JUEGO" Foreground="#8A93A6" FontSize="11" FontWeight="Bold"/>
                  <TextBlock x:Name="GamePath" FontSize="13" Margin="0,8,0,3" TextTrimming="CharacterEllipsis"/>
                  <TextBlock x:Name="GameInfo" Foreground="#8A93A6" FontSize="12"/>
                </StackPanel>
                <Button x:Name="BtnBrowse" Grid.Column="1" Style="{StaticResource Btn}" Content="Cambiar" VerticalAlignment="Center" Margin="10,0,0,0"/>
              </Grid>
            </Border>
            <Border Grid.Column="2" Background="#171A22" CornerRadius="12" Padding="18">
              <StackPanel>
                <TextBlock Text="SE JUGARÁ CON" Foreground="#8A93A6" FontSize="11" FontWeight="Bold"/>
                <TextBlock x:Name="SummaryName" FontSize="15" FontWeight="SemiBold" Margin="0,8,0,3" Foreground="#FF7A5C"/>
                <TextBlock x:Name="Summary" FontSize="12" TextWrapping="Wrap" Foreground="#C9CFDC"/>
              </StackPanel>
            </Border>
          </Grid>
        </StackPanel>
      </ScrollViewer>

      <ScrollViewer x:Name="PageSettings" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
        <StackPanel Margin="0,0,8,0">
          <TextBlock Style="{StaticResource H1}" Text="Ajustes"/>
          <TextBlock Style="{StaticResource Sub}" Text="Lo mismo que el menú F1 del juego (se guarda en defeat-settings.txt)."/>
          <TextBlock Style="{StaticResource Label}" Text="CONSOLA" Margin="0,0,0,8"/>
          <WrapPanel x:Name="GrpConsole"/>
          <TextBlock Style="{StaticResource Label}" Text="RESOLUCIÓN (SERIES X)"/>
          <WrapPanel x:Name="GrpRes"/>
          <TextBlock Style="{StaticResource Label}" Text="DLSS"/>
          <WrapPanel x:Name="GrpDlss"/>
          <TextBlock Style="{StaticResource Label}" Text="GENERACIÓN DE FRAMES"/>
          <WrapPanel x:Name="GrpFg"/>
          <TextBlock Style="{StaticResource Label}" Text="LÍMITE DE FPS"/>
          <WrapPanel x:Name="GrpFps"/>
          <TextBlock Style="{StaticResource Label}" Text="PANTALLA"/>
          <CheckBox x:Name="ChkFpsLine" Style="{StaticResource Toggle}" Content="Contador de fps arriba" Margin="0,0,0,12"/>
          <CheckBox x:Name="ChkFull" Style="{StaticResource Toggle}" Content="Pantalla completa sin bordes"/>
          <Border Background="#151820" CornerRadius="10" Padding="14,10" Margin="0,20,0,0">
            <TextBlock Foreground="#8A93A6" TextWrapping="Wrap" FontSize="12"
                       Text="En Series S la escena va siempre a 720 con DLSS Calidad: los tamaños menores parpadean. La generación de frames baja los fps reales y gasta VRAM; 3x y 4x solo en RTX 50, y en RTX 30 se usa FSR 3 a 2x."/>
          </Border>
        </StackPanel>
      </ScrollViewer>

      <ScrollViewer x:Name="PageExp" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
        <StackPanel Margin="0,0,8,0">
          <TextBlock Style="{StaticResource H1}" Text="Experimentos"/>
          <TextBlock Style="{StaticResource Sub}" Text="Interruptores en prueba (docs/experimentos.md). Apagados no cambian nada."/>
          <StackPanel x:Name="ExpList"/>
          <TextBlock Style="{StaticResource Label}" Text="OTROS INTERRUPTORES  (NOMBRE=valor, separados por espacios)"/>
          <TextBox x:Name="Extra" Style="{StaticResource Box}" FontFamily="Consolas"/>
        </StackPanel>
      </ScrollViewer>

      <ScrollViewer x:Name="PageTools" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
        <StackPanel Margin="0,0,8,0">
          <TextBlock Style="{StaticResource H1}" Text="Herramientas"/>
          <TextBlock Style="{StaticResource Sub}" Text="Logs de las partidas y descargas que se hacen una sola vez."/>
          <TextBlock Style="{StaticResource Label}" Text="CARPETA DE PARTIDAS" Margin="0,0,0,8"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="RunsDir" Style="{StaticResource Box}"/>
            <Button x:Name="BtnRuns" Grid.Column="1" Style="{StaticResource Btn}" Content="Elegir" Margin="8,0,0,0"/>
          </Grid>
          <TextBlock Style="{StaticResource Label}" Text="LOGS"/>
          <WrapPanel>
            <Button x:Name="BtnSaveLast" Style="{StaticResource Btn}" Content="Guardar el último log" Margin="0,0,8,8" Background="#2A1A17" BorderBrush="#FF5A36"/>
            <Button x:Name="BtnOpenLast" Style="{StaticResource Btn}" Content="Abrir el último log" Margin="0,0,8,8"/>
            <Button x:Name="BtnOpenRuns" Style="{StaticResource Btn}" Content="Abrir carpeta de partidas" Margin="0,0,8,8"/>
            <Button x:Name="BtnOpenRepo" Style="{StaticResource Btn}" Content="Abrir carpeta de Defeat-Hazard" Margin="0,0,8,8"/>
          </WrapPanel>
          <TextBlock Style="{StaticResource Label}" Text="DESCARGAS (UNA VEZ)"/>
          <WrapPanel>
            <Button x:Name="BtnDlss" Style="{StaticResource Btn}" Content="DLSS de NVIDIA" Margin="0,0,8,8"/>
            <Button x:Name="BtnFsr" Style="{StaticResource Btn}" Content="FSR 3 de AMD" Margin="0,0,8,8"/>
            <Button x:Name="BtnAgility" Style="{StaticResource Btn}" Content="Direct3D 12 Agility (Windows 10)" Margin="0,0,8,8"/>
          </WrapPanel>
        </StackPanel>
      </ScrollViewer>

      <DockPanel x:Name="PageLog" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top">
          <TextBlock Style="{StaticResource H1}" Text="Consola"/>
          <TextBlock x:Name="TaskState" Style="{StaticResource Sub}" Text="Sin tareas en marcha."/>
        </StackPanel>
        <Border Background="#0A0C10" BorderBrush="#1E222C" BorderThickness="1" CornerRadius="10" Padding="4" Margin="0,0,8,0">
          <TextBox x:Name="Output" Background="Transparent" Foreground="#C9D1E0" BorderThickness="0" IsReadOnly="True"
                   FontFamily="Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"
                   TextWrapping="NoWrap" Padding="8"/>
        </Border>
      </DockPanel>
    </Grid>

    <!-- Barra de acciones -->
    <Border Grid.Column="1" Grid.Row="1" Background="#0A0C10" BorderBrush="#1A1E26" BorderThickness="0,1,0,0" Padding="32,14">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <StackPanel VerticalAlignment="Center" Margin="0,0,16,0">
          <TextBlock x:Name="FootName" FontSize="14" FontWeight="SemiBold" Foreground="#FF7A5C"/>
          <TextBlock x:Name="FootText" FontSize="12" Foreground="#8A93A6" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="BtnStop" Style="{StaticResource Btn}" Content="Parar" Margin="0,0,8,0" IsEnabled="False"/>
          <Button x:Name="BtnBuild" Style="{StaticResource Btn}" Content="Compilar" Margin="0,0,8,0"/>
          <Button x:Name="BtnPreload" Style="{StaticResource Btn}" Content="Precargar shaders" Margin="0,0,14,0"/>
          <Button x:Name="BtnPlay" Style="{StaticResource Btn}" Padding="36,11" FontSize="15" Background="#FF5A36" BorderBrush="#FF7A5C" Foreground="#FFFFFF">
            <StackPanel Orientation="Horizontal"><TextBlock Text="&#x25B6;" Margin="0,0,10,0"/><TextBlock Text="JUGAR" FontWeight="Bold"/></StackPanel>
          </Button>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in $xaml.SelectNodes('//*[@*[local-name()="Name"]]')) {
    $name = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($name) { $ui[$name] = $window.FindName($name) }
}
$icoFile = Join-Path $repo 'Defeat-Hazard-Manager.ico'
if (Test-Path -LiteralPath $icoFile) { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icoFile) }
$bc = New-Object System.Windows.Media.BrushConverter
function Brush([string]$hex) { $bc.ConvertFromString($hex) }

# Grupos de opciones como píldoras: cada RadioButton lleva su valor en Tag.
function Add-Pills($panel, [string]$group, $options) {
    foreach ($o in $options) {
        $r = New-Object System.Windows.Controls.RadioButton
        $r.Style = $window.FindResource('Pill'); $r.GroupName = $group; $r.Content = $o[1]; $r.Tag = $o[0]
        [void]$panel.Children.Add($r)
    }
}
function Get-Pill($panel) { foreach ($r in $panel.Children) { if ($r.IsChecked) { return [string]$r.Tag } }; '' }
function Set-Pill($panel, [string]$value) {
    $hit = $false
    foreach ($r in $panel.Children) { $r.IsChecked = ([string]$r.Tag -eq $value); if ($r.IsChecked) { $hit = $true } }
    if (-not $hit -and $panel.Children.Count) { $panel.Children[0].IsChecked = $true }
}

Add-Pills $ui.GrpConsole 'console' @(@('x', 'Series X  ·  más nítido'), @('s', 'Series S  ·  más fluido'))
Add-Pills $ui.GrpRes 'res' @(@('1440', '2560x1440 nativo'), @('1080to1440', '1080 escalado a 1440'), @('4k', '4K'))
Add-Pills $ui.GrpDlss 'dlss' @(@('dlaa', 'DLAA'), @('quality', 'Calidad'), @('balanced', 'Equilibrado'), @('performance', 'Rendimiento'), @('off', 'Apagado'))
Add-Pills $ui.GrpFg 'fg' @(@('0', 'Apagada'), @('2', '2x'), @('3', '3x  ·  RTX 50'), @('4', '4x  ·  RTX 50'))
Add-Pills $ui.GrpFps 'fps' @(@('30', '30'), @('40', '40'), @('60', '60'), @('1000', 'Sin límite'))

# Experimentos: interruptor, nombre, explicación e interruptores DEFEAT_*.
$expBoxes = @{}
foreach ($k in $experiments.Keys) {
    $e = $experiments[$k]
    $card = New-Object System.Windows.Controls.Border
    $card.Background = Brush '#171A22'; $card.CornerRadius = 10; $card.Padding = '16,12'; $card.Margin = '0,0,0,8'
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle'); $cb.Tag = $k
    $sp = New-Object System.Windows.Controls.StackPanel
    $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $e.Name; $t1.FontWeight = 'SemiBold'; $t1.FontSize = 14
    $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $e.Text; $t2.Foreground = Brush '#8A93A6'; $t2.TextWrapping = 'Wrap'; $t2.Margin = '0,2,0,0'
    $t3 = New-Object System.Windows.Controls.TextBlock; $t3.Text = $e.Switches; $t3.Foreground = Brush '#4C5466'; $t3.FontFamily = 'Consolas'; $t3.FontSize = 11; $t3.TextWrapping = 'Wrap'; $t3.Margin = '0,4,0,0'
    [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2); [void]$sp.Children.Add($t3)
    $cb.Content = $sp
    $card.Child = $cb
    [void]$ui.ExpList.Children.Add($card)
    $expBoxes[$k] = $cb
}

# Tarjetas de perfil.
$cardTemplate = @'
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button">
  <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
          BorderThickness="1.5" CornerRadius="12" Padding="16,14">
    <ContentPresenter/>
  </Border>
  <ControlTemplate.Triggers>
    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#4A5263"/></Trigger>
  </ControlTemplate.Triggers>
</ControlTemplate>
'@
$cardSelected = @'
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button">
  <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
          BorderThickness="1.5" CornerRadius="12" Padding="16,14">
    <ContentPresenter/>
  </Border>
</ControlTemplate>
'@
$tplNormal = [Windows.Markup.XamlReader]::Parse($cardTemplate)
$tplSelected = [Windows.Markup.XamlReader]::Parse($cardSelected)
$presetCards = @{}
foreach ($k in $presets.Keys) {
    $p = $presets[$k]
    $b = New-Object System.Windows.Controls.Button
    $b.Tag = $k; $b.Cursor = 'Hand'; $b.Margin = '0,0,8,8'; $b.Template = $tplNormal
    $b.HorizontalContentAlignment = 'Stretch'; $b.MinHeight = 132
    $sp = New-Object System.Windows.Controls.StackPanel
    $top = New-Object System.Windows.Controls.DockPanel
    $icon = New-Object System.Windows.Controls.TextBlock; $icon.Text = $p.Icon; $icon.FontSize = 22; $icon.Foreground = Brush '#FF5A36'
    $badgeB = New-Object System.Windows.Controls.Border; $badgeB.CornerRadius = 8; $badgeB.Padding = '8,2'; $badgeB.Background = Brush '#232834'
    $badgeB.HorizontalAlignment = 'Right'; $badgeB.VerticalAlignment = 'Center'
    $badge = New-Object System.Windows.Controls.TextBlock; $badge.Text = $p.Badge; $badge.FontSize = 10; $badge.FontWeight = 'Bold'; $badge.Foreground = Brush '#AEB6C6'
    $badgeB.Child = $badge
    [System.Windows.Controls.DockPanel]::SetDock($badgeB, 'Right')
    [void]$top.Children.Add($badgeB); [void]$top.Children.Add($icon)
    $title = New-Object System.Windows.Controls.TextBlock; $title.Text = $p.Title; $title.FontSize = 16; $title.FontWeight = 'SemiBold'; $title.Margin = '0,10,0,4'; $title.Foreground = Brush '#E8EAF0'
    $desc = New-Object System.Windows.Controls.TextBlock; $desc.Text = $p.Text; $desc.TextWrapping = 'Wrap'; $desc.Foreground = Brush '#8A93A6'; $desc.FontSize = 12
    [void]$sp.Children.Add($top); [void]$sp.Children.Add($title); [void]$sp.Children.Add($desc)
    $b.Content = $sp
    [void]$ui.Presets.Children.Add($b)
    $presetCards[$k] = @{ Button = $b; Badge = $badgeB; BadgeText = $badge }
}

# --- Estado ------------------------------------------------------------------------------------------------------
$script:preset = ''
$script:loading = $false

function Show-Preset {
    foreach ($k in $presetCards.Keys) {
        $c = $presetCards[$k]
        $on = $k -eq $script:preset
        $c.Button.Template = if ($on) { $tplSelected } else { $tplNormal }
        $c.Button.Background = Brush $(if ($on) { '#221815' } else { '#171A22' })
        $c.Button.BorderBrush = Brush $(if ($on) { '#FF5A36' } else { '#232834' })
        $c.Badge.Background = Brush $(if ($on) { '#FF5A36' } else { '#232834' })
        $c.BadgeText.Foreground = Brush $(if ($on) { '#FFFFFF' } else { '#AEB6C6' })
    }
}

function Get-Choice {
    @{
        Console = Get-Pill $ui.GrpConsole; Res = Get-Pill $ui.GrpRes; Dlss = Get-Pill $ui.GrpDlss; Fg = Get-Pill $ui.GrpFg; Fps = Get-Pill $ui.GrpFps
        Exp = @($experiments.Keys | Where-Object { $expBoxes[$_].IsChecked })
    }
}

# El perfil que coincide con lo marcado, o '' (personalizado).
function Find-Preset {
    $c = Get-Choice
    foreach ($k in $presets.Keys) {
        $p = $presets[$k]
        if ($ui.Extra.Text.Trim() -ne [string]$p['Extra']) { continue }
        if ($c.Console -ne $p.Console -or $c.Dlss -ne $p.Dlss -or $c.Fg -ne $p.Fg -or $c.Fps -ne $p.Fps) { continue }
        if ($p.Console -eq 'x' -and $c.Res -ne $p.Res) { continue }
        if ((@($c.Exp | Sort-Object) -join ',') -ne (@($p.Exp | Sort-Object) -join ',')) { continue }
        return $k
    }
    ''
}

function Update-Summary {
    if ($script:loading) { return }
    $c = Get-Choice
    $script:preset = Find-Preset
    Show-Preset
    $resName = @{ '1440' = '2560x1440'; '1080to1440' = '1080 a 1440'; '4k' = '4K' }[$c.Res]
    $console = if ($c.Console -eq 's') { 'Series S a 720' } else { "Series X a $resName" }
    $dl = @{ dlaa = 'DLAA'; quality = 'DLSS Calidad'; balanced = 'DLSS Equilibrado'; performance = 'DLSS Rendimiento'; off = 'sin DLSS' }[$c.Dlss]
    if ($c.Console -eq 's' -and $c.Dlss -ne 'off') { $dl = 'DLSS Calidad' }
    $fgText = if ($c.Fg -eq '0') { 'sin generación de frames' } else { "generación de frames $($c.Fg)x" }
    $fpsText = if ($c.Fps -eq '1000') { 'sin límite de fps' } else { "límite de $($c.Fps) fps" }
    $exps = @($c.Exp | ForEach-Object { $experiments[$_].Name })
    $ui.SummaryName.Text = if ($script:preset) { $presets[$script:preset].Title } else { 'Personalizado' }
    $ui.FootName.Text = $ui.SummaryName.Text
    $ui.FootText.Text = "$console  ·  $dl  ·  $fgText" + $(if ($exps.Count) { "  ·  $($exps.Count) experimento$(if ($exps.Count -gt 1) { 's' })" } else { '' })
    $ui.Summary.Text = "$console  ·  $dl  ·  $fgText  ·  $fpsText" +
        $(if ($exps.Count) { "`n" + ($exps -join '  ·  ') } else { '' }) +
        $(if ($ui.Extra.Text.Trim()) { "`n" + $ui.Extra.Text.Trim() } else { '' })
}

function Apply-Preset([string]$k) {
    $p = $presets[$k]
    $script:loading = $true
    Set-Pill $ui.GrpConsole $p.Console; Set-Pill $ui.GrpRes $p.Res; Set-Pill $ui.GrpDlss $p.Dlss; Set-Pill $ui.GrpFg $p.Fg; Set-Pill $ui.GrpFps $p.Fps
    foreach ($e in $expBoxes.Keys) { $expBoxes[$e].IsChecked = $p.Exp -contains $e }
    $ui.Extra.Text = [string]$p['Extra']
    $script:loading = $false
    Update-Summary
    Save-All
}

function Load-All {
    $script:loading = $true
    $m = Read-Pairs $menuFile
    Set-Pill $ui.GrpConsole $(if ($m['DEFEAT_MENU_CONSOLE'] -eq 'series-s') { 's' } else { 'x' })
    Set-Pill $ui.GrpRes ([string]$m['DEFEAT_MENU_RES'])
    Set-Pill $ui.GrpDlss $(if ($m['DEFEAT_MENU_DLSS']) { [string]$m['DEFEAT_MENU_DLSS'] } else { 'quality' })
    $fgv = [string]$m['DEFEAT_MENU_FRAMEGEN']
    Set-Pill $ui.GrpFg $(if ($fgv -eq '1') { '2' } elseif ($fgv) { $fgv } else { '0' })
    $f = [string]$m['DEFEAT_MENU_FPS']
    Set-Pill $ui.GrpFps $(if ($f -in '30', '40', '60') { $f } else { '1000' })
    $ui.ChkFpsLine.IsChecked = $m['DEFEAT_FPS_LINE'] -eq '1'
    $ui.ChkFull.IsChecked = $m['DEFEAT_FULLSCREEN'] -eq '1'
    $me = Read-Pairs $mine
    $on = @(([string]$me['EXPERIMENTS']) -split ',' | Where-Object { $_ })
    foreach ($k in $expBoxes.Keys) { $expBoxes[$k].IsChecked = $on -contains $k }
    $ui.Extra.Text = [string]$me['EXTRA']
    $ui.RunsDir.Text = if ($me['RUNS_DIR']) { $me['RUNS_DIR'] } else { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'RunsGTA' }
    $script:loading = $false
    Update-Summary
}

function Save-All {
    $c = Get-Choice
    $m = [ordered]@{}
    $m['DEFEAT_MENU_CONSOLE'] = if ($c.Console -eq 's') { 'series-s' } else { 'series-x' }
    $m['DEFEAT_MENU_RES'] = $c.Res
    $m['DEFEAT_MENU_DLSS'] = $c.Dlss
    $m['DEFEAT_MENU_FRAMEGEN'] = $c.Fg
    $m['DEFEAT_MENU_FPS'] = $c.Fps
    $m['DEFEAT_FPS_LINE'] = if ($ui.ChkFpsLine.IsChecked) { '1' } else { '' }
    $m['DEFEAT_FULLSCREEN'] = if ($ui.ChkFull.IsChecked) { '1' } else { '' }
    Write-Pairs $menuFile $m '# Saved by the F1 menu; applied over the play settings at every start (an empty value: unset).'
    $me = [ordered]@{}
    $me['PRESET'] = $script:preset
    $me['EXPERIMENTS'] = (@($c.Exp | Sort-Object) -join ',')
    $me['EXTRA'] = $ui.Extra.Text.Trim()
    $me['RUNS_DIR'] = $ui.RunsDir.Text.Trim()
    Write-Pairs $mine $me '# Defeat-Hazard Manager: perfil, experimentos, interruptores extra y carpeta de partidas.'
}

# Los interruptores que van a -More: los de los experimentos marcados y los extra.
function Get-More {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($k in $experiments.Keys) { if ($expBoxes[$k].IsChecked) { $parts.Add($experiments[$k].Switches) } }
    if ($ui.Extra.Text.Trim()) { $parts.Add($ui.Extra.Text.Trim()) }
    ($parts -join ' ').Trim()
}

# Los argumentos del lanzador (`flags`: -PreloadOnly u otros) con los interruptores de -More.
function Get-LaunchArgs([string[]]$flags) {
    $a = @($flags)
    $sw = Get-More
    # La versión con diagnóstico: con BUILD=diag en defeat-claude.txt y ese perfil elegido, o siempre que
    # haya interruptores que solo existen en ella (capturas, pilas, valores vigilados, perfiles).
    $diagOnly = $sw -match 'DEFEAT_(WATCH|STACKS|CAPTURE|DUMP_TARGETS|PROFILE|TIMELINE|DATA_BREAK|CODE_BREAK)='
    if ($diagOnly -or ($script:preset -eq 'claude' -and [string]$presets['claude']['Build'] -eq 'diag')) { $a += @('-Build', 'diag') }
    if ($sw) { $a += @('-More', "`"$sw`"") }
    ($a -join ' ').Trim()
}

function Set-Chip($border, $text, [string]$label, [bool]$ok) {
    $text.Text = $label
    $border.Background = Brush $(if ($ok) { '#13241A' } else { '#2B1618' })
    $text.Foreground = Brush $(if ($ok) { '#5BD68A' } else { '#FF6B6B' })
}

$gpu = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA|AMD|Radeon|Intel' } |
    Select-Object -First 1 -ExpandProperty Name)
function Update-Status {
    $dir = Get-GameDir
    $gameOk = [bool]($dir -and (Test-Path -LiteralPath (Join-Path $dir 'game_scarlett_master.exe')))
    $ui.GamePath.Text = if ($dir) { $dir } else { 'Sin elegir' }
    $ui.GameInfo.Text = if ($gameOk) { 'game_scarlett_master.exe encontrado' } elseif ($dir) { 'En esa carpeta no está game_scarlett_master.exe' } else { 'Elige el game_scarlett_master.exe de tu copia' }
    $dot = [string][char]0x25CF
    Set-Chip $ui.ChipGame $ui.ChipGameText $(if ($gameOk) { "$dot  Juego listo" } else { "$dot  Falta el juego" }) $gameOk
    $built = Test-Path -LiteralPath $exe
    Set-Chip $ui.ChipBuild $ui.ChipBuildText $(if ($built) { "$dot  Compilado  " + (Get-Item -LiteralPath $exe).LastWriteTime.ToString('dd/MM HH:mm') } else { "$dot  Sin compilar" }) $built
    $ui.ChipGpu.Text = if ($gpu) { $gpu } else { 'GPU desconocida' }
    $ui.Version.Text = try { 'versión ' + [string](git -C $repo log -1 --format='%h  ·  %cd' --date='format:%d/%m %H:%M' 2>$null) } catch { '' }
}

# --- Navegación ----------------------------------------------------------------------------------------------------
$pages = [ordered]@{ NavHome = 'PageHome'; NavSettings = 'PageSettings'; NavExp = 'PageExp'; NavTools = 'PageTools'; NavLog = 'PageLog' }
function Show-Page([string]$nav) {
    foreach ($k in $pages.Keys) { $ui[$pages[$k]].Visibility = if ($k -eq $nav) { 'Visible' } else { 'Collapsed' } }
    if (-not $ui[$nav].IsChecked) { $ui[$nav].IsChecked = $true }
}
foreach ($k in $pages.Keys) { $ui[$k].Add_Checked({ param($s, $e) Show-Page $s.Name }) }

# --- Tareas en segundo plano: su salida va a un archivo que la ventana va leyendo -----------------------------------
$script:task = $null
$script:taskLog = $null
$script:taskPos = 0
$script:taskName = ''
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$rule = ([string][char]0x2501) * 3

function Write-Out([string]$text) {
    $ui.Output.AppendText(($text -replace "`r?`n", "`r`n"))
    $ui.Output.ScrollToEnd()
}

function Set-Busy([bool]$busy) {
    foreach ($b in 'BtnBuild', 'BtnPreload', 'BtnPlay') { $ui[$b].IsEnabled = -not $busy }
    $ui.BtnStop.IsEnabled = $busy
}

function Start-Task([string]$name, [string]$file, [string]$arguments) {
    if ($script:task -and -not $script:task.HasExited) {
        [void][System.Windows.MessageBox]::Show('Ya hay una tarea en marcha.', 'Defeat-Hazard Manager')
        return
    }
    $script:taskLog = Join-Path $dataDir ("manager-{0}.log" -f ($name -replace '\W', ''))
    [IO.File]::WriteAllText($script:taskLog, '')
    $script:taskPos = 0
    $script:taskName = $name
    $cmd = "`"$file`" $arguments > `"$($script:taskLog)`" 2>&1"
    Write-Out "`r`n$rule $name $rule`r`n"
    $script:task = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/s', '/c', "`"$cmd`"" -WorkingDirectory $repo -WindowStyle Hidden -PassThru
    $ui.TaskState.Text = "$name en marcha..."
    Set-Busy $true
    Show-Page 'NavLog'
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
            Write-Out ([Text.Encoding]::UTF8.GetString($buf, 0, $n) -replace '\x1b\[[0-9;]*m', '')
        }
    } finally { $fs.Dispose() }
}

$timer.Add_Tick({
    Read-TaskOutput
    if ($script:task -and $script:task.HasExited) {
        $timer.Stop()
        Read-TaskOutput
        $code = $script:task.ExitCode
        $verdict = if ($code -eq 0) { 'hecho' } else { "falló (código $code)" }
        Write-Out "`r`n$rule $($script:taskName): $verdict $rule`r`n"
        $ui.TaskState.Text = "$($script:taskName): $verdict." + $(if ($code -ne 0) { ' Mira las últimas líneas.' } else { '' })
        Set-Busy $false
        $script:task = $null
        Update-Status
    }
})

# --- Acciones -------------------------------------------------------------------------------------------------------
foreach ($k in $presetCards.Keys) { $presetCards[$k].Button.Add_Click({ param($s, $e) Apply-Preset ([string]$s.Tag) }) }
foreach ($g in 'GrpConsole', 'GrpRes', 'GrpDlss', 'GrpFg', 'GrpFps') {
    foreach ($r in $ui[$g].Children) { $r.Add_Checked({ Update-Summary }) }
}
foreach ($k in $expBoxes.Keys) { $expBoxes[$k].Add_Checked({ Update-Summary }); $expBoxes[$k].Add_Unchecked({ Update-Summary }) }
$ui.Extra.Add_TextChanged({ Update-Summary })

$ui.BtnBrowse.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'El ejecutable del juego (game_scarlett_master.exe)'
    $dlg.Filter = 'game_scarlett_master.exe|game_scarlett_master.exe|Ejecutables (*.exe)|*.exe'
    $cur = Get-GameDir
    if ($cur -and (Test-Path -LiteralPath $cur)) { $dlg.InitialDirectory = $cur }
    if ($dlg.ShowDialog($window)) {
        $dir = Split-Path -Parent $dlg.FileName
        if ($dir.StartsWith($repo, [StringComparison]::OrdinalIgnoreCase)) {
            [void][System.Windows.MessageBox]::Show('La copia del juego tiene que estar fuera de la carpeta de Defeat-Hazard: nada del juego entra en el repositorio.', 'Defeat-Hazard Manager')
            return
        }
        Set-GameDir $dir
        Update-Status
    }
})

$ui.BtnRuns.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Carpeta donde guardar los logs de las partidas'
    if ($dlg.ShowDialog() -eq 'OK') { $ui.RunsDir.Text = $dlg.SelectedPath; Save-All }
})

$ui.BtnBuild.Add_Click({
    Save-All
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        [void][System.Windows.MessageBox]::Show('No se encuentra cargo: instala Rust (ver README).', 'Defeat-Hazard Manager')
        return
    }
    Start-Task 'Compilar' 'cargo' 'build --release --locked -p defeat-hazard'
})

$ui.BtnPreload.Add_Click({
    Save-All
    if (-not (Get-GameDir)) { [void][System.Windows.MessageBox]::Show('Primero elige la copia del juego (Inicio).', 'Defeat-Hazard Manager'); return }
    Start-Task 'Precargar shaders' 'powershell.exe' ("-NoProfile -ExecutionPolicy Bypass -File `"$play`" " + (Get-LaunchArgs @('-PreloadOnly')))
})

$ui.BtnPlay.Add_Click({
    Save-All
    if (-not (Get-GameDir)) { [void][System.Windows.MessageBox]::Show('Primero elige la copia del juego (Inicio).', 'Defeat-Hazard Manager'); return }
    # En su propia ventana, por Defeat-Hazard.cmd: ahí se ven sus líneas, se cierra con el juego y se queda
    # abierta si algo falla.
    $launcher = Join-Path $repo 'Defeat-Hazard.cmd'
    $arguments = Get-LaunchArgs @()
    Write-Out "`r`n$rule Jugar $rule`r`nDefeat-Hazard.cmd $arguments`r`n"
    Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/s', '/c', "`"`"$launcher`" $arguments`"" -WorkingDirectory $repo | Out-Null
})

$ui.BtnStop.Add_Click({
    if ($script:task -and -not $script:task.HasExited) {
        & taskkill.exe /PID $script:task.Id /T /F | Out-Null
        Write-Out "`r`n(parado)`r`n"
    }
})

$ui.BtnOpenLast.Add_Click({ if (Test-Path -LiteralPath $lastRun) { Start-Process notepad.exe -ArgumentList "`"$lastRun`"" } else { [void][System.Windows.MessageBox]::Show('Todavía no hay last-run.log.', 'Defeat-Hazard Manager') } })

$ui.BtnSaveLast.Add_Click({
    if (-not (Test-Path -LiteralPath $lastRun)) { [void][System.Windows.MessageBox]::Show('Todavía no hay last-run.log.', 'Defeat-Hazard Manager'); return }
    $dir = $ui.RunsDir.Text.Trim()
    if (-not $dir) { [void][System.Windows.MessageBox]::Show('Elige antes la carpeta de partidas.', 'Defeat-Hazard Manager'); return }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.InitialDirectory = $dir; $dlg.Filter = 'Log (*.log)|*.log'
    $dlg.FileName = if ($script:preset -and $presets[$script:preset]['Run']) { [string]$presets[$script:preset]['Run'] }
        else { 'run_1_' + $(if ($script:preset) { $script:preset } else { 'personalizado' }) + '.log' }
    if ($dlg.ShowDialog($window)) {
        Copy-Item -LiteralPath $lastRun -Destination $dlg.FileName -Force
        Write-Out "Guardado: $($dlg.FileName)`r`n"
        [void][System.Windows.MessageBox]::Show("Guardado en:`n$($dlg.FileName)", 'Defeat-Hazard Manager')
    }
})

$ui.BtnOpenRuns.Add_Click({ $d = $ui.RunsDir.Text.Trim(); if ($d) { New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe -ArgumentList "`"$d`"" } })
$ui.BtnOpenRepo.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$repo`"" })
$ui.BtnDlss.Add_Click({ Start-Process -FilePath (Join-Path $repo 'Get-NVIDIA-DLSS.cmd') -WorkingDirectory $repo })
$ui.BtnFsr.Add_Click({ Start-Process -FilePath (Join-Path $repo 'Get-AMD-FSR.cmd') -WorkingDirectory $repo })
$ui.BtnAgility.Add_Click({ Start-Task 'Instalar Agility' 'powershell.exe' ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $PSScriptRoot 'get-d3d12.ps1')) })

$window.Add_Closing({
    param($s, $e)
    if ($script:task -and -not $script:task.HasExited) {
        $r = [System.Windows.MessageBox]::Show('Hay una tarea en marcha. ¿Pararla y salir?', 'Defeat-Hazard Manager', 'YesNo')
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
        & taskkill.exe /PID $script:task.Id /T /F | Out-Null
    }
    Save-All
})

Load-All
Update-Status
Write-Out "Defeat-Hazard Manager  ·  $repo`r`n"

if ($shot) {
    # Dibuja la ventana (en la página DEFEAT_MANAGER_PAGE) en un PNG y se cierra.
    $window.Add_ContentRendered({
        if ($env:DEFEAT_MANAGER_PAGE) { Show-Page $env:DEFEAT_MANAGER_PAGE }
        if ($env:DEFEAT_MANAGER_PRESET) { $script:loading = $false; Apply-Preset $env:DEFEAT_MANAGER_PRESET }
        $window.UpdateLayout()
        $window.Dispatcher.Invoke([Action] {}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
        $content = $window.Content
        $w = [int]$content.ActualWidth; $h = [int]$content.ActualHeight
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $bg = New-Object System.Windows.Media.DrawingVisual
        $dc = $bg.RenderOpen(); $dc.DrawRectangle((Brush '#0E1015'), $null, (New-Object System.Windows.Rect(0, 0, $w, $h))); $dc.Close()
        $bmp.Render($bg); $bmp.Render($content)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($shot); $enc.Save($fs); $fs.Dispose()
        $window.Close()
    })
}
[void]$window.ShowDialog()
