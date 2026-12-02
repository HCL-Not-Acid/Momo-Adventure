extends MossPlayer2
class_name FirefoxPlayer2
## 火狐玩家 2：复用双人角色公共移动/资源规则，狐火弹为当前唯一实现技能之外的普攻。

const FIREBALL_SCENE := preload("res://scenes/pets/firefox_projectile.tscn")
const FRAME_COUNTS := {"idle": 4, "move": 6, "attack": 4, "evolution": 4}


func _get_sprite_frames() -> SpriteFrames:
	var result := SpriteFrames.new()
	result.remove_animation("default")
	for current_stage in range(1, 4):
		for anim: String in ["idle", "move", "attack", "evolution"]:
			var suffix: String = "walk" if anim == "move" else ("evolve" if anim == "evolution" else anim)
			var path := "res://assets/sprites/enemies/firefox_stage%d_%s.png" % [current_stage, suffix]
			var image := Image.new()
			if image.load(path) != OK:
				push_error("火狐动画素材加载失败：" + path)
				continue
			image.convert(Image.FORMAT_RGBA8)
			var count := int(FRAME_COUNTS[anim])
			var frame_width := image.get_width() / count
			var anim_name := "%s_%d" % [anim, current_stage]
			result.add_animation(anim_name)
			result.set_animation_speed(anim_name, 8.0 if anim == "evolution" else 10.0 if anim == "move" or anim == "attack" else 5.0)
			result.set_animation_loop(anim_name, anim in ["idle", "move", "evolution"])
			for i in range(count):
				var frame := image.get_region(Rect2i(i * frame_width, 0, frame_width, image.get_height()))
				result.add_frame(anim_name, ImageTexture.create_from_image(frame))
	return result


func _try_attack() -> void:
	if _action_lock > 0.0 or _attack_cooldown > 0.0 or _evolving:
		return
	_attack_cooldown = 0.8
	_action_lock = 0.4
	_play("attack", true)
	var projectile := FIREBALL_SCENE.instantiate() as Area2D
	projectile.global_position = global_position + Vector2(18.0 * facing, -18.0)
	projectile.set("direction", facing)
	get_tree().current_scene.add_child(projectile)


func _update_attack_hit(_delta: float) -> void:
	pass


func _try_skill() -> void:
	# 焰环新素材尚未提供，暂不触发旧技能动画或伪造效果。
	return
