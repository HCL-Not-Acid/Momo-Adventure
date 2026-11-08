# forest_level（森林关卡）

关卡入口场景：`res://scenes/forest_level/level_forest.tscn`

## 1. 项目结构

```
game/scenes/forest_level/
├── level_forest.tscn        # 关卡主场景（入口）
├── ladder_floor_bridge.gd   # 梯子 <-> 地板 穿越桥接脚本（挂载在 Floors 上）
├── chest_normal.gd / .tscn  # 普通宝箱（交互物件）
├── ladder_marker.tscn       # 梯子攀爬检测区域（Area2D）
├── Floor_mid.tscn           # 带草皮地板贴图
├── Floor_under.tscn         # 无草皮地板/墙体填充贴图
├── Jump_floor_mid.tscn      # 跳跃平台贴图
├── Wall_Mid.tscn / Wall_Top.tscn  # 墙体中段/顶部贴图
├── Trap.tscn                # 尖刺藤蔓陷阱
├── boss_lock_door.tscn      # Boss 门（未接入关卡）
└── enemy_large.tscn         # 大型敌人占位（Marker2D，未接入关卡）
```

## 2. 场景文件说明（本文件夹内各场景的作用）

| 场景 | 作用 |
| --- | --- |
| `level_forest.tscn` | 关卡主场景，组合所有地形、梯子与机关；游戏从这里进入 |
| `chest_normal.tscn` | 普通宝箱预制体，摆进关卡 `Chests` 节点下即可使用 |
| `ladder_marker.tscn` | 梯子攀爬检测单元（Area2D），多个垂直叠放构成一条梯道，摆进 `LadderMarkers/Mxx` 下 |
| `Floor_mid.tscn` | 单块带草皮地板贴图，摆进 Floors 各组的 `FMxx` 节点 |
| `Floor_under.tscn` | 单块无草皮地板/填充贴图，用于平台侧面与墙体填充 |
| `Jump_floor_mid.tscn` | 单块跳跃平台贴图，用于悬空平台段 |
| `Wall_Mid.tscn` | 墙体中段贴图，可纵向叠加 |
| `Wall_Top.tscn` | 墙体顶帽贴图 |
| `Trap.tscn` | 尖刺藤蔓陷阱预制体，摆进关卡 `Traps` 节点下 |
| `boss_lock_door.tscn` | Boss 战入口门预制体（暂未接入关卡） |
| `enemy_large.tscn` | 大型敌人出生点占位（暂未接入关卡） |

## 3. level_forest.tscn 场景树（简版）

```
level_forest
├── ParallaxBackground          # 远景视差（FarParallaxLayer / MidParallaxLayer + Sprite2D）
├── Floors                      # 关卡地板（实例化 Floor_mid / Floor_under / Jump_floor_mid）
├── Walls                       # 关卡墙体（实例化 Wall_Mid / Wall_Top）
├── LadderMarkers               # 梯子检测区（实例化 ladder_marker，按 Mxx 分组）
├── Chests                      # 宝箱容器（摆放 chest_normal 实例）
├── Traps                       # 陷阱容器（摆放 Trap 实例）
├── Sign                        # 提示牌/标识容器
└── Test_Collision              # 碰撞调试分组（结构与根级 Floors/Walls/LadderMarkers 一致）
    ├── Floors                  # F/J 系列各组：StaticBody2D 碰撞 + 贴图实例
    ├── Walls                   # W01–W17：StaticBody2D 碰撞 + Wall_Mid/Wall_Top 实例
    └── LadderMarkers           # M01–M11：每组若干 ladder_marker 实例叠成梯道
```

要点：

- **Floors**：42 组（F01–F18 普通地面、J 系列跳跃/悬空段），碰撞统一为 `collision_layer = 2`；
- **Walls**：17 组竖直墙（W01–W17），贴图与碰撞体同步摆放；
- **LadderMarkers**：11 组梯道，对应关系见下文映射表；
- **Traps**：已摆放 1 个陷阱实例 `T01`（位置约 (976, 272)）；
- 当前场景**不含玩家实例**，整合时在根节点下实例化 `res://scenes/player/player.tscn` 即可。

## 4. 梯子与地板对应关系

桥接脚本 `ladder_floor_bridge.gd` 中的 `link_overrides` 显式指定了 11 组对应关系：

| 地板（Floors） | 梯子（LadderMarkers） |
| --- | --- |
| F09 | M05 |
| F10 | M04 |
| F12 | M06 |
| F13 | M08 |
| F14 | M10 |
| J03 | M02 |
| J06 | M01 |
| J07 | M03 |
| J15 | M07 |
| J41 | M09 |
| J43 | M11 |

未在表中的梯子分组由脚本按几何位置自动匹配顶板。新增对应关系时优先改 `link_overrides`，不要依赖自动匹配。

## 5. 使用说明

1. **打开与运行**：用 Godot 4 打开工程后，把 `level_forest.tscn` 设为主场景（或直接 F6 运行当前场景）。
2. **摆放地形**：从文件系统面板把 `Floor_mid.tscn`、`Floor_under.tscn`、`Jump_floor_mid.tscn`、`Wall_Mid.tscn`、`Wall_Top.tscn` 拖到对应分组下；每段地板记得配一个 `StaticBody2D + CollisionShape2D`（`collision_layer` 统一为 2），并让贴图视觉顶边与碰撞顶面对齐（对齐公式见调试注意事项）。
3. **摆放宝箱**：把 `chest_normal.tscn` 实例拖到 `Chests` 节点下；奖励逻辑写在 `chest_normal.gd` 的 `_give_reward()` 里，开箱后通过 `opened` 信号联动其他系统。
4. **摆放陷阱**：把 `Trap.tscn` 实例拖到 `Traps` 节点下（当前已有 `T01`，可复制调整）。
5. **新增梯子**：在 `LadderMarkers` 下新建 `Mxx` 分组 → 放入若干 `ladder_marker.tscn` 垂直叠成梯道 → 在 `ladder_floor_bridge.gd` 的 `link_overrides` 中加一行 `"Mxx": "Fxx"/"Jxx"` 指定顶板。
6. **接入玩家**：在根节点下实例化玩家场景（当前场景未包含）；玩家需在 `players` 组内，桥接脚本按该组查找。
7. **改完保存**（Ctrl+S）再交给他人或脚本处理，编辑器未保存的内容读不到。

