extends CanvasLayer
## 화면 위 글씨와 창:
##   조준점, 조준점 위 이름표, 조준점 아래 "지금 할 수 있는 행동", 알림(toast), 저울 숫자,
##   Esc 설정 창(감도·소리, 일시 정지), 레시피 크게 보기(만들 개수 +/-).
## 창이 열려 있는 동안 게임은 멈추고 마우스가 풀린다.

const Sfx := preload("res://scripts/sfx.gd")
const SettingsPanel := preload("res://scripts/settings_panel.gd")

var font: Font

var _name_label: Label
var _action_label: Label
var _toast_label: Label
var _toast_time := 0.0
## 눈에 띄는 알림 띠 (예약 문의 등)
var _alert: PanelContainer
var _alert_label: Label
var _alert_time := 0.0
var _alert_t := 0.0
var _status_label: Label
var _readout: Label
var _readout_box: PanelContainer

## 지금 열린 창: "" / "menu" / "paper"
var _overlay := ""
var _overlay_time := 0.0
## 마우스가 풀려 있던 시간. 웹에서는 마우스 잠금이 조금 늦게 걸려서 바로 설정 창을 열지 않는다.
var _free_time := 0.0
var _was_captured := false  ## 지난 프레임에 마우스가 잠겨 있었는지
var _resume_label: Label  ## "화면을 클릭하면 계속해요"

# 설정 창
var _menu: PanelContainer
var _tutorial_button: Button
var _code_row: HBoxContainer  ## 같이 하기: 방 코드 줄 (설정 창)
var _code_edit: LineEdit

# 레시피 크게 보기
var _paper: PanelContainer
var _paper_title: Label
var _paper_tabs: HBoxContainer
var _paper_res: HFlowContainer
var _paper_count: Label
var _paper_count_row: HBoxContainer
var _paper_ing: Label
var _paper_warn: Label
var _paper_steps: Label
var _paper_note: Label
var _recipe_logic: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var theme := preload("res://scripts/ui_style.gd").theme(font)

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
	_name_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_action_label = _centered_label(root, 16, 46, 19, Color(1, 0.96, 0.85, 1))
	_toast_label = _centered_label(root, -300, -240, 24, Color(1, 0.97, 0.9, 1))
	_toast_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast_label.modulate.a = 0.0
	_build_alert(root)
	_resume_label = _centered_label(root, 60, 110, 26, Color(1, 0.97, 0.88, 1))
	_resume_label.text = "화면을 클릭하면 계속해요"
	_resume_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_resume_label.add_theme_constant_override("outline_size", 6)
	_resume_label.visible = false
	add_to_group("hud")

	var help := Label.new()
	help.text = "WASD 이동 · 마우스 시선 · 왼쪽 클릭 집기/놓기/조작 · 재료 들고 볼 보며 누른 채 아래로 끌기: 붓기(위로 올리면 덜) · Shift 달리기 · C 앉기 · R 밀대 돌리기 · Esc 설정·일시 정지"
	help.position = Vector2(16, 12)
	help.add_theme_font_size_override("font_size", 14)
	help.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(help)

	_build_readout(root)

	_status_label = Label.new()
	_status_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_status_label.offset_left = -360
	_status_label.offset_right = -18
	_status_label.offset_top = 12
	_status_label.offset_bottom = 120
	_status_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", Color(1, 0.96, 0.85, 0.95))
	_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_status_label.add_theme_constant_override("outline_size", 5)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_status_label)

	_build_paper(root)
	_build_menu(root)


