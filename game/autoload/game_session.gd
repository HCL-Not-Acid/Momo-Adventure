extends Node

## 全局关卡信息（跨场景保留，供失败页 / 结算页 / 暂停菜单判断“现在是第几关”）。
## 关卡编号从 1 开始：1 = 月影墓园，2 = 雾光菌林。

const LEVEL_NAMES := {
	1: "月影墓园",
	2: "雾光菌林",
}
const LEVEL_SCENES := {
	1: "res://scenes/forest_level/new_forest.tscn",
	2: "res://scenes/winter-level/winter_level.tscn",
}

var level := 1
var next_level_growth: Dictionary = {}


func set_level(value: int) -> void:
	level = clampi(value, 1, 2)


func level_name() -> String:
	return LEVEL_NAMES.get(level, LEVEL_NAMES[1])


func level_scene() -> String:
	return LEVEL_SCENES.get(level, LEVEL_SCENES[1])


func is_last_level() -> bool:
	return level >= 2
