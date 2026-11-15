# forest_level（森林关卡）

关卡入口场景：`res://scenes/forest_level/level_forest.tscn`

## 1. 项目结构

```
game/scenes/forest_level/
├── level_forest.tscn        # 关卡主场景（入口）
├── boss_cave.tscn           # Boss 洞穴场景（BossEnter 转场目标）
├── ladder_floor_bridge.gd   # 梯子 <-> 地板 穿越桥接脚本（挂载在 Floors 上）
├── boss_enter.gd            # BossEnter 转场脚本（森林 -> 洞穴）
├── win_door.gd              # 通关门脚本（Boss 死后启用，玩家进入即通关）
├── trap.gd                  # 尖刺藤蔓陷阱脚本
├── chest_normal.gd / .tscn  # 普通宝箱（交互物件）
├── ladder_marker.tscn       # 梯子攀爬检测区域（Area2D）
├── Floor_mid.tscn           # 带草皮地板贴图
├── Floor_under.tscn         # 无草皮地板/墙体填充贴图
├── Jump_floor_mid.tscn      # 跳跃平台贴图
├── Wall_Mid.tscn / Wall_Top.tscn  # 墙体中段/顶部贴图
├── Trap.tscn                # 尖刺藤蔓陷阱
└── Sign.tscn                # 按键说明提示牌
```

## 2. 场景文件说明（本文件夹内各场景的作用）

| 场景 | 作用 |
| --- | --- |
| `level_forest.tscn` | 关卡主场景，组合所有地形、梯子与机关；游戏从这里进入 |
| `boss_cave.tscn` | Boss 洞穴场景，由 BossEnter 黑屏转场进入；根节点带 `BlackScreen`、`PlayerSpawnFromForest`（玩家落点）、`WinDoor`（通关门） |
| `chest_normal.tscn` | 普通宝箱预制体，摆进关卡 `Chests` 节点下即可使用 |
| `ladder_marker.tscn` | 梯子攀爬检测单元（Area2D），多个垂直叠放构成一条梯道，摆进 `LadderMarkers/Mxx` 下 |
| `Floor_mid.tscn` | 单块带草皮地板贴图，摆进 Floors 各组的 `FMxx` 节点 |
| `Floor_under.tscn` | 单块无草皮地板/填充贴图，用于平台侧面与墙体填充 |
| `Jump_floor_mid.tscn` | 单块跳跃平台贴图，用于悬空平台段 |
| `Wall_Mid.tscn` | 墙体中段贴图，可纵向叠加 |
| `Wall_Top.tscn` | 墙体顶帽贴图 |
| `Trap.tscn` | 尖刺藤蔓陷阱预制体，摆进关卡 `Traps` 节点下 |
| `Sign.tscn` | 按键说明提示牌（Sprite2D + Label，文本写在 Label 上） |

## 3. level_forest.tscn 场景树（简版）

```
level_forest
├── BlackScreen                # 全屏黑幕（BossEnter 转场用）
├── Chests                     # 宝箱容器（chest_normal 实例）
├── Traps                      # 陷阱容器（Trap 实例，当前 T01–T06）
├── BossDoor                   # Boss 战入口（内含 BossEnter Area2D，挂 boss_enter.gd）
├── Sign                       # 按键说明提示牌（Sign 实例）
├── ParallaxBackground         # 远景视差（FarParallaxLayer / MidParallaxLayer + Sprite2D）
├── Player                     # 玩家容器（player.tscn 实例，位置约 (176, 240)）
└── Test_Collision             # 地形分组（唯一的碰撞/贴图分组）
	├── Floors                  # F/J 系列各组：StaticBody2D 碰撞 + 贴图实例
	├── Walls                   # W01–W17：StaticBody2D 碰撞 + Wall_Mid/Wall_Top 实例
	└── LadderMarkers           # M01–M11：每组若干 ladder_marker 实例叠成梯道
```

要点：

