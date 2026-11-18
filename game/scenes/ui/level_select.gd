extends Control

## Level select: 3 level cards, level 1 unlocked by default,
## levels 2/3 locked until previous level is beaten.
## Victory popup shows after clearing a level (exit / next level).

const SAVE_PATH := "user://progress.cfg"

@onready var level1_btn: TextureButton = $LevelCards/Level1
@onready var level2_btn: TextureButton = $LevelCards/Level2
@onready var level3_btn: TextureButton = $LevelCards/Level3
@onready var back_btn: TextureButton = $BackBtn
@onready var lock_popup: Control = $LockPopup
@onready var victory_popup: Control = $VictoryPopup

const CARD_UNLOCKED_2 := preload("res://assets/ui/ui_level_card_2.png")
const CARD_LOCKED_2 := preload("res://assets/ui/ui_level_card_2_locked.png")
const CARD_UNLOCKED_3 := preload("res://assets/ui/ui_level_card_3.png")
const CARD_LOCKED_3 := preload("res://assets/ui/ui_level_card_3_locked.png")

# how many levels are unlocked (1 = only level 1)
var unlocked := 1

# one tween per button so fast mouse moves do not fight each other
var _hover_tweens: Dictionary = {}


func _ready() -> void:
	_setup_font()
	_load_progress()
	_refresh_level_buttons()
	call_deferred("_setup_hovers")
	_play_menu_music()


## Three level cards + the exit card all get a hover pop and a hand cursor.
func _setup_hovers() -> void:
	for b in [level1_btn, level2_btn, level3_btn, back_btn]:
		b.pivot_offset = b.size / 2
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.mouse_entered.connect(_on_hover.bind(b, true))
		b.mouse_exited.connect(_on_hover.bind(b, false))


func _on_hover(b: Control, hovered: bool) -> void:
	if _hover_tweens.has(b):
		(_hover_tweens[b] as Tween).kill()
	var tw := create_tween().set_parallel(true)
	_hover_tweens[b] = tw
	var target_scale := Vector2(1.07, 1.07) if hovered else Vector2.ONE
	var target_color := Color(1.12, 1.12, 1.12) if hovered else Color(1, 1, 1)
	tw.tween_property(b, "scale", target_scale, 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "modulate", target_color, 0.12)


func _play_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")


func _play_level_music(level: int) -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_level_music", level)


func _setup_font() -> void:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "PingFang SC"])
	theme = Theme.new()
	theme.default_font = f
	theme.default_font_size = 20


func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		unlocked = int(cfg.get_value("progress", "unlocked", 1))


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "unlocked", unlocked)
	cfg.save(SAVE_PATH)


func _refresh_level_buttons() -> void:
	level2_btn.texture_normal = CARD_UNLOCKED_2 if unlocked >= 2 else CARD_LOCKED_2
	level2_btn.texture_hover = level2_btn.texture_normal
	level2_btn.texture_pressed = level2_btn.texture_normal
	level3_btn.texture_normal = CARD_UNLOCKED_3 if unlocked >= 3 else CARD_LOCKED_3
	level3_btn.texture_hover = level3_btn.texture_normal
	level3_btn.texture_pressed = level3_btn.texture_normal


func _on_level1_pressed() -> void:
	_play_level_music(1)
	get_tree().change_scene_to_file("res://main.tscn")


func _on_level2_pressed() -> void:
	if unlocked >= 2:
		_play_level_music(2)
		get_tree().change_scene_to_file("res://main.tscn")
	else:
		lock_popup.visible = true


func _on_level3_pressed() -> void:
	if unlocked >= 3:
		_play_level_music(3)
		get_tree().change_scene_to_file("res://main.tscn")
	else:
		lock_popup.visible = true


func _on_lock_popup_ok_pressed() -> void:
	lock_popup.visible = false


func _on_back_pressed() -> void:
	_play_menu_music()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


## Called by game code after a level is beaten to show victory popup.
func show_victory(level: int) -> void:
	if level >= unlocked:
		unlocked = level + 1
		_save_progress()
	_refresh_level_buttons()
	victory_popup.visible = true


func _on_victory_exit_pressed() -> void:
	victory_popup.visible = false
	_play_menu_music()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _on_victory_next_pressed() -> void:
	victory_popup.visible = false
	var next_level: int = mini(unlocked, 3)
	if next_level > 1:
		_play_level_music(next_level)
		get_tree().change_scene_to_file("res://main.tscn")
