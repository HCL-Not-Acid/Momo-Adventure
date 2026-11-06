# 临时脚本：Test_Collision/Floors 下 Floor_under 实例 y+4（已与碰撞顶对齐的跳过）
$ErrorActionPreference = 'Stop'
$p = 'e:\github2026\Momo-Adventure\game\scenes\forest_level\level_forest.tscn'
$enc = New-Object System.Text.UTF8Encoding($false)
$lines = [System.IO.File]::ReadAllLines($p)

# 1) RectangleShape2D id -> size.y
$shapes = @{}
for ($i = 0; $i -lt $lines.Length - 1; $i++) {
    if ($lines[$i] -match '^\[sub_resource type="RectangleShape2D" id="([^"]+)"\]') {
        if ($lines[$i + 1] -match '^size = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
            $shapes[$Matches[1]] = [double]$Matches[2]
        }
    }
}

# 2) 收集 Test_Collision/Floors 下所有碰撞顶边 y
$tops = New-Object System.Collections.Generic.List[double]
for ($i = 0; $i -lt $lines.Length; $i++) {
    if ($lines[$i] -match '^\[node name="CollisionShape2D"[^\n]*parent="(Test_Collision/Floors/[^"]+)"') {
        $posY = [double]::NaN; $shapeId = ''
        for ($j = $i + 1; $j -lt [Math]::Min($i + 6, $lines.Length); $j++) {
            if ($lines[$j] -match '^position = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') { $posY = [double]$Matches[2] }
            if ($lines[$j] -match '^shape = SubResource\("([^"]+)"\)$') { $shapeId = $Matches[1]; break }
        }
        if ($shapeId -ne '' -and $shapes.ContainsKey($shapeId) -and -not [double]::IsNaN($posY)) {
            $tops.Add($posY - $shapes[$shapeId] * 0.5)
        }
    }
}
Write-Output ("collision tops: " + (($tops | Sort-Object) -join ', '))

# 3) 遍历 Floors 下的 Floor_under 实例，判定是否已对齐
$moved = 0; $skipped = 0
$pending = $false; $yIdx = -1; $x = 0.0; $y = 0.0; $sy = 0.1; $hasScale = $false

function Flush-Node {
    if ($script:pending -and $script:yIdx -ge 0) {
        $vtop = $script:y - 113.0 * $script:sy
        $aligned = $false
        foreach ($t in $script:tops) {
            if ([Math]::Abs($vtop - $t) -le 2.0) { $aligned = $true; break }
        }
        if ($aligned) {
            $script:skipped++
            Write-Output ("SKIP  line " + ($script:yIdx + 1) + "  y=" + $script:y + " vtop=" + [Math]::Round($vtop, 1))
        } else {
            $ny = $script:y + 4
            $script:lines[$script:yIdx] = 'position = Vector2(' + $script:x + ', ' + $ny + ')'
            $script:moved++
            Write-Output ("MOVE  line " + ($script:yIdx + 1) + "  y=" + $script:y + " -> " + $ny + "  vtop=" + [Math]::Round($vtop, 1))
        }
    }
    $script:pending = $false; $script:yIdx = -1
}

for ($i = 0; $i -lt $lines.Length; $i++) {
    $ln = $lines[$i]
    if ($ln -match '^\[node name="([^"]+)" parent="(Test_Collision/Floors/[^"]+)" [^\n]*instance=ExtResource\("14_ypel1"\)\]') {
        Flush-Node
        $pending = $true; $yIdx = -1; $sy = 0.1; $hasScale = $false
    }
    elseif ($pending -and $ln -match '^position = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
        $x = $Matches[1]; $y = [double]$Matches[2]; $yIdx = $i
    }
    elseif ($pending -and $ln -match '^scale = Vector2\((-?[\d.]+), (-?[\d.]+)\)$') {
        $sy = [double]$Matches[2]; $hasScale = $true
        Flush-Node
    }
    elseif ($ln -match '^\[') {
        Flush-Node
    }
}
Flush-Node

[System.IO.File]::WriteAllLines($p, $lines, $enc)
Write-Output "moved=$moved skipped=$skipped"
