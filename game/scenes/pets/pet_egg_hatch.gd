extends Node2D
## 拾取后显示对应宠物的孵化过程，管理器在4秒时生成玩家2角色。

const EGG_SHEET := preload("res://assets/sprites/enemies/pet_moss_egg__spritesheet.png")
const FOX_EGG_SHEET := preload("res://assets/sprites/enemies/pet_firefox_egg_spritesheet.png")
const FOX_REGIONS := {
	"incubation": [Rect2(76, 343, 178, 148), Rect2(330, 342, 177, 148), Rect2(584, 342, 176, 148), Rect2(844, 341, 182, 149)],
	"cracking": [Rect2(66, 581, 168, 144), Rect2(309, 581, 180, 144), Rect2(543, 581, 185, 144), Rect2(795, 581, 188, 142), Rect2(1047, 581, 189, 142), Rect2(1300, 581, 187, 142)],
	"hatching": [Rect2(65, 822, 183, 155), Rect2(309, 822, 185, 155), Rect2(550, 822, 203, 156), Rect2(801, 822, 200, 154), Rect2(1045, 822, 196, 155), Rect2(1290, 822, 191, 153)],
}
# 各动画帧内最低不透明像素（蛋底）到 region 底边的透明留白，用于让蛋底边贴地
const ANIM_BOTTOM_GAP := {
	"incubation": 28.0,
	"cracking": 26.0,
	"hatching": 47.0,
}

var species := "moss"
var _sprite: Sprite2D
var _frames: Array[AtlasTexture] = []
var _elapsed := 0.0
var _frame_elapsed := 0.0
var _current_animation := "incubation"
var _current_index := 0


func _ready() -> void:
	_sprite = Sprite2D.new()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2.ONE * (32.0 / 142.0 if species == "firefox" else 0.2)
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
	if species == "firefox":
		var phase_duration := 2.0 if _current_animation == "hatching" else 1.0
		frame_duration = phase_duration / float(_frames.size())
	if _frame_elapsed >= frame_duration:
		_frame_elapsed = 0.0
		_current_index = mini(_current_index + 1, _frames.size() - 1) if species == "firefox" \
			else (_current_index + 1) % _frames.size()
		_sprite.texture = _frames[_current_index]
		_update_sprite_anchor()


func _set_animation(animation_name: String) -> void:
	_current_animation = animation_name
	_current_index = 0
	_frame_elapsed = 0.0
	_frames.clear()
	if species == "firefox":
		for region: Rect2 in FOX_REGIONS[animation_name]:
			var frame := AtlasTexture.new()
			frame.atlas = FOX_EGG_SHEET
			frame.region = region
			_frames.append(frame)
		_sprite.texture = _frames[0]
		_update_sprite_anchor()
		return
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
	var gap := 1.0 if species == "firefox" else float(ANIM_BOTTOM_GAP.get(_current_animation, 0.0))
	_sprite.position.y = -(frame.region.size.y * 0.5 - gap) * _sprite.scale.y
