# new_forest.tscn 敌人点位交接说明

> 供最后写刷怪/整合代码的同学使用。本文只描述点位与设计意图，不含任何代码改动。

## 1. 场景与节点路径

- 场景：`res://scenes/forest_level/new_forest.tscn`
- 场景树相关分支：

```
NewForest (Node2D)
└── Enemy (Node2D)          # 父节点无位移，点位坐标即全局坐标
	├── Single (Node2D)     # 单点位刷怪
	│   └── E01 … E08       # Marker2D，共 8 个
	├── Group (Node2D)      # 单波次刷怪
	│   └── G01 … G09       # Marker2D，共 9 个
	└── Boss (Node2D)
		├── BossTrigger     # Marker2D，触发点
		└── BossBorn        # Marker2D，Boss 出生点
```

## 2. 点位清单（父节点均无位移，坐标为场景本地 = 全局）

| 分组 | 点位 | 坐标 (x, y) |
| --- | --- | --- |
| Single | E01 | (1088, 64) |
| Single | E02 | (1840, 192) |
| Single | E03 | (3200, 96) |
| Single | E04 | (3600, 128) |
| Single | E05 | (4544, 96) |
| Single | E06 | (5104, 112) |
| Single | E07 | (6336, 128) |
| Single | E08 | (8256, 16) |
| Group | G01 | (672, 288) |
| Group | G02 | (1904, 288) |
| Group | G03 | (2432, 224) |
| Group | G04 | (3328, 224) |
| Group | G05 | (4736, 224) |
| Group | G06 | (5248, 224) |
| Group | G07 | (6272, 288) |
| Group | G08 | (6912, 320) |
| Group | G09 | (8192, 224) |
| Boss | BossTrigger | (9088, 96) |
| Boss | BossBorn | (9904, 96) |

## 3. 生成规则（设计意图，原话）

- **Single**：每个点位只准备放 **1~2 只**敌人。
- **Group**：每个点位准备放 **6~8 只**敌人，**间隔 1 秒依次产生**（同一波内排队生成）。
- **Boss**：`BossTrigger` 是触发点（玩家到达/进入时触发），`BossBorn` 是 Boss 出生点。

## 4. 需要你补充给整合同学的空缺项（目前场景里没有这些信息）

这些是脚本无法从 Marker2D 推断出来的，必须明确，否则整合代码只能靠猜：

1. **敌人类型**：Single / Group / Boss 各自用哪个预制体？
   - 可用敌人预制体（`res://scenes/enemies/`）：`spore_enemy.tscn`、`slime_enemy.tscn`、`boar_enemy.tscn`、`vine_lobber_enemy.tscn`、`pet_moss_enemy.tscn`、`fox_spirit_enemy.tscn`、`ice_owl_enemy.tscn`、`ice_stag_enemy.tscn`、`ice_spore_enemy.tscn`。
   - 可用 Boss 预制体：`boss_forest_ancient.tscn`、`boss_forest_sprite.tscn`、`boss_moss_guardian.tscn`。
2. **数量是否随机**："1~2" / "6~8" 是每次随机取值，还是固定数量？随机的话用什么分布？
3. **激活时机**：Single / Group 是关卡开始就全部生成，还是玩家靠近到某个距离才生成（避免一次性刷满 9×8 只）？
4. **BossTrigger 判定方式**：是"玩家 x 越过 9088"这种线性判定，还是需要一个 Area2D 检测区？触发半径多少？
5. **坐标含义**：Marker 的 y 是敌人脚底位置还是中心位置？（现有测试脚本里不同敌人有不同偏移：孢子菇 -34、史莱姆 -18、野猪/投手 -24、霜角鹿 -24）
6. **死亡后处理**：敌人死亡后是否重生？Boss 死亡后是否调用 `win_door.gd` 的 `enable_portal()` 开启通关门？
7. **掉落物**：生成的敌人是否要连接 `drop_spawner.gd` 的 `drop_requested` 信号？

## 5. 给整合同学的技术提示

- 建议新增独立脚本（例如挂在 `Enemy` 节点上，或写一个 autoload/生成器），**不要修改** `new_forest.tscn` 里已有的点位和其他代码。
- 点位通过 `get_node("Enemy/Single")` 等路径或 `find_children` 收集；Marker2D 只有 `position`，没有触发区，需要脚本自己做距离判定或动态创建 Area2D。
- Group 的 1 秒间隔可用 `get_tree().create_timer(1.0)` 或 `Timer` 节点实现；注意场景切换/暂停时要能停止。
- 现有刷怪参考：`res://scenes/integration/forest_player_enemy_test.gd`（`_spawn_random_enemies` / `_spawn_ice_enemies` 里有落地射线、脚底对齐、掉落连接的写法）。
- 碰撞约定：玩家 layer 1，地形 layer 2，掉落物走 `drop_spawner.gd`；新增 Area2D 检测区的 `collision_mask` 要对准玩家层（1）。
- Boss 区域靠地图最右端：BossTrigger x=9088、BossBorn x=9904；现有测试相机 `limit_right=10000`，Boss 战若要限制场地需单独处理相机或加边界墙。
