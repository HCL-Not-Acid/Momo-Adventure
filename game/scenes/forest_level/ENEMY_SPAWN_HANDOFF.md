# 第一关（new_forest.tscn）敌人刷怪机制说明

> 本文描述**当前实际生效**的刷怪机制，取代早期基于 `Enemy/Single`、`Enemy/Group`、`Enemy/Boss` Marker2D 点位的设计稿。
> 以代码为准：`game/scenes/forest_level/enemy_spawner.gd`（刷怪器）与 `game/scenes/integration/forest_player_enemy_test.gd`（相机状态机/触发调度）。

## 1. 场景与脚本归属

- 关卡地图：`res://scenes/forest_level/new_forest.tscn`
  - 其中 `Enemy` 节点（`Node2D`，`new_forest.tscn:234`）挂载 `res://scenes/forest_level/enemy_spawner.gd`，即第一关的刷怪器。
- 第一关正式入口：`res://scenes/integration/forest_player_enemy_test.tscn`（`level_select.gd:16` 的 `LEVEL_SCENES[1]`）。
  - 其脚本 `forest_player_enemy_test.gd` 预加载 `new_forest.tscn`，实例化后取 `Enemy` 节点作为 `_enemy_spawner`（`forest_player_enemy_test.gd:118-120`），相机状态机通过接口驱动它刷怪。
- 点位说明：`new_forest.tscn` 里保留 `Enemy/Single (E01..E08)`、`Enemy/Group (G01..G09)`、`Enemy/Boss (BossTrigger / BossBorn)` 等 Marker2D。当前普通敌人与 Boss 流程由下面的「战斗房间表」驱动（`Group`/`Boss` 点位不参与刷怪）；**`Enemy/Single` 的 8 个点位则用于固定放置藤蔓投手**（见第 4 节）。这些点位的当前坐标见第 7 节。

## 2. 总体流程

1. **开局**：`enemy_spawner._ready()` 等一帧 physics_frame，取 `players` 组第一个节点为 `player`，查找掉落目标 `drop_target`（`drop_spawner` 组或 `DropSpawner` 节点），初始化房间状态，然后在 `Enemy/Single` 的 8 个点位一次性固定生成 8 只藤蔓投手（不随进房激活、不移动，一直待在原地），最后固定生成 1 只苔藓团子（`moss_pet`，x=500、地面 y≈328，出生点位于开局画面内）。
2. **引导双人**：玩家击败开局苔藓团子、捡蛋孵化出玩家二后，整合并入房间推进（未孵化前相机状态机不触发房间，`_has_partner_formed()` 为 false）。
3. **进房触发**：玩家1 `x >= 房间.trigger_x`，且玩家1与玩家2（含孵化中的蛋）都在新房画面安全区内时，相机状态机进入 `TRANSITION_IN`，三次 Hermite 缓动把固定机位移到房间的 `(cam_x, cam_y)`。
4. **锁定激活**：相机到达 `LOCKED` 时调用 `_enemy_spawner.call("activate_room", room_index, cam_transition_to)`（`forest_player_enemy_test.gd:352-353`）。刷怪器据此排好普通敌人的画外生成队列；单房间的 `Enemy/Single` 固定藤蔓已在开局生成并归属本房间 `live`，此处不再重复生成。
5. **逐个入画**：`_update_active_room(delta)` 每帧按间隔 `SPAWN_GAP` 从队列逐个生成普通敌人，落点全在镜头视野边缘之外，敌人靠移动自己走进画面。生成时把 `drop_requested` 接到 `drop_target.spawn`，并按 `enemy_speed_scale` 提高移速。
6. **清怪判定**：`is_room_clear(room_index)` 为「已激活 + 待生成队列空 + 存活列表无 hp>0 敌人（含藤蔓投手）」。整合场景据此结束战斗态、放行左右闸门并继续探索。未入画的敌人不会主动攻击（由 `enemy_engagement.gd` 处理）。

## 3. 战斗房间表 ROOMS（共 7 间，按前进顺序）

视口 640×360、镜头 zoom 0.75、offset=(0,-80)：可视宽 853.33（半宽 426.67），可视高 480.0。
每个房间字段：`cam_x/cam_y` 固定机位、`trigger_x` 玩家1触发横坐标（也是 Single 点位归属区间的下界）、`highs` 本房高台段索引（仅作地形记录，不再用于藤蔓投手生成）、`ground_enemies` 普通敌人上限、`spawn_left/spawn_right` 画外刷怪带 `[x_min, x_max, 参考地面y]`（空数组表示该侧无可用实地），可选 `only_slimes` / `boar_allowed`。

