extends CanvasLayer

## 玩家或宠物死亡时显示的失败界面（森林原木 UI 版）。
## 画面使用 res://momo_ui/defeat.tscn（月影墓园）或 defeat_mist.tscn（雾光菌林），
## 页面按钮走 action_requested(action, level)：retry → 重新挑战，exit → 退出。
## 对外仍然只发 restart_requested / home_requested 两个信号，调用方无需改动。

signal restart_requested
signal home_requested

## true = 第二关（雾光菌林）失败页，false = 第一关（月影墓园）失败页
@export var mist_variant := false

const DEFEAT_PAGE := preload("res://momo_ui/defeat.tscn")
const DEFEAT_MIST_PAGE := preload("res://momo_ui/defeat_mist.tscn")

var page: Control


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var packed: PackedScene = DEFEAT_MIST_PAGE if mist_variant else DEFEAT_PAGE
	page = packed.instantiate() as Control
	add_child(page)
	if page != null:
		page.connect("action_requested", _on_action_requested)


func _on_action_requested(action: String, _level: int) -> void:
	match action:
		"retry":
			restart_requested.emit()
		"exit":
			home_requested.emit()
