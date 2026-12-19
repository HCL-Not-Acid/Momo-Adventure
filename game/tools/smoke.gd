extends SceneTree

## 冒烟跑一遍指定场景，打印运行细节，离开时尝试截图（仅窗口模式有效）。
## 用法（仓库根目录）：
##   Godot --path game --script res://tools/smoke.gd -- <场景路径> <帧数>
## 例：
##   Godot --path game --script res://tools/smoke.gd -- res://scenes/level/level_runner.tscn 180
## 注意：--headless 没有渲染器，截图是空图或失败；要截图必须不带 --headless 且机器有桌面会话。
## 要判断流程是否真的通，用 tools/verify_flow.gd（无头可用，输出 PASS/FAIL + 退出码）。

var _scene_path := "res://scenes/ui/main_menu.tscn"
var _frames := 60
var _frame := 0


func _initialize() -> void:
	var argv: PackedStringArray = OS.get_cmdline_user_args()
	if argv.size() >= 1:
		_scene_path = argv[0]
	if argv.size() >= 2:
		_frames = int(argv[1])
	print("[smoke] 加载 %s，跑 %d 帧，渲染驱动=%s" % [_scene_path, _frames, DisplayServer.get_name()])
	var packed: PackedScene = load(_scene_path) as PackedScene
	if packed == null:
		print("[smoke] FAIL 场景加载失败：" + _scene_path)
		quit(1)
		return
	var inst: Node = packed.instantiate()
	root.add_child(inst)
	current_scene = inst
	print("[smoke] 当前场景 = %s paused = %s" % [str(inst.name), str(paused)])


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < _frames:
		return false
	print("[smoke] 已跑 %d 帧，当前场景 = %s" % [_frame, str(current_scene.name) if current_scene != null else "null"])
	if DisplayServer.get_name() == "headless":
		print("[smoke] headless 模式跳过截图（无渲染器）")
	else:
		var image: Image = root.get_texture().get_image()
		if image != null:
			var out := "user://smoke.png"
			var err: int = image.save_png(out)
			print("[smoke] 截图 %s（err=%d）" % [ProjectSettings.globalize_path(out), err])
		else:
			print("[smoke] 截图失败：窗口纹理为空")
	print("[smoke] RESULT: PASS（本脚本只证明场景能加载运行，不代表流程通过）")
	quit(0)
	return true
