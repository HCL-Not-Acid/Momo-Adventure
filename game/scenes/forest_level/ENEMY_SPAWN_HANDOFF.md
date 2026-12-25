# 第一关（new_forest.tscn）敌人刷怪机制说明

> 本文描述**当前实际生效**的刷怪机制，以代码为准：`scenes/forest_level/enemy_spawner.gd`（刷怪器）与 `scenes/integration/forest_player_enemy_test.gd`（相机状态机/触发调度）。

## 1. 场景与脚本归属

- 关卡地图：`res://scenes/forest_level/new_forest.tscn`
  - `Enemy` 节点（`Node2D`）挂载 `res://scenes/forest_level/enemy_spawner.gd`，即第一关刷怪器。
  - `Enemy/Room` 下的 `Marker2D` 点位（当前 `G01..G06` 共 6 个）决定运行时房间表 `_rooms`：每个点位就是一间房的固定机位中心。
  - `Enemy/Single` 下的 `E01..E08` 共 8 个点位用于开局固定放置藤蔓投手。
  - `Enemy/Boss` 的 `BossTrigger / BossBorn` 决定关卡末端 Boss 触发点与出生点。
- 第一关正式入口：`res://scenes/integration/forest_player_enemy_test.tscn`（`level_select.gd` 的 `LEVEL_SCENES[1]`）。
  - 其脚本 `forest_player_enemy_test.gd` 预加载 `new_forest.tscn`，实例化后取 `Enemy` 节点作为 `_enemy_spawner`，相机状态机通过接口驱动刷怪。

## 2. 总体流程

1. **开局**：`enemy_spawner._ready()` 等一帧 physics_frame，取 `players` 组第一个节点为 `player`，查找掉落目标 `drop_target`；按 `Enemy/Room` 点位构建房间表 `_rooms`（当前 6 间），初始化房间状态；在 `Enemy/Single` 的 8 个点位一次性固定生成 8 只藤蔓投手（不随进房激活、不移动，一直待在原地，按 `trigger_x` 区间归属各自房间的 `live`，参与清怪判定）；最后固定生成 1 只苔藓团子（`moss_pet`，x=500、地面 y≈328，位于开局画面内）。
2. **引导双人**：玩家击败开局苔藓团子、捡蛋孵化出玩家二后，整合场景才允许触发房间（`_has_partner_formed()`）。
3. **进房触发**：玩家1 `x >= 房间.trigger_x`，且玩家1与玩家2（含孵化中的蛋）都在新房画面安全区内时，相机进入 `TRANSITION_IN`，三次 Hermite 缓动到固定机位 `(cam_x, cam_y)`。
4. **锁定激活**：相机到达 `LOCKED` 时调用 `_enemy_spawner.call("activate_room", room_index, cam_transition_to)`，刷怪器按 `_build_room_spawn_list()` 排好普通敌人的画外生成队列；Single 固定藤蔓已在开局生成并归属本房间 `live`，不再重复生成。
5. **逐个入画**：`_update_active_room(delta)` 每帧按 `SPAWN_GAP=0.55` 秒从队列逐个生成，落点全部在镜头视野边缘之外（距边缘 ≥ `SPAWN_EDGE_CLEAR=28`），敌人自己走进画面；生成时把 `drop_requested` 接到 `drop_target.spawn`，并按 `enemy_speed_scale=1.5` 提高移速。
6. **清怪判定**：`is_room_clear(room_index)` = 已激活 + 待生成队列为空 + 存活列表无 `hp>0` 的敌人（含固定藤蔓投手）。清空后相机进入 `CLEARED_PAUSE → CLEARED_ADVANCE` 并放行闸门。6 间全部清完（`_cam_next_room >= room_count`）且玩家走到 `BossTrigger`（x=9088）后 Boss 出场。

## 3. 战斗房间表 ROOM_TEMPLATES（共 6 间，按前进顺序）

视口 640×360、镜头 zoom 0.75、offset=(0,-80)：可视宽 853.33（半宽 426.67），可视高 480.0。运行时 `_rooms[i]` 的 `cam_x/cam_y` 取 `Enemy/Room/G0(i+1)` 的点位坐标（与模板中的 cam 一致），`trigger_x` 按模板相对中心的偏移跟随，其余字段沿用模板。

每个房间字段：`name`、`cam_x/cam_y` 固定机位、`trigger_x` 玩家1触发横坐标（也是 Single 藤蔓归属区间的下界）、`highs` 本房高台段索引（仅作地形记录）、`ground_enemies` 普通敌人总名额、`slime_min/slime_max` 本房史莱姆总数范围、`spawn_left/spawn_right` 画外刷怪带 `[x_min, x_max, 参考地面y]`（空数组表示该侧无可用实地）、可选 `only_slimes` / `boar_allowed`。

