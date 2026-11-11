extends Node

## Global BGM manager.
## Keeps the menu track playing across UI scenes and switches to the
## matching level track when a level is started.

const SETTINGS_PATH := "user://settings.cfg"
const MENU_BGM := preload("res://assets/audio/bgm_main_menu.mp3")
const LEVEL_BGM := {
	1: preload("res://assets/audio/bgm_forest_levela.mp3"),
	2: preload("res://assets/audio/bgm_forest_levelb.mp3"),
	3: preload("res://assets/audio/bgm_forest_level3.mp3"),
}

var music_player: AudioStreamPlayer
var current_track := ""


func _ready() -> void:
	_ensure_buses()
	music_player = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.bus = "Music"
	add_child(music_player)
	_apply_saved_settings()
	play_menu_music()


## Create the Music / SFX buses once for the whole run.
func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


## Apply the volume/toggle values saved by the settings panel at startup.
func _apply_saved_settings() -> void:
	var cfg := ConfigFile.new()
	var music_volume := 0.7
	var music_enabled := true
	var sfx_volume := 0.7
	var sfx_enabled := true
	if cfg.load(SETTINGS_PATH) == OK:
		music_volume = float(cfg.get_value("audio", "music_volume", 0.7))
		music_enabled = bool(cfg.get_value("audio", "music_enabled", true))
		sfx_volume = float(cfg.get_value("audio", "sfx_volume", 0.7))
		sfx_enabled = bool(cfg.get_value("audio", "sfx_enabled", true))
	_apply_bus_volume("Music", music_volume if music_enabled else 0.0)
	_apply_bus_volume("SFX", sfx_volume if sfx_enabled else 0.0)


func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	# linear_to_db(0) is -inf, so clamp to a near-silent floor instead.
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clampf(linear, 0.0, 1.0), 0.0001)))


func play_menu_music() -> void:
	_play(MENU_BGM, "menu")


func play_level_music(level: int) -> void:
	_play(LEVEL_BGM.get(level, MENU_BGM), "level%d" % level)


func _play(stream: AudioStream, key: String) -> void:
	# Same track already playing: do not restart it across scene changes.
	if current_track == key and music_player.playing:
		return
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	music_player.stream = stream
	music_player.play()
	current_track = key
