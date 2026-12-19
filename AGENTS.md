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

## 3. 截图验收（带画面的运行）

内置脚本 `res://tools/smoke.gd`：加载场景、跑 N 帧、存一张截图、退出。

```powershell
& $G --path game --script res://tools/smoke.gd -- res://scenes/ui/level_select.tscn 30
# 输出截图：C:\Users\suimu\AppData\Roaming\Godot\app_userdata\Momo's Adventure\smoke.png
```

需要多张/多尺寸时，照抄 `tools\smoke.gd` 的写法自己写临时脚本（`extends SceneTree`，`_initialize()` 里 `root.add_child(场景)` → `await process_frame` → `root.get_texture().get_image().save_png(...)` → `quit()`），跑完删掉脚本和 `.uid`。
注意：临时脚本必须放在 `game\` 下（`--path game` 是根），退出时如果卡住，多半是脚本里 throw 了（比如 `SceneTree.root` 没有 `get_viewport_rect()`，要问场景节点要）。

## 3.5 完整链路自检（主菜单 → 选关 → 关卡）

直接跑主场景就是真实链路：`run/main_scene = res://scenes/ui/main_menu.tscn`，
主菜单「开始游戏」→ 选关 →「开始」→ `res://scenes/level/level_runner.tscn`（按 `GameSession.level` 搭一局）。

写临时 SceneTree 脚本时可以这样点按钮（不用模拟鼠标）：

```gdscript
var start := menu.find_child("StartBtn", true, false) as TextureButton
start.pressed.emit()                            # 主菜单进选关
var pick := current_scene.find_child("MomoUI", true, false)
pick.call("pick", 1)                            # 选第一关
pick.call("send", "start")                      # 等同点「开始」
```

判定基准：`current_scene.name == "LevelRunner"`、`current_scene.find_child("Player", true, false) != null`、
`current_scene.find_child("HUD", true, false) != null`、按 D 后玩家 x 增大、`GameSession.level` 与实际地图一致。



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

判定“跑通一局”的最小证据链：每到一个关键节点存一张截图 + 打印一次状态（`get_tree().paused`、玩家坐标、`PlayerPanel` 血量、`GameSession.level`），最后检查 `progress.cfg` 的 `unlocked` 有没有变成 2。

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
