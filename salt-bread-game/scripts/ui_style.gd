extends RefCounted
## 모든 창(모니터·정산·일시정지·설정)이 같이 쓰는 따뜻한 빵집 느낌의 화면 스타일.
## 크림색 바탕 · 갈색 글씨 · 둥근 카드 · 버튼 색을 한곳에서 정한다.
## fit(): 창 크기에 맞춰 패널 크기를 줄여 PC·웹 어디서도 잘리지 않게 한다.

const BG := Color("#fbf4e6")  ## 창 바탕 (크림)
const CARD := Color("#fffaf1")  ## 카드 바탕
const LINE := Color("#e6d6bd")  ## 테두리
const TEXT := Color("#3b2e25")  ## 본문 글씨
const MUTED := Color("#8a7764")  ## 설명 글씨
const ACCENT := Color("#a0632e")  ## 버튼·강조 (구운 빵색)
const ACCENT_DARK := Color("#7a4a22")
const PLUS := Color("#2f7a4a")  ## 이익 (초록)
const MINUS := Color("#b23a2e")  ## 손해 (빨강)
const WARN := Color("#b0562a")


static func _box(bg: Color, radius: int = 10, border: Color = Color(0, 0, 0, 0), bw: int = 0, pad: int = 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if bw > 0:
		s.border_color = border
		s.set_border_width_all(bw)
	s.content_margin_left = pad + 4
	s.content_margin_right = pad + 4
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


## 공통 테마 (글꼴·버튼·스크롤·구분선)
static func theme(font: Font) -> Theme:
	var t := Theme.new()
	if font != null:
		t.default_font = font
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	# 버튼: 갈색 바탕에 흰 글씨, 눌린 건 진하게, 못 누르는 건 흐리게
	var normal := _box(ACCENT, 8, Color(0, 0, 0, 0), 0, 6)
	var hover := _box(ACCENT.lightened(0.12), 8, Color(0, 0, 0, 0), 0, 6)
	var pressed := _box(ACCENT_DARK, 8, Color(0, 0, 0, 0), 0, 6)
	var disabled := _box(Color("#d9cbb6"), 8, Color(0, 0, 0, 0), 0, 6)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color("#fffaf1"))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("#9a8a76"))
	var sep := StyleBoxLine.new()
	sep.color = LINE
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 12)
	return t


## 탭 버튼처럼 연한 버튼 (지금 탭이면 진하게)
static func tab_button(b: Button, active: bool) -> void:
	var bg := ACCENT if active else Color("#efe2cc")
	b.add_theme_stylebox_override("normal", _box(bg, 8, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_stylebox_override("hover", _box(bg.lightened(0.08), 8, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_color_override("font_color", Color("#fffaf1") if active else TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE if active else ACCENT_DARK)


## 보조 버튼 (테두리만)
static func ghost_button(b: Button) -> void:
	b.add_theme_stylebox_override("normal", _box(CARD, 8, LINE, 2, 6))
	b.add_theme_stylebox_override("hover", _box(Color("#f4e8d4"), 8, ACCENT, 2, 6))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", ACCENT_DARK)


## 창 바탕 패널 스타일
static func window_box() -> StyleBoxFlat:
	var s := _box(BG, 14, Color("#d8c3a2"), 2, 22)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 18
	return s


## 둥근 카드 하나 (안에 VBox). title 이 있으면 위에 작은 제목
static func card(parent: Control, title: String = "", font_size: int = 17) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(CARD, 10, LINE, 1, 12))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if title != "":
		var l := Label.new()
		l.text = title
		l.add_theme_font_size_override("font_size", font_size)
		l.add_theme_color_override("font_color", MUTED)
		v.add_child(l)
	return v


## 돈 글씨: signed 면 +·- 를 붙이고 초록·빨강
static func money(parent: Control, amount: int, size: int = 20, signed: bool = false, suffix: String = "원") -> Label:
	var l := Label.new()
	var txt := _money_text(absi(amount)) + suffix
	if signed:
		txt = ("+" if amount > 0 else ("-" if amount < 0 else "±")) + txt
		l.add_theme_color_override("font_color", PLUS if amount > 0 else (MINUS if amount < 0 else MUTED))
	else:
		l.add_theme_color_override("font_color", TEXT)
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l


static func _money_text(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


## 패널을 화면 가운데에, 원하는 크기(want)보다 화면이 작으면 화면의 margin 비율 안으로 줄인다
static func fit(panel: Control, want: Vector2, margin: float = 0.04) -> void:
	var vp := panel.get_viewport_rect().size if panel.is_inside_tree() else Vector2(1600, 900)
	var w := minf(want.x, vp.x * (1.0 - margin * 2.0))
	var h := minf(want.y, vp.y * (1.0 - margin * 2.0))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -w * 0.5
	panel.offset_right = w * 0.5
	panel.offset_top = -h * 0.5
	panel.offset_bottom = h * 0.5


## 창 크기가 바뀔 때마다 fit 을 다시
static func keep_fit(panel: Control, want: Vector2, margin: float = 0.04) -> void:
	fit(panel, want, margin)
	var vp := panel.get_viewport()
	if vp != null:
		vp.size_changed.connect(func() -> void:
			if is_instance_valid(panel):
				fit(panel, want, margin))
