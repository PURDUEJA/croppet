# Draws Resources\AppIcon.ico, the same design as scripts/make-icon.swift.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, WindowsBase

function New-Picture([int]$pixels) {
    $visual = New-Object Windows.Media.DrawingVisual
    $dc = $visual.RenderOpen()
    # The Mac icon keeps a wide margin around the tile. Windows icons fill their space.
    $scale = $pixels / 864
    $dc.PushTransform((New-Object Windows.Media.MatrixTransform $scale, 0, 0, $scale, (-80 * $scale), (-80 * $scale)))
    $tile = New-Object Windows.Media.LinearGradientBrush ([Windows.Media.Color]::FromRgb(46, 69, 97)), ([Windows.Media.Color]::FromRgb(23, 33, 51)), 90
    $dc.DrawRoundedRectangle($tile, $null, (New-Object Windows.Rect 100, 100, 824, 824), 186, 186)
    $draw = {
        param($path, $brush, $width)
        $pen = New-Object Windows.Media.Pen $brush, $width
        $pen.StartLineCap = $pen.EndLineCap = 'Round'
        $pen.LineJoin = 'Round'
        $dc.DrawGeometry($null, $pen, [Windows.Media.Geometry]::Parse($path))
    }
    & $draw 'M402 272H272V402M622 272H752V402M402 752H272V622M622 752H752V622' ([Windows.Media.Brushes]::White) 50
    $red = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromRgb(255, 82, 69))
    & $draw 'M392 632 632 392M462 392H632V562' $red 62
    $dc.Close()
    $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap $pixels, $pixels, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = New-Object IO.MemoryStream
    $encoder.Save($stream)
    , $stream.ToArray()
}

$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pictures = $sizes | ForEach-Object { , (New-Picture $_) }
$file = New-Object IO.BinaryWriter ([IO.File]::Create((Join-Path (Split-Path $PSScriptRoot) 'Resources\AppIcon.ico')))
$file.Write([uint16]0); $file.Write([uint16]1); $file.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $side = [byte]($sizes[$i] % 256)  # 0 means 256.
    $file.Write($side); $file.Write($side); $file.Write([uint16]0)
    $file.Write([uint16]1); $file.Write([uint16]32)
    $file.Write([uint32]$pictures[$i].Length); $file.Write([uint32]$offset)
    $offset += $pictures[$i].Length
}
$pictures | ForEach-Object { $file.Write([byte[]]$_) }
$file.Close()
