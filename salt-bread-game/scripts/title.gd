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
const NetScript := preload("res://scripts/net.gd")

var _font: Font
var _new_button: Button
var _new_armed := false
var _help: Label
var _settings: PanelContainer
var _multi: PanelContainer
var _nick_edit: LineEdit
var _code_edit: LineEdit
var _multi_status: Label
var _multi_busy := false
var _slot_box: VBoxContainer  ## 방 만들기: 저장된 멀티 가게 목록
var _del_armed := ""  ## 지우기를 한 번 누른 멀티 가게 id
var _t := 0.0
var _dirt_warm := 0
## 시작 화면에 있는 동안 게임 스크립트·가게 장면을 조금씩 미리 읽어 둔다
## (웹은 한꺼번에 읽으면 시작을 누른 뒤 몇 초 멈춤). 읽은 건 Engine 메타에 붙잡아 두어 장면이 바뀌어도 남음
var _load_list: Array = []
var _load_i := -1
var _bread_tex: Texture2D = preload("res://assets/brand/title_bread.png")  # 게임 속 3D 빵을 찍은 그림 (tools/render_bread.gd), 둘레 여백 40px


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_process(true)
	get_tree().paused = false
	# PC 설치 버전: 받은 새 게임 파일을 불러온 뒤에도 게임 수치(GameData)가 옛 파일 것으로 남아 있을 수 있어 다시 읽음
	# (설치 파일에 든 옛 boot.gd 는 스크립트만 바꾸고 데이터는 다시 안 읽었음 → 멀티 서버 주소가 비어 연결 안 됨 등)
	GameData.reload()
	ShopScript.use_solo()  # 메인 화면의 이어하기·새로 시작은 혼자 하기 저장
	# 시작 화면으로 오면 멀티는 끝 (방장이면 방이 닫힘)
	var net := NetScript.get_net(get_tree())
	var why := str(net.get("last_close_reason"))
	net.set("last_close_reason", "")
	net.call("leave", "")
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
	_button(box, "같이 하기  (멀티 · 방 만들기 / 코드로 들어가기)", func() -> void:
		_multi.visible = not _multi.visible
		_settings.visible = false)
	_button(box, "설정  (감도·소리)", func() -> void: _settings.visible = not _settings.visible)
	_button(box, "조작법", _on_help)
	if not OS.has_feature("web"):
		_button(box, "끝내기", func() -> void: get_tree().quit())

	_help = _label(box, "\n".join([
		"WASD 이동 · 마우스로 둘러보기 · 왼쪽 클릭: 집기 / 놓기 / 조작",
		"재료를 들고 볼을 보며 누른 채 아래로 끌기: 붓기 (위로 올리면 천천히 → 멈춤)",
		"밀대를 들고 반죽을 누른 채 앞뒤로 끌기: 밀기 · 말기",
		"Shift 누르는 동안 달리기 · C 앉기·일어서기 · R 든 밀대 가로/세로 · Esc 설정(감도·소리)·일시 정지",
		"새벽에 빵을 만들어 진열하고, 영업 팻말을 '영업 중'으로 돌리면 영업 시작",
		"20시 영업이 끝나고 손님이 다 나가면 출입문을 클릭해 하루를 마감해요",
	]), 17, Color("#5a4a3a"))
	_help.visible = false

	_build_settings()
	_build_multi()
	if why != "":
		_multi.visible = true
		_multi_status.text = why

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
	ShopScript.use_solo()
	Settings.save()
	preload("res://scripts/loading_cover.gd").go(get_tree(), GAME_SCENE)


func _on_new() -> void:
	if not ShopScript.read_save().is_empty() and not _new_armed:
		_new_armed = true
		_new_button.text = "정말요? 한 번 더 누르면 저장이 지워져요"
		return
	Settings.save()
	ShopScript.use_solo()
	ShopScript.delete_save()
	preload("res://scripts/loading_cover.gd").go(get_tree(), GAME_SCENE)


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
	_warm_load_step()


