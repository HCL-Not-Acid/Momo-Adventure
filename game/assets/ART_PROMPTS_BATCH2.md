# 第二批美术素材 · ChatGPT 生成指令

统一风格前缀（每条指令都已包含，直接整段复制）。画风 = chibi 像素小探险家、奶油底、1px 深色描边、暖色调、细腻像素噪点。

---

## 一、小怪（横版侧视，脚底贴画布底部）

### 1. 棘刺刺猬 `forest_hedgehog`（32×32）

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small brown-gray hedgehog, side view. Show as a horizontal spritesheet: 4 idle frames (slow breathing), 6 crawling frames, 4 rolling-into-ball frames, 2 hurt frames (flinch white flash), 4 death frames (curl up and fade). Brown-gray body, dark brown quills, small orange eyes, 1px dark outline. All frames same size, feet on same baseline, cream #f0ead8 background.
```

### 2. 棘背野猪 `forest_boar`（32×32，冲锋姿态）

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small reddish-brown boar with green spikes on back, side view, tusks. Show as a horizontal spritesheet: 4 idle frames, 6 walking frames, 4 charge frames (head down, dust), 2 hurt frames, 4 death frames. Red-brown body, moss-green back spikes, dark outline, cream #f0ead8 background.
```

### 3. 孢子菇 `forest_spore`（32×32，固定远程）

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small stationary mushroom enemy with a purple-red cap, glowing orange spots, side view. Show as a horizontal spritesheet: 4 idle frames (swaying), 6 swaying frames, 4 shooting frames (cap glows, spore puff), 2 hurt frames, 4 death frames. Purple-red cap, orange glow dots, 1px dark outline, cream #f0ead8 background.
```

### 4. 苔牙史莱姆 补帧（16×16）

你已有一张史莱姆死亡 5 帧，还缺 idle/run/attack/hurt：

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small green slime enemy, glossy jelly body, two black dot eyes, side view. Show as a horizontal spritesheet: 4 idle squish frames, 6 hopping frames, 4 wind-up jump frames (body compresses low), 2 hurt frames (white flash). Green body #6fd65a, dark green shadow #3f9e3a, 1px dark outline, cream #f0ead8 background.
```

---

## 二、Boss：苔林遗迹守卫 `boss_moss_guardian`（96×96，两阶段）

```
Pixel art game boss sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A large ancient moss-covered stone guardian, side view: cracked gray stone body, green moss and vines covering it, glowing orange weak-point core on chest, heavy stone fists. 96x96 pixels. Show as a horizontal spritesheet: 6 idle frames, 6 attack frames (wind-up slam), 2 hurt frames, 6 death frames (stone cracks and crumbles), 4 phase-change frames (core flares, vines burst). Stone gray, moss green, orange glow, 1px dark outline, cream #f0ead8 background.
```

第二阶段外观（腐化后，颜色更暗、裂痕发光）：

```
Pixel art game boss sprite, same chibi cozy pixel style, 96x96. The same moss stone guardian in phase 2: darker stone, more glowing orange cracks, vines thorned, eyes glowing red, hunched aggressive pose. Single frame, side view, cream #f0ead8 background.
```

---

## 三、灵宠（16×16，敌对 + 友好各阶）

### 1. 萤火狐 `firefox`

