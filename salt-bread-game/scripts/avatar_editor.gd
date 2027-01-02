extends Control
## 같이 하기 "캐릭터 꾸미기" 화면. 왼쪽: 끌어서 돌려 보는 미리보기(제빵복 입은 모습), 오른쪽: 얼굴 / 머리 / 악세서리 탭.
## 고르면 바로 미리보기에 반영. 랜덤 · 처음으로 · 저장하고 닫기 · 취소.
## 창이 좁으면(세로로 긴 창·작은 웹 화면) 미리보기를 위, 고르는 칸을 아래로 바꿔 놓고, 고르는 칸은 스크롤.

const AvatarScript := preload("res://scripts/avatar.gd")
const RemoteScript := preload("res://scripts/remote_player.gd")

signal closed

const INK := Color("#4a2e16")
const SUB := Color("#5a4a3a")
const CREAM := Color("#fffaf0")
const LINE := Color("#c89a5a")
const PICK := Color("#f6dfb4")

var _cur: Dictionary = {}
var _tab := "얼굴·머리"
var _split: BoxContainer
var _preview_box: SubViewportContainer
var _vp: SubViewport
var _pivot: Node3D
var _model: Node3D
var _cam: Camera3D
var _close_up := false
var _tab_buttons: Dictionary = {}
var _rows: VBoxContainer
var _scroll: ScrollContainer
var _zoom_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.2, 0.13, 0.06, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.anchor_left = 0.04
	panel.anchor_right = 0.96
	panel.anchor_top = 0.04
	panel.anchor_bottom = 0.96
	panel.add_theme_stylebox_override("panel", _box_style(CREAM, LINE, 2, 12, 18))
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var t := _label(col, "캐릭터 꾸미기", 28, INK)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var note := _label(col, "같이 하기에서 다른 사람에게 보이는 내 모습이에요. 제빵사 옷·모자는 모두 같고, 앞치마는 색을 골라요. 미리보기를 끌면 돌아가요.", 15, Color("#6b5a4c"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_split = BoxContainer.new()
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", 14)
	col.add_child(_split)

	# 왼쪽: 미리보기
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.8
	left.add_theme_constant_override("separation", 6)
	_split.add_child(left)
	_preview_box = SubViewportContainer.new()
	_preview_box.stretch = true
	_preview_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_box.custom_minimum_size = Vector2(160, 180)
	_preview_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_preview_box.gui_input.connect(_on_preview_input)
	left.add_child(_preview_box)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_preview_box.add_child(_vp)
	_build_stage()
	var turn := HBoxContainer.new()
	turn.alignment = BoxContainer.ALIGNMENT_CENTER
	turn.add_theme_constant_override("separation", 8)
	left.add_child(turn)
	_small_button(turn, "◀ 돌리기", func() -> void: _pivot.rotation.y -= 0.6)
	_zoom_btn = _small_button(turn, "얼굴 가까이", func() -> void:
		_close_up = not _close_up
		_zoom_btn.text = "전신 보기" if _close_up else "얼굴 가까이"
		_place_camera())
	_small_button(turn, "돌리기 ▶", func() -> void: _pivot.rotation.y += 0.6)

	# 오른쪽: 탭 + 고르는 칸
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	_split.add_child(right)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	right.add_child(tabs)
	for name in AvatarScript.TABS:
		var nm: String = name
		var b := _small_button(tabs, nm, func() -> void:
			_tab = nm
			_fill_rows())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 19)
		_tab_buttons[nm] = b
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 10)
	_scroll.add_child(_rows)

	# 아래 단추
	var bottom := HFlowContainer.new()
	bottom.alignment = FlowContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("h_separation", 10)
	bottom.add_theme_constant_override("v_separation", 6)
	col.add_child(bottom)
	_small_button(bottom, "랜덤", func() -> void:
		_cur = AvatarScript.random_look()
		_changed())
	_small_button(bottom, "처음으로", func() -> void:
		_cur = AvatarScript.default_look()
		_changed())
	var save := _small_button(bottom, "저장하고 닫기", func() -> void:
		AvatarScript.save_mine(_cur)
		_close())
	save.add_theme_stylebox_override("normal", _box_style(PICK, Color("#a8742e"), 3, 8, 8))
	_small_button(bottom, "취소", _close)

	_cur = AvatarScript.mine()
	resized.connect(_relayout)
	_relayout()
	_fill_rows()
	_rebuild_model()


func _close() -> void:
	closed.emit()
	queue_free()


