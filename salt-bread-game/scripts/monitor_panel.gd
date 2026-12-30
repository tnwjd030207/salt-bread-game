extends CanvasLayer
## 모니터 화면. 게임을 멈추고 마우스로 누른다. 탭: 예약 주문 · 광고 · 리뷰 · 인터넷(PC 버전에서)
## 닫기 버튼이나 Esc 로 닫는다.

const Props := preload("res://scripts/props.gd")

const STATUS := {
	"new": "새 주문", "accepted": "수락함 · 준비 전", "ready": "준비 완료 · 손님 기다리는 중",
	"done": "완료", "declined": "거절함", "expired": "답을 안 해서 취소됨", "failed": "준비 못 함",
}

var _shop: Node
var _tab := "reserve"
var _body: VBoxContainer
var _msg: Label


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal")
	_shop = get_tree().get_first_node_in_group("shop")
	var scene := get_tree().current_scene
	var player := scene.get_node_or_null("Player") if scene != null else null
	if player != null and player.has_method("cancel_actions"):
		player.call("cancel_actions")
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var theme := Theme.new()
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.get("font") != null:
		theme.default_font = hud.get("font")
	theme.default_font_size = 18

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.theme = theme
	add_child(dim)

	# 모니터 테두리 + 화면
	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.offset_left = -440
	frame.offset_right = 440
	frame.offset_top = -300
	frame.offset_bottom = 300
	var fs := StyleBoxFlat.new()
	fs.bg_color = Color("#1e1f22")
	fs.set_corner_radius_all(10)
	fs.set_content_margin_all(14)
	frame.add_theme_stylebox_override("panel", fs)
	dim.add_child(frame)

	var screen := PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color("#f3f5f8")
	ss.set_content_margin_all(18)
	screen.add_theme_stylebox_override("panel", ss)
	frame.add_child(screen)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	screen.add_child(outer)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	outer.add_child(tabs)
	for t in [["reserve", "예약 주문"], ["ads", "광고"], ["reviews", "리뷰"], ["internet", "인터넷"]]:
		var key: String = t[0]
		_button(tabs, "  %s  " % t[1], func() -> void: _show(key))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(spacer)
	_button(tabs, "  닫기 (Esc)  ", _close)

	_msg = _label(outer, "", 16, Color("#8a2a1e"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	_show("reserve")


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	remove_from_group("modal")
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()


func _show(tab: String) -> void:
	_tab = tab
	_msg.text = ""
	for c in _body.get_children():
		c.queue_free()
	match tab:
		"reserve": _build_reserve()
		"ads": _build_ads()
		"reviews": _build_reviews()
		"internet":
			_label(_body, "인터넷 (구글 검색·유튜브)", 22, Color("#2a2420"))
			_label(_body, "인터넷은 PC 버전에서 넣을 예정이에요. 웹 버전에서는 쓸 수 없어요.", 17, Color("#5a5f66"))


# ---------------------------------------------------------------- 예약 주문

func _build_reserve() -> void:
	_label(_body, "예약 주문 · 지금 %s" % str(_shop.call("clock_text")), 22, Color("#2a2420"))
	var list: Array = _shop.get("reservations")
	if list.is_empty():
		_label(_body, "아직 들어온 예약이 없어요. 새 예약이 오면 띵 소리와 함께 알려 줘요.", 17, Color("#5a5f66"))
		return
	var price := int(_shop.call("unit_price"))
	for r in list:
		var rd: Dictionary = r
		var id := int(rd.get("id", 0))
		var row := PanelContainer.new()
		var st := StyleBoxFlat.new()
		st.bg_color = Color("#ffffff")
		st.set_corner_radius_all(6)
		st.set_content_margin_all(12)
		row.add_theme_stylebox_override("panel", st)
		_body.add_child(row)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		row.add_child(h)
		var status := str(rd.get("status", ""))
		var text := "소금빵 %d개 · %s원 · %s 픽업\n%s" % [int(rd.get("count", 0)), Props.money_text(int(rd.get("count", 0)) * price),
			str(_shop.call("time_text", float(rd.get("pickup_min", 0)))), str(STATUS.get(status, status))]
		var l := _label(h, text, 18, Color("#2a2420") if status in ["new", "accepted", "ready"] else Color("#8a9099"))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		match status:
			"new":
				_button(h, " 수락 ", func() -> void:
					_shop.call("answer_reservation", id, true)
					_show("reserve"))
				_button(h, " 거절 ", func() -> void:
					_shop.call("answer_reservation", id, false)
					_show("reserve"))
			"accepted":
				_button(h, " 준비하기 (진열대 빵 담기) ", func() -> void:
					var why := str(_shop.call("prepare_reservation", id))
					_show("reserve")
					_msg.text = why)


# ---------------------------------------------------------------- 광고

func _build_ads() -> void:
	_label(_body, "광고 · 가진 돈 %s원" % Props.money_text(int(_shop.get("money"))), 22, Color("#2a2420"))
	_label(_body, "광고하는 동안 손님이 더 자주, 더 많이 와요. 같은 광고를 또 하면 기간이 늘어나요.", 16, Color("#5a5f66"))
	var specs: Dictionary = _shop.call("ad_specs")
	for kind in specs:
		var s: Dictionary = specs[kind]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		_body.add_child(h)
		var until := int(_shop.call("ad_until", kind))
		var now := " · 지금 %d일차까지 하는 중" % until if until > 0 else ""
		var l := _label(h, "%s · %s원 · %d일 · 손님 +%d%%%s" % [str(s.get("name", kind)), Props.money_text(int(s.get("price", 0))),
			int(s.get("days", 1)), roundi(float(s.get("boost", 0)) * 100.0), now], 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var key: String = kind
		_button(h, " 광고하기 ", func() -> void:
			var why := str(_shop.call("buy_ad", key))
			_show("ads")
			_msg.text = why if why != "" else "광고를 시작했어요")


# ---------------------------------------------------------------- 리뷰

func _build_reviews() -> void:
	var log: Array = _shop.get("review_log")
	var total := 0.0
	for r in log:
		total += float((r as Dictionary).get("stars", 3))
	var avg := total / maxf(float(log.size()), 1.0)
	_label(_body, "온라인 리뷰 · 평균 %s %.1f점 (%d개)" % [_stars(roundi(avg)), avg, log.size()] if not log.is_empty() else "온라인 리뷰", 22, Color("#2a2420"))
	if log.is_empty():
		_label(_body, "아직 리뷰가 없어요.", 17, Color("#5a5f66"))
	for r in log:
		var rd: Dictionary = r
		_label(_body, "%s  %d일차\n%s" % [_stars(int(rd.get("stars", 3))), int(rd.get("day", 1)), str(rd.get("text", ""))], 17)


func _stars(n: int) -> String:
	return "★".repeat(clampi(n, 0, 5)) + "☆".repeat(5 - clampi(n, 0, 5))


# ---------------------------------------------------------------- 도우미

func _label(parent: Control, text: String, size: int = 18, color: Color = Color("#33302c")) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if parent is VBoxContainer or l.size_flags_horizontal == Control.SIZE_EXPAND_FILL:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