- 地形分组**只有 Test_Collision 这一套**（根级同名分组已合并删除），修改地形请只改这里；
- **Floors**：42 组（F01–F18 普通地面、J 系列跳跃/悬空段），碰撞统一为 `collision_layer = 2`；
- **Walls**：17 组竖直墙（W01–W17），贴图与碰撞体同步摆放；
- **LadderMarkers**：11 组梯道，对应关系见下文映射表；
- **Traps**：已摆放 6 个陷阱实例 `T01–T06`（x ≈ 928/1104/1152/1936/2000/2064，y ≈ 264）；
- 玩家实例（`player.tscn`）已在根节点 `Player` 下，位于 (176, 240)。

## 4. 碰撞层（Collision Layer / Mask）记录

统一约定（位掩码值 = Godot 检查器显示值）：

| 位掩码值 | 对应 Layer | 用途 |
| --- | --- | --- |
| 1 | Layer 1 | 玩家本体 |
| 2 | Layer 2 | 地形（地板 / 墙体） |
| 8 | Layer 4 | 梯子攀爬检测区 |
| 16 | Layer 5 | 关卡传送门（BossEnter / WinDoor） |
| 32 | Layer 6 | 陷阱检测区 |

各节点实际配置（扫描自 `level_forest.tscn` / `boss_cave.tscn` / 各预制体）：

| 节点 / 分组 | 类型 | collision_layer | collision_mask | 说明 |
| --- | --- | --- | --- | --- |
| `Test_Collision/Floors` 下全部 StaticBody2D（F/J 各组，共 42 组） | StaticBody2D | **2** | 1（默认） | 地板碰撞，全部为 2，无例外 |
| `Test_Collision/Walls` 下全部 StaticBody2D（W01–W17） | StaticBody2D | **2** | 1（默认） | 墙体碰撞，全部为 2 |
| 顶板单向碰撞 | CollisionShape2D | — | — | `one_way_collision` 由桥接脚本运行期强制开启，场景内设置不是最终生效值 |
| `Test_Collision/LadderMarkers` 下 ladder_marker 实例 | Area2D | **8**（Layer 4） | 0（运行时按玩家层补齐） | 攀爬检测区；玩家 `ClimbDetector` 与其重叠 + 按方向键进入攀爬 |
| `Traps/T01–T06`（Trap.tscn） | Area2D | **32**（Layer 6） | 2（运行时对准玩家层） | 陷阱判定区；判定形状运行期对齐尖刺贴图不透明区域 |
| `BossDoor/BossEnter` | Area2D | **16**（Layer 5） | 2（运行时对准玩家层） | 玩家进入触发黑屏转场进 boss_cave |
| `boss_cave/WinDoor` | Area2D | **16**（Layer 5） | 2 | 初始 `monitoring = false`，Boss 死亡调 `enable_portal()` 启用 |
| 玩家（player.tscn 根节点） | CharacterBody2D | **1**（Layer 1） | 2 | 玩家在 `players` 组（player.gd 第 52 行自动加组） |
| `Sign/Sign`（Sign.tscn） | Area2D | 1（默认） | 1（默认） | 纯提示牌，未接入交互逻辑 |
| 宝箱交互感应区 | Area2D | 1（默认） | 运行时创建 | chest_normal.gd 运行时贴合 Sprite2D 生成 |

注意事项：

1. **Area2D 的 `body_entered` 只对碰撞层落在自己 `collision_mask` 里的物体触发**——场景里多个 Area2D 的 mask 预填了 2（地形层），这是无效值，陷阱 / BossEnter 脚本会在 `_ready` 运行时把 mask 对准玩家的实际碰撞层（当前为 1），所以运行正常；
2. 修改玩家碰撞层时，上述运行时对齐逻辑会自动跟随；但**如果手摆了新的 Area2D 检测区，记得把 mask 设成玩家的层（1）**；
3. 新增第三种检测（如敌人、拾取物）时，先在上面的层级约定表中登记再使用，避免层位冲突。

## 5. 梯子与地板对应关系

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

## 6. 使用说明

