extends CanvasLayer

## 玩家或宠物死亡时显示的失败界面（森林原木 UI 版）。
## 画面按当前关卡自动取：第一关 → res://momo_ui/defeat.tscn（月影墓园），
## 第二关 → res://momo_ui/defeat_mist.tscn（雾光菌林）。
## 页面按钮走 action_requested(action, level)：retry → 重新挑战，select → 返回选关。
## 对外发 restart_requested（重试）；home_requested 保留给旧调用方兼容，当前不再发出。
signal restart_requested
signal home_requested

## true = 强制雾光菌林版失败页；false = 按 GameSession.level 自动判断
@export var mist_variant := false
@export var force_variant := false

const DEFEAT_PAGE := preload("res://momo_ui/defeat.tscn")
const DEFEAT_MIST_PAGE := preload("res://momo_ui/defeat_mist.tscn")
const SELECT_SCENE := "res://scenes/ui/level_select.tscn"

var page: Control


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var pack_page: PackedScene = DEFEAT_MIST_PAGE if _is_mist_level() else DEFEAT_PAGE
	page = pack_page.instantiate() as Control
	add_child(page)
	if page != null:
		page.connect("action_requested", _on_action_requested)
	# 失败页出现时冻结世界，角色不再能移动/攻击
	get_tree().paused = true


func _is_mist_level() -> bool:
	if force_variant:
		return mist_variant
	var session := get_node_or_null("/root/GameSession")
	if session != null:
		return int(session.get("level")) >= 2
	return mist_variant


func _on_action_requested(action: String, _level: int) -> void:
	match action:
		"retry":
			get_tree().paused = false
			restart_requested.emit()
		"select":
			get_tree().paused = false
			get_tree().change_scene_to_file(SELECT_SCENE)