## 6. 机关与交互物件清单

| 物件 | 场景/脚本 | 状态 |
| --- | --- | --- |
| 梯子穿越桥接 | `ladder_floor_bridge.gd`（运行时生效，不改场景） | 已接入 |
| 普通宝箱 | `chest_normal.tscn`（玩家靠近显示"按E打开"，单次开启，奖励接口 `_give_reward()` 预留） | 预制体完成，关卡内未摆放 |
| 尖刺藤蔓陷阱 | `Trap.tscn`（Area2D 触发） | 已接入 1 个：`T01`（Traps 下，位置约 (976, 272)） |
| Boss 门 | `boss_lock_door.tscn` | 未接入关卡 |
| 大型敌人 | `enemy_large.tscn`（占位） | 未接入关卡 |

## 7. 美术资源说明

位于 `res://game/assets/backgrounds/`：

| 资源 | 用途 |
| --- | --- |
| `floor_platform_mid.png` | 带草皮地板（Floor_mid / Jump_floor_mid 使用） |
| `floor_r_without_grass.png` | 无草皮地板/填充（Floor_under 使用，图 1254×1254，内容顶边偏移约 -113px） |
| `wall_mid.png` / `wall_top.png` | 墙体中段/顶帽（Wall_Mid / Wall_Top 使用） |
| `ladder1.png` | 梯子贴图（ladder_marker 使用） |
| `chest.png` | 宝箱精灵表（横向 4 帧：关闭→准备打开→打开→打开发光） |
| `spike_thorn_vine.png` | 尖刺藤蔓陷阱贴图 |
| `floor_ladder_entrance.png` | 梯子入口地板（暂未使用） |
| `floor_platform_left/right.png` | 地板左右边缘（暂未使用） |
| `bg_forest_day/dusk/night/autumn.png` | 森林远景四时段/季节变体（视差背景备选） |

## 8. 公共预制体依赖（跨关卡复用，本目录只做实例化）

- 玩家：`res://scenes/player/player.tscn`（需在根节点下实例化，加入 `players` 组）
- 宝箱：`chest_normal.tscn` 挂 `chest_normal.gd`，依赖输入动作 `interact`（E 键）
- 梯子检测：`ladder_marker.tscn`（Area2D，`collision_mask` 由桥接脚本运行时按玩家层补齐）
- 陷阱：`Trap.tscn`
- 输入动作依赖：`interact`（宝箱）、`move_down`/`ui_down`/`down` 任一（从顶板按下进梯子）

## 9. 脚本说明

### ladder_floor_bridge.gd（挂载于 Floors）

- 只在运行期生效，不修改场景文件；
- 功能：从顶板按"下"进入梯子（临时关闭顶板碰撞）、爬到顶端直接站上平台（单向碰撞托起 + 自动退出攀爬）、攀爬时玩家 z_index 提升（画在梯子前面）；
- 关键参数：`link_overrides`（梯子-顶板显式映射）、`force_one_way`（运行期强制顶板单向碰撞）、`climb_z_index`、`debug`；
- 多个梯子共用同一块顶板时自动合并管理，避免碰撞开关互相覆盖。

### chest_normal.gd（挂载于 chest_normal.tscn 根节点）

- 运行时自动创建"按E打开"提示（位置以 Sprite2D 为基准居中）；
- 运行时自动把交互感应区对齐到 Sprite2D 中心（尺寸 `sensor_size`，默认 48×48）；
- 奖励生成在 `_give_reward()` 的 TODO 位置，配合 `opened` 信号使用。

## 10. 调试注意事项

1. **改动坐标后先保存场景再让脚本/他人处理**：所有批量坐标调整都针对磁盘文件，编辑器未保存的改动读不到。
2. **贴图与碰撞对齐**：`Floor_under` 视觉顶边 ≈ `y − 113 × scale.y`，碰撞顶边 = 碰撞中心 y − 形状高/2；移动地板时贴图和 `CollisionShape2D` 要同步改，否则脚底悬空或穿模。
3. **梯子调试**：勾选 `ladder_floor_bridge.gd` 的 `debug`，输出面板会打印每个梯子绑定的顶板（`梯子 M05 -> 顶部相连地板 F09`），与 `link_overrides` 核对。
4. **z_index**：攀爬时玩家 z_index 被脚本临时抬升，离开梯道自动恢复；若手动改过玩家 z_index 层级注意冲突。
5. **宝箱感应区**：`chest_normal.tscn` 的感应区由脚本运行时贴合 Sprite2D，场景里 CollisionShape2D 的默认设置会被覆盖，无需手调。
6. **单向碰撞**：顶板单向碰撞由脚本运行期强制开启（`force_one_way`），场景文件里的设置不是最终生效值。
7. **M05/F09 这类"梯道嵌进平台"的组合**依赖映射表匹配，删除或移动对应地板前先确认 `link_overrides` 同步更新。
8. **场景里现有两套地形分组**（根级 Floors/Walls/LadderMarkers 与 Test_Collision 下同名分组，内容相同），桥接脚本在两处 Floors 上均有挂载；整合进主流程前建议确认保留哪一套、删除另一套，避免维护时改错位置。
