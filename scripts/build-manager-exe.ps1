# Builds Defeat-Hazard-Manager.exe in the repository folder: a small Windows program, with its own icon, that
# opens the manager (scripts\manager.ps1) with no console window. It uses the C# compiler that ships with the
# .NET Framework in every Windows 10 and 11, so nothing is downloaded or installed. The .exe and the .ico are
# git-ignored: run this again after cloning.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-manager-exe.ps1

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $repo 'Defeat-Hazard-Manager.exe'
$ico = Join-Path $repo 'Defeat-Hazard-Manager.ico'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (-not (Test-Path $csc)) { throw "No .NET Framework C# compiler (csc.exe) under $env:WINDIR\Microsoft.NET." }

# The icon: "DH" on a rounded dark square with an orange bar, drawn at 256, 64, 48, 32 and 16 pixels and packed
# as PNG images in one .ico (Windows Vista and later read those).
Add-Type -AssemblyName System.Drawing
function New-IconPng([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $r = [Math]::Max(2, [int]($size * 0.2))
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $r * 2
    $path.AddArc(0, 0, $d, $d, 180, 90); $path.AddArc($size - $d - 1, 0, $d, $d, 270, 90)
    $path.AddArc($size - $d - 1, $size - $d - 1, $d, $d, 0, 90); $path.AddArc(0, $size - $d - 1, $d, $d, 90, 90)
    $path.CloseFigure()
    $g.FillPath((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(14, 16, 21))), $path)
    $bar = [Math]::Max(2, [int]($size * 0.09))
    $g.FillRectangle((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 90, 54))), [int]($size * 0.2), [int]($size * 0.78), [int]($size * 0.6), $bar)
    $font = New-Object System.Drawing.Font('Segoe UI Black', [single]($size * 0.38), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object System.Drawing.StringFormat; $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $rect = New-Object System.Drawing.RectangleF(0, [single](-$size * 0.05), $size, $size)
    $g.DrawString('D', $font, (New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 90, 54))), (New-Object System.Drawing.RectangleF([single](-$size * 0.14), $rect.Y, $size, $size)), $fmt)
    $g.DrawString('H', $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF([single]($size * 0.14), $rect.Y, $size, $size)), $fmt)
    $g.Dispose()
    $ms = New-Object IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    , $ms.ToArray()
}
$sizes = 256, 64, 48, 32, 16
$images = @($sizes | ForEach-Object { , (New-IconPng $_) })
$out = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter($out)
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $png = $images[$i]
    $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$png.Length); $w.Write([uint32]$offset)
    $offset += $png.Length
}
foreach ($png in $images) { $w.Write($png) }
$w.Flush()
[IO.File]::WriteAllBytes($ico, $out.ToArray())

# The program: starts PowerShell on manager.ps1 beside it, hidden, and ends.
$source = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("Defeat-Hazard Manager")]
[assembly: System.Reflection.AssemblyProduct("Defeat-Hazard")]

static class Program {
    [STAThread]
    static void Main() {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "scripts", "manager.ps1");
        if (!File.Exists(script)) {
            MessageBox.Show("No se encuentra " + script + ".\nEl .exe tiene que estar en la carpeta de Defeat-Hazard.", "Defeat-Hazard Manager");
            return;
        }
        var info = new ProcessStartInfo("powershell.exe",
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"");
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        info.WorkingDirectory = dir;
        Process.Start(info);
    }
}
'@
$cs = Join-Path $env:TEMP 'defeat-manager-launcher.cs'
[IO.File]::WriteAllText($cs, $source)
& $csc /nologo /target:winexe /optimize+ "/win32icon:$ico" "/out:$exe" /reference:System.Windows.Forms.dll $cs
if ($LASTEXITCODE -ne 0) { throw "csc failed ($LASTEXITCODE)." }
Remove-Item $cs
Write-Host "Hecho: $exe"
