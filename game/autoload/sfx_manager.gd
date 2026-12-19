extends Node
## 全局音效播放：一次性 SFX 走已有 SFX 总线，播放完自动回收。
## 敌人脚本统一调用 SfxManager.play(音效名, 世界坐标)，避免各敌人重复建播放器。

const SFX := {
	"slime_hurt": preload("res://assets/audio/sfx/sfx_slime_hurt.ogg"),
	"slime_death": preload("res://assets/audio/sfx/sfx_slime_death.ogg"),
	"boss_hurt": preload("res://assets/audio/sfx/sfx_boss_hurt.ogg"),
	"boss_roar": preload("res://assets/audio/sfx/sfx_boss_roar.ogg"),
	"boss_phase_shift": preload("res://assets/audio/sfx/sfx_boss_phase_shift.ogg"),
	"boss_death": preload("res://assets/audio/sfx/sfx_boss_death.wav"),
}

## at 传世界坐标；不传则按无位置播放（仍走 SFX 总线）。
func play(key: String, at: Variant = null) -> void:
	var stream: AudioStream = SFX.get(key)
	if stream == null:
		return
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.bus = "SFX"
	add_child(player)
	if at is Vector2:
		player.global_position = at
	player.play()
	player.finished.connect(player.queue_free)