1. **打开与运行**：用 Godot 4 打开工程后，把 `level_forest.tscn` 设为主场景（或直接 F6 运行当前场景）。
2. **摆放地形**：从文件系统面板把 `Floor_mid.tscn`、`Floor_under.tscn`、`Jump_floor_mid.tscn`、`Wall_Mid.tscn`、`Wall_Top.tscn` 拖到 `Test_Collision` 对应分组下；每段地板记得配一个 `StaticBody2D + CollisionShape2D`（`collision_layer` 统一为 2），并让贴图视觉顶边与碰撞顶面对齐（对齐公式见调试注意事项）。
3. **摆放宝箱**：把 `chest_normal.tscn` 实例拖到 `Chests` 节点下；奖励逻辑写在 `chest_normal.gd` 的 `_give_reward()` 里，开箱后通过 `opened` 信号联动其他系统。
4. **摆放陷阱**：把 `Trap.tscn` 实例拖到 `Traps` 节点下（当前已有 `T01–T06`，可复制调整）；伤害数值与冷却在 `trap.gd` 导出参数里调。
5. **新增梯子**：在 `Test_Collision/LadderMarkers` 下新建 `Mxx` 分组 → 放入若干 `ladder_marker.tscn` 垂直叠成梯道 → 在 `ladder_floor_bridge.gd` 的 `link_overrides` 中加一行 `"Mxx": "Fxx"/"Jxx"` 指定顶板。
6. **Boss 转场**：`BossDoor/BossEnter` 已挂 `boss_enter.gd` 并指定 `cave_scene`（boss_cave.tscn）；玩家踩进区域即黑屏转场，洞穴内 `WinDoor` 在 Boss 死亡后调 `enable_portal()` 启用通关。
7. **改完保存**（Ctrl+S）再交给他人或脚本处理，编辑器未保存的内容读不到。

## 7. 机关与交互物件清单

| 物件 | 场景/脚本 | 状态 |
| --- | --- | --- |
| 梯子穿越桥接 | `ladder_floor_bridge.gd`（运行时生效，不改场景） | 已接入 |
| 普通宝箱 | `chest_normal.tscn`（玩家靠近显示"按E打开"，单次开启，奖励接口 `_give_reward()` 预留） | 预制体完成，关卡内未摆放 |
| 尖刺藤蔓陷阱 | `trap.gd` + `Trap.tscn`（伤害判定运行期对齐尖刺贴图；统一接口 `take_damage`） | 已接入 6 个：`T01–T06` |
| Boss 入口转场 | `boss_enter.gd`（挂 `BossDoor/BossEnter`） | 已接入 |
| 通关门 | `win_door.gd`（挂 `boss_cave/WinDoor`） | 已接入，待 Boss 死亡逻辑调用 `enable_portal()` |
| 按键说明提示牌 | `Sign.tscn`（Label 文本） | 已接入 |

## 8. 美术资源说明

位于 `res://game/assets/backgrounds/`：

| 资源 | 用途 |
| --- | --- |
| `floor_platform_mid.png` | 带草皮地板（Floor_mid / Jump_floor_mid 使用） |
| `floor_r_without_grass.png` | 无草皮地板/填充（Floor_under 使用，图 1254×1254，内容顶边偏移约 -113px） |
| `wall_mid.png` / `wall_top.png` | 墙体中段/顶帽（Wall_Mid / Wall_Top 使用） |
| `ladder1.png` | 梯子贴图（ladder_marker 使用） |
| `chest.png` | 宝箱精灵表（横向 4 帧：关闭→准备打开→打开→打开发光） |
| `spike_thorn_vine.png` | 尖刺藤蔓陷阱贴图（trap.gd 运行期按其不透明区域生成判定形状） |
| `signboard.png` | 提示牌贴图（Sign 使用） |
| `bg_forest_day/dusk/night/autumn.png` | 森林远景四时段/季节变体（视差背景备选） |

## 9. 公共预制体依赖（跨关卡复用，本目录只做实例化）

