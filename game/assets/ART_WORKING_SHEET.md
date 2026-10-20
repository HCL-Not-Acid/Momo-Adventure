# 蒋子卓 · 美术工作设定表 v1

这是你自己的制作清单。所有尺寸按 ART_SPEC：640×360、16px 网格、玩家 32×32、史莱姆 16×16。颜色下面给了具体 hex，直接吸色用。

---

## 一、主调色板（全项目共用，先定这套）

| 用途 | 色名 | Hex |
|---|---|---|
| 描边（所有轮廓） | outline | `#1d2b1f` |
| 草地亮 | grass_light | `#7ec850` |
| 草地暗 | grass_dark | `#4e9a3e` |
| 泥土亮 | dirt_light | `#a0724a` |
| 泥土暗 | dirt_dark | `#6b4a2f` |
| 树干 | trunk | `#7a5230` |
| 树叶亮 | leaf_light | `#3f8f3a` |
| 树叶暗 | leaf_dark | `#2a6628` |
| 石头 | stone | `#9aa3a8` |
| 水面 | water | `#4aa3d8` |
| 玩家兜帽 | hood | `#8a8f98` |
| 玩家衣服 | tunic | `#c9563c` |
| 玩家皮肤 | skin | `#f0c8a0` |
| 史莱姆亮 | slime_light | `#6fd65a` |
| 史莱姆暗 | slime_dark | `#3f9e3a` |
| 宝箱木 | chest_wood | `#b8864a` |
| 宝箱金 | chest_gold | `#e8c14a` |
| 血瓶红 | potion | `#d84040` |
| 红心 | hp_red | `#e04040` |

规则：每张图只用这 16 色，描边一律 `#1d2b1f`，1px。

---

## 二、玩家 momo（32×32）

形象设定：戴灰色猫耳兜帽的小探险家，红色短上衣，棕色小靴子，大眼睛。

| 动画 | 文件名 | 帧数 | 循环 | 说明 |
|---|---|---|---|---|
| idle | `player_idle_spritesheet.png` | 2 | 循环 | 呼吸感，身体上下 1px |
| run | `player_run_spritesheet.png` | 4 | 循环 | 摆腿摆臂，脚底不动 |
| jump | `player_jump.png` | 1 | 否 | 腿收起 |
| attack | `player_attack_spritesheet.png` | 3 | 否 | 向前挥一下 |
| hurt | `player_hurt.png` | 2 | 否 | 闪红 |

画布统一 32×32，脚底在 y=31。

---

## 三、史莱姆（16×16）

| 动画 | 文件名 | 帧数 | 循环 | 说明 |
|---|---|---|---|---|
| idle | `slime_idle_spritesheet.png` | 2 | 循环 | 压扁↔拉扁，Q 弹 |
| move | `slime_move_spritesheet.png` | 2 | 循环 | 跳一下的两帧 |
| hurt | `slime_hurt.png` | 1 | 否 | 变白闪一下 |
| death | `slime_death_spritesheet.png` | 3 | 否 | 缩成一滩消失 |

画布 16×16，脚底在 y=15。身体主色 `#6fd65a`，暗部 `#3f9e3a`，眼睛两个黑点。

---

## 四、林地地形 tileset（16×16/块）

文件放 `game/assets/sprites/tiles/`：

| 文件 | 用途 |
|---|---|
| `forest_grass.png` | 草地地表 |
| `forest_grass_top.png` | 草地顶面（带草沿） |
| `forest_dirt.png` | 泥土 |
| `forest_trunk.png` | 树干 |
| `forest_leaves.png` | 树叶团 |
| `forest_stone.png` | 石头 |
| `forest_water.png` | 水面 |
| `forest_platform.png` | 可站立小平台 |

---

## 五、道具（放 sprites/items/）

| 文件 | 尺寸 | 说明 |
|---|---|---|
| `chest_closed.png` | 16×16 | 宝箱关着，金色锁扣 |
| `chest_open.png` | 16×16 | 宝箱打开，里面露出金光 |
| `coin.png` | 8×8 | 金币圆形 |
| `potion_health.png` | 8×8 | 红色血瓶 |
| `heart.png` | 8×8 | 红心（HUD 也用这张） |

---

## 六、HUD（放 assets/ui/ + scenes/ui/hud.tscn）

| 文件 | 尺寸 | 说明 |
|---|---|---|
| `ui_heart.png` | 8×8 | 满血红心，复用 `heart.png` |
| `ui_coin_icon.png` | 8×8 | 金币图标 |
| `ui_button.png` | 48×16 | 通用按钮底 |
| `ui_panel.png` | 96×64 | 对话框/面板底 |

`hud.tscn` 里现在的两个 Label（HP / Coins）先用字体顶着，等上面 8×8 图出来后，把 Label 换成 TextureRect + 数字 Label 组合。

---

## 七、音效清单（放 assets/audio/）

| 文件 | 时长 | 用途 |
|---|---|---|
| `sfx_jump.ogg` | 0.2s | 起跳 |
| `sfx_attack.ogg` | 0.2s | 挥击 |
| `sfx_hurt.ogg` | 0.2s | 玩家受伤 |
| `sfx_slime_die.ogg` | 0.3s | 史莱姆死亡 |
| `sfx_pickup_coin.ogg` | 0.15s | 捡金币 |
| `sfx_pickup_heart.ogg` | 0.2s | 捡血瓶 |
| `sfx_chest_open.ogg` | 0.4s | 开宝箱 |
| `sfx_ui_click.ogg` | 0.1s | 按钮点击 |

音效没有音乐文件需求，先全是短音效；找不到素材时用 Bfxr / jsfxr 在线合成，别直接抄现成游戏音频。

---

## 八、制作顺序（建议）

1. momo idle + run（最优先，李雨润要拿它接玩家控制）
2. 史莱姆 idle + death
3. 草地 + 泥土 + 树叶 三块 tileset（姜京杨要搭灰盒关卡）
4. 红心 + 金币图标（接 HUD）
5. 宝箱 closed/open + 血瓶
6. 音效（最后补）

每做完一项：GitHub Desktop 提交 → 推分支 → 发 PR → 群里 @ 对应整合的人。
