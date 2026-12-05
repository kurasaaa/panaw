# Generates the Android launcher icons from the PANAW logo mark on a white tile.
# Run from the project root:  powershell -File scripts/make-icons.ps1
Add-Type -AssemblyName System.Drawing
$res   = "android/app/src/main/res"
$navy  = [System.Drawing.Color]::White  # tile behind the logo

function RoundRect($g, $brush, $x, $y, $w, $h, $r) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure(); $g.FillPath($brush, $p); $p.Dispose()
}
# Draws the PANAW logo mark (public/img/panaw-mark.png, rendered from panaw-mark.svg) centred; $mark = size in px.
$logo = [System.Drawing.Image]::FromFile((Resolve-Path "trikefair_final/trikefair/public/img/panaw-mark.png"))
function Mark($g, $size, $mark) {
  $o = ($size - $mark) / 2
  $g.DrawImage($logo, [single]$o, [single]$o, [single]$mark, [single]$mark)
}
function NewCanvas($size) {
  $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
  $g.Clear([System.Drawing.Color]::Transparent)
  return @($bmp, $g)
}

$densities = @{ 'mdpi' = 1; 'hdpi' = 1.5; 'xhdpi' = 2; 'xxhdpi' = 3; 'xxxhdpi' = 4 }
foreach ($d in $densities.Keys) {
  $s = $densities[$d]; $dir = "$res/mipmap-$d"
  # adaptive foreground: 108dp canvas, mark inside the 66dp safe zone
  $fg = 108 * $s; $bmp, $g = NewCanvas $fg; Mark $g $fg (54 * $s)
  $bmp.Save("$dir/ic_launcher_foreground.png", [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
  # legacy square icon: 48dp
  $sz = 48 * $s; $bmp, $g = NewCanvas $sz
  RoundRect $g (New-Object System.Drawing.SolidBrush $navy) 0 0 $sz $sz ($sz * 0.18); Mark $g $sz ($sz * 0.84)
  $bmp.Save("$dir/ic_launcher.png", [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
  # legacy round icon
  $bmp, $g = NewCanvas $sz
  $g.FillEllipse((New-Object System.Drawing.SolidBrush $navy), 0, 0, $sz, $sz); Mark $g $sz ($sz * 0.74)
  $bmp.Save("$dir/ic_launcher_round.png", [System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
}
Write-Output "Launcher icons written."