| # | 模板/运行名 | 点位 | cam (x,y) | trigger_x | highs | ground_enemies | 史莱姆 | 特殊标记 | spawn_left | spawn_right |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | R01_start_meadow / R01_G01 | G01 | (960, 240) | 650 | [0,1] | 4 | 2~4 | only_slimes | [64, 540, 328] | [1548, 1660, 264] |
| 2 | R02_vine_steps / R02_G02 | G02 | (1792, 240) | 1452 | [2,3] | 4 | 2~4 | — | [1200, 1436, 328] | [2408, 2796, 264] |
| 3 | R03_high_road / R03_G03 | G03 | (3408, 176) | 3046 | [4,5,6] | 7 | 1~3 | — | [2500, 2790, 264] | [3968, 4040, 200] |
| 4 | R04_bridge_gate / R04_G04 | G04 | (4944, 176) | 4500 | [9,10] | 7 | 1~3 | boar_allowed | 无 | [5618, 5692, 200] |
| 5 | R05_high_canopy / R05_G05 | G05 | (6272, 240) | 6200 | [11,12,13] | 8 | 0~2 | boar_allowed | [5560, 5640, 200] | [6740, 6860, 360] |
| 6 | R06_last_gate / R06_G06 | G06 | (8208, 176) | 7863 | [14,15,16] | 8 | 0~2 | boar_allowed | [7504, 7590, 328] | [8740, 8800, 200] |

> 调整房间数量/位置：在 `new_forest.tscn` 的 `Enemy/Room` 下增删/移动 `Marker2D` 并同步 `ROOM_TEMPLATES` 即可（点位按名字排序，超出模板数的房间复用最后一间模板）。`trigger_x` 同时决定 Single 藤蔓归属，需保证每只藤蔓落在其归属房间的画面内（见第 4 节表格）。

高台段 `HIGH_SEGMENTS`（17 段，`[x0, x1, 顶面y]`）：
`[772,890,256] [996,1178,96] [1732,1914,224] [1988,2122,160] [3076,3290,128] [3396,3562,32] [3588,3738,160] [4100,4218,128] [4228,4394,0] [5028,5146,144] [5156,5338,48] [5748,5914,0] [5924,6042,96] [6212,6426,160] [7796,7930,96] [7972,8130,150] [8146,8370,54]`

## 4. 敌人构成规则

**Single 固定藤蔓投手（固定炮台，不随机、不随进房激活）**：开局在 `Enemy/Single` 每个 Marker2D 位置固定生成一只（`_spawn_all_single_vines()`）。房间 `i` 认领 `[ROOMS[i].trigger_x, ROOMS[i+1].trigger_x)`（最后一间到无穷，x 小于第一间 `trigger_x` 归入第一间）。出生点以 Marker 的 y 为脚底，上抬 `FOOT_LIFT["vine"]=24` 后靠重力落稳。

| 房间 | trigger_x 区间 | 认领的 Single 点位（x） |
| --- | --- | --- |
| R01 | [650, 1452) | E01 (1088) |
| R02 | [1452, 3046) | E02 (1888) |
| R03 | [3046, 4500) | E03 (3232)、E04 (3600) |
| R04 | [4500, 6200) | E05 (4544)、E06 (5136) |
| R05 | [6200, 7863) | E07 (6272) |
| R06 | [7863, ∞) | E08 (8208) |

**普通敌人队列**（`_build_room_spawn_list()`）：

- **史莱姆（逐房递减）**：每房总数按模板 `slime_min~slime_max` 掷出（受 `SLIME_MAX_COUNT=4` 与 `ground_enemies` 限制）：R01/R02 为 2~4 只、R03/R04 为 1~3 只、R05/R06 为 0~2 只。两侧都有可用刷怪带且总数 ≥ 2 时先两侧各 1 只（两侧都会出现），剩余随机补到未满 `SLIME_MAX_PER_SIDE=2` 的一侧；只有一侧可用时全部走该侧，且不超过单侧上限 2 只（R04 实际为 1~2 只）。`only_slimes` 房间（R01）只出史莱姆，总数即史莱姆数。
- **野猪（1~3 只）**：只在 `boar_allowed` 房间（第 4~6 间，前三个房间没有）出现，单房 1~3 只（1 只 30%、2 只 40%、3 只 30%），再按剩余名额 clamp 到 `[BOAR_MIN_COUNT=1, min(BOAR_MAX_COUNT=3, extra)]`。
- **孢子菇**：非史莱姆的非野猪名额全部补孢子菇。第 2、3 间为史莱姆 + 孢子菇，第 4~6 间为史莱姆 + 野猪 + 孢子菇。
- **分侧**：史莱姆按上述规则分侧；其余普通敌人按 `LEFT_SPAWN_CHANCE=0.65` 分到左右（左侧概率略高），只有一侧可用时（如第 4 间）全走该侧。
- **落点约束**：每侧从靠画面边缘一侧按 `SPAWN_SPACING=26` 排开（越靠边缘越先生成、先入画），两侧按离边缘名次交错生成。落点需同时满足：完全在镜头外（距边缘 ≥ `SPAWN_EDGE_CLEAR=28`）、落在 `spawn_left/spawn_right` 刷怪带内、是平地（中心与左右 12px 高差 ≤12，斜坡/台阶跳过）、与参考地面 y 高差 ≤ `SPAWN_MAX_HEIGHT_DIFF=100`；先按偏移试探，再按 6px 扫描兜底。
- **生成节奏**：`SPAWN_START_DELAY=0.2` 秒后出第一只；大房间之后每 `SPAWN_GAP=0.55` 秒出一只。队列总数 ≤ `SMALL_ROOM_MAX_ENEMIES=4` 的小房间（R01 的 2~4 只史莱姆、R02 的 4 只）按 `SMALL_ROOM_SPAWN_GAP=0.15` 秒的短间隔一次性先后放完（左右两侧交替或单侧），不再拖节奏。另外，已出过敌人且场上敌人全部被清空、队列还有剩余时，剩余敌人会在同一帧立刻全部生成，不会出现“清空后还要等下一只”的情况。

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
- `enable_debug_print = true`：打印房间构建、房间锁定与每次生成的 `[Spawner]` 日志。
- `enemy_speed_scale = 1.5`：生成时把 `move_speed` / `chase_speed` / `patrol_speed` 乘此系数。
- `rng_seed = 0`：0 表示每次随机；非 0 固定随机种子（也可运行时调 `set_seed(value)`）。

