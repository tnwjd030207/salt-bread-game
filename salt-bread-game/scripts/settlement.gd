extends CanvasLayer
## 하루 정산·발주 화면. 게임을 멈춘 채로 띄운다 (마우스로 버튼 클릭).
## 오늘 판매·손님 반응·평판·월세를 보여 주고, 판매가를 바꾸고, 재료를 주문한 뒤 "다음 날 시작".
## game_over 면 폐업 화면만 보여 준다.

const Props := preload("res://scripts/props.gd")
const UI := preload("res://scripts/ui_style.gd")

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

	var hud := get_tree().get_first_node_in_group("hud")
	var theme := UI.theme(hud.get("font") if hud != null else null)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.theme = theme
	add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.window_box())
	dim.add_child(panel)
	UI.keep_fit(panel, Vector2(880, 800))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	# 스크롤 막대와 버튼이 붙지 않게 오른쪽 여백
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 16)
	scroll.add_child(pad)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	pad.add_child(box)

	if game_over:
		_build_game_over(box)
	else:
		_build_settlement(box)


func _label(parent: Control, text: String, size: int = 18, color: Color = UI.TEXT) -> Label:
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
	_label(box, "폐업했어요", 34, UI.WARN)
	_label(box, "밀린 월세를 낼 돈도, 가져갈 기구도 남지 않아 가게 문을 닫았어요.\n%d일 동안 가게를 꾸렸어요." % int(shop.get("day")))
	_reset_button = _button(box, "처음부터 다시 시작", _on_reset)


func _build_settlement(box: VBoxContainer) -> void:
	var day := int(shop.get("day"))
	_label(box, "%d일차 정산" % day, 32, UI.TEXT)

	# 오늘 장사: 매출 · 지출 · 순이익 (가장 크게, 이익은 초록 +, 손해는 빨강 -)
	var sold := int(shop.get("sold_today"))
	var revenue := int(shop.get("revenue_today"))
	_build_money_card(box, sold, revenue)
	var lines := PackedStringArray()
	if wasted > 0:
		lines.append("팔지 못하고 남은 빵 %d개 (내일이면 상해서 못 팔아요 · 쓰레기통에 버려요)" % wasted)
	if float(shop.get("cleaning_penalty")) > 0.0:
		lines.append(str(shop.get("cleaning_note")).replace("어제 ", ""))
	lines.append(str(shop.call("rating_text")))
	_label(box, "\n".join(lines))

	# 손님 반응 (많이 나온 순)
	var counts := {}
	for r in shop.get("reviews"):
		var said: Array = (r as Dictionary).get("lines", [(r as Dictionary).get("line", "")])
		for said_line in said:
			var line := str(said_line)
			counts[line] = int(counts.get(line, 0)) + 1
	if not bool(shop.call("owns", "monitor")):
		_label(box, "온라인 리뷰는 모니터를 사면 볼 수 있어요 (아래 기구·도구 사기)", 16, UI.MUTED)
	elif not counts.is_empty():
		var keys := counts.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(counts[a]) > int(counts[b]))
		var rlines := PackedStringArray(["오늘 리뷰 (모니터에서 자세히)"])
		for i in mini(keys.size(), 4):
			rlines.append("  \"%s\" × %d" % [str(keys[i]), int(counts[keys[i]])])
		_label(box, "\n".join(rlines), 17, UI.MUTED)

	box.add_child(HSeparator.new())

	# 월세
	_rent_label = _label(box, "")
	_pay_button = _button(box, "밀린 돈 내기", _on_pay)
	_refresh_rent()

	box.add_child(HSeparator.new())

	# 판매가
	var price_row := HBoxContainer.new()
	box.add_child(price_row)
	_label(price_row, "판매가  ")
	_price_label = _label(price_row, "", 20, UI.TEXT)
	_price_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_refresh_price()
	_label(box, "판매가는 계산대 컴퓨터(계산기)에서 언제든 바꿀 수 있어요", 16, UI.MUTED)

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
	_label(box, "재고 · " + " · ".join(stock_lines), 16, UI.MUTED)
	_label(box, "재료·봉투 주문은 계산대 컴퓨터(계산기)에서 언제든 할 수 있어요", 16, UI.MUTED)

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


