extends RefCounted
## "入画后才开战"统一判定（森林小怪共用）。
##
## 需求：敌人还没进入画面就开始攻击（例如孢子菇还在画外就发射子弹）是不允许的。
## 这里只负责"攻击起手"门控：
##   - 敌人从画外走入时照常移动/追击，但 state 机在 IDLE 等起手条件里要调用 _can_attack()；
##   - 只有敌人本体中心真正进入当前相机可视矩形（内缩 inset 像素）后，_can_attack() 才返回 true；
##   - 一旦入画就永久解除门控（敌人脚本里的 _engaged 置 true），不会因边缘抖动反复起手/取消。
## 不影响重力、受击、死亡与掉落；没有相机（独立小测试场景）时不做限制。

const DEFAULT_INSET := 12.0

static func is_in_camera_view(actor: Node2D, inset: float = DEFAULT_INSET) -> bool:
	if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
		return false
	var viewport := actor.get_viewport()
	if viewport == null:
		return false
	var camera := viewport.get_camera_2d()
	if camera == null:
		return true
	var view_size := actor.get_viewport_rect().size / camera.zoom
	var center := camera.global_position + camera.offset
	var rect := Rect2(center - view_size * 0.5, view_size).grow(-inset)
	return rect.has_point(actor.global_position)
