# AGENTS.md · Momo's Adventure

给自动化编码助手（Codex / CodeBuddy / 其它 agent）的落地说明：怎么在这台机器上真正把游戏跑起来、怎么验收，而不是只读代码猜。

## 1. 环境事实

- 仓库根：`C:\Users\suimu\Documents\GitHub\Momo-Adventure`，Godot 工程在子目录 `game\`（`game\project.godot`）。
- Godot 可执行：`C:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe`（注意外层同名目录，exe 在里层）。版本 4.7.2 stable。
- 渲染后端 `gl_compatibility`，视口 640×360，窗口 1280×720。
- 平台是 Windows，shell 用 PowerShell（`Bash` 不可用，别写 `cd &&` 之外的 bash 语法，用 `;` 或 `&&`）。
- 存档在 `C:\Users\suimu\AppData\Roaming\Godot\app_userdata\Momo's Adventure\`：`progress.cfg`（`unlocked` 关卡解锁）、`settings.cfg`（音量）。

## 2. 起跑命令

```powershell
$G = "C:\Godot\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

# 正常开窗口玩（主场景 = main.tscn，目前是空场景，正式入口待整合）
& $G --path game

# 直接跑某个场景（开发期最常用）
& $G --path game res://scenes/ui/main_menu.tscn
& $G --path game res://scenes/ui/level_select.tscn
& $G --path game res://scenes/integration/forest_player_enemy_test.tscn   # 森林整合测试场景（带玩家、敌人、HUD）

# 无头跑 N 帧然后退出，只看日志/报错（不渲染，截图会是空的）
& $G --path game --headless --quit-after 300 res://scenes/integration/forest_player_enemy_test.tscn

# 无头跑的时候把日志落盘（Codex 这类 agent 必用，否则拿不到任何证据）
& $G --path game --headless --quit-after 300 --log-file "$PWD\godot_run.log" res://scenes/ui/level_select.tscn
Get-Content godot_run.log | Select-String -Pattern 'ERROR|SCRIPT'

# 重新导入资源（改了图片/新增文件后跑一次）
& $G --path game --headless --import

# 版本自检
& $G --version
```

日志里出现 `SCRIPT ERROR` / `Parse Error` 就是脚本挂了；`invalid UID` 是已知的历史资源警告，不算新问题。

## 3. 无头流程自检（首选验收手段，agent 必须跑这个）

`res://tools/verify_flow.gd` 不需要窗口、不需要截图，真的点按钮走完：
主菜单 →「开始游戏」→ 选关 →「开始」→ 关卡 → 按 D 跑 → 受伤致死 → 失败页弹出且暂停，
逐条打印 `[verify] OK/FAIL`，最后打印 `RESULT: PASS|FAIL`，并用退出码表示结果（0 通过 / 1 有失败）。

```powershell
# 第一关
& $G --path game --headless --script res://tools/verify_flow.gd --log-file "$PWD\verify.log"
Get-Content verify.log | Select-String -Pattern '\[verify\]'

# 第二关（自检只在本次进程内临时解锁，不写存档）
& $G --path game --headless --script res://tools/verify_flow.gd --log-file "$PWD\verify2.log" -- 2
"exit=$LASTEXITCODE"
```

通过的标志：日志里有 `RESULT: PASS`、退出码 0、没有 `SCRIPT ERROR`。
当前基线（2026-12-19）：两关都 PASS；第二关打印 `关卡怪数量 = 0`（地图没有 Enemy 标记点，属内容缺口，不是脚本问题）。

**为什么 `--log-file` 里只有启动横幅**：那是正常的，场景脚本本身不打印任何东西，Godot 只写横幅和警告。
想要运行证据就必须让脚本自己 print——这就是 verify_flow.gd / smoke.gd 存在的原因。

## 3.2 截图（只在有桌面会话的窗口模式有效）

`res://tools/smoke.gd`：加载场景、跑 N 帧、有渲染器时存 `user://smoke.png`、打印状态后退出。

```powershell
& $G --path game --script res://tools/smoke.gd -- res://scenes/ui/level_select.tscn 30
# 截图：C:\Users\suimu\AppData\Roaming\Godot\app_userdata\Momo's Adventure\smoke.png
```

