extends Node2D

## 通关结算（森林原木 UI 版）：使用 res://momo_ui/final.tscn（雾光菌林 · 顺利通关）。
## 由 win_door.gd 在当前场景上方叠加显示（不切场景、不黑屏），
## 页面按钮走 action_requested(action, level)：select → 返回选关，exit → 返回主菜单。

const SELECT_SCENE := "res://scenes/ui/level_select.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const SAVE_PATH := "user://progress.cfg"

@onready var ui: Control = $MomoUI


func _ready() -> void:
	if ui != null:
		ui.connect("action_requested", _on_action_requested)


## 通关后把进度写进 user://progress.cfg（与旧版选关的解锁规则一致）。
## 只在真正通关时由 win_door.gd 调用；单独打开本场景预览不会改存档。
func mark_cleared() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var unlocked := int(cfg.get_value("progress", "unlocked", 1))
	if unlocked < 2:
		cfg.set_value("progress", "unlocked", 2)
		cfg.save(SAVE_PATH)


func _on_action_requested(action: String, _level: int) -> void:
	match action:
		"select":
			_play_menu_music()
			get_tree().change_scene_to_file(SELECT_SCENE)
		"exit":
			_play_menu_music()
			get_tree().change_scene_to_file(MENU_SCENE)


func _play_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")