func _warm_load_step() -> void:
	if _t < 0.5:
		return  # 시작 화면이 먼저 다 그려지게
	if _load_i < 0:
		_load_i = 0
		for fn in ResourceLoader.list_directory("res://scripts/"):
			if fn.ends_with(".gd"):
				_load_list.append("res://scripts/" + fn)
		_load_list.append(GAME_SCENE)
	if _load_i >= _load_list.size():
		return
	var keep: Array = Engine.get_meta("warm_loaded", [])
	var t0 := Time.get_ticks_usec()
	# 한 프레임에 6ms 안쪽으로 (큰 파일 하나는 넘을 수 있음)
	while _load_i < _load_list.size() and Time.get_ticks_usec() - t0 < 6000:
		var r := load(str(_load_list[_load_i]))
		if r != null:
			keep.append(r)
		_load_i += 1
	Engine.set_meta("warm_loaded", keep)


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
	# 나무 빵 도마 (윗면·앞면·손잡이·결) + 유산지
	var shelf_y := s.y * 0.72
	_draw_board(Vector2(s.x * 0.53, shelf_y), s.x * 0.47 - 24.0)
	# 소금빵 세 개 (가운데 것이 크게)
	# 아이콘과 같은 소금빵 그림 (assets/brand/splash.png, 바닥이 그림 높이 0.6 에 있음)
	_draw_bread(Vector2(s.x * 0.61, shelf_y - 12), 125.0, -0.06)
	_draw_bread(Vector2(s.x * 0.885, shelf_y - 14), 125.0, 0.05)
	_draw_bread(Vector2(s.x * 0.75, shelf_y - 10 + sin(_t * 1.2) * 2.0), 210.0, 0.0)
	# 김 (천천히 올라감)
	for k in 3:
		var phase := fmod(_t * 0.25 + k / 3.0, 1.0)
		var x := s.x * 0.75 + (k - 1) * 46.0 + sin(_t + k) * 8.0
		var y := shelf_y - 150 - phase * 160.0
		draw_circle(Vector2(x, y), 22.0 + phase * 18.0, Color(1, 1, 1, 0.35 * (1.0 - phase)))


