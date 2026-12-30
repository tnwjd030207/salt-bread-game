extends CanvasLayer
## 하루 정산·발주 화면. 게임을 멈춘 채로 띄운다 (마우스로 버튼 클릭).
## 오늘 판매·손님 반응·평판·월세를 보여 주고, 판매가를 바꾸고, 재료를 주문한 뒤 "다음 날 시작".
## game_over 면 폐업 화면만 보여 준다.

const Props := preload("res://scripts/props.gd")

var shop: Node
var wasted := 0
var game_over := false

var _order: Dictionary = {}  ## 재료 id -> 주문할 봉지 수
var _qty_labels: Dictionary = {}
var _total_label: Label
var _price_label: Label
var _rent_label: Label
var _pay_button: Button
var _reset_button: Button
var _reset_armed := false


func _ready() -> void:
	layer = 10
	add_to_group("settlement")
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var theme := Theme.new()
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.get("font") != null:
		theme.default_font = hud.get("font")
	theme.default_font_size = 18

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.theme = theme
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -400
	panel.offset_right = 400
	panel.offset_top = -380
	panel.offset_bottom = 380
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#f6f1e4")
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	dim.add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	scroll.add_child(box)

	if game_over:
		_build_game_over(box)
	else:
		_build_settlement(box)


func _label(parent: Control, text: String, size: int = 18, color: Color = Color("#33302c")) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	# 세로 목록에 바로 놓인 글만 줄바꿈 (가로 줄·표 안에서는 줄바꿈하면 폭이 0 이 되어 찌그러짐)
	if parent is VBoxContainer:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _build_game_over(box: VBoxContainer) -> void:
	_label(box, "폐업했어요", 34, Color("#8a2a1e"))
	_label(box, "밀린 월세를 낼 돈도, 가져갈 기구도 남지 않아 가게 문을 닫았어요.\n%d일 동안 가게를 꾸렸어요." % int(shop.get("day")))
	_reset_button = _button(box, "처음부터 다시 시작", _on_reset)


func _build_settlement(box: VBoxContainer) -> void:
	var day := int(shop.get("day"))
	_label(box, "%d일차 정산" % day, 32, Color("#2a2420"))

	# 오늘 장사
	var sold := int(shop.get("sold_today"))
	var revenue := int(shop.get("revenue_today"))
	var lines := PackedStringArray()
	lines.append("판매 %d개 · 매출 %s원" % [sold, Props.money_text(revenue)])
	if wasted > 0:
		lines.append("팔지 못하고 버린 빵 %d개" % wasted)
	lines.append("평판 %d점" % roundi(float(shop.get("reputation"))))
	_label(box, "\n".join(lines))

	# 손님 반응 (많이 나온 순)
	var counts := {}
	for r in shop.get("reviews"):
		var said: Array = (r as Dictionary).get("lines", [(r as Dictionary).get("line", "")])
		for said_line in said:
			var line := str(said_line)
			counts[line] = int(counts.get(line, 0)) + 1
	if not bool(shop.call("owns", "monitor")):
		_label(box, "온라인 리뷰는 모니터를 사면 볼 수 있어요 (아래 기구·도구 사기)", 16, Color("#8a8070"))
	elif not counts.is_empty():
		var keys := counts.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(counts[a]) > int(counts[b]))
		var rlines := PackedStringArray(["오늘 리뷰 (모니터에서 자세히)"])
		for i in mini(keys.size(), 4):
			rlines.append("  \"%s\" × %d" % [str(keys[i]), int(counts[keys[i]])])
		_label(box, "\n".join(rlines), 17, Color("#5a4a3a"))

	box.add_child(HSeparator.new())

	# 월세
	_rent_label = _label(box, "")
	_pay_button = _button(box, "밀린 돈 내기", _on_pay)
	_refresh_rent()

	box.add_child(HSeparator.new())

	# 판매가
	var price_row := HBoxContainer.new()
	box.add_child(price_row)
	_label(price_row, "소금빵 판매가  ")
	_button(price_row, " - 100 ", func() -> void: _change_price(-100))
	_price_label = _label(price_row, "", 20, Color("#2a2420"))
	_price_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_button(price_row, " + 100 ", func() -> void: _change_price(100))
	_refresh_price()

	box.add_child(HSeparator.new())

	# 발주
	_label(box, "재료 주문 (바로 들어와요)", 20, Color("#2a2420"))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 14)
	box.add_child(grid)
	for head in ["재료", "재고", "한 봉", "", "주문", ""]:
		_label(grid, head, 15, Color("#8a8070"))
	var names := GameData.section("ingredients")
	var supplies: Dictionary = shop.call("supplies")
	for id in supplies:
		var s: Dictionary = supplies[id]
		_order[id] = 0
		_label(grid, str((names.get(id, {}) as Dictionary).get("name", id)))
		var stock_text := "%sg" % Props.num(float(shop.call("stock_g", id)))
		var expiring := float(shop.call("expiring_g", id))
		if expiring > 0.0:
			stock_text += " (오늘 지나면 %sg 버림)" % Props.num(expiring)
		_label(grid, stock_text, 16, Color("#8a2a1e") if expiring > 0.0 else Color("#33302c"))
		_label(grid, "%sg · %s원" % [Props.num(float(s.get("pack_g", 0))), Props.money_text(int(s.get("price", 0)))], 16)
		var key: String = id
		_button(grid, " - ", func() -> void: _change_order(key, -1))
		_qty_labels[id] = _label(grid, "0봉", 18)
		_button(grid, " + ", func() -> void: _change_order(key, 1))
	_total_label = _label(box, "")
	_refresh_total()

	box.add_child(HSeparator.new())
	_build_shop_extras(box)

	box.add_child(HSeparator.new())
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	box.add_child(buttons)
	var next := _button(buttons, "  주문하고 다음 날 시작  ", _on_next)
	next.add_theme_font_size_override("font_size", 22)
	_button(buttons, "주문하고 메인 화면으로", func() -> void: _on_next(true))
	_reset_button = _button(buttons, "처음부터 다시", _on_reset)


