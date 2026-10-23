extends StaticBody2D
## Stationary graybox target with 30 HP.

var health := 30
var defeated := false
var health_label: Label


func _ready() -> void:
	health_label = Label.new()
	health_label.position = Vector2(-45, -57)
	health_label.size = Vector2(90, 20)
	health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(health_label)
	_update_label()


func take_damage(amount: int) -> void:
	if defeated:
		return
	health = maxi(0, health - amount)
	if health <= 0:
		defeated = true
		var contact_area := get_node_or_null("ContactArea") as Area2D
		if is_instance_valid(contact_area):
			contact_area.monitoring = false
			contact_area.collision_mask = 0
		_update_label()
		return
	_update_label()


func is_defeated() -> bool:
	return defeated


func _update_label() -> void:
	if is_instance_valid(health_label):
		health_label.text = "击败" if defeated else "靶子 HP：%d" % health