## 나무 도마. left_top: 윗면 앞쪽 왼쪽 끝, w: 폭(손잡이 포함)
func _draw_board(lt: Vector2, w: float) -> void:
	var depth := 62.0  # 윗면이 보이는 깊이 (원근)
	var thick := 26.0  # 앞면 두께
	var handle_w := 78.0
	var body_w := w - handle_w
	var inset := 26.0  # 뒤쪽이 좁아 보이게
	var r := 10.0
	# 바닥 그림자 (뒤 벽에 번짐)
	for i in 6:
		var g := float(i) / 5.0
		draw_rect(Rect2(lt.x - 10 + g * 6, lt.y + thick - 2 + g * 3, w + 20 - g * 12, 10), Color(0.35, 0.2, 0.08, 0.05))
	var top_col := Color("#c99559")
	var front_col := Color("#9c6634")
	var edge_col := Color("#7a4a22")
	# 손잡이 (몸통 오른쪽, 조금 좁게)
	var hx := lt.x + body_w - 4.0
	var hy := lt.y - depth * 0.78
	var hpoly := PackedVector2Array([Vector2(hx, hy), Vector2(hx + handle_w - 14, hy + 3), Vector2(hx + handle_w, hy + depth * 0.4),
		Vector2(hx + handle_w - 6, lt.y - 2), Vector2(hx, lt.y - 4)])
	draw_colored_polygon(hpoly, top_col.darkened(0.04))
	draw_rect(Rect2(hx, lt.y - 4, handle_w - 6, thick - 4), front_col.darkened(0.05))
	# 손잡이 구멍 (가죽 끈)
	var hole := Vector2(hx + handle_w * 0.6, hy + depth * 0.42)
	draw_set_transform(hole, 0.0, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, 8.0, edge_col.darkened(0.35))
	draw_circle(Vector2(0, -1.5), 6.0, Color("#3a2414"))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# 윗면 (원근 사다리꼴, 모서리 둥글게)
	var top := PackedVector2Array()
	var a := Vector2(lt.x + inset, lt.y - depth)
	var b := Vector2(lt.x + body_w - inset * 0.4, lt.y - depth)
	var c := Vector2(lt.x + body_w, lt.y)
	var d := lt
	for pt in [[a, PI, PI * 1.5], [b, PI * 1.5, TAU], [c, 0.0, PI * 0.5], [d, PI * 0.5, PI]]:
		var ctr: Vector2 = pt[0] + Vector2(r if pt[1] >= PI * 0.5 and pt[1] < PI * 1.5 else -r, r if pt[1] >= PI else -r)
		for k in 5:
			var ang: float = lerpf(pt[1], pt[2], float(k) / 4.0)
			top.append(ctr + Vector2(cos(ang), sin(ang)) * r)
	draw_colored_polygon(top, top_col)
	# 윗면 빛: 앞쪽이 밝고 뒤쪽이 조금 어둡게 (띠를 겹쳐 그라데이션)
	for i in 8:
		var g := float(i) / 7.0
		var yy := lerpf(lt.y - depth + 4.0, lt.y - 6.0, g)
		var xl := lerpf(a.x, d.x, g) + 6.0
		var xr := lerpf(b.x, c.x, g) - 6.0
		draw_rect(Rect2(xl, yy, xr - xl, (depth - 10.0) / 8.0 + 1.0), Color(1.0, 0.92, 0.75, 0.05 * g) if g > 0.5 else Color(0.3, 0.15, 0.05, 0.05 * (1.0 - g)))
	# 앞면 (두께)
	var front := PackedVector2Array([Vector2(lt.x + 2, lt.y), Vector2(lt.x + body_w - 2, lt.y), Vector2(lt.x + body_w - 4, lt.y + thick),
		Vector2(lt.x + 4, lt.y + thick)])
	draw_colored_polygon(front, front_col)
	draw_rect(Rect2(lt.x + 4, lt.y + thick * 0.55, body_w - 8, thick * 0.45 - 1), Color(0.25, 0.12, 0.04, 0.18))
	draw_line(Vector2(lt.x + 4, lt.y + 1), Vector2(lt.x + body_w - 4, lt.y + 1), top_col.lightened(0.25), 2.0)  # 모서리 빛
	draw_line(Vector2(lt.x + 6, lt.y + thick), Vector2(lt.x + body_w - 6, lt.y + thick), edge_col, 2.0)
	# 나무결: 윗면은 길게 흐르는 물결, 앞면은 나이테 끝
	var rng := RandomNumberGenerator.new()
	rng.seed = 2412
	for i in 13:
		var y0 := lt.y - depth + 5.0 + float(i) * (depth - 8.0) / 12.0
		var line := PackedVector2Array()
		var ph := rng.randf() * TAU
		var amp := rng.randf_range(0.8, 2.2)
		var x0 := lt.x + inset * (1.0 - float(i) / 12.0) + 10.0
		var x1 := lt.x + body_w - 14.0
		var n := 40
		for k in n + 1:
			var x := lerpf(x0, x1, float(k) / n)
			line.append(Vector2(x, y0 + sin(x * 0.018 + ph) * amp + sin(x * 0.05 + ph * 2.0) * 0.6))
		draw_polyline(line, Color(0.45, 0.25, 0.1, rng.randf_range(0.16, 0.34)), rng.randf_range(1.0, 1.8), true)
	# 옹이 두 개
	for kn in [Vector2(lt.x + body_w * 0.22, lt.y - depth * 0.45), Vector2(lt.x + body_w * 0.71, lt.y - depth * 0.62)]:
		draw_set_transform(kn, 0.0, Vector2(1.0, 0.4))
		for ring in 3:
			draw_arc(Vector2.ZERO, 9.0 - ring * 3.0, 0, TAU, 20, Color(0.42, 0.22, 0.08, 0.35), 1.2, true)
		draw_set_transform_matrix(Transform2D.IDENTITY)
	for i in 5:
		var x := lt.x + 20.0 + rng.randf() * (body_w - 40.0)
		draw_line(Vector2(x, lt.y + 4), Vector2(x + rng.randf_range(-6, 6), lt.y + thick - 4), Color(0.35, 0.18, 0.06, 0.2), 1.0)
	# 유산지 (빵 밑에 깐 종이, 살짝 구겨진 가장자리)
	var px0 := lt.x + body_w * 0.12
	var px1 := lt.x + body_w * 0.95
	var paper := PackedVector2Array([Vector2(px0 + 10, lt.y - depth + 6), Vector2(px1 - 8, lt.y - depth + 4), Vector2(px1, lt.y - 5),
		Vector2(lerpf(px0, px1, 0.5), lt.y - 3), Vector2(px0, lt.y - 6)])
	draw_colored_polygon(paper, Color(0.98, 0.95, 0.88, 0.92))
	draw_polyline(PackedVector2Array([paper[4], paper[3], paper[2]]), Color(0.75, 0.66, 0.5, 0.5), 1.0, true)
	for i in 4:
		var fx := lerpf(px0 + 20, px1 - 30, float(i) / 3.0)
		draw_line(Vector2(fx, lt.y - depth + 8), Vector2(fx + 14, lt.y - 8), Color(0.85, 0.78, 0.65, 0.35), 1.0, true)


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


