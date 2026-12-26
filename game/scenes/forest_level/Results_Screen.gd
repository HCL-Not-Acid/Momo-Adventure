extends CanvasLayer

## 通关结算（森林原木 UI 版）：
##   第一关（月影墓园）→ res://momo_ui/first.tscn（“下一关” + “返回/退出”）
##   第二关（雾光菌林）→ res://momo_ui/final.tscn（“返回选关” + “退出”）
## 由 win_door.gd 在当前场景上方叠加显示（不切场景、不黑屏），
## 页面按钮走 action_requested(action, level)：next → 进第二关，select → 返回选关，exit → 返回主菜单。

const SELECT_SCENE := "res://scenes/ui/level_select.tscn"
const LEVEL_SCENE := "res://scenes/integration/winter_player_enemy_test.tscn"
const SAVE_PATH := "user://progress.cfg"
## 与 level_select.gd 的 SAVE_VERSION 保持一致
const SAVE_VERSION := 1
const FIRST_PAGE := preload("res://momo_ui/first.tscn")
const FINAL_PAGE := preload("res://momo_ui/final.tscn")

## 0 = 按 GameSession.level 自动判断；填 1/2 可强制指定（调试用）
@export var level := 0

var ui: Control
var next_level_growth: Dictionary = {}


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var page_level := _resolve_level()
	var packed: PackedScene = FINAL_PAGE if page_level >= 2 else FIRST_PAGE
	ui = packed.instantiate() as Control
	add_child(ui)
	if ui != null:
		ui.connect("action_requested", _on_action_requested)
	# 结算期间冻结世界：角色不再能移动/攻击，只有结算控件接收输入
	get_tree().paused = true


func _resolve_level() -> int:
	if level >= 1:
		return level
	var session := get_node_or_null("/root/GameSession")
	if session != null:
		return int(session.get("level"))
	return 1


## 通关后把进度写进 user://progress.cfg（两关通关都解锁到第二关）。
## 由第一关击败 Boss 后的通关卡片（forest_player_enemy_test._show_victory_card）调用；
## 单独打开本场景预览不会改存档。写入时带上 SAVE_VERSION，选关页只认当前版本的存档。
func mark_cleared() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var unlocked := int(cfg.get_value("progress", "unlocked", 1))
	if unlocked < 2:
		unlocked = 2
	cfg.set_value("progress", "version", SAVE_VERSION)
	cfg.set_value("progress", "unlocked", unlocked)
	cfg.save(SAVE_PATH)


func _on_action_requested(action: String, _level: int) -> void:
	get_tree().paused = false
	match action:
		"next":
			var session := get_node_or_null("/root/GameSession")
			if session != null:
				session.call("set_level", 2)
				session.set("next_level_growth", next_level_growth.duplicate())
			get_tree().change_scene_to_file(LEVEL_SCENE)
		"select":
			_play_menu_music()
			get_tree().change_scene_to_file(SELECT_SCENE)
		"exit":
			# 按钮写的是“退出游戏”，就真的退出程序，不再偷偷回主菜单
			get_tree().quit()


func _play_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")
