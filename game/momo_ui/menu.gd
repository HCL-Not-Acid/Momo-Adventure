extends Control
signal action_requested(action: String, level: int)
@export var page := "choose"
@export var second_unlocked := true
## 结算/失败卡片与开场手记卡片同尺寸（392×196），在画面正中显示
const CARD_SIZE := Vector2(392.0, 196.0)
const PAGE_SIZE := Vector2(640.0, 360.0)
## 悬停呼吸浮动：抬起 2px 后围绕该位置上下轻微起伏（周期 1.6 秒，幅度 2px）
const CARD_BOB_PERIOD := 1.6
const CARD_BOB_AMPLITUDE := 2.0
const CARD_HOVER_LIFT := 2.0
const CARD_HOVER_ANIM := 0.16
var selected := 1
var hovered := 0
var cards: Array[TextureButton] = []
var _lock_hint: Label
var _select_hint: Label
var _select_hint_tween: Tween
var _content: Control
var _bob_time := 0.0
var _hover_anim: Array[float] = []

func tex(path: String) -> Texture2D:
	return load("res://momo_ui/" + path + ".png")

func button_at(x: int, y: int) -> TextureButton:
	var b := TextureButton.new()
	b.position = Vector2(x,y)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_content.add_child(b)
	return b

## 卡片基准纵向位置：选中 72、未选中 74（像素级整数位移，不缩放）；
## 悬停时的抬起与上下呼吸浮动在 _process 里平滑叠加
func card_y(level: int) -> float:
	return 72.0 if selected == level else 74.0

func refresh() -> void:
	for i in range(cards.size()):
		var level := i + 1
		var key: String = ["moon","mist"][i]
		var locked := i == 1 and not second_unlocked
		cards[i].disabled = locked
		cards[i].focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
		if i >= _hover_anim.size() or _hover_anim[i] <= 0.0:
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
	_hide_select_hint()
	refresh()

## 鼠标移到卡片上：锁定卡不响应，其余切到亮边 focus 图并播放上下呼吸浮动
func _on_card_hover(level: int, inside: bool) -> void:
	if level == 2 and not second_unlocked:
		return
	hovered = level if inside else 0
	refresh()

## 选关页每帧更新未锁定卡片的悬浮呼吸动画
func _process(delta: float) -> void:
	if page != "choose" or cards.is_empty():
		return
	_bob_time += delta
	var wave := sin(_bob_time * TAU / CARD_BOB_PERIOD)
	for i in range(cards.size()):
		var level := i + 1
		var locked := i == 1 and not second_unlocked
		var target := 1.0 if (hovered == level and not locked) else 0.0
		if i >= _hover_anim.size():
			_hover_anim.resize(cards.size())
		_hover_anim[i] = move_toward(_hover_anim[i], target, delta / CARD_HOVER_ANIM)
		var a := _hover_anim[i]
		var base_y := card_y(level)
		if a <= 0.0:
			cards[i].position.y = base_y
		else:
			cards[i].position.y = base_y - CARD_HOVER_LIFT * a + wave * CARD_BOB_AMPLITUDE * a

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	process_mode = Node.PROCESS_MODE_ALWAYS
	_content = self
	if page == "choose":
		_build_choose()
	else:
		_build_card_page()

func _build_choose() -> void:
	var bg := TextureRect.new()
	bg.texture = tex("screens/choose_base_valley")
	# 选关底图是 1280×720，塞进 640 逻辑尺寸后正好落在 1280 物理像素上（1:1，不模糊）
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.size = PAGE_SIZE
	add_child(bg)
	# 初始不预选任何关卡：点中某张未锁卡片后其边缘才亮起表示被选中
	selected = 0
	_hover_anim.resize(2)
	_hover_anim.fill(0.0)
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
	_select_hint = Label.new()
	_select_hint.name = "SelectHint"
	_select_hint.text = "请先点选关卡"
	_select_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_select_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_select_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_hint.add_theme_font_size_override("font_size", 10)
	_select_hint.add_theme_color_override("font_color", Color(0.93, 0.88, 0.72, 1))
	_select_hint.add_theme_color_override("font_outline_color", Color(0.07, 0.11, 0.07, 1))
	_select_hint.add_theme_constant_override("outline_size", 3)
	_select_hint.size = Vector2(150, 28)
	_select_hint.position = Vector2(42, 302)
	_select_hint.modulate.a = 0.0
	add_child(_select_hint)
	refresh()
	_add_actions(["back","start"])

## 未选关就点“开始”时，在按钮左侧空白处短暂提示
func _show_select_hint() -> void:
	if _select_hint == null:
		return
	if _select_hint_tween != null and _select_hint_tween.is_valid():
		_select_hint_tween.kill()
	_select_hint.modulate.a = 1.0
	_select_hint_tween = create_tween()
	_select_hint_tween.tween_interval(1.0)
	_select_hint_tween.tween_property(_select_hint, "modulate:a", 0.0, 0.35)

func _hide_select_hint() -> void:
	if _select_hint_tween != null and _select_hint_tween.is_valid():
		_select_hint_tween.kill()
	if _select_hint != null:
		_select_hint.modulate.a = 0.0

## 结算/失败页：整页缩放成与手记卡片同尺寸的居中卡片，背景压暗
func _build_card_page() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.02, 0.03, 0.02, 0.5)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var card := Control.new()
	card.name = "Card"
	card.clip_contents = true
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.anchor_left = 0.5
	card.anchor_top = 0.5
	card.anchor_right = 0.5
	card.anchor_bottom = 0.5
	card.offset_left = -CARD_SIZE.x * 0.5
	card.offset_top = -CARD_SIZE.y * 0.5
	card.offset_right = CARD_SIZE.x * 0.5
	card.offset_bottom = CARD_SIZE.y * 0.5
	add_child(card)
	var content := Control.new()
	content.name = "Content"
	content.size = PAGE_SIZE
	content.scale = Vector2(CARD_SIZE.x / PAGE_SIZE.x, CARD_SIZE.y / PAGE_SIZE.y)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 缩小后线性过滤，避免烘焙在底图里的像素文字断笔
	content.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	card.add_child(content)
	_content = content
	var bg := TextureRect.new()
	bg.texture = tex("screens/" + page + "_base")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.size = PAGE_SIZE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(bg)
	selected = 2 if page in ["final","defeat_mist"] else 1
	var actions := ["retry","select"]
	if page == "first":
		actions = ["next","exit"]
	elif page == "final":
		actions = ["select","exit"]
	_add_actions(actions)

func _add_actions(actions: Array) -> void:
	for i in range(actions.size()):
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
	# 选关页必须先点选一张未锁关卡卡片，再点“开始”才会进入关卡
	if page == "choose" and action == "start" and selected <= 0:
		_show_select_hint()
		return
	action_requested.emit(action,2 if action == "next" else selected)