| # | 名称 | cam (x,y) | trigger_x | highs | ground_enemies | 特殊标记 | spawn_left | spawn_right |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | R01_start_meadow | (1000, 280) | 690 | [0,1] | 4 | only_slimes | [64, 540, 328] | [1548, 1660, 264] |
| 2 | R02_vine_steps | (1950, 250) | 1610 | [2,3] | 4 | — | [1200, 1436, 328] | [2408, 2796, 264] |
| 3 | R03_high_road | (3410, 200) | 3048 | [4,5,6] | 7 | — | [2500, 2790, 264] | [3968, 4040, 200] |
| 4 | R04_sky_terraces | (4320, 190) | 4000 | [7,8] | 6 | boar_allowed | [3764, 3838, 264] | [4776, 4800, 54] |
| 5 | R05_bridge_gate | (5160, 210) | 4860 | [9,10] | 7 | boar_allowed | 无 | [5618, 5692, 200] |
| 6 | R06_high_canopy | (6100, 250) | 6100 | [11,12,13] | 8 | boar_allowed | [5560, 5640, 200] | [6564, 6636, 392] |
| 7 | R07_last_gate | (8050, 215) | 7705 | [14,15,16] | 8 | boar_allowed | [7504, 7590, 328] | [8510, 8596, 264] |

高台段 `HIGH_SEGMENTS`（17 段，`[x0, x1, 顶面y]`）：
`[772,890,256] [996,1178,96] [1732,1914,224] [1988,2122,160] [3076,3290,128] [3396,3562,32] [3588,3738,160] [4100,4218,128] [4228,4394,0] [5028,5146,144] [5156,5338,48] [5748,5914,0] [5924,6042,96] [6212,6426,160] [7796,7930,96] [7972,8130,150] [8146,8370,54]`

## 4. 敌人构成规则

**Single 固定藤蔓投手（固定炮台，不随机、不随进房激活）**：游戏开始时（`_ready()`）就在 `Enemy/Single` 的每个 Marker2D 位置固定生成一只藤蔓投手（`_spawn_all_single_vines()`），一直待在原地，不再按高台随机挑选，也不等玩家走近或相机锁房才出现。房间按 `trigger_x` 区间认领自己名下的 Single 点位：房间 `i` 认领 `[ROOMS[i].trigger_x, ROOMS[i+1].trigger_x)`（最后一间到无穷，x 小于第一间 `trigger_x` 时归入第一间），因此每个 Single 点位恰好归属一个房间，并计入该房间 `live` 列表参与清怪判定。出生点以 Marker 的 y 为脚底位置，上抬 `FOOT_LIFT["vine"]=24` 后靠重力落稳。

| 房间 | trigger_x 区间 | 认领的 Single 点位（x） |
| --- | --- | --- |
| R01 | [690, 1610) | E01 (1088) |
| R02 | [1610, 3048) | E02 (1840) |
| R03 | [3048, 4000) | E03 (3232)、E04 (3600) |
| R04 | [4000, 4860) | E05 (4544) |
| R05 | [4860, 6100) | E06 (5136) |
| R06 | [6100, 7705) | E07 (6272) |
| R07 | [7705, ∞) | E08 (8208) |

**普通敌人队列**（`_build_room_spawn_list()`）：

- **史莱姆**：每个可用侧各 1~2 只（每侧出 2 只的概率 `SLIME_TWO_CHANCE=0.5`，两侧都会出现），整房总数上限 `SLIME_MAX_COUNT=4`，也不超过 `ground_enemies`。`only_slimes` 房间（R01）只出史莱姆，总数即史莱姆数。
- **野猪**：只在 `boar_allowed` 房间（第 4~7 间）出现，一般 2~3 只、最多 `BOAR_MAX_COUNT=4` 只（2 只 45%、3 只 40%、4 只 15%，再按剩余名额 clamp 到 `[BOAR_MIN_COUNT=2, min(4, extra)]`）。
- **孢子菇**：非史莱姆的非野猪名额全部补孢子菇。因此第 2、3 间只有史莱姆 + 孢子菇，第 4~7 间为史莱姆 + 野猪 + 孢子菇。
- **分侧**：史莱姆按侧固定分配；其余普通敌人按 `LEFT_SPAWN_CHANCE=0.65` 分到左右（左侧概率略高），只有一侧可用时（如第 5 间）全走该侧。
- **落点约束**：每侧从靠画面边缘一侧按 `SPAWN_SPACING=26` 排开（越靠边缘越先生成、先入画），两侧按离边缘名次交错生成。落点需同时满足：完全在镜头外（距边缘 ≥ `SPAWN_EDGE_CLEAR=28`）、落在 `spawn_left/spawn_right` 刷怪带内、是平地（中心与左右 12px 高差 ≤12，斜坡/台阶跳过）、与参考地面 y 高差 ≤ `SPAWN_MAX_HEIGHT_DIFF=100`；先按偏移试探，再按 6px 扫描兜底。
- **生成节奏**：`SPAWN_START_DELAY=0.2` 秒后出第一只，之后每 `SPAWN_GAP=0.55` 秒出一只。

