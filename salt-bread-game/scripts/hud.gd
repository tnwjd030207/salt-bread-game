extends CanvasLayer
## 조준점, 조준점 위 이름표, 조준점 아래 "지금 할 수 있는 행동", 조작 안내.

var font: Font

var _name_label: Label
var _action_label: Label
var _paused_label: Label
var _menu_button: Button
var _toast_label: Label
var _toast_time := 0.0
var _paper: PanelContainer
var _paper_title: Label
var _paper_body: Label
var _status_label: Label


func _ready() -> void:
	var theme := Theme.new()
	if font != null:
		theme.default_font = font
	theme.default_font_size = 18

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	add_child(root)

	var crosshair := ColorRect.new()
	crosshair.color = Color(1, 1, 1, 0.85)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -2
	crosshair.offset_right = 2
	crosshair.offset_top = -2
	crosshair.offset_bottom = 2
	root.add_child(crosshair)

	_name_label = _centered_label(root, -46, -16, 15, Color(1, 1, 1, 0.6))
	_action_label = _centered_label(root, 16, 46, 19, Color(1, 0.96, 0.85, 1))
	_paused_label = _centered_label(root, 80, 120, 22, Color(1, 1, 1, 0.9))
	_paused_label.text = "화면을 클릭하면 다시 조작합니다"
	# Esc 로 마우스를 풀었을 때만 보이는 "메인 화면으로" (오늘 한 일은 저장되지 않음)
	_menu_button = Button.new()
	_menu_button.text = "메인 화면으로  (오늘 한 일은 저장 안 됨)"
	_menu_button.set_anchors_preset(Control.PRESET_CENTER)
	_menu_button.offset_left = -190
	_menu_button.offset_right = 190
	_menu_button.offset_top = 130
	_menu_button.offset_bottom = 172
	_menu_button.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/title.tscn"))
	root.add_child(_menu_button)
	_toast_label = _centered_label(root, -260, -220, 24, Color(1, 0.97, 0.9, 1))
	_toast_label.modulate.a = 0.0
	add_to_group("hud")

	var help := Label.new()
	help.text = "WASD 이동 · 마우스 시선 · 왼쪽 클릭 집기/놓기/조작 · 재료 들고 볼 보며 누른 채 아래로 끌기: 붓기 · C 앉기(Ctrl 누르는 동안) · Esc 마우스 풀기"
	help.position = Vector2(16, 12)
	help.add_theme_font_size_override("font_size", 14)
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(help)

	_build_paper(root)

	_status_label = Label.new()
	_status_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_status_label.offset_left = -360
	_status_label.offset_right = -18
	_status_label.offset_top = 12
	_status_label.offset_bottom = 120
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color(1, 0.96, 0.85, 0.95))
	_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_status_label.add_theme_constant_override("outline_size", 5)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_status_label)


func _process(delta: float) -> void:
	_paused_label.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	_menu_button.visible = _paused_label.visible and get_tree().get_first_node_in_group("settlement") == null
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast_label.modulate.a = clampf(_toast_time / 0.6, 0.0, 1.0)


## 화면 위쪽에 잠깐 뜨는 알림 (계량 점수 등)
func toast(text: String, seconds: float = 4.0) -> void:
	_toast_label.text = text
	_toast_time = seconds
	_toast_label.modulate.a = 1.0


## target_name: 조준점 위 이름 (빈 문자열이면 숨김)
## action: 조준점 아래 행동 안내 (빈 문자열이면 숨김)
func show_target(target_name: String, action: String) -> void:
	_name_label.text = target_name
	_action_label.text = action


func _centered_label(parent: Control, top: float, bottom: float, size: int, color: Color) -> Label:
	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_CENTER)
	label.offset_left = -300
	label.offset_right = 300
	label.offset_top = top
	label.offset_bottom = bottom
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 5)
	parent.add_child(label)
	return label


# ---------------------------------------------------------------- 크게 보기 (레시피 종이)

func _build_paper(root: Control) -> void:
	_paper = PanelContainer.new()
	_paper.set_anchors_preset(Control.PRESET_CENTER)
	_paper.offset_left = -300
	_paper.offset_right = 300
	_paper.offset_top = -320
	_paper.offset_bottom = 320
	_paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#f6f1e4")
	style.set_corner_radius_all(4)
	style.set_content_margin_all(36)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 18
	_paper.add_theme_stylebox_override("panel", style)
	root.add_child(_paper)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paper.add_child(box)
	_paper_title = Label.new()
	_paper_title.add_theme_font_size_override("font_size", 30)
	_paper_title.add_theme_color_override("font_color", Color("#2a2420"))
	_paper_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_paper_title)
	_paper_body = Label.new()
	_paper_body.add_theme_font_size_override("font_size", 22)
	_paper_body.add_theme_color_override("font_color", Color("#33302c"))
	_paper_body.add_theme_constant_override("line_spacing", 6)
	_paper_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_paper_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_paper_body)
	var hint := Label.new()
	hint.text = "클릭하면 닫기"
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", Color("#8a8070"))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	_paper.visible = false


func show_paper(title: String, text: String) -> void:
	_paper_title.text = title
	_paper_body.text = text
	_paper.visible = true


func hide_paper() -> void:
	_paper.visible = false


func is_paper_open() -> bool:
	return _paper != null and _paper.visible


## 오른쪽 위: 돈·영업 상태
func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
