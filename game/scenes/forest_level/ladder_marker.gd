extends Area2D

func _on_body_entered(body: Node2D):
	if body.is_in_group("player"):
		body.entering_ladder = true

func _on_body_exited(body: Node2D):
	if body.is_in_group("player"):
		body.entering_ladder = false
