extends Node2D

const LIFETIME := 0.20
var _age := 0.0
var _tint := Color.WHITE


static func spawn(actor: Node2D, feet_offset: Vector2, tint: Color) -> void:
	var effect := new()
	effect._tint = tint
	effect.z_index = actor.z_index - 1
	actor.get_parent().add_child(effect)
	effect.global_position = actor.global_position + feet_offset


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var progress := _age / LIFETIME
	var tint := _tint
	tint.a = 0.9 * (1.0 - progress)
	for side in [-1.0, 1.0]:
		for i in 3:
			var x := float(side) * (4.0 + i * 4.0 + 18.0 * progress)
			var y := 4.0 * progress - i * 2.0
			draw_rect(Rect2(Vector2(x, y).round(), Vector2(5 - i, 2)), tint)