供相机状态机 / 测试调用的接口：
- `get_room_count() -> int`、`get_room(room_index) -> Dictionary`：读运行时房间表 `_rooms`。
- `activate_room(room_index, cam_pos)`：相机锁定到固定机位时排好该房间普通敌人的画外生成队列（重复调用同一房间幂等）。
- `is_room_clear(room_index) -> bool`：该房间是否清空（闸门/相机状态机使用）。
- `is_wave_active() -> bool`、`room_live_enemies(room_index) -> Array`、`live_enemies_in_view() -> int`：状态查询（兼容旧接口 / 调试）。
- `set_seed(value: int)`：重设随机种子。

## 6. 相关文件

- 刷怪器：`game/scenes/forest_level/enemy_spawner.gd`
- 相机状态机 / 触发与闸门：`game/scenes/integration/forest_player_enemy_test.gd`（`_try_start_room_transition` / `_update_camera_transition` / `_is_current_room_clear` / `_apply_room_gates`）
- 地图：`game/scenes/forest_level/new_forest.tscn`（`Enemy` 节点挂刷怪器；`Enemy/Room` 的 G01..G06 为 6 间房机位点位，`Enemy/Single` 的 E01..E08 为固定藤蔓点位）
- 未入画不攻击：`game/scenes/enemies/enemy_engagement.gd`
- 掉落生成：`game/scenes/combat/drop_spawner.gd`（`drop_requested` → `spawn`）

## 7. 场景内 Marker2D 点位清单（当前坐标）

`Enemy/Single`、`Enemy/Room`、`Enemy/Boss` 均为 `Enemy` 子节点；其中 `Enemy/Room` 节点本身位于 (0, -16)，故 Room 点位世界坐标 = 场景内局部坐标 y − 16（下表已换算为世界坐标）。

| 分组 | 点位 | 世界坐标 (x, y) | 说明 |
| --- | --- | --- | --- |
| Single | E01 | (1088, 64) | 固定藤蔓，归 R01 |
| Single | E02 | (1888, 192) | 固定藤蔓，归 R02 |
| Single | E03 | (3232, 96) | 固定藤蔓，归 R03 |
| Single | E04 | (3600, 128) | 固定藤蔓，归 R03 |
| Single | E05 | (4544, 128) | 固定藤蔓，归 R04 |
| Single | E06 | (5136, 112) | 固定藤蔓，归 R04 |
| Single | E07 | (6272, 128) | 固定藤蔓，归 R05 |
| Single | E08 | (8208, 32) | 固定藤蔓，归 R06 |
| Room | G01 | (960, 240) | R01 机位（场景局部 (960, 256)） |
| Room | G02 | (1792, 240) | R02 机位（场景局部 (1792, 256)） |
| Room | G03 | (3408, 176) | R03 机位（场景局部 (3408, 192)） |
| Room | G04 | (4944, 176) | R04 机位（场景局部 (4944, 192)） |
| Room | G05 | (6272, 240) | R05 机位（场景局部 (6272, 256)） |
| Room | G06 | (8208, 176) | R06 机位（场景局部 (8208, 192)） |
| Boss | BossTrigger | (9088, 96) | 所有房间清完后，玩家越过此 x 触发 Boss |
| Boss | BossBorn | (9904, 96) | Boss 出生点 |
| 直属 | Player2 | (512, 288) | 玩家2出生点 |
