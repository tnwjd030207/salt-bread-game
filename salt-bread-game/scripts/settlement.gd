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
		lines.append("팔지 못하고 남은 빵 %d개 (내일이면 딱딱해져요 · 쓰레기통에 버릴 수 있어요)" % wasted)
	if float(shop.get("cleaning_penalty")) > 0.0:
		lines.append(str(shop.get("cleaning_note")).replace("어제 ", ""))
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

	# 발주는 계산대 컴퓨터에서 (언제든). 여기선 재고만 보여 준다
	var names := GameData.section("ingredients")
	var supplies: Dictionary = shop.call("supplies")
	var stock_lines := PackedStringArray()
	for id in supplies:
		if not bool(shop.call("supply_available", id)):
			continue
		var t := "%s %sg" % [str((names.get(id, {}) as Dictionary).get("name", id)), Props.num(float(shop.call("stock_g", id)))]
		if float(shop.call("expiring_g", id)) > 0.0:
			t += "(곧 버림)"
		stock_lines.append(t)
	stock_lines.append("종이봉투 %d장" % int(shop.get("bags")))
	_label(box, "재고 · " + " · ".join(stock_lines), 16, Color("#5a4a3a"))
	_label(box, "재료·봉투 주문은 계산대 컴퓨터(계산기)에서 언제든 할 수 있어요", 16, Color("#8a8070"))

	box.add_child(HSeparator.new())
	_build_shop_extras(box)

	box.add_child(HSeparator.new())
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	box.add_child(buttons)
	var next := _button(buttons, "  주문하고 다음 날 시작  ", _on_next)
	next.add_theme_font_size_override("font_size", 22)
	_button(buttons, "메인 화면으로", func() -> void: _on_next(true))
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
	if _total_label == null:
		return
	var cost := _order_cost()
	_total_label.text = "주문 합계 %s원 · 주문 뒤 남는 돈 %s원" % [Props.money_text(cost), Props.money_text(int(shop.get("money")) - cost)]


func _change_price(delta: int) -> void:
	shop.set("price", clampi(int(shop.get("price")) + delta, 500, 20000))
	_refresh_price()


func _refresh_price() -> void:
	var p := int(shop.get("price"))
	var base := int(shop.call("price_of", "plain_salt_bread"))
	var note := ""
	var r := float(p) / maxf(float(base), 1.0)
	if r > 1.2:
		note = " (많이 비쌈: 손님이 덜 오고, 그냥 나가거나 비싸다고 해요)"
	elif r > 1.0:
		note = " (조금 비쌈: 손님이 조금 덜 오고 만족 ↓)"
	elif r <= 0.85:
		note = " (쌈: 손님이 더 오고 칭찬해요 · 남는 돈 ↓)"
	elif r < 1.0:
		note = " (조금 쌈: 손님이 조금 더 와요)"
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
	_extras_msg = _label(_extras_box, "가진 돈 %s원" % Props.money_text(money), 16, Color("#5a4a3a"))

	_label(_extras_box, "기구·도구 사기 (다음 날 아침부터 놓여요)", 20, Color("#2a2420"))
	var stacks_shown: Array = []
	for e in shop.call("equipment_list"):
		var ed: Dictionary = e
		var desc := str(ed.get("desc", ""))
		# 같은 stack(철판)은 한 줄: 아직 안 산 첫 번째 것을 하나씩 판다
		var stack := str(ed.get("stack", ""))
		if stack != "":
			if stacks_shown.has(stack):
				continue
			stacks_shown.append(stack)
			var group: Array = (shop.call("equipment_list") as Array).filter(func(x: Variant) -> bool: return str((x as Dictionary).get("stack", "")) == stack)
			var bought := group.filter(func(x: Variant) -> bool: return bool(shop.call("owns", str((x as Dictionary).get("id", ""))))).size()
			for x in group:
				if not bool(shop.call("owns", str((x as Dictionary).get("id", "")))):
					ed = x
					break
			desc = "1개씩 · 지금까지 %d개 더 샀어요 (최대 %d개)" % [bought, group.size()]
		var id := str(ed.get("id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_extras_box.add_child(row)
		var l := _label(row, "%s · %s원 · %s" % [str(ed.get("name", id)), Props.money_text(int(ed.get("price", 0))), desc], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if bool(shop.call("owns", id)):
			_label(row, "있음", 16, Color("#2f8f4e"))
		elif str(ed.get("requires", "")) != "" and not bool(shop.call("owns", str(ed.get("requires")))):
			_label(row, "%s 먼저" % _equip_name(str(ed.get("requires"))), 15, Color("#8a8070"))
		else:
			var b := _button(row, " 사기 ", func() -> void:
				if bool(shop.call("buy_equipment", id)):
					_refresh_extras()
					_refresh_total())
			b.disabled = money < int(ed.get("price", 0))

	_extras_box.add_child(HSeparator.new())
	_label(_extras_box, "알바는 모니터(계산대 위, 기구 사기에서 구매)에서 구할 수 있어요" if not bool(shop.call("owns", "monitor")) else "알바는 계산대 위 모니터의 \"알바\" 탭에서 구해요", 16, Color("#8a8070"))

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
		if not bool(shop.call("unlocked", s)):
			_label(row, "%d일차부터" % int(s.get("unlock_day", 1)), 15, Color("#8a8070"))
			continue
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


func _equip_name(id: String) -> String:
	for e in shop.call("equipment_list"):
		if str((e as Dictionary).get("id", "")) == id:
			return str((e as Dictionary).get("name", id))
	return id