`--headless` 下没有渲染器，脚本会打印「headless 模式跳过截图」并正常退出；
要真截图必须不带 `--headless`，且在能创建窗口的会话里跑（无显示环境截不出图，不是场景的问题）。

自己写临时渲染脚本时照抄 `tools\smoke.gd` 的写法：`extends SceneTree`，在 `_process` 里数帧、
`root.get_texture().get_image().save_png(...)`、数够帧 `quit()`；不要用 `await process_frame` 循环
（无头/异常时会挂住不退出），跑完删脚本和 `.uid`。

## 3.5 完整链路自检（主菜单 → 选关 → 关卡）

先跑 `tools/verify_flow.gd`（第 3 节），这就是自动化版的“完整链路”。

需要加检查项时，照它改：在 `_process` 里按阶段推进，阶段里用 `Input.action_press/release` 模拟输入，
用 `print("[verify] ...")` 输出证据。点 UI 不用模拟鼠标：

```gdscript
var start := current_scene.find_child("StartBtn", true, false) as TextureButton
start.pressed.emit()                            # 主菜单进选关
var pick := current_scene.find_child("MomoUI", true, false)
pick.call("pick", 1)                            # 选第一关（第二关要先 cs.set("unlocked", 2)）
pick.call("send", "start")                      # 等同点「开始」
```

判定基准：`current_scene.name == "LevelRunner"`、`find_child("Player")`、`find_child("GameHUD")`、
`find_child("LevelCamera")`、按 D 后玩家 x 增大、`GameSession.level` 与地图一致、死亡后 `failure` 存在且 `paused == true`。



键盘事件注入（写在 SceneTree 临时脚本里）：

```gdscript
func _press(action: String, frames: int) -> void:
	var ev := InputEventAction.new()
	ev.action = action      # move_right / jump / attack / dash / interact / pause / player_skill_one ...
	ev.pressed = true
	Input.parse_input_event(ev)
	for i in range(frames):
		await physics_frame
	ev.pressed = false
	Input.parse_input_event(ev)
```

游戏内可用的输入动作见 `game\project.godot` 的 `[input]` 段（`move_left/right`、`jump`、`attack`(J)、`dash`(K)、`interact`(E)、`pause`(Esc)、`player_skill_one/two`(1/2)、`p2_*`）。

判定“跑通一局”的最小证据链：`tools/verify_flow.gd` 的 `RESULT: PASS` 日志 + 退出码 0（无显示环境就靠这个），
能用窗口时再补关键节点截图；截图里的状态（`paused`、坐标、`GameSession.level`）要和日志对得上。

## 5. 代码地图（改动前先看这几处）

- 主菜单 `scenes/ui/main_menu.tscn/.gd`；选关 `scenes/ui/level_select.tscn/.gd`
- 森林原木 UI 页面 `momo_ui/`（`menu.gd` 一个脚本驱动 choose/first/final/defeat/defeat_mist 五种页面，按钮走 `action_requested(action, level)`）
- 关卡：`scenes/forest_level/new_forest.tscn`（月影墓园）、`scenes/winter-level/winter_level.tscn`（雾光菌林）、`scenes/forest_level/boss_cave.tscn`
- 结算 `scenes/forest_level/Results_Screen.*` + `win_door.gd`；失败 `scenes/ui/failure_screen.*`
- HUD `scenes/ui/hud.tscn/.gd`；音频 `autoload/music_manager.gd`
- 全局状态/暂停：`autoload/game_session.gd`（当前关卡）、`autoload/pause_menu.gd`（Esc 暂停）

## 6. 协作红线

- 只改被点名的范围；美术素材（`assets/`、`momo_meadow/`）不要重画或替换。
- 像素风：不要给 UI 加缩放导致的糊边；新增贴图保持最近邻（`texture_filter = 1`）。
- 不擅自 `git commit` / `git push`，不改 `user://` 存档做“假装通过”的验收。
- 窗口自适应是“整体等比缩放 + 居中留深绿边（82,99,67）”，改布局时别破坏这条。
