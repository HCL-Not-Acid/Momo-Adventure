# Tiles 地形素材清单

> 对照依据：《美术需求收集与状态追踪表》场景与环境、《ART_WORKING_SHEET》林地地形
> 规范：普通地砖 16×16（可 32×16），PNG 透明底，可无缝平铺

## 已完成（整图已入库，未拆分）

| 文件 | 说明 | 状态 |
|---|---|---|
| `forest_tileset_sheet.png` | 森林地形精灵表整图 | ✅ 已有整图，需按 tile 拆分或按 tileset 使用 |

## 待完成（按 ART_WORKING_SHEET 需拆出以下地块）

| 文件 | 用途 | 尺寸 |
|---|---|---|
| `forest_grass.png` | 草地地表 | 16×16 |
| `forest_grass_top.png` | 草地顶面（带草沿） | 16×16 |
| `forest_dirt.png` | 泥土 | 16×16 |
| `forest_trunk.png` | 树干 | 16×16 |
| `forest_leaves.png` | 树叶团 | 16×16 |
| `forest_stone.png` | 石头 | 16×16 |
| `forest_water.png` | 水面 | 16×16 |
| `forest_platform.png` | 可站立小平台 | 16×16 |

## 备注

- 第一关地形为苔绿色草地，可无缝拼接；若 `forest_tileset_sheet.png` 已含上述地块，拆分命名即可。
- 背景层见 `assets/backgroud/`（已完成 4 时段背景 + 主菜单背景）。
