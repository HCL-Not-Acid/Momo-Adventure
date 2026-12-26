extends Control

## 开场过场：在主菜单与旅人手记之间播放 momo.ogv（旅人油灯下拆读「北方驿站来信」）。
## 按钮从视频开始播放就存在：点一下按钮快进到最后一帧并暂停，再点一下进入旅人手记。
## 沿用整体等比缩放 + 居中留深绿边（82,99,67），不拉伸、不裁切。

const INTRO_SCENE := "res://scenes/ui/intro_menu.tscn"
const VIDEO_STREAM := "res://momo_ui/art/momo.ogv"
const FPS := 30.0

@onready var video_player: VideoStreamPlayer = $VideoPlayer
@onready var continue_btn: TextureButton = $ContinueBtn

enum Phase { PLAYING, PAUSED_AT_END, LEAVING }
var _phase := Phase.PLAYING


func _ready() -> void:
	_pause_menu_music()
	get_viewport().size_changed.connect(_layout_to_viewport)
	_layout_to_viewport()
	video_player.finished.connect(_on_video_finished)
	continue_btn.pressed.connect(_on_click)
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


## 第一次点按钮快进到最后一帧并暂停，第二次点按钮进入手记页。
func _on_click() -> void:
	match _phase:
		Phase.PLAYING:
			_skip_to_last_frame()
		Phase.PAUSED_AT_END:
			_go_next()


## 快进到最后一帧并暂停（按钮从头到尾都可见，无需再切换显隐）。
func _skip_to_last_frame() -> void:
	_phase = Phase.PAUSED_AT_END
	var last_frame := maxf(video_player.get_stream_length() - 1.0 / FPS, 0.0)
	video_player.stream_position = last_frame
	video_player.paused = true


## 视频自然播完时同样等玩家再点按钮进入手记页。
func _on_video_finished() -> void:
	if _phase == Phase.PLAYING:
		_phase = Phase.PAUSED_AT_END


func _go_next() -> void:
	if _phase == Phase.LEAVING:
		return
	_phase = Phase.LEAVING
	video_player.stop()
	video_player.stream = null
	get_tree().change_scene_to_file(INTRO_SCENE)
