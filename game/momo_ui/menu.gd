extends Control
signal action_requested(action: String, level: int)
@export var page := "choose"
@export var second_unlocked := true
var selected := 1
var hovered := 0
var cards: Array[TextureButton] = []
var _lock_hint: Label

func tex(path: String) -> Texture2D:
	return load("res://momo_ui/" + path + ".png")

func button_at(x: int, y: int) -> TextureButton:
	var b := TextureButton.new()
	b.position = Vector2(x,y)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_child(b)
	return b

## 卡片纵向位置：选中 72、未选中 74，鼠标悬停再抬高 2 像素（像素级整数位移，不缩放）
func card_y(level: int) -> float:
	var y := 72.0 if selected == level else 74.0
	if hovered == level:
		y -= 2.0
	return y

func refresh() -> void:
	for i in range(cards.size()):
		var level := i + 1
		var key: String = ["moon","mist"][i]
		var locked := i == 1 and not second_unlocked
		cards[i].disabled = locked
		cards[i].focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
		cards[i].position.y = card_y(level)
		if locked:
			cards[i].texture_normal = tex("cards/"+key+"_locked")
			cards[i].texture_hover = cards[i].texture_normal
			cards[i].texture_pressed = cards[i].texture_normal
		else:
			# 选中的卡常亮（亮框 focus 图），不再依赖鼠标悬停；其余保持 normal
			var lit: bool = selected == level or hovered == level
			cards[i].texture_normal = tex("cards/"+key+("_focus" if lit else "_normal"))
			cards[i].texture_hover = tex("cards/"+key+"_focus")
			cards[i].texture_pressed = tex("cards/"+key+"_focus")
	if _lock_hint != null:
		_lock_hint.visible = not second_unlocked

func pick(level: int) -> void:
	if level == 2 and not second_unlocked:
		return
	selected = level
	refresh()

## 鼠标移到卡片上：锁定卡不响应，其余抬高一格并切到 focus 图
func _on_card_hover(level: int, inside: bool) -> void:
	if level == 2 and not second_unlocked:
		return
	hovered = level if inside else 0
	refresh()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := TextureRect.new()
	bg.texture = tex("screens/" + ("choose_base_valley" if page == "choose" else page + "_base"))
	# 选关底图是 1280×720，塞进 640 逻辑尺寸后正好落在 1280 物理像素上（1:1，不模糊）
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.size = Vector2(640, 360)
	add_child(bg)
	var actions := ["retry","select"]
	selected = 2 if page in ["final","defeat_mist"] else 1
	if page == "choose":
		actions = ["back","start"]
		for i in range(2):
			var card := button_at(42+294*i,74)
			cards.append(card)
			card.pressed.connect(pick.bind(i+1))
			card.focus_entered.connect(pick.bind(i+1))
			card.mouse_entered.connect(_on_card_hover.bind(i+1, true))
			card.mouse_exited.connect(_on_card_hover.bind(i+1, false))
		_lock_hint = Label.new()
		_lock_hint.name = "LockHint"
		_lock_hint.text = "通关「月影墓园」后解锁"
		_lock_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_lock_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lock_hint.add_theme_font_size_override("font_size", 10)
		_lock_hint.add_theme_color_override("font_color", Color(0.93, 0.88, 0.72, 1))
		_lock_hint.add_theme_color_override("font_outline_color", Color(0.07, 0.11, 0.07, 1))
		_lock_hint.add_theme_constant_override("outline_size", 3)
		_lock_hint.size = Vector2(262, 14)
		_lock_hint.position = Vector2(42 + 294 + 0, 286)
		add_child(_lock_hint)
		refresh()
	elif page == "first":
		actions = ["next","select"]
	elif page == "final":
		actions = ["select","exit"]
	for i in range(2):
		var b := button_at(208+120*i,302)
		var path = "buttons/"+actions[i]+"_"
		b.texture_normal = tex(path+"normal")
		b.texture_hover = tex(path+"focus")
		b.texture_pressed = tex(path+"pressed")
		b.focus_entered.connect(func(): b.texture_normal = tex(path+"focus"))
		b.focus_exited.connect(func(): b.texture_normal = tex(path+"normal"))
		# 悬停时整块木牌提亮一档，配合换图给出明确反馈
		b.mouse_entered.connect(func(): b.modulate = Color(1.12,1.12,1.12))
		b.mouse_exited.connect(func(): b.modulate = Color(1,1,1))
		b.pressed.connect(send.bind(actions[i]))
func send(action: String) -> void:
	action_requested.emit(action,2 if action == "next" else selected)
