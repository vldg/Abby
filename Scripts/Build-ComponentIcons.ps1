[CmdletBinding()]
param(
    # A release of Product.psd1 whose brcc32.exe compiles the resource; the newest by default.
    [string]$DelphiVersion,
    [string]$DelphiBin
)

# Draws the original artwork of the TAbby palette icon at every size, writes the
# resource script Source/Abby.Reg.rc and compiles it with brcc32 into Source/Abby.Reg.dcr,
# which Abby.Reg.pas includes with {$R *.dcr} (Delphi only). The drawing is a white
# invoice sheet with two text lines and a check mark, on an Abby blue rounded square.
# The 24-pixel bitmap serves the palette; its fuchsia lower-left pixel is the
# transparent color, as the IDE expects. The 128-pixel PNG serves previews and the
# DPM and GetIt package metadata. Abby keeps this script instead of the generic one of
# the store templates, whose icons are monograms.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'BuildTools.ps1')
$product = Get-Product
$DelphiVersion = Resolve-DelphiVersion $DelphiVersion
$settings = Get-DelphiSettings $DelphiVersion $DelphiBin
$resourceCompiler = Join-Path $settings.Bin 'brcc32.exe'
if (-not (Test-Path -LiteralPath $resourceCompiler)) { throw "Resource compiler not found: $resourceCompiler" }
$repository = Split-Path -Parent $PSScriptRoot
$pngDirectory = Join-Path $repository 'Resources\ComponentIcons\png'
$bmpDirectory = Join-Path $repository 'Resources\ComponentIcons\bmp'
$sourceDirectory = Join-Path $repository $product.SourceFolder
foreach ($directory in $pngDirectory, $bmpDirectory) {
    $null = New-Item -ItemType Directory -Path $directory -Force
}

Add-Type -AssemblyName System.Drawing
$blue = [System.Drawing.Color]::FromArgb(255, 26, 93, 183)
$blueDark = [System.Drawing.Color]::FromArgb(255, 15, 61, 124)
$paper = [System.Drawing.Color]::White
$line = [System.Drawing.Color]::FromArgb(255, 120, 150, 190)
$check = [System.Drawing.Color]::FromArgb(255, 34, 160, 94)
$transparent = [System.Drawing.Color]::FromArgb(255, 255, 0, 255)

function New-Artwork([int]$Size) {
    # One drawing for every size: a rounded blue square, a white sheet turned
    # slightly towards the top right, two text lines and a check mark.
    $bitmap = New-Object System.Drawing.Bitmap $Size, $Size
    $g = [System.Drawing.Graphics]::FromImage($bitmap)
    $g.SmoothingMode = 'AntiAlias'
    $scale = $Size / 32.0
    $r = [Math]::Max(1, [int](6 * $scale))
    $brushBlue = New-Object System.Drawing.Drawing2D.LinearGradientBrush (
        (New-Object System.Drawing.Point(0, 0)), (New-Object System.Drawing.Point(0, $Size)),
        $blue, $blueDark)
    # Transparent outside the rounded square.
    $g.Clear($transparent)
    $square = New-Object System.Drawing.Drawing2D.GraphicsPath
    $square.AddArc(0, 0, 2 * $r, 2 * $r, 180, 90)
    $square.AddArc($Size - 2 * $r - 1, 0, 2 * $r, 2 * $r, 270, 90)
    $square.AddArc($Size - 2 * $r - 1, $Size - 2 * $r - 1, 2 * $r, 2 * $r, 0, 90)
    $square.AddArc(0, $Size - 2 * $r - 1, 2 * $r, 2 * $r, 90, 90)
    $square.CloseFigure()
    $g.FillPath($brushBlue, $square)
    # The sheet, filling most of the square.
    $margin = [Math]::Max(2, [int](5 * $scale))
    $sheet = New-Object System.Drawing.Rectangle ($margin), ($margin), ($Size - 2 * $margin), ($Size - 2 * $margin)
    $brushPaper = New-Object System.Drawing.SolidBrush $paper
    $rSheet = [Math]::Max(1, [int](2 * $scale))
    $sheetPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $sheetPath.AddArc($sheet.X, $sheet.Y, 2 * $rSheet, 2 * $rSheet, 180, 90)
    $sheetPath.AddArc($sheet.Right - 2 * $rSheet - 1, $sheet.Y, 2 * $rSheet, 2 * $rSheet, 270, 90)
    $sheetPath.AddArc($sheet.Right - 2 * $rSheet - 1, $sheet.Bottom - 2 * $rSheet - 1, 2 * $rSheet, 2 * $rSheet, 0, 90)
    $sheetPath.AddArc($sheet.X, $sheet.Bottom - 2 * $rSheet - 1, 2 * $rSheet, 2 * $rSheet, 90, 90)
    $sheetPath.CloseFigure()
    $g.FillPath($brushPaper, $sheetPath)
    # Two text lines, then the check mark under them.
    $brushLine = New-Object System.Drawing.SolidBrush $line
    $lineHeight = [Math]::Max(1, [int](2 * $scale))
    $inset = [Math]::Max(2, [int](4 * $scale))
    $g.FillRectangle($brushLine, $sheet.X + $inset, $sheet.Y + $inset,
        ($sheet.Width - 2 * $inset), $lineHeight)
    $g.FillRectangle($brushLine, $sheet.X + $inset, $sheet.Y + $inset + 2 * $lineHeight + [int](1 * $scale),
        ([int](($sheet.Width - 2 * $inset) * 0.7)), $lineHeight)
    if ($Size -ge 24) {
        # The check mark as a polyline, invisible below 24 pixels.
        $pen = New-Object System.Drawing.Pen ($check), ([Math]::Max(1.5, 2.5 * $scale))
        $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
        $cx = $sheet.X + $sheet.Width * 0.5; $cy = $sheet.Y + $sheet.Height * 0.62
        $arm = $sheet.Height * 0.16
        $g.DrawPolygon($pen, @(
            (New-Object System.Drawing.PointF ($cx - 1.6 * $arm), ($cy + 0.1 * $arm)),
            (New-Object System.Drawing.PointF ($cx - 0.5 * $arm), ($cy + 1.2 * $arm)),
            (New-Object System.Drawing.PointF ($cx + 1.6 * $arm), ($cy - 1.2 * $arm))
        ))
        $pen.Dispose()
    }
    $g.Dispose()
    $bitmap
}

