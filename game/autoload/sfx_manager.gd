extends Node
## 全局音效播放：一次性 SFX 走已有 SFX 总线，播放完自动回收。
## 敌人脚本统一调用 SfxManager.play(音效名, 世界坐标)，避免各敌人重复建播放器。

const SFX := {
	# 主角
	"player_sword_swing": preload("res://assets/audio/sfx/sfx_player_sword_swing.ogg"),
	"player_sword_hit": preload("res://assets/audio/sfx/sfx_hit_impact.ogg"),
	"player_jump": preload("res://assets/audio/sfx/sfx_player_jump.ogg"),
	"player_land": preload("res://assets/audio/sfx/sfx_player_land.ogg"),
	"player_dash": preload("res://assets/audio/sfx/sfx_player_dash.ogg"),
	"player_spin": preload("res://assets/audio/sfx/sfx_player_spin.ogg"),
	"player_block": preload("res://assets/audio/sfx/sfx_chain.ogg"),
	"player_hurt": preload("res://assets/audio/sfx/sfx_player_hurt.ogg"),
	"player_death": preload("res://assets/audio/sfx/sfx_player_death.ogg"),
	"player_heal": preload("res://assets/audio/sfx/sfx_potion_heal.ogg"),
	"player_run_step": preload("res://assets/audio/sfx/sfx_player_run_step.ogg"),
	"moss_run_step": preload("res://assets/audio/sfx/sfx_moss_run_step.ogg"),
	"chest_open": preload("res://assets/audio/sfx/sfx_chest_open_full.ogg"),
	"card_flip": preload("res://assets/audio/sfx/sfx_card_flip.ogg"),
	"level_up": preload("res://assets/audio/sfx/sfx_level_up.ogg"),
	# 己方宠物（苔藓伙伴 / 火狐玩家2）
	"moss_root_attack": preload("res://assets/audio/sfx/sfx_moss_root_attack.ogg"),
	"moss_seed_volley": preload("res://assets/audio/sfx/sfx_moss_seed_volley.ogg"),
	"moss_thorn_burst": preload("res://assets/audio/sfx/sfx_moss_thorn_burst.ogg"),
	"pet_fox_hurt": preload("res://assets/audio/sfx/sfx_fox_hurt.ogg"),
	"pet_fox_death": preload("res://assets/audio/sfx/sfx_fox_death.ogg"),
	"pet_fox_fire": preload("res://assets/audio/sfx/sfx_fox_fire.ogg"),
	"pet_fox_dash": preload("res://assets/audio/sfx/sfx_fox_dash.ogg"),
	"pet_heal": preload("res://assets/audio/sfx/sfx_familiar_heal.ogg"),
	"pet_hatch": preload("res://assets/audio/sfx/sfx_pet_hatch.ogg"),
	# 敌人
	"slime_hurt": preload("res://assets/audio/sfx/sfx_slime_hurt.ogg"),
	"slime_death": preload("res://assets/audio/sfx/sfx_slime_death.ogg"),
	"spore_hurt": preload("res://assets/audio/sfx/sfx_spore_hurt.ogg"),
	"spore_death": preload("res://assets/audio/sfx/sfx_spore_death.ogg"),
	"spore_shoot": preload("res://assets/audio/sfx/sfx_spore_shoot.ogg"),
	"boar_hurt": preload("res://assets/audio/sfx/sfx_boar_hurt.ogg"),
	"boar_death": preload("res://assets/audio/sfx/sfx_boar_death.ogg"),
	"boar_warn": preload("res://assets/audio/sfx/sfx_boar_warn.ogg"),
	"boar_charge": preload("res://assets/audio/sfx/sfx_boar_charge.ogg"),
	"vine_hurt": preload("res://assets/audio/sfx/sfx_vine_hurt.ogg"),
	"vine_death": preload("res://assets/audio/sfx/sfx_vine_death.ogg"),
	"vine_windup": preload("res://assets/audio/sfx/sfx_vine_windup.ogg"),
	"vine_throw": preload("res://assets/audio/sfx/sfx_vine_throw.ogg"),
	"pet_moss_hurt": preload("res://assets/audio/sfx/sfx_pet_moss_hurt.ogg"),
	"pet_moss_death": preload("res://assets/audio/sfx/sfx_pet_moss_death.ogg"),
	"pet_moss_windup": preload("res://assets/audio/sfx/sfx_pet_moss_windup.ogg"),
	"pet_moss_roll": preload("res://assets/audio/sfx/sfx_pet_moss_roll.ogg"),
	"fox_hurt": preload("res://assets/audio/sfx/sfx_fox_hurt.ogg"),
	"fox_death": preload("res://assets/audio/sfx/sfx_fox_death.ogg"),
	"fox_charge": preload("res://assets/audio/sfx/sfx_fox_charge.ogg"),
	"fox_fire": preload("res://assets/audio/sfx/sfx_fox_fire.ogg"),
	# 第二关敌人（雪鸮 / 冰孢菇 / 霜角鹿 / 灯笼菇）
	"ice_owl_hurt": preload("res://assets/audio/sfx/sfx_ice_owl_hurt.ogg"),
	"ice_owl_death": preload("res://assets/audio/sfx/sfx_ice_owl_death.ogg"),
	"ice_owl_windup": preload("res://assets/audio/sfx/sfx_ice_owl_windup.ogg"),
	"ice_owl_dive": preload("res://assets/audio/sfx/sfx_ice_owl_dive.ogg"),
	"ice_spore_hurt": preload("res://assets/audio/sfx/sfx_ice_spore_hurt.ogg"),
	"ice_spore_death": preload("res://assets/audio/sfx/sfx_ice_spore_death.ogg"),
	"ice_spore_windup": preload("res://assets/audio/sfx/sfx_ice_spore_windup.ogg"),
	"ice_spore_shoot": preload("res://assets/audio/sfx/sfx_ice_spore_shoot.ogg"),
	"ice_stag_hurt": preload("res://assets/audio/sfx/sfx_ice_stag_hurt.ogg"),
	"ice_stag_death": preload("res://assets/audio/sfx/sfx_ice_stag_death.ogg"),
	"ice_stag_warn": preload("res://assets/audio/sfx/sfx_ice_stag_warn.ogg"),
	"ice_stag_charge": preload("res://assets/audio/sfx/sfx_ice_stag_charge.ogg"),
	"lamp_shroom_hurt": preload("res://assets/audio/sfx/sfx_lamp_shroom_hurt.ogg"),
	"lamp_shroom_death": preload("res://assets/audio/sfx/sfx_lamp_shroom_death.ogg"),
	"lamp_shroom_windup": preload("res://assets/audio/sfx/sfx_lamp_shroom_windup.ogg"),
	"lamp_shroom_slash": preload("res://assets/audio/sfx/sfx_lamp_shroom_slash.ogg"),
	"boss_hurt": preload("res://assets/audio/sfx/sfx_boss_hurt.ogg"),
	"boss_roar": preload("res://assets/audio/sfx/sfx_boss_roar.ogg"),
	"boss_phase_shift": preload("res://assets/audio/sfx/sfx_boss_phase_shift.ogg"),
	"boss_death": preload("res://assets/audio/sfx/sfx_boss_death.wav"),
}

## at 传世界坐标则按 2D 位置播放；不传则按无位置播放（UI 音效，仍走 SFX 总线）。
## 暂停时（如翻牌界面）也保持播放，避免音效被场景暂停冻结。
func play(key: String, at: Variant = null, pitch := 1.0, volume_db := 0.0) -> void:
	var stream: AudioStream = SFX.get(key)
	if stream == null:
		return
	var player
	if at is Vector2:
		player = AudioStreamPlayer2D.new()
	else:
		player = AudioStreamPlayer.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream = stream
	player.bus = "SFX"
	player.pitch_scale = pitch
	player.volume_db = volume_db
	add_child(player)
	if at is Vector2:
		(player as AudioStreamPlayer2D).global_position = at
	player.play()
	player.finished.connect(player.queue_free)
