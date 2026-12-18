extends Control

## 山谷绘本版音量滑块：木轨 + 绿色填充 + 橡果滑块的像素级绘制。
## 全部用 _draw() 按整数坐标画，不走 Control 布局，避免贴图被拉伸或尺寸被布局改写。

signal value_changed(value: float)

## 轨道两端装饰留白（1x 版 track 宽 552，绿色槽实际 64..492）
const FILL_LEFT := 64.0
const FILL_RIGHT := 60.0
const FILL_TOP := 15.0
const THUMB_Y := 1.0

@export var track_texture: Texture2D
@export var fill_texture: Texture2D
@export var thumb_texture: Texture2D

var value := 0.7
var enabled := true


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	queue_redraw()


func set_value(v: float) -> void:
	value = clampf(v, 0.0, 1.0)
	queue_redraw()
	value_changed.emit(value)


func set_enabled(on: bool) -> void:
	enabled = on
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	modulate = Color(1, 1, 1) if on else Color(0.5, 0.5, 0.5)
	queue_redraw()


func _draw() -> void:
	if track_texture != null:
		draw_texture(track_texture, Vector2.ZERO)
	var span := maxf(1.0, size.x - FILL_LEFT - FILL_RIGHT)
	var w := maxf(1.0, roundf(span * value))
	if fill_texture != null:
		# 只裁切左侧 w 像素，不缩放，保持像素原样
		draw_texture_rect_region(fill_texture, Rect2(FILL_LEFT, FILL_TOP, w, fill_texture.get_height()),
			Rect2(0.0, 0.0, w, fill_texture.get_height()))
	if thumb_texture != null:
		var tx := roundf(FILL_LEFT + span * value - thumb_texture.get_width() * 0.5)
		draw_texture(thumb_texture, Vector2(tx, THUMB_Y))


func _gui_input(event: InputEvent) -> void:
	if not enabled:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		_drag_to(mb.position.x)
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_drag_to(mm.position.x)
		accept_event()


func _drag_to(x: float) -> void:
	var span := maxf(1.0, size.x - FILL_LEFT - FILL_RIGHT)
	set_value((x - FILL_LEFT) / span)
