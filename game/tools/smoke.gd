extends SceneTree

## 冒烟跑一遍指定场景，保存一张截图，退出时打印错误数。
## 用法（在仓库根目录）：
##   Godot --path game --script res://tools/smoke.gd -- <场景路径> <帧数>
## 例：
##   Godot --path game --script res://tools/smoke.gd -- res://scenes/integration/forest_player_enemy_test.tscn 180

func _initialize() -> void:
	var argv := OS.get_cmdline_user_args()
	var scene_path := "res://scenes/ui/main_menu.tscn"
	var frames := 60
	if argv.size() >= 1:
		scene_path = argv[0]
	if argv.size() >= 2:
		frames = int(argv[1])

	var packed := load(scene_path) as PackedScene
	if packed == null:
		push_error("场景加载失败：" + scene_path)
		quit(1)
		return
	var inst := packed.instantiate()
	root.add_child(inst)
	current_scene = inst

	for i in range(frames):
		await process_frame

	var image := root.get_texture().get_image()
	if image != null:
		var out := "user://smoke.png"
		image.save_png(out)
		print("[smoke] 场景=%s 帧数=%d 截图=%s" % [scene_path, frames, ProjectSettings.globalize_path(out)])
	print("[smoke] current_scene=%s paused=%s" % [current_scene.name if current_scene != null else "null", paused])
	quit(0)
