Add-Type -AssemblyName System.Drawing
foreach ($p in @('e:/github2026/Momo-Adventure/game/assets/backgrounds/breakable_ice_wall.png','e:/github2026/Momo-Adventure/game/assets/backgrounds/breakable_ice_wall_break.png')) {
  $img = [System.Drawing.Image]::FromFile($p)
  Write-Output ("{0}: {1}x{2}" -f (Split-Path $p -Leaf), $img.Width, $img.Height)
  $img.Dispose()
}
