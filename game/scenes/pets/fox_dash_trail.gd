extends Area2D
## 一次短冲共用一个触发区，沿实际走过的地面逐段铺开。

const SHEET := preload("res://assets/sprites/enemies/fox_dash_trail.png")
const LIFETIME := 3.0
var recipient: Node2D
var _spans: Array[Rect2] = []
var _life := LIFETIME
var _frame := 0
var _used := false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	monitorable = false
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	body_entered.connect(_on_body_entered)


func extend_to(start: Vector2, finish: Vector2) -> void:
	var a := to_local(start).round()
	var b := to_local(finish).round()
	var width := absf(b.x - a.x)
	if width < 1.0:
		return
	_life = LIFETIME
	var ground := roundf((a.y + b.y) * 0.5)
	var left := minf(a.x, b.x)
	_spans.append(Rect2(left, ground - 26, width, 32))
	if not _used:
		var box := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = Vector2(width, 10)
		box.shape = shape
		box.position = Vector2(left + width * 0.5, ground - 5)
		add_child(box)
	queue_redraw()


func _on_body_entered(body: Node2D) -> void:
	if not _used and body == recipient and body.has_method("receive_fox_trail"):
		_used = true
		set_deferred("monitoring", false)
		body.call("receive_fox_trail")


func _process(delta: float) -> void:
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	var next := int((LIFETIME - _life) * 10) % 4
	if next != _frame:
		_frame = next
		queue_redraw()


func _draw() -> void:
	for span in _spans:
		var x := span.position.x
		while x < span.end.x:
			var u := fposmod(x, 64.0)
			var width := minf(64.0 - u, span.end.x - x)
			draw_texture_rect_region(SHEET, Rect2(x, span.position.y, width, 32),
					Rect2(_frame * 64 + u, 0, width, 32))
			x += width