# ---------------------------------------------------------------- 동작

func _order_cost() -> int:
	var supplies: Dictionary = shop.call("supplies")
	var cost := 0
	for id in _order:
		cost += int((supplies[id] as Dictionary).get("price", 0)) * int(_order[id])
	return cost


func _change_order(id: String, delta: int) -> void:
	var supplies: Dictionary = shop.call("supplies")
	var next := maxi(int(_order[id]) + delta, 0)
	var price := int((supplies[id] as Dictionary).get("price", 0))
	if delta > 0 and _order_cost() + price > int(shop.get("money")):
		return  # 돈이 모자람
	_order[id] = next
	(_qty_labels[id] as Label).text = "%d봉" % next
	_refresh_total()


func _refresh_total() -> void:
	var cost := _order_cost()
	_total_label.text = "주문 합계 %s원 · 주문 뒤 남는 돈 %s원" % [Props.money_text(cost), Props.money_text(int(shop.get("money")) - cost)]


func _change_price(delta: int) -> void:
	shop.set("price", clampi(int(shop.get("price")) + delta, 500, 20000))
	_refresh_price()


func _refresh_price() -> void:
	var p := int(shop.get("price"))
	var base := int(shop.call("price_of", "plain_salt_bread"))
	var note := ""
	if p > base:
		note = " (기본보다 비쌈: 손님 만족 ↓)"
	elif p < base:
		note = " (기본보다 쌈: 남는 돈 ↓)"
	_price_label.text = "%s원%s" % [Props.money_text(p), note]


func _refresh_rent() -> void:
	var debt := int(shop.get("debt"))
	var days := int(shop.get("days_to_rent"))
	var rent := int(shop.call("rent_amount"))
	if debt > 0:
		var deadline := int(shop.get("notice_deadline"))
		_rent_label.text = "밀린 월세 %s원 · %d일차까지 안 내면 집주인이 기구를 가져가요" % [Props.money_text(debt), deadline]
		_rent_label.add_theme_color_override("font_color", Color("#8a2a1e"))
		_pay_button.visible = true
		_pay_button.disabled = int(shop.get("money")) <= 0
	else:
		var when := "내일 아침" if days <= 1 else "%d일 뒤" % days
		_rent_label.text = "다음 월세·관리비 %s원 · %s (그때 돈이 있으면 자동으로 냄)" % [Props.money_text(rent), when]
		_rent_label.add_theme_color_override("font_color", Color("#33302c"))
		_pay_button.visible = false


