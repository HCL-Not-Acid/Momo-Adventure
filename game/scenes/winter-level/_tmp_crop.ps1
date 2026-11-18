Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile('e:/github2026/Momo-Adventure/game/assets/backgrounds/breakable_ice_wall.png')
# candidates: name, x, y (16x16 patch)
$cands = @(
  @('b1', 320, 944), @('b2', 288, 992), @('b3', 352, 896), @('b4', 256, 960),
  @('s1', 336, 256), @('s2', 304, 272), @('s3', 368, 240), @('m1', 224, 784)
)
$outdir = 'e:/github2026/Momo-Adventure/game/scenes/winter-level/_tmp_crops'
New-Item -ItemType Directory -Force -Path $outdir | Out-Null
foreach ($c in $cands) {
  $name = $c[0]; $x = $c[1]; $y = $c[2]
  # build 3x3 repeat montage (48x48) then scale x8 -> 384x384
  $montage = New-Object System.Drawing.Bitmap 48, 48
  $g = [System.Drawing.Graphics]::FromImage($montage)
  $crop = $src.Clone((New-Object System.Drawing.Rectangle $x, $y, 16, 16), $src.PixelFormat)
  for ($i = 0; $i -lt 3; $i++) {
    for ($j = 0; $j -lt 3; $j++) {
      $g.DrawImage($crop, ($i * 16), ($j * 16))
    }
  }
  $g.Dispose()
  $big = New-Object System.Drawing.Bitmap 384, 384
  $g2 = [System.Drawing.Graphics]::FromImage($big)
  $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
  $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
  $g2.DrawImage($montage, 0, 0, 384, 384)
  $g2.Dispose()
  $big.Save("$outdir/$name.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $big.Dispose(); $montage.Dispose(); $crop.Dispose()
}
$src.Dispose()
Write-Output 'done'
