extends Sprite2D
## river.tscn 水流动画。
## river-sheet02.png 是 2 列 x 8 行、每帧 110x55 的动画帧图集；
## 运行时逐帧切换 region_rect，让河水看起来在流动，不改动贴图资源本身。

@export var fps: float = 2.0
@export var frame_count: int = 8
@export var column: int = 0
@export var frame_size: Vector2 = Vector2(110.0, 55.0)

var _frame: int = 0
var _elapsed: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	region_enabled = true
	if frame_size.x <= 0.0 or frame_size.y <= 0.0:
		return
	if texture != null:
		var max_column: int = maxi(0, int(texture.get_width() / frame_size.x) - 1)
		column = clampi(column, 0, max_column)
		frame_count = clampi(
			frame_count,
			1,
			maxi(1, int(ceil(float(texture.get_height()) / frame_size.y)))
		)
	_apply_frame()


func _process(delta: float) -> void:
	if not region_enabled or frame_count <= 1:
		return
	_elapsed += delta
	var step: float = 1.0 / maxf(fps, 0.01)
	while _elapsed >= step:
		_elapsed -= step
		_frame = (_frame + 1) % frame_count
		_apply_frame()


func _apply_frame() -> void:
	region_rect = Rect2(
		float(column) * frame_size.x,
		float(_frame) * frame_size.y,
		frame_size.x,
		frame_size.y
	)
