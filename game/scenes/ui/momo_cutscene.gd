extends Control

## 开场过场：在主菜单与旅人手记之间播放 momo.ogv（旅人油灯下拆读「北方驿站来信」）。
## 视频播完自动进入旅人手记；按任意键或点击可跳过。
## 沿用整体等比缩放 + 居中留深绿边（82,99,67），不拉伸、不裁切。

const INTRO_SCENE := "res://scenes/ui/intro_menu.tscn"
const VIDEO_STREAM := "res://momo_ui/art/momo.ogv"

@onready var video_player: VideoStreamPlayer = $VideoPlayer

var _transitioning := false


func _ready() -> void:
	_pause_menu_music()
	get_viewport().size_changed.connect(_layout_to_viewport)
	_layout_to_viewport()
	video_player.finished.connect(_go_next)
	video_player.stream = load(VIDEO_STREAM)
	video_player.play()


## 整体等比缩放：背景与视频共用同一缩放系数并居中，构图比例不变。
func _layout_to_viewport() -> void:
	var vp := get_viewport_rect().size
	var s: float = minf(vp.x / 640.0, vp.y / 360.0)
	scale = Vector2(0.5, 0.5) * s
	position = ((vp - Vector2(640.0, 360.0) * s) * 0.5).round()


## 过场期间停掉菜单 BGM，让视频自带的配乐单独播放；进入手记页后会重新起菜单音乐。
func _pause_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager == null:
		return
	var player: AudioStreamPlayer = manager.get("music_player") as AudioStreamPlayer
	if player != null:
		player.stop()
	manager.set("current_track", "")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_go_next()
	elif event is InputEventMouseButton and event.pressed:
		_go_next()


func _go_next() -> void:
	if _transitioning:
		return
	_transitioning = true
	video_player.stop()
	video_player.stream = null
	get_tree().change_scene_to_file(INTRO_SCENE)
