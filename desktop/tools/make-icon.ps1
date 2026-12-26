# 从 assets\lansend-icon-src.png 生成 Tauri 所需的多尺寸图标
# - 把四角的纯白背景抠成透明（标志本身在中心，不受影响）
# - 输出 16/24/32/48/64/128/256/512 png 与多尺寸 icon.ico（PNG 压缩格式，Vista+ 支持）
param(
  [string]$Src = "C:\Users\Administrator\Doubao\chats\2026-12-25\new-chat-7\assets\lansend-icon-src.png",
  [string]$IconDir = "C:\Users\Administrator\Doubao\chats\2026-12-25\new-chat-7\src-tauri\icons"
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

if (-not (Test-Path -LiteralPath $Src)) { throw "source not found: $Src" }
if (-not (Test-Path -LiteralPath $IconDir)) { throw "icon dir not found: $IconDir" }

$src0 = [System.Drawing.Bitmap]::FromFile((Resolve-Path -LiteralPath $Src).Path)
# 统一到 1024 见方，便于后续缩放
$size = 1024
$base = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g0 = [System.Drawing.Graphics]::FromImage($base)
$g0.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$g0.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$g0.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
$g0.DrawImage($src0, (New-Object System.Drawing.Rectangle(0, 0, $size, $size)))
$g0.Dispose()
$src0.Dispose()

# 四角抠白：每个角取 30% 见方的区域，接近白色的像素置为透明
$corner = [int]($size * 0.3)
$rect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
$data = $base.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$bytes = New-Object byte[] ($data.Stride * $size)
[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
for ($y = 0; $y -lt $size; $y++) {
  $inYBand = ($y -lt $corner) -or ($y -ge ($size - $corner))
  if (-not $inYBand) { continue }
  for ($x = 0; $x -lt $size; $x++) {
    $inXBand = ($x -lt $corner) -or ($x -ge ($size - $corner))
    if (-not $inXBand) { continue }
    $i = $y * $data.Stride + $x * 4
    $b = $bytes[$i]; $gc = $bytes[$i + 1]; $r = $bytes[$i + 2]
    if ($r -ge 244 -and $gc -ge 244 -and $b -ge 244) { $bytes[$i + 3] = 0 }
  }
}
[System.Runtime.InteropServices.Marshal]::Copy($bytes, 0, $data.Scan0, $bytes.Length)
$base.UnlockBits($data)

# 去边缘白边：把半透明白色的 RGB 往外扩一点，避免缩放后出现白晕
for ($y = 0; $y -lt $size; $y++) {
  for ($x = 0; $x -lt $size; $x++) {
    $c = $base.GetPixel($x, $y)
    if ($c.A -lt 255 -and $c.A -gt 0 -and $c.R -gt 240 -and $c.G -gt 240 -and $c.B -gt 240) {
      $base.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($c.A, 107, 75, 255))
    }
  }
}

function Resize-Icon([System.Drawing.Bitmap]$src, [int]$n) {
  $bmp = New-Object System.Drawing.Bitmap($n, $n, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
  $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
  $g.Clear([System.Drawing.Color]::Transparent)
  $g.DrawImage($src, (New-Object System.Drawing.Rectangle(0, 0, $n, $n)))
  $g.Dispose()
  return $bmp
}

$sizes = @(16, 24, 32, 48, 64, 128, 256, 512)
$pngs = @{}
foreach ($n in $sizes) {
  $bmp = Resize-Icon $base $n
  $ms = New-Object System.IO.MemoryStream
  $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
  $pngs[$n] = $ms.ToArray()
  $bmp.Dispose()
  $ms.Dispose()
}

# Tauri 约定的文件名
$map = @{ 32 = "32x32.png"; 64 = "64x64.png"; 128 = "128x128.png"; 256 = "128x128@2x.png"; 512 = "icon.png" }
foreach ($n in $map.Keys) {
  $out = Join-Path $IconDir $map[$n]
  [System.IO.File]::WriteAllBytes($out, $pngs[$n])
}

# Windows Store 尺寸（Tauri 模板里会带，保持可用）
$store = @{ "Square30x30Logo.png" = 30; "Square44x44Logo.png" = 44; "Square71x71Logo.png" = 71; "Square89x89Logo.png" = 89; "Square107x107Logo.png" = 107; "Square142x142Logo.png" = 142; "Square150x150Logo.png" = 150; "Square284x284Logo.png" = 284; "Square310x310Logo.png" = 310; "StoreLogo.png" = 50 }
foreach ($k in $store.Keys) {
  $bmp = Resize-Icon $base ([int]$store[$k])
  $bmp.Save((Join-Path $IconDir $k), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

# 组装 ICO：ICONDIR + ICONDIRENTRY[] + PNG 数据
$icoSizes = @(16, 24, 32, 48, 64, 128, 256)
$ms = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter($ms)
$bw.Write([UInt16]0)             # reserved
$bw.Write([UInt16]1)             # type = icon
$bw.Write([UInt16]$icoSizes.Count)
$offset = 6 + 16 * $icoSizes.Count
foreach ($n in $icoSizes) {
  $len = $pngs[$n].Length
  $bw.Write([Byte]($(if ($n -ge 256) { 0 } else { $n })))  # width
  $bw.Write([Byte]($(if ($n -ge 256) { 0 } else { $n })))  # height
  $bw.Write([Byte]0)             # colors
  $bw.Write([Byte]0)             # reserved
  $bw.Write([UInt16]1)           # planes
  $bw.Write([UInt16]32)          # bpp
  $bw.Write([UInt32]$len)
  $bw.Write([UInt32]$offset)
  $offset += $len
}
foreach ($n in $icoSizes) { $bw.Write($pngs[$n]) }
$bw.Flush()
[System.IO.File]::WriteAllBytes((Join-Path $IconDir "icon.ico"), $ms.ToArray())
$bw.Dispose(); $ms.Dispose()

# 交付用大图
$base.Save((Join-Path (Split-Path -Parent $IconDir) "..\assets\lansend-icon-1024.png"), [System.Drawing.Imaging.ImageFormat]::Png)
$base.Dispose()

Get-ChildItem $IconDir -Filter *.png | Select-Object Name, Length
Get-Item (Join-Path $IconDir "icon.ico") | Select-Object Name, Length
