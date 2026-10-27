# Enemies 敌人素材清单

> 对照依据：《第一关敌人与灵宠设定卡 enemy-rules.md》《美术需求收集与状态追踪表》敌人与Boss
> 规范：史莱姆 16×16、刺猬/野猪/孢子菇 32×32、Boss 96×96、灵宠 16×16；脚底贴画布底部中线
> 帧数：小怪 idle4/run6/attack4/hurt2/death4；Boss idle6/attack6/hurt2/death6/phase4；灵宠同小怪

## 已完成（整张精灵表已恢复，透明底）

| 敌人 | 已有文件 | 状态 |
|---|---|---|
| 苔牙史莱姆 `forest_slime` | `slime_sheet.png` | ✅ 整表，待 Godot 框帧 |
| 棘刺刺猬 `forest_hedgehog` | `hedgehog_sheet.png` | ✅ 整表 |
| 棘背野猪 `forest_boar` | `boar_sheet.png` | ✅ 整表 |
| 孢子菇 `forest_spore`（=蘑菇小怪 `mushroom_minion`） | `mushroom_minion_sheet.png` | ✅ 整表，对应关系已确认 |
| 苔林守卫 Boss `boss_moss_guardian`（=苔岩巨像 `boss_stone_golem`） | `boss_stone_golem_sheet.png` + `boss_stone_golem_lava.png` | ✅ 整表 + 单图，对应关系已确认 |
| 萤火狐 `firefox`（=橙狐灵兽 `fox_spirit`） | `fox_spirit_sheet.png` + `fox_spirit_idle.png` + `fox_spirit_twotail.png` | ✅ 整表 + 单图，对应关系已确认 |
| 苔团 `mossbud`（=苔藓小怪 `moss_minion`） | `moss_minion_sheet.png` + `moss_minion_idle.png` | ✅ 整表 + 单图，对应关系已确认 |
| 苔芽 `moss_sprout` | `moss_sprout.png` | ✅ 单图 |

## 旧候选图（用户已确认保留）

| 文件 | 说明 |
|---|---|
| `boss_mushroom.png` | 蘑菇 Boss 单图，保留 |
| `boss_shadow_wolf.png` | 暗影狼 Boss 单图，保留 |
| `boss_tree_ent.png` | 树妖 Boss 单图，保留 |

## 待完成

| 需求 | 说明 |
|---|---|
| 孢子菇 `forest_spore` 动画 | ✅ 已确认由 mushroom_minion 复用，完成 |
| Boss 苔林遗迹守卫两阶段 | ✅ 已确认由 boss_stone_golem 复用；需按 96×96 规范验收、石灰+苔绿+橙色弱点 |
| 敌对萤火狐 `firefox` 动画 | ✅ 已确认由 fox_spirit 复用；待机4/移动6/攻击4/受击2/死亡4 |
| 敌对苔团 `mossbud` 动画 | ✅ 已确认由 moss_minion 复用 |
| 友好灵宠动画 idle/run/attack/skill/evolve | 缺失，需生成（skill/evolve 需群确认） |
| 灵宠三阶外观（幼灵/成灵/守护灵） | 第一版至少出阶1+阶2，阶3可占位 |
| 灵宠碎片图 | 萤火碎片 `pet_firefox_fragment`、苔团碎片 `pet_moss_fragment`（16×16，放 items/） |

## 备注

- 所有精灵表为 AI 生成整图，需在 Godot 用 AnimatedSprite2D 框帧使用。
- 帧数按 enemy-rules 验收：小怪 idle4/run6/attack4/hurt2/death4，Boss idle6/attack6/hurt2/death6/phase4。