## 매출 · 지출(항목별) · 순이익 카드
func _build_money_card(box: VBoxContainer, sold: int, revenue: int) -> void:
	var card := UI.card(box, "오늘 장사")
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 30)
	card.add_child(top)
	var spent: Dictionary = shop.get("spent_today")
	var wages := int(shop.call("wages_due"))
	# 월세는 한 달(7일)에 한 번이라 하루 순이익에 넣지 않고 아래 월세 줄에 따로 보여 준다
	var expense := wages
	for k in spent:
		expense += int(spent[k])
	var net := revenue - expense
	# 판 빵 개수 (크게)
	var sv := VBoxContainer.new()
	top.add_child(sv)
	_label(sv, "판 빵", 16, UI.MUTED).autowrap_mode = TextServer.AUTOWRAP_OFF
	_label(sv, "%d개" % sold, 40, UI.TEXT).autowrap_mode = TextServer.AUTOWRAP_OFF
	for col in [["매출", revenue, 1], ["지출", -expense, -1], ["순이익", net, 0]]:
		var v := VBoxContainer.new()
		top.add_child(v)
		_label(v, str(col[0]), 16, UI.MUTED)
		var big := int(col[2]) == 0
		UI.money(v, int(col[1]), 40 if big else 28, true)
	var detail := PackedStringArray()
	var sk: Dictionary = shop.get("sold_kinds")
	var parts := PackedStringArray()
	for k in sk:
		parts.append("%s %d개" % [preload("res://scripts/service.gd").short_name(str(k)), int(sk[k])])
	detail.append("판매 %d개" % sold + (" (%s)" % " · ".join(parts) if parts.size() > 0 else ""))
	var tips := int(shop.get("tips_today"))
	if tips > 0:
		detail.append("예약 팁 %s원 포함" % Props.money_text(tips))
	_label(card, " · ".join(detail), 16, UI.MUTED)
	var ex := PackedStringArray()
	for k in spent:
		if int(spent[k]) > 0:
			ex.append("%s %s원" % [k, Props.money_text(int(spent[k]))])
	if wages > 0:
		ex.append("알바 일당 %s원 (내일 아침)" % Props.money_text(wages))
	_label(card, "지출 내역 · " + (" · ".join(ex) if not ex.is_empty() else "없음"), 16, UI.MUTED)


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


func _refresh_price() -> void:
	var parts: Array = []
	for k0 in (shop.call("sale_kinds") as Array):
		var kind := str(k0)
		var p := int(shop.call("price_for", kind))
		var base := int(shop.call("price_of", kind))
		var r := float(p) / maxf(float(base), 1.0)
		var note := ""
		if r > 1.2:
			note = " (많이 비쌈)"
		elif r > 1.0:
			note = " (조금 비쌈)"
		elif r <= 0.85:
			note = " (쌈)"
		elif r < 1.0:
			note = " (조금 쌈)"
		parts.append("%s %s원%s" % [preload("res://scripts/service.gd").short_name(kind), Props.money_text(p), note])
	_price_label.text = " · ".join(parts)


func _refresh_rent() -> void:
	var debt := int(shop.get("debt"))
	var days := int(shop.get("days_to_rent"))
	var rent := int(shop.call("rent_amount"))
	if debt > 0:
		var deadline := int(shop.get("notice_deadline"))
		_rent_label.text = "밀린 월세 %s원 · %d일차까지 안 내면 집주인이 기구를 가져가요" % [Props.money_text(debt), deadline]
		_rent_label.add_theme_color_override("font_color", UI.WARN)
		_pay_button.visible = true
		_pay_button.disabled = int(shop.get("money")) <= 0
	else:
		var when := "내일 아침" if days <= 1 else "%d일 뒤" % days
		_rent_label.text = "다음 월세·관리비 %s원 · %s (그때 돈이 있으면 자동으로 냄)" % [Props.money_text(rent), when]
		_rent_label.add_theme_color_override("font_color", UI.TEXT)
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
	preload("res://scripts/loading_cover.gd").go(get_tree())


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
	_extras_msg = _label(_extras_box, "가진 돈 %s원" % Props.money_text(money), 16, UI.MUTED)

	_label(_extras_box, "기구·도구 사기 (다음 날 아침부터 놓여요)", 20, UI.TEXT)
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
			_label(row, "있음", 16, UI.PLUS)
		elif str(ed.get("requires", "")) != "" and not bool(shop.call("owns", str(ed.get("requires")))):
			_label(row, "%s 먼저" % _equip_name(str(ed.get("requires"))), 15, UI.MUTED)
		else:
			var b := _button(row, " 사기 ", func() -> void:
				if bool(shop.call("buy_equipment", id)):
					_refresh_extras()
					_refresh_total())
			b.disabled = money < int(ed.get("price", 0))

	_extras_box.add_child(HSeparator.new())
	_label(_extras_box, "알바는 모니터(계산대 위, 기구 사기에서 구매)에서 구할 수 있어요" if not bool(shop.call("owns", "monitor")) else "알바는 계산대 위 모니터의 \"알바\" 탭에서 구해요", 16, UI.MUTED)

	_extras_box.add_child(HSeparator.new())
	_label(_extras_box, "광고 (내일부터 효과)", 20, UI.TEXT)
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
			_label(row, "%d일차부터" % int(s.get("unlock_day", 1)), 15, UI.MUTED)
			continue
		if bool(s.get("needs_monitor", false)) and not bool(shop.call("owns", "monitor")):
			_label(row, "모니터 필요", 15, UI.MUTED)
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