foreach ($size in 16, 24, 32, 128) {
    $artwork = New-Artwork $size
    $pngPath = Join-Path $pngDirectory "Abby-$size.png"
    # Every PNG carries real alpha, the 24-pixel one too (TABBY_PNG, the high-DPI
    # palette): the fuchsia of the bitmap becomes transparent. Only the BMP keeps it.
    $png = $artwork.Clone()
    for ($y = 0; $y -lt $png.Height; $y++) {
        for ($x = 0; $x -lt $png.Width; $x++) {
            $pixel = $png.GetPixel($x, $y)
            if ($pixel.R -eq 255 -and $pixel.G -eq 0 -and $pixel.B -eq 255) {
                $png.SetPixel($x, $y, [System.Drawing.Color]::FromArgb(0, 255, 255, 255))
            }
        }
    }
    $png.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $png.Dispose()
    if ($size -eq 24) {
        # The palette bitmap: same drawing, written as a classic 24-bit BMP (what
        # brcc32 accepts), with the fuchsia background left where the rounded
        # square does not reach. Its lower-left pixel is the transparent color.
        $bmpPath = Join-Path $bmpDirectory 'TAbby.bmp'
        $width = $artwork.Width; $height = $artwork.Height
        $rowBytes = $width * 3
        $padding = (4 - ($rowBytes % 4)) % 4
        $pixelBytes = ($rowBytes + $padding) * $height
        $stream = [IO.File]::Create($bmpPath)
        $writer = New-Object IO.BinaryWriter $stream
        try {
            # BITMAPFILEHEADER: 'BM', file size, reserved, offset 54.
            $writer.Write([char]'B'); $writer.Write([char]'M')
            $writer.Write([uint32](54 + $pixelBytes)); $writer.Write([uint32]0)
            $writer.Write([uint32]54)
            # BITMAPINFOHEADER: 40 bytes, 24 bpp, no compression.
            $writer.Write([uint32]40); $writer.Write([int32]$width); $writer.Write([int32]$height)
            $writer.Write([uint16]1); $writer.Write([uint16]24)
            $writer.Write([uint32]0); $writer.Write([uint32]$pixelBytes)
            $writer.Write([int32]2835); $writer.Write([int32]2835)
            $writer.Write([uint32]0); $writer.Write([uint32]0)
            $zero = [byte]0
            for ($y = $height - 1; $y -ge 0; $y--) {
                for ($x = 0; $x -lt $width; $x++) {
                    $pixel = $artwork.GetPixel($x, $y)
                    $writer.Write([byte]$pixel.B); $writer.Write([byte]$pixel.G); $writer.Write([byte]$pixel.R)
                }
                for ($p = 0; $p -lt $padding; $p++) { $writer.Write($zero) }
            }
        } finally {
            $writer.Dispose(); $stream.Dispose()
        }
        Write-Host "Palette bitmap ready: Resources\ComponentIcons\bmp\TAbby.bmp"
    }
    $artwork.Dispose()
    Write-Host "Icon ready: Resources\ComponentIcons\png\Abby-$size.png"
}

$rcLines = @(
    '// Generated by Scripts/Build-ComponentIcons.ps1.'
    'TABBY BITMAP "..\Resources\ComponentIcons\bmp\TAbby.bmp"'
    'TABBY16_PNG RCDATA "..\Resources\ComponentIcons\png\Abby-16.png"'
    'TABBY_PNG RCDATA "..\Resources\ComponentIcons\png\Abby-24.png"'
    'TABBY32_PNG RCDATA "..\Resources\ComponentIcons\png\Abby-32.png"'
    'TABBY128_PNG RCDATA "..\Resources\ComponentIcons\png\Abby-128.png"'
)
[IO.File]::WriteAllLines((Join-Path $sourceDirectory 'Abby.Reg.rc'), [string[]]$rcLines, [Text.UTF8Encoding]::new($false))

Push-Location $sourceDirectory
try {
    & $resourceCompiler '-32' '-foAbby.Reg.dcr' 'Abby.Reg.rc'
    if ($LASTEXITCODE -ne 0) { throw 'Resource compilation failed: Abby.Reg.dcr' }
} finally { Pop-Location }
Write-Host 'Palette resource ready: Source\Abby.Reg.dcr'
