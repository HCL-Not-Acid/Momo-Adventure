class_name DropTable
extends Resource
## 掉落表资源：包含若干条掉落项。
## 由掉落生成器(drop_spawner.gd)读取并掷随机。
## 字段约定见 enemy-rules.md §7。

@export var table_id: String = ""
@export var entries: Array[DropEntry] = []
