extends CanvasLayer
## 玩家或宠物死亡时显示的失败界面。

signal restart_requested
signal home_requested

@onready var restart_button: TextureButton = $FailureUI/Panel/RestartButton
@onready var home_button: TextureButton = $FailureUI/Panel/HomeButton


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	restart_button.pressed.connect(func() -> void: restart_requested.emit())
	home_button.pressed.connect(func() -> void: home_requested.emit())