func _on_pay() -> void:
	shop.call("pay_debt")
	_refresh_rent()
	_refresh_total()


func _on_next(to_title: bool = false) -> void:
	for id in _order:
		if int(_order[id]) > 0:
			shop.call("buy", id, int(_order[id]))
	shop.call("start_next_day", to_title)


func _on_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset_button.text = "정말요? 한 번 더 누르면 저장이 지워져요"
		return
	shop.call("delete_save")
	get_tree().paused = false
	get_tree().reload_current_scene()


# ---------------------------------------------------------------- 기구·알바·광고

var _extras_box: VBoxContainer
var _extras_msg: Label


func _build_shop_extras(box: VBoxContainer) -> void:
	_extras_box = VBoxContainer.new()
	_extras_box.add_theme_constant_override("separation", 8)
	box.add_child(_extras_box)
	_refresh_extras()


func _refresh_extras() -> void:
	for c in _extras_box.get_children():
		c.queue_free()
	var money := int(shop.get("money"))
	_extras_msg = _label(_extras_box, "가진 돈 %s원 (재료 주문은 다음 날 시작할 때 빠져요)" % Props.money_text(money), 16, Color("#5a4a3a"))

	_label(_extras_box, "기구·도구 사기 (다음 날 아침부터 놓여요)", 20, Color("#2a2420"))
	for e in shop.call("equipment_list"):
		var ed: Dictionary = e
		var id := str(ed.get("id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_extras_box.add_child(row)
		var l := _label(row, "%s · %s원 · %s" % [str(ed.get("name", id)), Props.money_text(int(ed.get("price", 0))), str(ed.get("desc", ""))], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if bool(shop.call("owns", id)):
			_label(row, "있음", 16, Color("#2f8f4e"))
		else:
			var b := _button(row, " 사기 ", func() -> void:
				if bool(shop.call("buy_equipment", id)):
					_refresh_extras()
					_refresh_total())
			b.disabled = money < int(ed.get("price", 0))

	_extras_box.add_child(HSeparator.new())
	_label(_extras_box, "알바 (한 명에 한 가지 일 · 일당은 다음 날 아침에 냄)", 20, Color("#2a2420"))
	var jobs: Dictionary = shop.call("staff_jobs")
	for job in jobs:
		var j: Dictionary = jobs[job]
		var key: String = job
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_extras_box.add_child(row)
		var hired := bool(shop.call("has_staff", key))
		var l := _label(row, "%s · 일당 %s원%s" % [str(j.get("name", key)), Props.money_text(int(j.get("wage", 0))), " · 일하는 중" if hired else ""], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if key == "barista" and not bool(shop.call("owns", "coffee_machine")):
			_label(row, "커피머신 필요", 15, Color("#8a8070"))
			continue
		_button(row, " 내보내기 " if hired else " 고용하기 ", func() -> void:
			shop.call("set_hired", key, not hired)
			_refresh_extras())

	_extras_box.add_child(HSeparator.new())
	_label(_extras_box, "광고 (내일부터 효과)", 20, Color("#2a2420"))
	var specs: Dictionary = shop.call("ad_specs")
	for kind in specs:
		var s: Dictionary = specs[kind]
		var key: String = kind
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_extras_box.add_child(row)
		var until := int(shop.call("ad_until", key))
		var l := _label(row, "%s · %s원 · %d일 · 손님 +%d%%%s" % [str(s.get("name", key)), Props.money_text(int(s.get("price", 0))), int(s.get("days", 1)),
			roundi(float(s.get("boost", 0)) * 100.0), " · %d일차까지" % until if until > 0 else ""], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if bool(s.get("needs_monitor", false)) and not bool(shop.call("owns", "monitor")):
			_label(row, "모니터 필요", 15, Color("#8a8070"))
			continue
		var b := _button(row, " 광고하기 ", func() -> void:
			var why := str(shop.call("buy_ad", key, true))
			_refresh_extras()
			_refresh_total()
			if why != "":
				_extras_msg.text = why)
		b.disabled = money < int(s.get("price", 0))