func _process(delta: float) -> void:
	_watch_fps(delta)
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast_label.modulate.a = clampf(_toast_time / 0.6, 0.0, 1.0)
	if _alert_time > 0.0:
		_alert_time -= delta
		_alert_t += delta
		# 위에서 내려오고, 처음 몇 번 깜빡이며 커졌다 작아짐, 끝에 사라짐
		var drop := clampf(_alert_t / 0.25, 0.0, 1.0)
		_alert.position.y = lerpf(-90.0, 64.0, 1.0 - pow(1.0 - drop, 3.0))
		var pulse := 1.0 + 0.05 * sin(_alert_t * 12.0) * clampf(1.5 - _alert_t, 0.0, 1.0)
		_alert.scale = Vector2(pulse, pulse)
		_alert.pivot_offset = _alert.size * 0.5
		_alert.modulate.a = clampf(_alert_time / 0.6, 0.0, 1.0)
		_alert.position.x = (get_viewport().get_visible_rect().size.x - _alert.size.x) * 0.5
		if _alert_time <= 0.0:
			_alert.visible = false
	_overlay_time += delta
	# 잠겨 있던 마우스가 풀리면 (Esc, 다른 창 클릭, 웹에서 포인터 잠금 해제) 설정 창을 연다.
	# 계속하기를 누른 뒤 브라우저가 바로 다시 잠가 주지 않을 때는 창을 또 띄우지 않고 "클릭하면 계속" 안내만.
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _overlay == "" and not modal_open() and not captured:
		if _was_captured:
			_free_time += delta
			if _free_time > 0.15:
				_was_captured = false
				open_menu()
		_resume_label.visible = not _was_captured
	else:
		_free_time = 0.0
		_resume_label.visible = false
		if captured:
			_was_captured = true


func _unhandled_input(event: InputEvent) -> void:
	# Esc 는 설정 창을 열기만 한다 (닫기·계속하기는 버튼을 마우스로)
	if event.is_action_pressed("ui_cancel"):
		if _overlay == "" and not modal_open():
			open_menu()
		get_viewport().set_input_as_handled()
		return
	# 창을 닫았는데 마우스가 아직 안 잠겼으면: 화면을 클릭하면 잠그고 계속
	var click := event as InputEventMouseButton
	if _overlay == "" and not modal_open() and click != null and click.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return
	# 레시피 창 바깥을 클릭하면 닫기
	var mb := event as InputEventMouseButton
	if _overlay == "paper" and _overlay_time > 0.25 and mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		close_overlay()
		get_viewport().set_input_as_handled()


## 정산·튜토리얼 질문처럼 다른 스크립트가 띄운 창이 있는지
func modal_open() -> bool:
	return get_tree().get_first_node_in_group("settlement") != null or get_tree().get_first_node_in_group("modal") != null


## HUD 창(설정·레시피)이 떠 있는지. 떠 있으면 플레이어는 조작하지 않는다.
func blocks_input() -> bool:
	return _overlay != ""


func _open(kind: String) -> void:
	var scene := get_tree().current_scene
	var player := scene.get_node_or_null("Player") if scene != null else null
	if player != null and player.has_method("cancel_actions"):
		player.call("cancel_actions")
	_overlay = kind
	_overlay_time = 0.0
	_menu.visible = kind == "menu"
	_paper.visible = kind == "paper"
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_overlay() -> void:
	if _overlay == "menu":
		Settings.save()
	_was_captured = false
	_overlay = ""
	_menu.visible = false
	_paper.visible = false
	if not modal_open():
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 화면 위쪽에 잠깐 뜨는 알림 (계량 점수 등)
# ---------------------------------------------------------------- 렉 줄이기
var _fps_t := -3.0  ## 처음 3초는 로딩 직후라 빼고 잼
var _fps_frames := 0
## 자동 테스트(-s 스크립트)로 돌 때는 설정 파일을 건드리지 않게
var _is_test := OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script")


## 플레이 중(멈춤 아님) fps 를 재서 너무 낮으면 그래픽 품질을 한 단계 자동으로 낮춘다 (설정에서 직접 고르면 안 함)
func _watch_fps(delta: float) -> void:
	if get_tree().paused or Engine.time_scale != 1.0 or _is_test:
		return
	var st := get_node_or_null("/root/Settings")
	if st == null or str(st.get("quality")) != "":
		return
	_fps_t += delta
	if _fps_t <= 0.0:
		return
	_fps_frames += 1
	var g := GameData.section("graphics")
	if _fps_t < float(g.get("auto_check_sec", 6.0)):
		return
	var fps := float(_fps_frames) / _fps_t
	_fps_t = -2.0
	_fps_frames = 0
	if fps < float(g.get("auto_lower_fps", 40.0)):
		var q := str(st.call("auto_lower"))
		if q != "":
			var nm := str(((g.get("levels", {}) as Dictionary).get(q, {}) as Dictionary).get("name", q))
			toast("렉을 줄이려고 그래픽 품질을 '%s'(으)로 낮췄어요 · Esc 설정에서 바꿀 수 있어요" % nm, 5.0)