敌对形态（橙黄小狐狸，青色眼）：

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small orange-yellow fox spirit with glowing cyan eyes, side view. Show as a horizontal spritesheet: 4 idle frames, 6 running frames, 4 fire-orb attack frames, 2 hurt frames, 4 death frames. Orange-yellow fur, cyan glow eyes, bushy tail, 1px dark outline, cream #f0ead8 background.
```

友好阶1 幼灵（跟随小精灵版）：

```
Pixel art game sprite, same cozy chibi pixel style, 16x16. A tiny cute baby fox spirit following the player: round body, orange fur, big cyan eyes, small ears. Single idle pose, side view, cream #f0ead8 background.
```

友好阶2 成灵（双尾）：

```
Pixel art game sprite, same cozy chibi pixel style, 16x16. The fox spirit evolved: slightly bigger, two tails, brighter orange fur, cyan markings on cheeks, determined expression. Single idle pose, side view, cream #f0ead8 background.
```

### 2. 苔团 `mossbud`

敌对形态（苔绿小球，橙眼）：

```
Pixel art game sprite, cozy coniferous forest adventure style, detailed chibi proportions, warm earthy palette, fine pixel texture. A small moss-green round creature with orange eyes, tiny leaf sprout on top, side view. Show as a horizontal spritesheet: 4 idle frames, 6 rolling frames, 4 roll-attack frames (curl into ball), 2 hurt frames, 4 death frames. Moss green body, orange eyes, 1px dark outline, cream #f0ead8 background.
```

友好阶1 幼灵：

```
Pixel art game sprite, same cozy chibi pixel style, 16x16. A tiny cute moss ball spirit: round green body, big orange eyes, small leaf on top, chubby. Single idle pose, side view, cream #f0ead8 background.
```

友好阶2 成灵（苔甲团）：

```
Pixel art game sprite, same cozy chibi pixel style, 16x16. The moss ball spirit evolved: slightly bigger, small mossy shell armor on back, two leaves on head, orange eyes. Single idle pose, side view, cream #f0ead8 background.
```

---

## 四、掉落物 / 拾取物（放 items/）

一张图全部出齐：

```
Pixel art game item sheet, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. A row of small game pickup items on cream #f0ead8 background, each 16x16 pixels: a gold coin, a glowing blue xp crystal shard, a red heart health fragment, a sharp brown hedgehog spike, a white boar tusk, a purple spore cap, an ancient bronze gear, a mossy leaf charm, a glowing orange fox spirit fragment, a glowing green moss spirit fragment. Clean flat colors, 1px dark outline.
```

---

## 五、武器（独立图标，装备切换用）

**短剑：**
```
Pixel art game icon, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. A short steel sword icon, silver blade, golden crossguard, brown leather grip, side angle, 32x32 pixels, 1px dark outline, cream #f0ead8 background.
```

**短弓：**
```
Pixel art game icon, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. A short wooden bow icon, curved brown wood, taut string, a single arrow nocked, 32x32 pixels, 1px dark outline, cream #f0ead8 background.
```

---

## 六、HUD / UI 界面

**背包 / 储物界面（打开背包的面板）：**
```
Pixel art game UI panel, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. An open inventory backpack interface: a large parchment-colored panel with wooden frame border, 4 columns x 5 rows of empty item slots with subtle borders, a small gold coin counter at top right, a close button with X icon at top right corner, decorative pinecones in corners. 16:9 widescreen panel, cream #f0ead8 background, 1px dark outline.
```

**灵宠 HUD 条（左下角小横条）：**
```
Pixel art game UI kit, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. A pet HUD widget on cream #f0ead8 background: a small square fox avatar portrait on left, next to it a horizontal green experience bar, below the bar a small "Q" skill button icon with cooldown overlay ring. Compact horizontal layout, 1px dark outline.
```

**Boss 血条（顶部横条）：**
```
Pixel art game UI bar, cozy coniferous forest adventure style, warm earthy palette, fine pixel texture. A long boss health bar across the top of the screen: dark wooden frame, red health fill inside, small moss guardian icon at left, segmented tick marks. Wide horizontal bar, cream #f0ead8 background, 1px dark outline.
```

---

## 七、生成顺序建议

1. 先出刺猬、野猪、孢子菇三个小怪 spritesheet（江艳菲等素材接逻辑）
2. 再出 Boss 两阶段
3. 灵宠敌对形态 + 友好阶1
4. 掉落物整排 + 武器图标
5. 背包界面 + HUD 条 + Boss 血条

出完丢进 `Desktop\art-asset\`，我负责去背、命名、入库、提 PR。
