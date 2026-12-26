extends SceneTree

## 无头流程自检：主菜单 → 开场过场(momo.ogv) → 旅人手记 → 选关 → 第一关 → 移动 → 死亡失败页。
## 不需要窗口、不依赖截图，逐条打印 [verify] OK / FAIL，最后打印 RESULT 并用退出码表示结果。
##
## 用法（仓库根目录）：
##   Godot --path game --headless --script res://tools/verify_flow.gd --log-file <日志路径>
##   默认验第一关；验第二关在末尾加用户参数：... verify_flow.gd -- 2
## 退出码：0 = 全部通过，1 = 有失败项（日志里有失败行）。

const MAIN_SCENE := "res://scenes/ui/main_menu.tscn"
const MAX_FRAMES := 1800

var _frame := 0
var _phase := 0
var _next := 0
var _fails := 0
var _x0 := 0.0
var _death_deadline := 0
var _level := 1


func _initialize() -> void:
	print("[verify] ===== 流程自检开始（headless 可跑）=====")
	print("[verify] 引擎 %s 平台 %s" % [str(Engine.get_version_info().get("string", "?")), OS.get_name()])
	var argv: PackedStringArray = OS.get_cmdline_user_args()
	if argv.size() >= 1:
		_level = int(argv[0])
	print("[verify] 目标关卡 = %d" % _level)
	var err: int = change_scene_to_file(MAIN_SCENE)
	if err != OK:
		_fail("启动主菜单失败，err=%d" % err)
		_phase = 99
	else:
		_phase = 1
		_next = _frame + 12


func _process(_delta: float) -> bool:
	_frame += 1
	if _phase == 99:
		return _finish()
	if _frame > MAX_FRAMES:
		_fail("超时：%d 帧没走完流程，卡在阶段 %d" % [MAX_FRAMES, _phase])
		return _finish()
	if _frame < _next:
		return false
	match _phase:
		1:
			_step_menu()
		2:
			_step_cutscene()
		20:
			_step_cutscene_paused()
		3:
			_step_intro()
		4:
			_step_select()
		5:
			_step_level()
		6:
			_step_move()
		7:
			_step_death_poll()
		_:
			return _finish()
	return false


func _step_menu() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "MainMenu", "启动场景 = MainMenu（%s）" % _node_name(cs)):
		_phase = 99
		return
	var btn: Node = cs.find_child("StartBtn", true, false)
	if not _check(btn is BaseButton, "找到开始按钮 StartBtn"):
		_phase = 99
		return
	print("[verify] 模拟点击 开始游戏")
	(btn as BaseButton).pressed.emit()
	_phase = 2
	_next = _frame + 20


func _step_cutscene() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "MomoCutscene", "点开始后进入开场过场 MomoCutscene（%s）" % _node_name(cs)):
		_phase = 99
		return
	var vsp: Node = cs.find_child("VideoPlayer", true, false)
	if not _check(vsp is VideoStreamPlayer, "过场里有 VideoStreamPlayer 加载 momo.ogv"):
		_phase = 99
		return
	_check((vsp as VideoStreamPlayer).stream != null, "过场视频流已加载")
	_check(int(cs.get("_phase")) == 0, "过场初始处于 PLAYING 阶段")
	var btn: Node = cs.find_child("ContinueBtn", true, false)
	if not _check(btn is BaseButton and (btn as CanvasItem).visible, "继续按钮一开始就在画面上（可见）"):
		_phase = 99
		return
	print("[verify] 模拟第一次点击按钮：快进到最后一帧并暂停")
	(btn as BaseButton).pressed.emit()
	_phase = 20
	_next = _frame + 10


func _step_cutscene_paused() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "MomoCutscene", "第一次点击后仍停留在 MomoCutscene（%s）" % _node_name(cs)):
		_phase = 99
		return
	var vsp := cs.find_child("VideoPlayer", true, false) as VideoStreamPlayer
	var btn := cs.find_child("ContinueBtn", true, false) as TextureButton
	_check(int(cs.get("_phase")) == 1, "第一次点击后进入 PAUSED_AT_END 阶段")
	_check(vsp.paused, "第一次点击后视频已暂停")
	var total: float = vsp.get_stream_length()
	var pos: float = vsp.stream_position
	var expected: float = maxf(total - 1.0 / 30.0, 0.0)
	_check(absf(pos - expected) < 0.25, "第一次点击后停在最后一帧（pos %.3f / 期望 %.3f / 总长 %.3f）" % [pos, expected, total])
	if not _check(btn != null and btn.visible, "第一次点击后 ContinueBtn 仍可见"):
		_phase = 99
		return
	print("[verify] 模拟第二次点击按钮：进入旅人手记")
	btn.pressed.emit()
	_phase = 3
	_next = _frame + 20


