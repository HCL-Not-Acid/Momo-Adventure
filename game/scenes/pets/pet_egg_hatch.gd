extends Node2D
## 拾取后显示的苔团蛋孵化过程，管理器在4秒时生成玩家2角色。

const EGG_SHEET := preload("res://assets/sprites/enemies/pet_moss_egg__spritesheet.png")
# 各动画帧内最低不透明像素（蛋底）到 region 底边的透明留白，用于让蛋底边贴地
const ANIM_BOTTOM_GAP := {
	"incubation": 28.0,
	"cracking": 26.0,
	"hatching": 47.0,
}

var _sprite: Sprite2D
var _frames: Array[AtlasTexture] = []
var _elapsed := 0.0
var _frame_elapsed := 0.0
var _current_animation := "incubation"
var _current_index := 0


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(0.2, 0.2)
	add_child(_sprite)
	_set_animation("incubation")


func _process(delta: float) -> void:
	_elapsed += delta
	_frame_elapsed += delta
	if _elapsed >= 2.0 and _current_animation != "hatching":
		_set_animation("hatching")
	elif _elapsed >= 1.0 and _current_animation == "incubation":
		_set_animation("cracking")
	var frame_duration := 0.25 if _current_animation == "incubation" else 0.1428
	if _frame_elapsed >= frame_duration:
		_frame_elapsed = 0.0
		_current_index = (_current_index + 1) % _frames.size()
		_sprite.texture = _frames[_current_index]
		_update_sprite_anchor()


func _set_animation(animation_name: String) -> void:
	_current_animation = animation_name
	_current_index = 0
	_frame_elapsed = 0.0
	_frames.clear()
	var regions: Array[Rect2i]
	if animation_name == "hatching":
		regions = [
			Rect2i(45, 825, 190, 195), Rect2i(249, 825, 190, 195),
			Rect2i(443, 825, 190, 195), Rect2i(635, 825, 190, 195),
			Rect2i(829, 825, 190, 195), Rect2i(1047, 825, 190, 195),
			Rect2i(1280, 825, 190, 195),
		]
	elif animation_name == "cracking":
		regions = [
			Rect2i(50, 570, 190, 205), Rect2i(255, 570, 200, 205),
			Rect2i(470, 570, 205, 205), Rect2i(690, 570, 205, 205),
			Rect2i(915, 570, 190, 205), Rect2i(1100, 570, 195, 205),
			Rect2i(1295, 570, 205, 205),
		]
	else:
		regions = [
			Rect2i(64, 315, 220, 220), Rect2i(358, 315, 220, 220),
			Rect2i(615, 315, 220, 220), Rect2i(852, 315, 220, 220),
		]
	for region in regions:
		var atlas := AtlasTexture.new()
		atlas.atlas = EGG_SHEET
		atlas.region = Rect2(Vector2(region.position), Vector2(region.size))
		_frames.append(atlas)
	_sprite.texture = _frames[0]
	_update_sprite_anchor()


## 让当前帧内最低不透明像素（蛋底）对齐节点原点，避免孵化过程悬空。
func _update_sprite_anchor() -> void:
	if _frames.is_empty():
		return
	var frame := _frames[_current_index]
	var gap := float(ANIM_BOTTOM_GAP.get(_current_animation, 0.0))
	_sprite.position.y = -(frame.region.size.y * 0.5 - gap) * _sprite.scale.y
