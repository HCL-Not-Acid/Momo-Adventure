extends RefCounted
## 两位玩家的提示与按键判定共用同一个脚边范围。
const TERRAIN := 2 | 128


static func nearest(actor: CharacterBody2D, feet: Vector2, partner: bool, include_full := false) -> Node2D:
	if actor.get("dead"):
		return null
	var closest: Node2D
	var best := INF
	var blocked_potion: Node2D
	var excluded: Array[RID] = [actor.get_rid()]
	for teammate in actor.get_tree().get_nodes_in_group("players"):
		if teammate is PhysicsBody2D:
			excluded.append(teammate.get_rid())
	var space := actor.get_world_2d().direct_space_state
	for item in actor.get_tree().get_nodes_in_group("pickups"):
		if not item is Node2D or item.is_queued_for_deletion() or not item.has_method("try_pickup") or item.get("_picked"):
			continue
		var offset: Vector2 = item.global_position - feet
		if absf(offset.x) > 48 or offset.y < -36 or offset.y > 16 or offset.length_squared() >= best:
			continue
		var id := "pet_firefox_egg" if item is FoxEggPickup else str(item.get("item_id"))
		if id in ["pet_moss_egg", "pet_firefox_egg"]:
			if partner:
				continue
			var manager := actor.get_node("PetManager")
			if manager.is_hatching() or is_instance_valid(manager.active_pet):
				continue
		var full := id == "health_potion" and int(actor.get("health")) >= int(actor.get("max_health"))
		if full and not include_full:
			continue
		# 蛋的原点在地面，射线终点抬高一点，避免把所在平台误判成遮挡。
		var ray := PhysicsRayQueryParameters2D.create(feet + Vector2.UP * 12,
				item.global_position + Vector2.UP, TERRAIN, excluded)
		ray.hit_from_inside = true
		if not space.intersect_ray(ray).is_empty():
			continue
		if full:
			blocked_potion = item
			continue
		best = offset.length_squared()
		closest = item
	return closest if closest != null else blocked_potion


static func collect(actor: CharacterBody2D, feet: Vector2, partner: bool) -> void:
	var item := nearest(actor, feet, partner, true)
	if item != null:
		item.call("try_pickup", actor)
