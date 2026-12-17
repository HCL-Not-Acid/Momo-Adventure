extends Control

## Level select（森林原木 UI 版）
## 画面使用 res://momo_ui/choose.tscn（640×360，两关卡片：月影墓园 / 雾光菌林），
## 交互统一走该页面的 action_requested(action, level) 信号：
##   back  → 返回主菜单
##   start → 进入所选关卡（level 从 1 开始）
## 旧版的 3 张卡片、锁提示弹窗、通关弹窗已由本页内置的卡片锁定态与结算页取代。

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const LEVEL_SCENE := "res://main.tscn"
const SAVE_PATH := "user://progress.cfg"

## 打开存档锁：为 true 时按 user://progress.cfg 的 unlocked 决定雾光菌林是否上锁；
## 为 false（默认）时两关都开放，方便当前开发/测试阶段直接进关。
@export var use_progress_lock := false

@onready var ui: Control = $MomoUI

# 已解锁关卡数（1 = 只有第一关）
var unlocked := 2


func _ready() -> void:
	_load_progress()
	if ui != null:
		ui.set("second_unlocked", unlocked >= 2)
		# 子节点 _ready 已经按默认值刷过一次卡片，这里按存档结果重刷锁定态
		if ui.has_method("refresh"):
			ui.call("refresh")
		ui.connect("action_requested", _on_action_requested)
	_play_menu_music()


func _load_progress() -> void:
	if not use_progress_lock:
		unlocked = 2
		return
	unlocked = 1
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		unlocked = int(cfg.get_value("progress", "unlocked", 1))


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "unlocked", unlocked)
	cfg.save(SAVE_PATH)


## 供结算流程调用：记录已通关关卡，解锁下一关。
func show_victory(level: int) -> void:
	if level >= unlocked:
		unlocked = level + 1
		_save_progress()


func _on_action_requested(action: String, level: int) -> void:
	match action:
		"back":
			_play_menu_music()
			get_tree().change_scene_to_file(MENU_SCENE)
		"start":
			if level == 2 and unlocked < 2:
				return
			_play_level_music(level)
			get_tree().change_scene_to_file(LEVEL_SCENE)
		"next":
			_play_level_music(2)
			get_tree().change_scene_to_file(LEVEL_SCENE)


func _play_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")


func _play_level_music(level: int) -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_level_music", level)