## 가로로 넓으면 미리보기 | 고르는 칸, 좁으면 위아래
func _relayout() -> void:
	if _split == null:
		return
	_split.vertical = size.x < size.y * 1.15 or size.x < 760.0


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#f4e6cf")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#fff4e4")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 25, 0)
	sun.light_energy = 1.1
	_vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, 200, 0)
	fill.light_energy = 0.35
	_vp.add_child(fill)
	# 발밑 동그란 바닥
	var floor_mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.55
	cm.height = 0.02
	floor_mi.mesh = cm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("#d9b98a")
	floor_mi.material_override = fm
	floor_mi.position.y = -0.01
	_vp.add_child(floor_mi)
	_pivot = Node3D.new()
	_vp.add_child(_pivot)
	_cam = Camera3D.new()
	_vp.add_child(_cam)
	_place_camera()


func _place_camera() -> void:
	if _close_up:
		_cam.fov = 30.0
		_cam.position = Vector3(0, 1.66, 1.05)
		_cam.look_at(Vector3(0, 1.66, 0))
	else:
		_cam.fov = 38.0
		_cam.position = Vector3(0, 1.08, 3.2)
		_cam.look_at(Vector3(0, 0.98, 0))


func _on_preview_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and ((ev as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_pivot.rotation.y += (ev as InputEventMouseMotion).relative.x * 0.012
	elif ev is InputEventScreenDrag:
		_pivot.rotation.y += (ev as InputEventScreenDrag).relative.x * 0.012


func _rebuild_model() -> void:
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
	var m := RemoteScript.new()
	m.preview = true
	m.avatar = _cur.duplicate(true)
	_pivot.add_child(m)
	# 몸은 +Z 가 앞 → 카메라(+Z 쪽)를 봄
	_model = m


func _changed() -> void:
	_fill_rows()
	_rebuild_model()


## 지금 탭의 칸들: 이름 + 고르는 단추 (색은 색 단추)
func _fill_rows() -> void:
	for tb in _tab_buttons:
		var on: bool = tb == _tab
		(_tab_buttons[tb] as Button).add_theme_stylebox_override("normal", _box_style(PICK if on else CREAM, Color("#a8742e") if on else LINE, 3 if on else 2, 8, 6))
	for c in _rows.get_children():
		c.queue_free()
	for item in AvatarScript.TABS[_tab]:
		var key := str(item[0])
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_rows.add_child(row)
		_label(row, str(item[1]), 17, SUB)
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		row.add_child(flow)
		for ch in AvatarScript.choices(key):
			var val: Variant = ch[0]
			var picked := AvatarScript._same(val, _cur.get(key))
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.tooltip_text = str(ch[1])
			if key in AvatarScript.COLOR_KEYS:
				b.custom_minimum_size = Vector2(38, 38)
				var sw := _box_style(Color(str(val)), Color("#4a2e16") if picked else Color("#d8c3a0"), 4 if picked else 2, 19, 0)
				b.add_theme_stylebox_override("normal", sw)
				b.add_theme_stylebox_override("hover", _box_style(Color(str(val)).lightened(0.1), Color("#4a2e16"), 3, 19, 0))
				b.add_theme_stylebox_override("pressed", sw)
			else:
				b.text = str(ch[1])
				b.add_theme_font_size_override("font_size", 16)
				b.custom_minimum_size = Vector2(0, 36)
				var st := _box_style(PICK if picked else Color("#ffffff"), Color("#a8742e") if picked else LINE, 3 if picked else 1, 7, 10)
				b.add_theme_stylebox_override("normal", st)
				b.add_theme_stylebox_override("hover", _box_style(PICK, LINE, 2, 7, 10))
				b.add_theme_stylebox_override("pressed", st)
				b.add_theme_color_override("font_color", INK)
				b.add_theme_color_override("font_hover_color", INK)
				b.add_theme_color_override("font_pressed_color", INK)
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
			b.pressed.connect(func() -> void:
				_cur[key] = val
				_changed())
			flow.add_child(b)


func _label(parent: Control, text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _small_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 42)
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_stylebox_override("normal", _box_style(CREAM, LINE, 2, 8, 14))
	b.add_theme_stylebox_override("hover", _box_style(PICK, LINE, 2, 8, 14))
	b.add_theme_stylebox_override("pressed", _box_style(PICK, LINE, 2, 8, 14))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", Color("#2a1808"))
	b.add_theme_color_override("font_pressed_color", Color("#2a1808"))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _box_style(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	st.set_corner_radius_all(radius)
	st.content_margin_left = pad
	st.content_margin_right = pad
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	return st
