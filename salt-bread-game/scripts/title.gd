extends Control
## 메인 화면: 이어하기 / 새로 시작 / 설정 / 조작법 / 끝내기.
## 배경의 소금빵 그림은 _draw 로 그린다 (기본 도형).

const ShopScript := preload("res://scripts/shop.gd")
const GAME_SCENE := "res://scenes/main.tscn"
const FONT_PATH := "res://assets/fonts/noto_kr_medium.tres"
const SettingsPanel := preload("res://scripts/settings_panel.gd")
const Sfx := preload("res://scripts/sfx.gd")
const DirtScript := preload("res://scripts/dirt.gd")
const UpdaterScript := preload("res://scripts/updater.gd")

var _font: Font
var _new_button: Button
var _new_armed := false
var _help: Label
var _settings: PanelContainer
var _t := 0.0
var _dirt_warm := 0
var _bread_tex: Texture2D = preload("res://assets/brand/title_bread.png")  # 게임 속 3D 빵을 찍은 그림 (tools/render_bread.gd), 둘레 여백 40px


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_process(true)
	get_tree().paused = false
	_font = load(FONT_PATH) as Font
	var theme_res := Theme.new()
	if _font != null:
		theme_res.default_font = _font
	theme_res.default_font_size = 22
	theme = theme_res

	# PC 설치 버전: 새 버전 확인·받기, 바뀐 점 보여 주기 (맨 위에, 웹에선 아무것도 안 함)
	var updater := UpdaterScript.new()
	updater.setup(_font)
	updater.z_index = 100
	add_child.call_deferred(updater)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.offset_left = 120
	box.offset_top = -230
	box.offset_right = 860
	box.offset_bottom = 300
	box.add_theme_constant_override("separation", 14)
	add_child(box)

	var title := _label(box, "소금빵 가게 시뮬레이션", 60, Color("#4a2e16"))
	title.add_theme_constant_override("outline_size", 0)
	_label(box, "새벽 5시, 오늘도 빵을 굽습니다", 24, Color("#7a5634"))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 24)
	box.add_child(gap)

	var save := ShopScript.read_save()
	if not save.is_empty():
		var info := "%d일차 · %s원" % [int(save.get("day", 1)), _money(int(save.get("money", 0)))]
		if bool(save.get("bankrupt", false)):
			info = "폐업한 가게"
		_button(box, "이어하기  (%s)" % info, _on_continue)
	_new_button = _button(box, "새로 시작", _on_new)
	_button(box, "설정  (감도·소리)", func() -> void: _settings.visible = not _settings.visible)
	_button(box, "조작법", _on_help)
	if not OS.has_feature("web"):
		_button(box, "끝내기", func() -> void: get_tree().quit())

	_help = _label(box, "\n".join([
		"WASD 이동 · 마우스로 둘러보기 · 왼쪽 클릭: 집기 / 놓기 / 조작",
		"재료를 들고 볼을 보며 누른 채 아래로 끌기: 붓기",
		"밀대를 들고 반죽을 누른 채 앞뒤로 끌기: 밀기 · 말기",
		"Shift 누르는 동안 달리기 · C 앉기·일어서기 · Esc 설정(감도·소리)·일시 정지",
		"새벽에 빵을 만들어 진열하고, 영업 팻말을 '영업 중'으로 돌리면 영업 시작",
		"20시 영업이 끝나고 손님이 다 나가면 출입문을 클릭해 하루를 마감해요",
	]), 17, Color("#5a4a3a"))
	_help.visible = false

	_build_settings()

	var foot := _label(self, "기본 도형으로 만든 1인칭 빵집 게임 · Godot", 14, Color("#8a7058"))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.offset_left = 120
	foot.offset_top = -48


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(500, 54)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#fffaf0")
	normal.border_color = Color("#c89a5a")
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 22
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#f6dfb4")
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color("#4a2e16"))
	b.add_theme_color_override("font_hover_color", Color("#2a1808"))
	b.add_theme_color_override("font_pressed_color", Color("#2a1808"))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _money(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out


func _on_continue() -> void:
	Settings.save()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_new() -> void:
	if not ShopScript.read_save().is_empty() and not _new_armed:
		_new_armed = true
		_new_button.text = "정말요? 한 번 더 누르면 저장이 지워져요"
		return
	Settings.save()
	ShopScript.delete_save()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_help() -> void:
	_help.visible = not _help.visible


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()
	# 게임 소리를 미리 만들어 둔다 (게임 중 처음 날 때 멈칫하지 않게)
	if not Sfx.warm_step() and _dirt_warm < 15:
		# 얼룩 무늬도 미리 (게임 중 처음 생길 때 멈칫하지 않게)
		DirtScript.blob_texture(["pan", "bench", "fixture", "table", "floor"][_dirt_warm / 3], _dirt_warm % 3)
		_dirt_warm += 1


# ---------------------------------------------------------------- 배경 그림

func _draw() -> void:
	var s := size
	# 새벽빛 배경: 위는 크림색, 아래는 따뜻한 빵색
	var top := Color("#fbf3e3")
	var bottom := Color("#efd4a6")
	var bands := 24
	for i in bands:
		var y0 := s.y * float(i) / bands
		draw_rect(Rect2(0, y0, s.x, s.y / bands + 1.0), top.lerp(bottom, float(i) / (bands - 1)))
	# 나무 진열대 선반
	var shelf_y := s.y * 0.72
	draw_rect(Rect2(s.x * 0.5, shelf_y, s.x * 0.5, 18), Color("#a8743f"))
	draw_rect(Rect2(s.x * 0.5, shelf_y + 18, s.x * 0.5, 6), Color("#7d5228"))
	# 소금빵 세 개 (가운데 것이 크게)
	# 아이콘과 같은 소금빵 그림 (assets/brand/splash.png, 바닥이 그림 높이 0.6 에 있음)
	_draw_bread(Vector2(s.x * 0.6, shelf_y + 3), 125.0, -0.06)
	_draw_bread(Vector2(s.x * 0.9, shelf_y + 3), 125.0, 0.05)
	_draw_bread(Vector2(s.x * 0.75, shelf_y + 3 + sin(_t * 1.2) * 2.0), 210.0, 0.0)
	# 김 (천천히 올라감)
	for k in 3:
		var phase := fmod(_t * 0.25 + k / 3.0, 1.0)
		var x := s.x * 0.75 + (k - 1) * 46.0 + sin(_t + k) * 8.0
		var y := shelf_y - 150 - phase * 160.0
		draw_circle(Vector2(x, y), 22.0 + phase * 18.0, Color(1, 1, 1, 0.35 * (1.0 - phase)))


## 소금빵 그림 하나. c: 바닥 가운데, w: 빵 폭(픽셀), tilt: 기울기
func _draw_bread(c: Vector2, w: float, tilt: float) -> void:
	if _bread_tex == null:
		return
	# 그림 둘레에 40px 여백이 있다: 여백을 뺀 폭이 w, 아래 여백을 뺀 곳이 바닥
	var ts := _bread_tex.get_size()
	var k := w / maxf(ts.x - 80.0, 1.0)
	var size := ts * k
	draw_set_transform(c, tilt, Vector2.ONE)
	# 바닥 그림자
	draw_set_transform(c + Vector2(0, 4), tilt, Vector2(1.0, 0.12))
	draw_circle(Vector2.ZERO, w * 0.5, Color(0.3, 0.17, 0.06, 0.18))
	draw_set_transform(c, tilt, Vector2.ONE)
	draw_texture_rect(_bread_tex, Rect2(Vector2(-size.x * 0.5, -(ts.y - 40.0) * k), size), false)
	draw_set_transform_matrix(Transform2D.IDENTITY)


# ---------------------------------------------------------------- 설정 (게임 안 Esc 창과 같은 항목)

func _build_settings() -> void:
	_settings = PanelContainer.new()
	_settings.set_anchors_preset(Control.PRESET_CENTER)
	_settings.offset_left = -240
	_settings.offset_right = 240
	_settings.offset_top = -170
	_settings.offset_bottom = 170
	_settings.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_settings.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fffaf0")
	style.border_color = Color("#c89a5a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(26)
	style.shadow_color = Color(0, 0, 0, 0.25)
	style.shadow_size = 16
	_settings.add_theme_stylebox_override("panel", style)
	add_child(_settings)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_settings.add_child(box)
	var t := _label(box, "설정", 30, Color("#4a2e16"))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	SettingsPanel.build(box, Color("#5a4a3a"), Color("#4a2e16"))
	var close := _button(box, "닫기", func() -> void:
		Settings.save()
		_settings.visible = false)
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(200, 48)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_settings.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _settings != null and _settings.visible:
		Settings.save()
		_settings.visible = false
