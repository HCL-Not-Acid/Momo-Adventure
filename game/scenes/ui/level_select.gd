extends Control

## Level select（森林原木 UI 版）
## 画面使用 res://momo_ui/choose.tscn（640×360，两关卡片：月影墓园 / 雾光菌林），
## 交互统一走该页面的 action_requested(action, level) 信号：
##   back  → 返回主菜单
##   start → 进入所选关卡（level 从 1 开始）
## 旧版的 3 张卡片、锁提示弹窗、通关弹窗已由本页内置的卡片锁定态与结算页取代。

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
## 主菜单预先打包好：后台加载关卡期间返回也能用 change_scene_to_packed 立即切换，不触发同步读盘
const MENU_PACKED := preload("res://scenes/ui/main_menu.tscn")
## 正式整合：选关直接进入对应的关卡运行器（关卡+玩家+敌人+HUD 已组装好）。
## 旧的 res://main.tscn 只是空 Node2D，已不再作为关卡入口。
const LEVEL_SCENES := {
	1: "res://scenes/integration/forest_player_enemy_test.tscn",
	2: "res://scenes/integration/winter_player_enemy_test.tscn",
}
const SAVE_PATH := "user://progress.cfg"
## 存档格式版本：只采信当前版本写下的通关记录。
## 旧格式（无 version 字段，例如早期测试脚本遗留的 unlocked=2）一律视为未通关，第二关保持上锁。
const SAVE_VERSION := 1

## 打开存档锁：为 true 时按 user://progress.cfg 的 unlocked 决定雾光菌林是否上锁；
## 为 false 时两关都开放（仅供单独调试选关页，正式入口 level_select.tscn 已设为 true）。
@export var use_progress_lock := true

@onready var ui: Control = $MomoUI

# 已解锁关卡数（1 = 只有第一关）
var unlocked := 2

# 已在后台发起预加载的关卡（避免重复请求）
var _preload_paths := {}
# 正在等待后台加载完成、准备进入的关卡
var _pending_level := 0
var _pending_path := ""
var _loading_label: Label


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
	_build_loading_label()
	# 进入选关界面就在后台线程预加载关卡场景，点“开始”后无需等待同步读盘
	_preload_level_async(1)
	_preload_level_async(2)


## 未预加载完就点“开始”时的轻量提示（加载在后台线程进行，界面不冻结）
func _build_loading_label() -> void:
	if ui == null:
		return
	_loading_label = Label.new()
	_loading_label.name = "LoadingHint"
	_loading_label.text = "载入中…"
	_loading_label.visible = false
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_label.add_theme_font_size_override("font_size", 10)
	_loading_label.add_theme_color_override("font_color", Color(0.93, 0.88, 0.72, 1))
	_loading_label.add_theme_color_override("font_outline_color", Color(0.07, 0.11, 0.07, 1))
	_loading_label.add_theme_constant_override("outline_size", 3)
	_loading_label.position = Vector2(220, 332)
	_loading_label.size = Vector2(200, 16)
	ui.add_child(_loading_label)


## 后台线程预加载关卡场景（主菜单里可能已为第一关发起过同一请求，会直接复用）
func _preload_level_async(level: int) -> void:
	if level < 1 or level > unlocked:
		return
	if _preload_paths.has(level):
		return
	var path: String = LEVEL_SCENES.get(level, "")
	if path == "":
		return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		if ResourceLoader.load_threaded_request(path) != OK:
			return
	elif status == ResourceLoader.THREAD_LOAD_FAILED:
		return
	_preload_paths[level] = path


func _process(_delta: float) -> void:
	if _pending_level <= 0:
		return
	var status := ResourceLoader.load_threaded_get_status(_pending_path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_enter_level(_pending_path)
	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		# 兜底：后台加载失败时退回同步加载
		var path := _pending_path
		_clear_pending()
		var packed := load(path) as PackedScene
		if packed != null:
			get_tree().change_scene_to_packed(packed)


func _enter_level(path: String) -> void:
	_clear_pending()
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	if packed == null:
		packed = load(path) as PackedScene
	if packed == null:
		return
	get_tree().change_scene_to_packed(packed)


func _clear_pending() -> void:
	_pending_level = 0
	_pending_path = ""
	if _loading_label != null:
		_loading_label.visible = false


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
	if cfg.load(SAVE_PATH) != OK:
		return
	if int(cfg.get_value("progress", "version", 0)) < SAVE_VERSION:
		return
	unlocked = clampi(int(cfg.get_value("progress", "unlocked", 1)), 1, LEVEL_SCENES.size())


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "version", SAVE_VERSION)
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
			_clear_pending()
			_play_menu_music()
			get_tree().change_scene_to_packed(MENU_PACKED)
		"start":
			# 已在载入中时忽略重复点击；只能进入已解锁且已点选的关卡
			if _pending_level > 0 or level < 1 or level > unlocked:
				return
			_set_session_level(level)
			_play_level_music(level)
			_goto_level(level)
		"next":
			if _pending_level > 0:
				return
			_set_session_level(2)
			_play_level_music(2)
			_goto_level(2)


## 按关卡编号跳到对应关卡运行器；未知编号回退到第一关，避免再跳空壳场景。
## 场景资源平时已由后台线程预加载：加载完成则立即切换（不卡顿）；
## 尚未完成则挂起等待，在 _process 里轮询到加载完成再切，期间界面保持响应。
func _goto_level(level: int) -> void:
	var path: String = LEVEL_SCENES.get(level, LEVEL_SCENES[1])
	_preload_level_async(level)
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_enter_level(path)
		return
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(path)
	_pending_level = level
	_pending_path = path
	if _loading_label != null:
		_loading_label.visible = true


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