# ---------------------------------------------------------------- 같이 하기 (멀티 1단계)

func _exit_tree() -> void:
	var n := get_tree().root.get_node_or_null("Net")
	if n != null:
		n.call("forget", self)


func _build_multi() -> void:
	_multi = PanelContainer.new()
	_multi.set_anchors_preset(Control.PRESET_CENTER)
	_multi.offset_left = -300
	_multi.offset_right = 300
	_multi.offset_top = -330
	_multi.offset_bottom = 330
	_multi.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_multi.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fffaf0")
	style.border_color = Color("#c89a5a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(26)
	style.shadow_color = Color(0, 0, 0, 0.25)
	style.shadow_size = 16
	_multi.add_theme_stylebox_override("panel", style)
	add_child(_multi)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_multi.add_child(box)
	var t := _label(box, "같이 하기", 30, Color("#4a2e16"))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var note := _label(box, "방장의 가게에서 같이 일해요. 같이 하기 가게는 혼자 하기 저장과 따로, 가게마다 방장 컴퓨터에 저장돼요.", 16, Color("#6b5a4c"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(540, 0)
	_label(box, "닉네임 · 내 모습", 18, Color("#5a4a3a"))
	var nick_row := HBoxContainer.new()
	nick_row.add_theme_constant_override("separation", 10)
	box.add_child(nick_row)
	_nick_edit = _edit(nick_row, "머리 위에 보일 이름", 12)
	_nick_edit.custom_minimum_size = Vector2(330, 46)
	_nick_edit.text = _load_nick()
	var dress := _button(nick_row, "캐릭터 꾸미기", _open_avatar_editor)
	dress.custom_minimum_size = Vector2(200, 46)
	dress.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(box, "방 만들기 (어느 가게로 할지 골라요 · 친구에게 코드 알려 주기)", 18, Color("#5a4a3a"))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 150)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_slot_box = VBoxContainer.new()
	_slot_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_slot_box)
	_fill_slots()
	_label(box, "친구가 알려 준 방 코드 (6자리)", 18, Color("#5a4a3a"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_code_edit = _edit(row, "123456", 6)
	_code_edit.custom_minimum_size = Vector2(200, 50)
	var join := _button(row, "들어가기", _on_join)
	join.custom_minimum_size = Vector2(200, 50)
	_multi_status = _label(box, "", 17, Color("#a4452a"))
	_multi_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_multi_status.custom_minimum_size = Vector2(540, 0)
	var close := _button(box, "닫기", func() -> void:
		_multi.visible = false
		if _multi_busy:
			_multi_busy = false
			NetScript.get_net(get_tree()).call("leave", ""))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(200, 46)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_multi.visible = false
	var net := NetScript.get_net(get_tree())
	net.hosted.connect(_on_hosted)
	net.joined.connect(func(host_name: String) -> void:
		_multi_status.text = "%s 님의 가게에 들어가는 중…" % host_name)
	net.message.connect(_on_net_message)
	net.closed.connect(func(why: String) -> void:
		_multi_busy = false
		ShopScript.use_solo()
		_multi_status.text = why)


## 같이 하기 캐릭터 꾸미기 (방 만들기·들어가기 전에)
func _open_avatar_editor() -> void:
	if _multi_busy:
		return
	var ed: Control = preload("res://scripts/avatar_editor.gd").new()
	ed.z_index = 50
	add_child(ed)
	_multi.visible = false
	ed.closed.connect(func() -> void: _multi.visible = true)


func _edit(parent: Control, hint: String, max_len: int) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.max_length = max_len
	e.custom_minimum_size = Vector2(540, 46)
	e.add_theme_font_size_override("font_size", 22)
	e.add_theme_color_override("font_color", Color("#4a2e16"))
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#ffffff")
	st.border_color = Color("#c89a5a")
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.content_margin_left = 12
	e.add_theme_stylebox_override("normal", st)
	e.add_theme_stylebox_override("focus", st)
	parent.add_child(e)
	return e


const NICK_PATH := "user://multi.cfg"


func _load_nick() -> String:
	var cf := ConfigFile.new()
	if cf.load(NICK_PATH) == OK:
		return str(cf.get_value("multi", "nickname", ""))
	return ""


func _nick() -> String:
	var n := _nick_edit.text.strip_edges()
	if n == "":
		n = "제빵사%d" % (randi() % 90 + 10)
		_nick_edit.text = n
	var cf := ConfigFile.new()
	cf.load(NICK_PATH)  # 다른 설정(모니터 규칙)은 그대로 두고
	cf.set_value("multi", "nickname", n)
	cf.save(NICK_PATH)
	return n


## 저장된 멀티 가게마다 "이 가게로 방 만들기" + 지우기, 맨 아래 "새 가게로 방 만들기"
func _fill_slots() -> void:
	for c in _slot_box.get_children():
		c.queue_free()
	for e in ShopScript.multi_slots():
		var sv: Dictionary = e.save
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_slot_box.add_child(row)
		var info := "같이 하기 가게 %d · %d일차 · %s원" % [int(e.n), int(sv.get("day", 1)), _money(int(sv.get("money", 0)))]
		if bool(sv.get("bankrupt", false)):
			info = "같이 하기 가게 %d · 폐업한 가게" % int(e.n)
		var fr: Array = sv.get("multi_friends", [])
		if not fr.is_empty():
			info += " · 같이: " + ", ".join(PackedStringArray(fr.slice(maxi(0, fr.size() - 2))))
		var id := str(e.id)
		var b := _button(row, info, func() -> void: _on_host(id))
		b.custom_minimum_size = Vector2(430, 46)
		b.add_theme_font_size_override("font_size", 17)
		b.clip_text = true
		var del := _button(row, "정말 지울까요?" if _del_armed == id else "지우기", func() -> void:
			if _del_armed != id:
				_del_armed = id
			else:
				_del_armed = ""
				ShopScript.delete_multi_slot(id)
			_fill_slots.call_deferred())
		del.custom_minimum_size = Vector2(110, 46)
		del.add_theme_font_size_override("font_size", 16)
	var nb := _button(_slot_box, "+ 새 가게로 방 만들기", func() -> void: _on_host(ShopScript.new_multi_slot_id()))
	nb.custom_minimum_size = Vector2(548, 46)


func _on_host(slot_id: String) -> void:
	if _multi_busy:
		return
	ShopScript.use_multi_slot(slot_id)
	_multi_busy = true
	_multi_status.text = "방을 만드는 중…"
	NetScript.get_net(get_tree()).call("host_room", _nick())


func _on_join() -> void:
	if _multi_busy:
		return
	var c := _code_edit.text.strip_edges()
	if c.length() != 6 or not c.is_valid_int():
		_multi_status.text = "방 코드는 숫자 6자리예요"
		return
	_multi_busy = true
	_multi_status.text = "방을 찾는 중…"
	NetScript.get_net(get_tree()).call("join_room", c, _nick())


func _on_hosted(_code: String) -> void:
	# 방장은 고른 같이 하기 가게 저장으로 (없으면 새 가게)
	Settings.save()
	preload("res://scripts/loading_cover.gd").go(get_tree(), GAME_SCENE)


func _on_net_message(_from: int, d: Dictionary) -> void:
	if str(d.get("k", "")) != "welcome":
		return
	var net := NetScript.get_net(get_tree())
	net.set("guest_save", d.get("save", {}))
	Settings.save()
	preload("res://scripts/loading_cover.gd").go(get_tree(), GAME_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _settings != null and _settings.visible:
		Settings.save()
		_settings.visible = false
