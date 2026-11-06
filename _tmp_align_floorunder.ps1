# Temp script: move Floor_under instances under Test_Collision/Floors down 4px, skip aligned ones
$ErrorActionPreference = 'Stop'
$p = 'e:\github2026\Momo-Adventure\game\scenes\forest_level\level_forest.tscn'
$enc = New-Object System.Text.UTF8Encoding($false)
$lines = [System.IO.File]::ReadAllLines($p)

# 1) RectangleShape2D id -> size.y
$shapes = @{}
for ($i = 0; $i -lt $lines.Length - 1; $i++) {
    if ($lines[$i] -match '^\[sub_resource type="RectangleShape2D" id="([^"]+)"\]') {
        $sid = $Matches[1]
        if ($lines[$i + 1] -match '^size = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
            $shapes[$sid] = [double]$Matches[2]
        }
    }
}
Write-Output "shapes=$($shapes.Count)"

# 2) collect all collision top edges under Test_Collision/Floors
$tops = New-Object System.Collections.Generic.List[double]
for ($i = 0; $i -lt $lines.Length; $i++) {
    if ($lines[$i] -match '^\[node name="CollisionShape2D".*parent="Test_Collision/Floors/[^"]+"') {
        $posY = [double]::NaN; $sid = ''
        for ($j = $i + 1; $j -lt [Math]::Min($i + 6, $lines.Length); $j++) {
            if ($lines[$j] -match '^position = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') { $posY = [double]$Matches[2] }
            if ($lines[$j] -match '^shape = SubResource\("([^"]+)"\)$') { $sid = $Matches[1]; break }
        }
        if ($sid -ne '' -and $shapes.ContainsKey($sid) -and -not [double]::IsNaN($posY)) {
            $tops.Add($posY - $shapes[$sid] * 0.5) | Out-Null
        }
    }
}
Write-Output "tops=$($tops.Count)"

# 3) iterate Floor_under instances
$moved = 0; $skipped = 0; $headers = 0; $noY = 0
$pending = $false; $yIdx = -1; $x = ''; $y = 0.0; $sy = 0.1

function Flush-Node {
    if (-not $script:pending) { return }
    if ($script:yIdx -lt 0) { $script:noY++; $script:pending = $false; return }
    $vtop = $script:y - 113.0 * $script:sy
    $aligned = $false
    foreach ($t in $script:tops) {
        if ([Math]::Abs($vtop - $t) -le 2.0) { $aligned = $true; break }
    }
    if ($aligned) {
        $script:skipped++
        Write-Output ("SKIP  line " + ($script:yIdx + 1) + "  y=" + $script:y)
    } else {
        $ny = $script:y + 4
        $script:lines[$script:yIdx] = 'position = Vector2(' + $script:x + ', ' + $ny + ')'
        $script:moved++
        Write-Output ("MOVE  line " + ($script:yIdx + 1) + "  y=" + $script:y + " -> " + $ny)
    }
    $script:pending = $false; $script:yIdx = -1
}

for ($i = 0; $i -lt $lines.Length; $i++) {
    $ln = $lines[$i]
    if ($ln -match '^\[node name="[^"]+" parent="Test_Collision/Floors/[^"]+"[^\n]*instance=ExtResource\("14_ypel1"\)\]') {
        $headers++
        Write-Output ("HDR i=$i yIdx=$yIdx")
        Flush-Node
        $pending = $true; $yIdx = -1; $sy = 0.1
        Write-Output ("SET pending=$pending yIdx=$yIdx")
    }
    elseif ($pending -and $ln -match '^position = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
        $x = $Matches[1]; $y = [double]$Matches[2]; $yIdx = $i
        Write-Output ("POS i=$i y=$y")
    }
    elseif ($pending -and $ln -match '^scale = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
        $sy = [double]$Matches[2]
        Write-Output ("SCALE before flush: scriptPending=$script:pending scriptYIdx=$script:yIdx")
        Flush-Node
    }
    elseif ($ln -match '^\[') {
        Flush-Node
    }
}
Flush-Node

[System.IO.File]::WriteAllLines($p, $lines, $enc)
Write-Output "headers=$headers moved=$moved skipped=$skipped noY=$noY"