## 멀티: 친구 동작을 대신 하는 중이면 알림은 친구에게 (net_sync.gd)
func _net_redirect() -> Node:
	if not is_inside_tree() or not get_tree().has_meta("net_acting_hud"):
		return null
	var h: Variant = get_tree().get_meta("net_acting_hud")
	return h if h is Node and is_instance_valid(h) and h != self else null


func toast(text: String, seconds: float = 4.0) -> void:
	var r := _net_redirect()
	if r != null:
		r.call("toast", text, seconds)
		return
	_toast_label.text = text
	_toast_time = seconds
	_toast_label.modulate.a = 1.0


## 화면 위쪽 가운데에 크게 내려오는 알림 띠 (주황 바탕). toast 보다 눈에 띄게.
func alert(text: String, seconds: float = 6.0) -> void:
	var r := _net_redirect()
	if r != null:
		r.call("alert", text, seconds)
		return
	_alert_label.text = text
	_alert.visible = true
	_alert.reset_size()
	_alert_time = seconds
	_alert_t = 0.0


func _build_alert(root: Control) -> void:
	_alert = PanelContainer.new()
	_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#e8782a")
	sb.border_color = Color("#fff1d6")
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	_alert.add_theme_stylebox_override("panel", sb)
	_alert_label = Label.new()
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.add_theme_font_size_override("font_size", 28)
	_alert_label.add_theme_color_override("font_color", Color("#fffaf0"))
	_alert_label.add_theme_color_override("font_outline_color", Color("#7a3410"))
	_alert_label.add_theme_constant_override("outline_size", 6)
	_alert.add_child(_alert_label)
	root.add_child(_alert)


## target_name: 조준점 위 이름 (빈 문자열이면 숨김)
## action: 조준점 아래 행동 안내 (빈 문자열이면 숨김)
func show_target(target_name: String, action: String) -> void:
	_name_label.text = target_name
	_action_label.text = action


## 조준점 오른쪽의 큰 저울 숫자 (빈 문자열이면 숨김)
func show_readout(text: String) -> void:
	_readout.text = text
	_readout_box.visible = text != ""


## 가운데 정렬 글씨. 글이 길면 양쪽으로 늘어나고 그래도 길면 줄을 바꾼다 (한쪽으로 치우치지 않게).
func _centered_label(parent: Control, top: float, bottom: float, size: int, color: Color) -> Label:
	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_CENTER)
	label.offset_left = -460
	label.offset_right = 460
	label.offset_top = top
	label.offset_bottom = bottom
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 5)
	parent.add_child(label)
	return label


func _build_readout(root: Control) -> void:
	_readout_box = PanelContainer.new()
	_readout_box.set_anchors_preset(Control.PRESET_CENTER)
	_readout_box.offset_left = 70
	_readout_box.offset_right = 270
	_readout_box.offset_top = -34
	_readout_box.offset_bottom = 34
	_readout_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.08, 0.82)
	style.border_color = Color(0.49, 1.0, 0.69, 0.5)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(8)
	_readout_box.add_theme_stylebox_override("panel", style)
	_readout = Label.new()
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_readout.add_theme_font_size_override("font_size", 34)
	_readout.add_theme_color_override("font_color", Color("#7dffb0"))
	_readout_box.add_child(_readout)
	_readout_box.visible = false
	root.add_child(_readout_box)


