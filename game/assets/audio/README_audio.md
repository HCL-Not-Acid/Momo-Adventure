# Audio 音频素材清单

> 对照依据：《美术需求收集与状态追踪表》音效、《ART_SPEC》音效规范
> 规范：短音效 `.ogg` 优先或 `.wav`，≤3 秒；BGM `.ogg` 30 秒以上可无缝循环；统一响度，无人声/版权旋律

## 已完成（素材库已就位）

| 素材 | 文件 | 状态 |
|---|---|---|
| 通用音效包 | `80-CC0-RPG-SFX.zip`（已解压到 `80-CC0-RPG-SFX/`） | ✅ CC0 素材库 |
| 近战/挥砍 | `blade_01~03.ogg` | ✅ |
| 敌人受击/死亡 | `creature_hurt_01~02.ogg`、`creature_die_01.ogg`、`creature_misc_01~08.ogg`、`creature_monster_01~04.ogg`、`creature_roar_01~03.ogg` | ✅ |
| 史莱姆 | `creature_slime_01~04.ogg` | ✅ |
| 金币/宝石 | `item_coins_01~04.ogg`、`item_gem_01~04.ogg` | ✅ |
| 杂项拾取 | `item_misc_01~06.ogg` | ✅ |
| 石头/木头/金属打击 | `item_stone_01~04.ogg`、`item_wood_01~05.ogg`、`metal_01~03.ogg` | ✅ |
| 魔法/火焰 | `spell_01~02.ogg`、`spell_fire_01~07.ogg` | ✅ |
| 锁/链条/书 | `lock_01~03.ogg`、`chain_01~03.ogg`、`book_01~04.ogg` | ✅ |
| 环境杂项 | `misc_01~03.ogg`、`stones_01~04.ogg`、`wood_01~05.ogg` | ✅ |

## 待完成（需求清单 README_audio.md AUD-01~20 的映射/生成）

| 需求编号 | 用途 | 状态 |
|---|---|---|
| AUD-01 玩家跳跃 | 轻快短跳 | 待从库中挑选或生成 |
| AUD-02 玩家落地 | 轻巧落地 | 待挑选/生成 |
| AUD-03 玩家冲刺 | 快速呼啸 | 待挑选/生成 |
| AUD-04 旧铁剑挥空 | 挥剑破风 | 库内 `blade_*` 可映射，待确认 |
| AUD-05 锻造锤挥击 | 沉重风切 | 待挑选 |
| AUD-06 攻击命中 | 清脆打击 | 库内 `metal_*/stone_*/wood_*` 可映射 |
| AUD-07/08 敌人受击/死亡 | 短促受击/消散 | 库内 `creature_*` 可映射 |
| AUD-09/10 Boss 受击/转阶段 | 厚重撞击/岩石开裂 | 库内 `creature_roar_*`/`stones_*` 可映射 |
| AUD-11 拾取金币 | 清脆叮声 | 库内 `item_coins_*` 可映射 |
| AUD-12 拾取回血 | 温暖治愈 | 待挑选 |
| AUD-13 宝箱打开 | 木箱咔哒 | 库内 `wood_*`/`lock_*` 可映射 |
| AUD-14 UI 点击 | 木质点击 | 待挑选 |
| AUD-15/16 灵宠攻击/回血 | 魔法弹/治愈 | 库内 `spell_*` 可映射 |
| AUD-17 关卡通关 | 轻快胜利 | 待挑选/生成 |
| AUD-18 BGM 森林关卡 | 30s+ 无缝循环 | ❌ 缺失，需生成/搜索 |
| AUD-19 BGM 主菜单 | 温暖奇幻循环 | ❌ 缺失，需生成/搜索 |
| AUD-20 森林环境氛围 | 鸟鸣微风溪流循环 | ❌ 缺失，需生成/搜索 |

## 备注

- `README_audio.md` 为原始需求队列（AUD-01~20 全部标"未生成"）；本清单对照素材库后更新状态：大部分短音效可从 CC0 库映射，BGM 与环境音仍需生成。
- 映射确认后建议按 ART_SPEC 命名规范重命名：`sfx_jump.ogg`、`sfx_hit.ogg`、`sfx_enemy_death.ogg`、`bgm_forest_level.ogg` 等。
