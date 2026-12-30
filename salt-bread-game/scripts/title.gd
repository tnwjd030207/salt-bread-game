extends Control
## 메인 화면: 이어하기 / 새로 시작 / 조작법 / 끝내기.
## 배경의 소금빵 그림은 _draw 로 그린다 (기본 도형).

const ShopScript := preload("res://scripts/shop.gd")
const GAME_SCENE := "res://scenes/main.tscn"
const FONT_PATH := "res://assets/fonts/noto_kr_medium.tres"

var _font: Font
var _new_button: Button
var _new_armed := false
var _help: Label
var _t := 0.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	_font = load(FONT_PATH) as Font
	var theme_res := Theme.new()
	if _font != null:
		theme_res.default_font = _font
	theme_res.default_font_size = 22
	theme = theme_res

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	box.offset_left = 120
	box.offset_top = -230
	box.offset_right = 620
	box.offset_bottom = 300
	box.add_theme_constant_override("separation", 14)
	add_child(box)

	var title := _label(box, "소금빵 가게", 76, Color("#4a2e16"))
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
	_button(box, "조작법", _on_help)
	if not OS.has_feature("web"):
		_button(box, "끝내기", func() -> void: get_tree().quit())

	_help = _label(box, "\n".join([
		"WASD 이동 · 마우스로 둘러보기 · 왼쪽 클릭: 집기 / 놓기 / 조작",
		"재료를 들고 볼을 보며 누른 채 아래로 끌기: 붓기",
		"밀대를 들고 반죽을 누른 채 앞뒤로 끌기: 밀기 · 말기",
		"C 앉기 (Ctrl 누르는 동안) · Esc 마우스 풀기",
		"새벽에 빵을 만들어 진열하고, 영업 팻말을 OPEN 으로 돌리면 영업 시작",
		"20시 영업이 끝나면 주방 벽시계를 클릭해 하루를 정산해요",
	]), 17, Color("#5a4a3a"))
	_help.visible = false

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
	b.custom_minimum_size = Vector2(380, 54)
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
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_new() -> void:
	if not ShopScript.read_save().is_empty() and not _new_armed:
		_new_armed = true
		_new_button.text = "정말요? 한 번 더 누르면 저장이 지워져요"
		return
	ShopScript.delete_save()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_help() -> void:
	_help.visible = not _help.visible


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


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
	_draw_bread(Vector2(s.x * 0.62, shelf_y - 40), 120.0, -0.06)
	_draw_bread(Vector2(s.x * 0.88, shelf_y - 40), 120.0, 0.05)
	_draw_bread(Vector2(s.x * 0.75, shelf_y - 70 + sin(_t * 1.2) * 3.0), 190.0, 0.0)
	# 김 (천천히 올라감)
	for k in 3:
		var phase := fmod(_t * 0.25 + k / 3.0, 1.0)
		var x := s.x * 0.75 + (k - 1) * 46.0 + sin(_t + k) * 8.0
		var y := shelf_y - 150 - phase * 160.0
		draw_circle(Vector2(x, y), 22.0 + phase * 18.0, Color(1, 1, 1, 0.35 * (1.0 - phase)))


## 옆에서 본 소금빵: 가운데가 통통한 초승달 + 비스듬한 결 + 가운데 소금 몇 알
func _draw_bread(c: Vector2, w: float, tilt: float) -> void:
	var h := w * 0.42
	var pts := PackedVector2Array()
	var n := 40
	for i in n + 1:
		var t := float(i) / n
		var x := (t - 0.5) * w
		var top_y := -pow(sin(PI * t), 0.55) * h
		pts.append(Vector2(x, top_y - pow(2.0 * t - 1.0, 2.0) * h * 0.12))
	for i in range(n, -1, -1):
		var t := float(i) / n
		pts.append(Vector2((t - 0.5) * w * 1.04, h * 0.08))
	var xf := Transform2D(tilt, c)
	# 바닥 그림자와 버터에 튀겨진 테두리
	draw_set_transform_matrix(xf)
	draw_rect(Rect2(-w * 0.55, h * 0.06, w * 1.1, h * 0.08), Color(0.35, 0.2, 0.08, 0.25))
	draw_colored_polygon(pts, Color("#c8873e"))
	# 위쪽 밝은 면
	var hi := PackedVector2Array()
	for p in pts:
		hi.append(Vector2(p.x * 0.86, p.y * 0.8 - h * 0.08))
	draw_colored_polygon(hi.slice(0, n + 1) + PackedVector2Array([Vector2(w * 0.43, -h * 0.05), Vector2(-w * 0.43, -h * 0.05)]), Color("#dca35a"))
	# 결 (비스듬한 줄)
	for k in 5:
		var x0 := (float(k) - 2.0) * w * 0.17
		draw_line(Vector2(x0 - w * 0.05, -h * 0.9 * pow(sin(PI * (0.5 + x0 / w)), 0.55)), Vector2(x0 + w * 0.07, h * 0.02),
			Color("#9a5f26"), maxf(w * 0.018, 2.0))
	# 소금 (가운데만)
	var salt := [Vector2(-0.06, -0.93), Vector2(0.02, -0.97), Vector2(0.08, -0.9), Vector2(-0.01, -0.86), Vector2(0.05, -0.99)]
	for sp: Vector2 in salt:
		draw_rect(Rect2(Vector2(sp.x * w, sp.y * h) - Vector2.ONE * w * 0.012, Vector2.ONE * w * 0.024), Color("#fffdf8"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
