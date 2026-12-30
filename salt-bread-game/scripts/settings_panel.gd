extends RefCounted
## 설정 조절 줄들 (마우스 감도, 전체 소리, 효과음, 주변 소리, 전체 화면·창 모드).
## 게임 안 Esc 창(hud.gd)과 메인 화면(title.gd)이 같이 쓴다. 값은 자동 로드 Settings 에 바로 반영.


## box 안에 슬라이더 줄 4개를 만든다.
static func build(box: Control, name_color: Color, value_color: Color) -> void:
	var sens := _row(box, "마우스 감도", 0.2, 3.0, 0.05, Settings.sensitivity, name_color, value_color)
	(sens[1] as Label).text = "%.2f배" % Settings.sensitivity
	(sens[0] as HSlider).value_changed.connect(func(v: float) -> void:
		Settings.sensitivity = v
		(sens[1] as Label).text = "%.2f배" % v)
	for pair in [["Master", "전체 소리"], ["SFX", "효과음"], ["Ambient", "주변 소리"]]:
		var bus: String = pair[0]
		var row := _row(box, pair[1], 0.0, 1.0, 0.01, float(Settings.volume[bus]), name_color, value_color)
		(row[1] as Label).text = "%d%%" % roundi(float(Settings.volume[bus]) * 100.0)
		(row[0] as HSlider).value_changed.connect(func(v: float) -> void:
			Settings.set_volume(bus, v)
			(row[1] as Label).text = "%d%%" % roundi(v * 100.0))
	# 그래픽 품질: 낮음 · 중간 · 높음 (게임이 무거우면 낮추기)
	var qrow := HBoxContainer.new()
	qrow.add_theme_constant_override("separation", 8)
	box.add_child(qrow)
	var ql := Label.new()
	ql.text = "그래픽 품질"
	ql.custom_minimum_size.x = 110
	ql.add_theme_font_size_override("font_size", 18)
	ql.add_theme_color_override("font_color", name_color)
	qrow.add_child(ql)
	var group := ButtonGroup.new()
	var levels: Dictionary = GameData.section("graphics").get("levels", {})
	for key in ["low", "medium", "high"]:
		var qb := Button.new()
		qb.text = str((levels.get(key, {}) as Dictionary).get("name", key))
		qb.toggle_mode = true
		qb.button_group = group
		qb.button_pressed = Settings.get_quality() == key
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.add_theme_font_size_override("font_size", 18)
		var k: String = key
		qb.pressed.connect(func() -> void: Settings.set_quality(k))
		qrow.add_child(qb)
	# 화면: 전체 화면 / 창 모드 (고르는 대로. 웹에서도 됨)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 12)
	box.add_child(srow)
	var sl := Label.new()
	sl.text = "화면"
	sl.custom_minimum_size.x = 110
	sl.add_theme_font_size_override("font_size", 18)
	sl.add_theme_color_override("font_color", name_color)
	srow.add_child(sl)
	var sb := Button.new()
	sb.add_theme_font_size_override("font_size", 18)
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var refresh := func() -> void:
		var full := DisplayServer.window_get_mode() >= DisplayServer.WINDOW_MODE_FULLSCREEN
		sb.text = "지금 전체 화면 · 창 모드로 바꾸기" if full else "지금 창 모드 · 전체 화면으로 바꾸기"
	refresh.call()
	sb.pressed.connect(func() -> void:
		var full := DisplayServer.window_get_mode() >= DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		sb.get_tree().create_timer(0.3).timeout.connect(refresh))
	srow.add_child(sb)


## [슬라이더, 값 글씨] 를 돌려준다
static func _row(parent: Control, title: String, lo: float, hi: float, step: float, value: float, name_color: Color, value_color: Color) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var name_l := Label.new()
	name_l.text = title
	name_l.custom_minimum_size.x = 110
	name_l.add_theme_font_size_override("font_size", 18)
	name_l.add_theme_color_override("font_color", name_color)
	row.add_child(name_l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(160, 28)
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size.x = 64
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", 18)
	v.add_theme_color_override("font_color", value_color)
	row.add_child(v)
	return [s, v]
