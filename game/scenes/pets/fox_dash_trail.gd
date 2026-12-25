extends Area2D
## 一次短冲共用一个触发区，沿实际走过的地面逐段铺开。

const SHEET := preload("res://assets/sprites/enemies/fox_dash_trail.png")
const LIFETIME := 3.0
## 火焰对敌人的伤害：每条火尾对同一只敌人只结算一次（站在火里或之后走进火里的敌人都会被烧到）
const TRAIL_DAMAGE := 12
const HIT_ATTACK_TYPE := "fox_trail"
var recipient: Node2D
var _spans: Array[Rect2] = []
var _life := LIFETIME
var _frame := 0
var _used := false
var _hit_enemies: Dictionary = {}   # 已结算过的敌人 instance_id，避免同一条火尾反复扣血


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


func _physics_process(_delta: float) -> void:
	_damage_enemies_on_trail()


## 逐帧扫描 enemies 组：与任一火焰段重叠且尚未结算过的敌人扣一次血。
## 敌人的受击盒/身体在各自脚本里层数不一（32/16/0 + 独立 Hurtbox），统一按身体碰撞矩形与
## 火焰段矩形求交，不依赖物理层碰撞信号。
func _damage_enemies_on_trail() -> void:
	if _spans.is_empty():
		return
	for candidate in get_tree().get_nodes_in_group("enemies"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var enemy := candidate as Node2D
		if enemy.is_queued_for_deletion() or not enemy.has_method("take_damage"):
			continue
		var id := enemy.get_instance_id()
		if _hit_enemies.has(id):
			continue
		var hp_value: Variant = enemy.get("hp")
		if hp_value != null and int(hp_value) <= 0:
			continue
		if not _enemy_overlaps_spans(enemy):
			continue
		_hit_enemies[id] = true
		enemy.call("take_damage", TRAIL_DAMAGE, enemy.global_position, HIT_ATTACK_TYPE)


func _enemy_overlaps_spans(enemy: Node2D) -> bool:
	var rect := _enemy_body_rect(enemy).grow(-1.0)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false
	for span in _spans:
		var world_span := Rect2(to_global(span.position), span.size).grow(2.0)
		if world_span.intersects(rect):
			return true
	return false


## 敌人本体碰撞矩形（世界坐标）：取本体上的第一个碰撞形状，跳过 Hurtbox/AttackBox 这类 Area2D 子区域。
func _enemy_body_rect(enemy: Node2D) -> Rect2:
	for c in enemy.find_children("*", "CollisionShape2D", true, false):
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.get_parent() is Area2D:
			continue
		var center := cs.global_position
		var gscale := cs.global_scale.abs()
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			var size := Vector2(s.x * gscale.x, s.y * gscale.y)
			return Rect2(center - size * 0.5, size)
		if cs.shape is CapsuleShape2D:
			var cap := cs.shape as CapsuleShape2D
			var size := Vector2(cap.radius * 2.0 * gscale.x, cap.height * gscale.y)
			return Rect2(center - size * 0.5, size)
	return Rect2(enemy.global_position - Vector2(14.0, 28.0), Vector2(28.0, 40.0))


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
