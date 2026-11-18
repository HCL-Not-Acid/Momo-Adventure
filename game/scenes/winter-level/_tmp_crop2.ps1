Add-Type -AssemblyName System.Drawing
$src = [System.Drawing.Bitmap]::FromFile('e:/github2026/Momo-Adventure/game/assets/backgrounds/breakable_ice_wall_break.png')
$cands = @(
  @('k1', 192, 432), @('k2', 208, 464), @('k3', 176, 480), @('k4', 224, 416)
)
$outdir = 'e:/github2026/Momo-Adventure/game/scenes/winter-level/_tmp_crops'
foreach ($c in $cands) {
  $name = $c[0]; $x = $c[1]; $y = $c[2]
  $montage = New-Object System.Drawing.Bitmap 48, 48
  $g = [System.Drawing.Graphics]::FromImage($montage)
  $crop = $src.Clone((New-Object System.Drawing.Rectangle $x, $y, 16, 16), $src.PixelFormat)
  for ($i = 0; $i -lt 3; $i++) {
    for ($j = 0; $j -lt 3; $j++) { $g.DrawImage($crop, ($i * 16), ($j * 16)) }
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