func _step_intro() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "IntroMenu", "点开始后进入 IntroMenu（%s）" % _node_name(cs)):
		_phase = 99
		return
	_check(cs.find_child("P1KeysLabel", true, false) != null, "旅人手记里显示玩家1 操作说明")
	_check(cs.find_child("P2KeysLabel", true, false) != null, "旅人手记里显示玩家2 操作说明")
	var btn: Node = cs.find_child("ContinueBtn", true, false)
	if not _check(btn is BaseButton, "找到继续按钮 ContinueBtn"):
		_phase = 99
		return
	print("[verify] 模拟点击 继续·选择关卡")
	(btn as BaseButton).pressed.emit()
	_phase = 4
	_next = _frame + 20


func _step_select() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "LevelSelect", "点开始后进入 LevelSelect（%s）" % _node_name(cs)):
		_phase = 99
		return
	var ui: Node = cs.find_child("MomoUI", true, false)
	if not _check(ui != null, "选关 UI 节点 MomoUI 存在"):
		_phase = 99
		return
	if _level > 1:
		# 第二关默认按存档锁着（use_progress_lock），自检只在本进程内临时解锁，不写存档
		cs.set("unlocked", 2)
		ui.set("second_unlocked", true)
		ui.call("refresh")
	ui.call("pick", _level)
	print("[verify] 选第 %d 关，模拟点击 开始" % _level)
	ui.call("send", "start")
	_phase = 5
	_next = _frame + 30


func _step_level() -> void:
	var cs: Node = current_scene
	if not _check(cs != null and cs.name == "LevelRunner", "进入 LevelRunner（%s）" % _node_name(cs)):
		_phase = 99
		return
	var p: Node = cs.get("player") as Node
	if not _check(p != null and is_instance_valid(p), "关卡里生成了玩家"):
		_phase = 99
		return
	_check(cs.find_child("GameHUD", true, false) != null, "关卡里挂上了 HUD")
	_check(cs.find_child("LevelCamera", true, false) != null, "关卡里挂上了相机")
	var session: Node = root.get_node_or_null("GameSession")
	_check(session != null and int(session.get("level")) == _level, "GameSession.level == %d" % _level)
	var enemies: int = _count_enemies(cs)
	print("[verify] 关卡怪数量 = %d" % enemies)
	var body := p as Node2D
	print("[verify] 玩家位置 %s，按 D 跑 45 帧" % str(body.global_position))
	_x0 = body.global_position.x
	Input.action_press("move_right")
	_phase = 6
	_next = _frame + 45


func _step_move() -> void:
	Input.action_release("move_right")
	var p: Node = _player()
	if p == null:
		_fail("移动检测时玩家不存在")
		_phase = 99
		return
	var x1: float = (p as Node2D).global_position.x
	_check(x1 > _x0 + 8.0, "按 D 能移动：x %.1f → %.1f" % [_x0, x1])
	print("[verify] 模拟受伤致死")
	p.call("take_damage", 999)
	_phase = 7
	_death_deadline = _frame + 300


func _step_death_poll() -> void:
	var cs: Node = current_scene
	var failure: Node = null
	if cs != null:
		failure = cs.get("failure") as Node
	if failure != null and is_instance_valid(failure):
		_check(paused, "死亡后弹出失败页，且世界已暂停（paused=true）")
		var retry_ok: bool = failure.has_signal("restart_requested")
		_check(retry_ok, "失败页带重试信号 restart_requested")
		paused = false
		_phase = 99
		return
	if _frame > _death_deadline:
		_fail("死亡后 %.1f 秒内没弹出失败页" % (300.0 / 60.0))
		_phase = 99


func _player() -> Node:
	var cs: Node = current_scene
	if cs == null:
		return null
	return cs.get("player") as Node


func _count_enemies(cs: Node) -> int:
	var n := 0
	for child in cs.get_children():
		if child.name.begins_with("SporeEnemy") or child.name.begins_with("SlimeEnemy") \
				or child.name.begins_with("BoarEnemy") or child.name.begins_with("VineLobber"):
			n += 1
	return n


func _node_name(n: Node) -> String:
	return str(n.name) if n != null else "null"


func _check(cond: bool, msg: String) -> bool:
	if cond:
		print("[verify] OK   " + msg)
	else:
		_fails += 1
		print("[verify] FAIL " + msg)
	return cond


func _fail(msg: String) -> void:
	_fails += 1
	print("[verify] FAIL " + msg)


func _finish() -> bool:
	if _fails == 0:
		print("[verify] RESULT: PASS")
		print("[verify] ===== 流程自检结束 =====")
		quit(0)
	else:
		print("[verify] RESULT: FAIL（%d 项）" % _fails)
		print("[verify] ===== 流程自检结束 =====")
		quit(1)
	return true
