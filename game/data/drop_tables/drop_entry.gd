class_name DropEntry
extends Resource
## 单条掉落项：物品编号、最小/最大数量、掉落概率(0~1)、是否必掉。
## 字段约定见 enemy-rules.md §7（掉落表放 game/data/drop_tables/）。

@export var item_id: String = ""
@export var min_amount: int = 1
@export var max_amount: int = 1
@export_range(0.0, 1.0) var probability: float = 1.0
@export var guaranteed: bool = false