**敌人类型与出生上抬 `FOOT_LIFT`**（生成点 y = 落地地面 y − FOOT_LIFT，靠重力落稳）：

| kind | 预制体 | FOOT_LIFT |
| --- | --- | --- |
| spore | `res://scenes/enemies/spore_enemy.tscn` | 34.0 |
| slime | `res://scenes/enemies/slime_enemy.tscn` | 18.0 |
| boar | `res://scenes/enemies/boar_enemy.tscn` | 24.0 |
| vine | `res://scenes/enemies/vine_lobber_enemy.tscn` | 24.0 |
| moss_pet | `res://scenes/enemies/pet_moss_enemy.tscn` | 18.0 |
| fox | `res://scenes/enemies/fox_spirit_enemy.tscn` | 18.0（预留，当前房间表未使用） |

射线只打地形层 `GROUND_MASK=2`（layer 2），避开玩家（layer 1）与左右墙。生成节点命名 `P<serial>_<kind>_<serial>`。

## 5. 可导出参数与对外接口

导出参数（`enemy_spawner.gd`）：
- `enable_debug_print = true`：打印房间锁定与每次生成的 `[Spawner]` 日志。
- `enemy_speed_scale = 1.5`：生成时把敌人的 `move_speed` / `chase_speed` / `patrol_speed` 乘此系数，让画外走入不至于太慢。
- `rng_seed = 0`：0 表示每次随机；非 0 固定随机种子（调试/测试用，也可运行时调 `set_seed(value)`）。

供相机状态机 / 测试调用的接口：
- `get_room_count() -> int`、`get_room(room_index) -> Dictionary`：读房间表。
- `activate_room(room_index, cam_pos)`：相机锁定到固定机位时排好该房间普通敌人的画外生成队列（重复调用同一房间幂等）；固定藤蔓已在开局生成。
- `is_room_clear(room_index) -> bool`：该房间是否清空（闸门/相机状态机使用）。
- `is_wave_active() -> bool`、`room_live_enemies(room_index) -> Array`、`live_enemies_in_view() -> int`：状态查询（兼容旧接口 / 调试）。
- `set_seed(value: int)`：重设随机种子。

## 6. 相关文件

- 刷怪器：`game/scenes/forest_level/enemy_spawner.gd`
- 相机状态机 / 触发与闸门：`game/scenes/integration/forest_player_enemy_test.gd`（`_try_start_room_transition` / `_update_camera_transition` / `_is_current_room_clear` / `_apply_room_gates`）
- 地图：`game/scenes/forest_level/new_forest.tscn`（`Enemy` 节点挂刷怪器；旧 Marker2D 点位已不再使用）
- 未入画不攻击：`game/scenes/enemies/enemy_engagement.gd`
- 掉落生成：`game/scenes/combat/drop_spawner.gd`（`drop_requested` → `spawn`）

## 7. 场景内 Marker2D 点位清单（当前坐标）

`Enemy` 父节点无位移，下列坐标即场景本地 = 全局。其中 `Enemy/Single` 的 8 个点位用于固定放置藤蔓投手（见第 4 节），`Enemy/Group` 与 `Enemy/Boss` 点位当前不参与刷怪，仅作场景记录。父节点：`Enemy/Single`、`Enemy/Group`、`Enemy/Boss`；`Enemy/Player2` 为玩家2出生点。

| 分组 | 点位 | 当前坐标 (x, y) | 相对旧版变动 |
| --- | --- | --- | --- |
| Single | E01 | (1088, 64) | — |
| Single | E02 | (1840, 192) | — |
| Single | E03 | (3232, 96) | 原 (3200, 96)，x +32 |
| Single | E04 | (3600, 128) | — |
| Single | E05 | (4544, 128) | 原 (4544, 96)，y +32 |
| Single | E06 | (5136, 112) | 原 (5104, 112)，x +32 |
| Single | E07 | (6272, 128) | 原 (6336, 128)，x −64 |
| Single | E08 | (8208, 32) | 原 (8256, 16)，x −48、y +16 |
| Group | G01 | (704, 288) | 旧文档记 (672, 288)，场景实际一直是 (704, 288) |
| Group | G02 | (1904, 288) | — |
| Group | G03 | (2432, 224) | — |
| Group | G04 | (3328, 224) | — |
| Group | G05 | (4736, 224) | — |
| Group | G06 | (5248, 224) | — |
| Group | G07 | (6272, 288) | — |
| Group | G08 | (6912, 320) | — |
| Group | G09 | (8192, 224) | — |
| Boss | BossTrigger | (9088, 96) | — |
| Boss | BossBorn | (9904, 96) | — |
| 直属 | Player2 | (512, 288) | — |

> 本次仅 `Enemy/Single` 下的 E03、E05、E06、E07、E08 五个点位移动；`Enemy/Group`、`Enemy/Boss` 坐标未变。