func _panel(root: Control, w: float, h: float, bg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -w * 0.5
	p.offset_right = w * 0.5
	p.offset_top = -h * 0.5
	p.offset_bottom = h * 0.5
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(14)
	style.set_content_margin_all(22)
	style.border_color = Color("#d8c3a2")
	style.set_border_width_all(2)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 18
	p.add_theme_stylebox_override("panel", style)
	p.visible = false
	root.add_child(p)
	# 창이 작으면 줄여서 잘리지 않게
	preload("res://scripts/ui_style.gd").keep_fit(p, Vector2(w, h))
	return p


func _text(parent: Control, text: String, size: int, color: Color, center: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if center:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, on_press: Callable, min_w: float = 0.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 42)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(func() -> void:
		Sfx.play_ui(self, Sfx.knock(900.0, 0.02, 0.25, 0.3), -10.0)
		on_press.call())
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- 설정 창 (Esc)

func _build_menu(root: Control) -> void:
	_menu = _panel(root, 480, 610, preload("res://scripts/ui_style.gd").BG)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_menu.add_child(box)
	_text(box, "일시 정지 · 설정", 28, preload("res://scripts/ui_style.gd").TEXT, true)
	box.add_child(HSeparator.new())
	# 같이 하기: 방 코드 (골라서 복사하거나 복사 버튼)
	_code_row = HBoxContainer.new()
	_code_row.add_theme_constant_override("separation", 8)
	box.add_child(_code_row)
	var cl := Label.new()
	cl.text = "방 코드"
	cl.add_theme_font_size_override("font_size", 18)
	cl.add_theme_color_override("font_color", preload("res://scripts/ui_style.gd").TEXT)
	_code_row.add_child(cl)
	_code_edit = LineEdit.new()
	_code_edit.editable = false
	_code_edit.selecting_enabled = true
	_code_edit.custom_minimum_size = Vector2(170, 40)
	_code_edit.add_theme_font_size_override("font_size", 22)
	_code_row.add_child(_code_edit)
	_button(_code_row, "복사", func() -> void:
		DisplayServer.clipboard_set(_code_edit.text)
		toast("방 코드 %s 를 복사했어요 · 친구에게 붙여넣어 보내요" % _code_edit.text, 2.5), 90.0)

	SettingsPanel.build(box, preload("res://scripts/ui_style.gd").TEXT, preload("res://scripts/ui_style.gd").ACCENT_DARK)

	box.add_child(HSeparator.new())
	_button(box, "계속하기", close_overlay)
	_tutorial_button = _button(box, "튜토리얼 그만하기", func() -> void:
		get_tree().call_group("tutorial", "stop")
		_tutorial_button.visible = false)
	_button(box, "메인 화면으로  (오늘 한 일은 저장 안 됨)", func() -> void:
		Settings.save()
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/title.tscn"))


func open_menu() -> void:
	_tutorial_button.visible = get_tree().get_first_node_in_group("tutorial") != null
	var net := get_tree().root.get_node_or_null("Net")
	var code := str(net.get("code")) if net != null and bool(net.call("is_open")) else ""
	_code_row.visible = code != ""
	_code_edit.text = code
	_open("menu")



# ---------------------------------------------------------------- 레시피 크게 보기

func _build_paper(root: Control) -> void:
	_paper = _panel(root, 640, 600, Color("#f6f1e4"))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	_paper.add_child(box)
	# 가진 레시피가 둘 이상이면 위쪽 탭으로 고른다
	_paper_tabs = HBoxContainer.new()
	_paper_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_paper_tabs.add_theme_constant_override("separation", 8)
	box.add_child(_paper_tabs)
	# 오늘 예약이 있으면: 예약 주문으로 만들기 (그 주문의 개수·맛 조절로 볼을 채움)
	_paper_res = HFlowContainer.new()
	_paper_res.alignment = FlowContainer.ALIGNMENT_CENTER
	_paper_res.add_theme_constant_override("h_separation", 6)
	box.add_child(_paper_res)
	_paper_title = _text(box, "", 32, Color("#2a2420"), true)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	_paper_count_row = row
	box.add_child(row)
	_text(row, "만들 개수", 20, Color("#5a4a3a")).autowrap_mode = TextServer.AUTOWRAP_OFF
	_button(row, "−", func() -> void: _change_pieces(-1), 52)
	_paper_count = _text(row, "", 26, Color("#2a2420"), true)
	_paper_count.custom_minimum_size.x = 80
	_paper_count.autowrap_mode = TextServer.AUTOWRAP_OFF
	_button(row, "+", func() -> void: _change_pieces(1), 52)
	_text(row, "(재료 양이 같이 바뀌어요)", 15, Color("#8a8070")).autowrap_mode = TextServer.AUTOWRAP_OFF

	box.add_child(HSeparator.new())
	_paper_ing = _text(box, "", 23, Color("#2a2420"))
	_paper_ing.add_theme_constant_override("line_spacing", 4)
	_paper_warn = _text(box, "", 17, Color("#b03a2a"))
	box.add_child(HSeparator.new())
	_paper_steps = _text(box, "", 19, Color("#3a332c"))
	_paper_steps.add_theme_constant_override("line_spacing", 4)
	_paper_note = _text(box, "", 16, Color("#8a4a3a"), true)
	var close := _button(box, "닫기  (바깥 클릭)", close_overlay)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.custom_minimum_size.x = 260


func show_recipe(_recipe_id: String = "") -> void:
	var r := _net_redirect()
	if r != null:
		r.call("show_recipe", _recipe_id)
		return
	_recipe_logic = get_tree().get_first_node_in_group("recipe_sheet")
	_fill_paper()
	_open("paper")


func _change_pieces(step: int) -> void:
	if _recipe_logic == null:
		return
	_recipe_logic.call("change_pieces", step)
	_fill_paper()


func _fill_paper() -> void:
	if _recipe_logic == null:
		return
	for c in _paper_tabs.get_children():
		c.queue_free()
	var tabs: Array = _recipe_logic.call("tabs")
	_paper_tabs.visible = tabs.size() > 1
	var cur := str(_recipe_logic.call("current_id"))
	_paper_count_row.visible = GameData.selected_res.is_empty()
	for c in _paper_res.get_children():
		c.queue_free()
	var res: Array = _recipe_logic.call("res_choices")
	_paper_res.visible = not res.is_empty()
	if not res.is_empty():
		var cur_res := int(GameData.selected_res.get("id", -1))
		_text(_paper_res, "예약으로 만들기:", 16, Color("#6a4a2a")).autowrap_mode = TextServer.AUTOWRAP_OFF
		var nb := _button(_paper_res, ("● " if cur_res < 0 else "") + "보통 배합", func() -> void:
			_recipe_logic.call("select_res", -1)
			_fill_paper())
		nb.disabled = cur_res < 0
		for rc in res:
			var rid := int(rc[0])
			var rb := _button(_paper_res, ("● " if rid == cur_res else "") + str(rc[1]), func() -> void:
				_recipe_logic.call("select_res", rid)
				_fill_paper())
			rb.disabled = rid == cur_res
	for tb in tabs:
		var tid := str(tb[0])
		var btn := _button(_paper_tabs, ("● " if tid == cur and GameData.selected_res.is_empty() else "") + str(tb[1]), func() -> void:
			_recipe_logic.call("select", tid)
			_fill_paper())
		btn.disabled = tid == cur and GameData.selected_res.is_empty()
	var t: Dictionary = _recipe_logic.call("paper_text")
	_paper_title.text = str(t["title"])
	_paper_count.text = "%d개" % GameData.pieces()
	_paper_ing.text = str(t["ingredients"])
	_paper_steps.text = str(t["steps"])
	_paper_note.text = str(t["note"])
	var short: PackedStringArray = _recipe_logic.call("short_items")
	_paper_warn.text = "" if short.is_empty() else "재고가 모자라요: %s (계산대 컴퓨터로 주문)" % ", ".join(short)
	_paper_warn.visible = not short.is_empty()


func is_paper_open() -> bool:
	return _overlay == "paper"


func hide_paper() -> void:
	if _overlay == "paper":
		close_overlay()


## 오른쪽 위: 돈·영업 상태
func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
