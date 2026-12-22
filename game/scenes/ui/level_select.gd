extends Control

## Level select（森林原木 UI 版）
## 画面使用 res://momo_ui/choose.tscn（640×360，两关卡片：月影墓园 / 雾光菌林），
## 交互统一走该页面的 action_requested(action, level) 信号：
##   back  → 返回主菜单
##   start → 进入所选关卡（level 从 1 开始）
## 旧版的 3 张卡片、锁提示弹窗、通关弹窗已由本页内置的卡片锁定态与结算页取代。

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
## 正式整合：选关直接进入对应的关卡运行器（关卡+玩家+敌人+HUD 已组装好）。
## 旧的 res://main.tscn 只是空 Node2D，已不再作为关卡入口。
const LEVEL_SCENES := {
	1: "res://scenes/integration/forest_player_enemy_test.tscn",
	2: "res://scenes/integration/winter_player_enemy_test.tscn",
}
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
	get_viewport().size_changed.connect(_center_ui)
	_center_ui()


## 整体等比缩放并居中：背景、卡牌、标题、按钮共用一个缩放系数，构图比例永远不变；
## 窗口不是 16:9 时多出来的部分留深绿底色，不拉伸、不裁切
func _center_ui() -> void:
	if ui == null:
		return
	var vp := get_viewport_rect().size
	var s: float = minf(vp.x / 640.0, vp.y / 360.0)
	ui.scale = Vector2(s, s)
	ui.position = ((vp - Vector2(640.0, 360.0) * s) * 0.5).round()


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
			_set_session_level(level)
			_play_level_music(level)
			_goto_level(level)
		"next":
			_set_session_level(2)
			_play_level_music(2)
			_goto_level(2)


## 按关卡编号跳到对应关卡运行器；未知编号回退到第一关，避免再跳空壳场景。
func _goto_level(level: int) -> void:
	var path: String = LEVEL_SCENES.get(level, LEVEL_SCENES[1])
	get_tree().change_scene_to_file(path)


## 把关卡编号记到全局，失败页 / 结算页据此选对应版本
func _set_session_level(level: int) -> void:
	var session := get_node_or_null("/root/GameSession")
	if session != null:
		session.call("set_level", level)


func _play_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")


func _play_level_music(level: int) -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_level_music", level)