- 玩家：`res://scenes/player/player.tscn`（已在场景 `Player` 节点下实例化；玩家在 `players` 组，layer 1 / mask 2）
- 宝箱：`chest_normal.tscn` 挂 `chest_normal.gd`，依赖输入动作 `interact`（E 键）
- 梯子检测：`ladder_marker.tscn`（Area2D，layer 4；`collision_mask` 由桥接脚本运行时按玩家层补齐）
- 陷阱：`Trap.tscn` 挂 `trap.gd`，统一走玩家 `take_damage` 接口
- 输入动作依赖：`interact`（宝箱）、`move_down`/`ui_down`/`down` 任一（从顶板按下进梯子）

## 10. 脚本说明

### ladder_floor_bridge.gd（挂载于 Floors）

- 只在运行期生效，不修改场景文件；
- 功能：从顶板按"下"进入梯子（临时关闭顶板碰撞）、爬到顶端直接站上平台（单向碰撞托起 + 自动退出攀爬）、攀爬时玩家 z_index 提升（画在梯子前面）；
- 攀爬触发为中心对齐判定：玩家碰撞中心与梯道中心水平距离 ≤ `center_align_tolerance` 才允许触发；
- 关键参数：`link_overrides`（梯子-顶板显式映射）、`force_one_way`（运行期强制顶板单向碰撞）、`center_align_tolerance`、`debug`；
- 多个梯子共用同一块顶板时自动合并管理，避免碰撞开关互相覆盖。

### chest_normal.gd（挂载于 chest_normal.tscn 根节点）

- 运行时自动创建"按E打开"提示（位置以 Sprite2D 为基准居中）；
- 运行时自动把交互感应区对齐到 Sprite2D 中心（尺寸 `sensor_size`，默认 48×48）；
- 奖励生成在 `_give_reward()` 的 TODO 位置，配合 `opened` 信号使用。

### trap.gd（挂载于 Trap.tscn 根节点）

- 玩家进入判定区 → 调用玩家 `take_damage(damage)`（`damage`、`damage_cooldown` 为导出参数）；
- 伤害判定区运行期对齐尖刺贴图的不透明区域（`align_trigger_to_sprite`），视觉碰到才扣血；
- 不重复实现无敌逻辑，冷却仅作额外保险；`hurt(player, amount)` 信号供特效/音效绑定。

### boss_enter.gd（挂载于 BossDoor/BossEnter）/ win_door.gd（挂载于 boss_cave/WinDoor）

- 共用同一套 `FadeRunner` 内部类：黑屏淡入 → `change_scene_to_file` 切场景 → 黑屏淡出并放置玩家到指定 Marker；
- BossEnter：layer 5，转场锁防重复触发；WinDoor：初始不检测，Boss 死亡调 `enable_portal()` 启用。

## 11. 调试注意事项

1. **改动坐标后先保存场景再让脚本/他人处理**：所有批量坐标调整都针对磁盘文件，编辑器未保存的改动读不到。
2. **贴图与碰撞对齐**：`Floor_under` 视觉顶边 ≈ `y − 113 × scale.y`，碰撞顶边 = 碰撞中心 y − 形状高/2；移动地板时贴图和 `CollisionShape2D` 要同步改，否则脚底悬空或穿模。
3. **梯子调试**：勾选 `ladder_floor_bridge.gd` 的 `debug`，输出面板会打印每个梯子绑定的顶板（`梯子 M05 -> 顶部相连地板 F09`），与 `link_overrides` 核对。
4. **z_index**：攀爬时玩家 z_index 被脚本临时抬升，离开梯道自动恢复；若手动改过玩家 z_index 层级注意冲突。
5. **宝箱感应区**：`chest_normal.tscn` 的感应区由脚本运行时贴合 Sprite2D，场景里 CollisionShape2D 的默认设置会被覆盖，无需手调。
6. **单向碰撞**：顶板单向碰撞由脚本运行期强制开启（`force_one_way`），场景文件里的设置不是最终生效值。
7. **M05/F09 这类"梯道嵌进平台"的组合**依赖映射表匹配，删除或移动对应地板前先确认 `link_overrides` 同步更新。
8. **碰撞层排错顺序**：Area2D 检测不到 → 先查 `collision_mask` 是否包含对方层（玩家=1、地形=2，对照第 4 节记录表），再查分组过滤，最后查形状位置。
