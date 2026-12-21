extends Node
## 仅切换玩家二的三个动作，方向键和主角按键保持不变。
signal mode_changed

const PATH := "user://player2_controls.cfg"
const ACTIONS := [&"p2_pickup", &"p2_attack", &"p2_skill"]
const NUMPAD := [KEY_KP_4, KEY_KP_5, KEY_KP_6]
const COMPACT := [KEY_P, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]
var compact := false


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		compact = cfg.get_value("controls", "keyboard_mode", "numpad") == "compact"
	_apply()


func toggle() -> void:
	compact = not compact
	_apply()
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "keyboard_mode", "compact" if compact else "numpad")
	if cfg.save(PATH) != OK:
		push_warning("无法保存玩家二键位，本次游戏仍可使用所选方案。")
	mode_changed.emit()


func _apply() -> void:
	var keys := COMPACT if compact else NUMPAD
	for i in ACTIONS.size():
		var action: StringName = ACTIONS[i]
		Input.action_release(action)
		InputMap.action_erase_events(action)
		var event := InputEventKey.new()
		event.physical_keycode = keys[i]
		InputMap.action_add_event(action, event)


func key_text(action: StringName, full := true) -> String:
	var i := ACTIONS.find(action)
	if compact:
		return ["P", "[", "]"][i]
	return ("小键盘" if full else "") + str(4 + i)
