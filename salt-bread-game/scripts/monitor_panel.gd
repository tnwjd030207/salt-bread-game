extends CanvasLayer
## 모니터 화면. 게임을 멈추고 마우스로 누른다.
##   mode "monitor" (산 모니터): 예약 주문 · 광고 · 알바 · 리뷰 · 인터넷(PC 버전에서)
##   mode "pos" (계산대 컴퓨터, 처음부터 있음): 재료·봉투 발주 (언제든, 바로 들어옴)
## 닫기 버튼이나 Esc 로 닫는다.

const Props := preload("res://scripts/props.gd")
const UI := preload("res://scripts/ui_style.gd")


## "monitor" 또는 "pos"
var mode := "monitor"
var _shop: Node
var _tab := "reserve"
var _body: VBoxContainer
var _msg: Label
var _tab_buttons: Dictionary = {}
var _footer: VBoxContainer  ## 스크롤 밖 아래에 늘 보이는 줄 (발주 합계)
var _cart: Dictionary = {}  ## 발주 장바구니: 재료 id(또는 "bags") -> 봉 수
var _guest := false  ## 멀티로 들어온 사람: 바꾸는 일은 방장에게 보내서 (모니터는 방장 승인)
var _perm_row: HBoxContainer
const NetScript := preload("res://scripts/net.gd")


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal")
	add_to_group("monitor_panel")
	_shop = get_tree().get_first_node_in_group("shop")
	_guest = _shop != null and bool(_shop.get("net_guest"))
	var scene := get_tree().current_scene
	var player := scene.get_node_or_null("Player") if scene != null else null
	if player != null and player.has_method("cancel_actions"):
		player.call("cancel_actions")
	# 멀티 중엔 게임을 멈추지 않음 (다른 사람은 계속 일함)
	if not NetScript.active(get_tree()):
		get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var hud := get_tree().get_first_node_in_group("hud")
	var theme := UI.theme(hud.get("font") if hud != null else null)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.theme = theme
	add_child(dim)

	# 모니터 테두리 + 화면
	# 모니터 테두리(짙은 베젤) 안에 크림색 화면. 창이 작으면 줄어든다 (잘리지 않게)
	var frame := PanelContainer.new()
	var fs := StyleBoxFlat.new()
	fs.bg_color = Color("#2b2420")
	fs.set_corner_radius_all(16)
	fs.set_content_margin_all(12)
	fs.shadow_color = Color(0, 0, 0, 0.4)
	fs.shadow_size = 20
	frame.add_theme_stylebox_override("panel", fs)
	dim.add_child(frame)
	UI.keep_fit(frame, Vector2(960, 660))

	var screen := PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = UI.BG
	ss.set_corner_radius_all(8)
	ss.set_content_margin_all(18)
	screen.add_theme_stylebox_override("panel", ss)
	frame.add_child(screen)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	screen.add_child(outer)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	outer.add_child(tabs)
	var new_n := int(_shop.call("new_recipe_count")) if _shop != null else 0
	var tab_list := [["order", "재료·봉투 발주"], ["price", "판매가"], ["recipe", "레시피" + ("  NEW" if new_n > 0 else "")]] if mode == "pos" else [["reserve", "예약 주문"], ["ads", "광고"], ["staff", "알바"], ["reviews", "리뷰"], ["internet", "인터넷"]]
	for t in tab_list:
		var key: String = t[0]
		_tab_buttons[key] = _button(tabs, "  %s  " % t[1], func() -> void: _show(key))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(spacer)
	UI.ghost_button(_button(tabs, "  닫기  ", _close))
	outer.add_child(HSeparator.new())

	_msg = _label(outer, "", 16, UI.WARN)
	if mode == "monitor" and NetScript.active(get_tree()):
		_perm_row = HBoxContainer.new()
		_perm_row.add_theme_constant_override("separation", 8)
		outer.add_child(_perm_row)
		_build_perm()

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 14)
	scroll.add_child(pad)
	pad.add_child(_body)
	_footer = VBoxContainer.new()
	outer.add_child(_footer)
	_show(str(tab_list[0][0]))


func _input(event: InputEvent) -> void:
	# Esc 는 일시정지(설정) 창 전용: 이 창은 마우스로 닫기 버튼을 눌러서만 닫음
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()


func _close() -> void:
	remove_from_group("modal")
	if get_tree().get_first_node_in_group("modal") == null:
		get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	queue_free()


func _show(tab: String) -> void:
	_tab = tab
	for k in _tab_buttons:
		UI.tab_button(_tab_buttons[k], k == tab)
	get_tree().call_group("tutorial", "on_event", "monitor_" + tab)
	_msg.text = ""
	_msg.add_theme_color_override("font_color", UI.WARN)
	for c in _body.get_children():
		c.queue_free()
	for c in _footer.get_children():
		c.queue_free()
	match tab:
		"reserve": _build_reserve()
		"ads": _build_ads()
		"reviews": _build_reviews()
		"order": _build_order()
		"price": _build_price()
		"recipe": _build_recipes()
		"staff": _build_staff()
		"internet":
			_label(_body, "인터넷 (구글 검색·유튜브)", 22, UI.TEXT)
			_label(_body, "인터넷은 PC 버전에서 넣을 예정이에요. 웹 버전에서는 쓸 수 없어요.", 17, UI.MUTED)


# ---------------------------------------------------------------- 예약 주문

func _build_reserve() -> void:
	var day := int(_shop.get("day"))
	if not bool(_shop.call("res_open")):
		_label(_body, "예약 주문 · %d일차부터 열려요" % int(_shop.call("res_open_day")), 22, UI.TEXT)
		_label(_body, "모니터를 산 지 %d일 뒤부터 예약 문의가 들어와요. 그날 예약 받는 법을 알려 드릴게요. 광고·알바·리뷰 탭은 지금 바로 쓸 수 있어요." % int(GameData.section("reservations").get("open_after_days", 3)), 17, UI.MUTED)
		return
	_label(_body, "예약 주문 · 지금 %s · 예약 선반 %d칸" % [str(_shop.call("clock_text")), int(_shop.call("reserve_slots"))], 22, UI.TEXT)
	_label(_body, "예약은 모두 내일 찾으러 와요. 수락하면 내일 아침 예약 선반에 이름표 붙은 상자가 놓여요. 벽 레시피 종이에서 예약을 골라 만들고 (맞춤·단체만 맛 조절), 상자에 담아 두었다가 손님에게 상자를 건네요. 거절해도 벌점은 없어요.", 15, UI.MUTED)
	var list: Array = _shop.get("reservations")
	var sections := [
		["새 예약 문의 (내일)", func(r: Dictionary) -> bool: return str(r.get("status", "")) == "new"],
		["오늘 찾으러 와요", func(r: Dictionary) -> bool: return int(r.get("day", 0)) == day and str(r.get("status", "")) != "new"],
		["내일 예약", func(r: Dictionary) -> bool: return int(r.get("day", 0)) == day + 1 and str(r.get("status", "")) == "accepted"],
	]
	var any := false
	for sec in sections:
		var rows: Array = list.filter(func(r: Variant) -> bool: return (sec[1] as Callable).call(r))
		if rows.is_empty():
			continue
		any = true
		_label(_body, str(sec[0]), 18, Color("#6a4a2a"))
		for r in rows:
			_reserve_row(r as Dictionary)
	if not any:
		_label(_body, "아직 들어온 예약이 없어요. 새 문의가 오면 띵 소리와 함께 알려 줘요.", 17, UI.MUTED)


const RES_STATUS := {
	"accepted": "수락함 · 상자에 담는 중", "ready": "상자 다 참 · 손님 기다리는 중",
	"done": "건넴", "declined": "거절함", "expired": "하루 동안 답이 없어 거절됨", "failed": "준비 못 함",
}


func _reserve_row(rd: Dictionary) -> void:
	var id := int(rd.get("id", 0))
	var row := PanelContainer.new()
	var st := StyleBoxFlat.new()
	var kind := str(rd.get("kind", "normal"))
	st.bg_color = Color("#fdf0d8") if kind == "group" else (Color("#f6f0e6") if kind == "custom" else UI.CARD)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(10)
	row.add_theme_stylebox_override("panel", st)
	_body.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	row.add_child(h)
	var status := str(rd.get("status", ""))
	var recipe_name := str(GameData.recipe(str(rd.get("recipe", ""))).get("name", ""))
	var have := (rd.get("breads", []) as Array).size()
	var line2 := "%s %d개 · 맛: %s · %s에 찾으러 옴 · %s원" % [recipe_name, int(rd.get("count", 0)), str(_shop.call("res_request_text", rd)),
		str(_shop.call("time_text", float(rd.get("pickup_min", 0)))), Props.money_text(int(_shop.call("reservation_total", rd)))]
	var line3 := ""
	if status == "new":
		line3 = "수락·거절을 골라야 다음 문의가 와요 (오늘 안에 답이 없으면 거절)"
		if kind == "custom":
			line3 += " · 맛을 맞추면 팁 + 단골"
		elif kind == "group":
			line3 += " · 큰 주문, 평판이 크게 올라요"
	else:
		line3 = str(RES_STATUS.get(status, status))
		if status == "accepted" and int(rd.get("day", 0)) == int(_shop.get("day")):
			line3 += " (%d/%d)" % [have, int(rd.get("count", 0))]
	var text := "[%s] %s\n%s\n%s" % [str(_shop.call("res_kind_name", rd)), str(rd.get("name", "")), line2, line3]
	var l := _label(h, text, 16, UI.TEXT if status in ["new", "accepted", "ready"] else Color("#8a9099"))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if status == "new":
		_button(h, " 수락 ", func() -> void:
			_do([["answer_reservation", [id, true]]], "예약 수락: %s" % str(rd.get("name", "")), func(r: Array) -> void:
				var why := str(r[0])
				_show("reserve")
				_msg.text = why if why != "" else "수락했어요. 내일 아침 예약 선반에 상자가 놓여요"))
		_button(h, " 거절 ", func() -> void:
			_do([["answer_reservation", [id, false]]], "예약 거절: %s" % str(rd.get("name", "")), func(_r: Array) -> void: _show("reserve")))



# ---------------------------------------------------------------- 광고

func _build_ads() -> void:
	_label(_body, "광고 · 가진 돈 %s원" % Props.money_text(int(_shop.get("money"))), 22, UI.TEXT)
	_label(_body, "광고하는 동안 손님이 더 자주, 더 많이 와요. 같은 광고를 또 하면 기간이 늘어나요.", 16, UI.MUTED)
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
		if not bool(_shop.call("unlocked", s)):
			_label(h, "%d일차부터" % int(s.get("unlock_day", 1)), 16, UI.MUTED)
			continue
		var key: String = kind
		_button(h, " 광고하기 ", func() -> void:
			_do([["buy_ad", [key]]], "광고: %s (%s원)" % [str(s.get("name", key)), Props.money_text(int(s.get("price", 0)))], func(r: Array) -> void:
				var why := str(r[0])
				_show("ads")
				_msg.text = why if why != "" else "광고를 시작했어요"))


# ---------------------------------------------------------------- 리뷰

func _build_reviews() -> void:
	var log: Array = _shop.get("review_log")
	var total := 0.0
	for r in log:
		total += float((r as Dictionary).get("stars", 3))
	var avg := total / maxf(float(log.size()), 1.0)
	_label(_body, "온라인 리뷰 · 평균 %s %.1f / 5.0 (%d개) · 가게 %s" % [_stars(roundi(avg)), avg, log.size(), str(_shop.call("rating_text"))] if not log.is_empty() else "온라인 리뷰 · 가게 %s" % str(_shop.call("rating_text")), 22, UI.TEXT)
	_label(_body, "가게 평판과 리뷰는 둘 다 5.0 만점이에요. 평판은 손님 반응이 쌓여 조금씩 움직여요.", 15, UI.MUTED)
	if log.is_empty():
		_label(_body, "아직 리뷰가 없어요.", 17, UI.MUTED)
	for r in log:
		var rd: Dictionary = r
		_label(_body, "%s %d.0  %d일차\n%s" % [_stars(int(rd.get("stars", 3))), clampi(int(rd.get("stars", 3)), 0, 5), int(rd.get("day", 1)), str(rd.get("text", ""))], 17)


func _stars(n: int) -> String:
	return "★".repeat(clampi(n, 0, 5)) + "☆".repeat(5 - clampi(n, 0, 5))


# ---------------------------------------------------------------- 도우미

func _label(parent: Control, text: String, size: int = 18, color: Color = UI.TEXT) -> Label:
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


# ---------------------------------------------------------------- 발주 (계산대 컴퓨터)

func _build_price() -> void:
	_label(_body, "빵 종류별 판매가", 22, UI.TEXT)
	_label(_body, "종류마다 따로 정해요. 언제든 바꿀 수 있고, 진열대 가격표도 바로 바뀌어요.", 16, UI.MUTED)
	for k0 in (_shop.call("sale_kinds") as Array):
		var kind := str(k0)
		var p := int(_shop.call("price_for", kind))
		var base := int(_shop.call("price_of", kind))
		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(1, 1, 1, 0.55)
		cs.set_corner_radius_all(8)
		cs.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", cs)
		_body.add_child(card)
		var v := VBoxContainer.new()
		card.add_child(v)
		var name := str(GameData.recipe(kind).get("name", kind))
		_label(v, "%s · 지금 %s원 (기본 %s원)" % [name, Props.money_text(p), Props.money_text(base)], 20, UI.TEXT)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		v.add_child(row)
		for d in [-500, -100, 100, 500]:
			var step: int = d
			_button(row, " %s%d " % ["+" if step > 0 else "", step], func() -> void:
				_do([["set_price_for", [kind, int(_shop.call("price_for", kind)) + step]]], "", func(_r: Array) -> void: _show("price")))
		_button(row, " 기본값 ", func() -> void:
			_do([["set_price_for", [kind, base]]], "", func(_r: Array) -> void: _show("price")))
		var r := float(p) / maxf(float(base), 1.0)
		var note := "기본 가격이에요"
		if r > 1.2:
			note = "많이 비싸요: 손님이 덜 오고, 그냥 나가거나 비싸다고 해요"
		elif r > 1.0:
			note = "조금 비싸요: 손님이 조금 덜 오고 만족이 줄어요"
		elif r <= 0.85:
			note = "싸요: 손님이 더 오고 칭찬해요 · 남는 돈은 줄어요"
		elif r < 1.0:
			note = "조금 싸요"
		_label(v, note, 16, UI.WARN if r > 1.0 else UI.MUTED)


func _build_order() -> void:
	var money := int(_shop.get("money"))
	_label(_body, "재료·봉투 발주", 24, UI.TEXT)
	_label(_body, "수량을 정하고 [주문하기]를 누르면 바로 들어와요. 재료는 유통기한이 있으니 쓸 만큼만.", 16, UI.MUTED)
	var names := GameData.section("ingredients")
	var supplies: Dictionary = _shop.call("supplies")
	var rows: Array = []  # [id, 이름, 재고 글, 재고 경고, 단위 글, 단가]
	for id in supplies:
		if not bool(_shop.call("supply_available", id)):
			continue
		var sp: Dictionary = supplies[id]
		var stock := "%sg" % Props.num(float(_shop.call("stock_g", id)))
		var expiring := float(_shop.call("expiring_g", id))
		if expiring > 0.0:
			stock += "\n(오늘 지나면 %sg 버림)" % Props.num(expiring)
		rows.append([id, str((names.get(id, {}) as Dictionary).get("name", id)), stock, expiring > 0.0, "%sg 한 봉" % Props.num(float(sp.get("pack_g", 0))), int(sp.get("price", 0))])
	var bspec: Dictionary = GameData.section("service").get("bags", {})
	var bag_rows: Array = [["bags", "종이봉투", "%d장" % int(_shop.get("bags")), int(_shop.get("bags")) < 5, "%d장 한 묶음" % int(bspec.get("pack", 0)), int(bspec.get("price", 0))]]
	for group in [["재료", rows], ["포장", bag_rows]]:
		var card := UI.card(_body, str(group[0]), 16)
		var grid := GridContainer.new()
		grid.columns = 6
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 8)
		card.add_child(grid)
		var widths := [110, 150, 130, 90, 130, 110]
		var hi := 0
		for head in ["품목", "재고", "단위", "단가", "수량", "금액"]:
			var hl := _label(grid, head, 14, UI.MUTED)
			hl.custom_minimum_size.x = widths[hi]
			hi += 1
		for r in group[1]:
			var rid := str(r[0])
			var n := int(_cart.get(rid, 0))
			_label(grid, str(r[1]), 18)
			var st := _label(grid, str(r[2]), 16, UI.WARN if bool(r[3]) else UI.TEXT)
			st.autowrap_mode = TextServer.AUTOWRAP_OFF
			_label(grid, str(r[4]), 16, UI.MUTED)
			_label(grid, "%s원" % Props.money_text(int(r[5])), 16)
			var qty := HBoxContainer.new()
			qty.add_theme_constant_override("separation", 6)
			grid.add_child(qty)
			var minus := _button(qty, " − ", func() -> void: _cart_add(rid, -1))
			minus.disabled = n <= 0
			var ql := _label(qty, "%d" % n, 18)
			ql.custom_minimum_size.x = 30
			ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_button(qty, " + ", func() -> void: _cart_add(rid, 1))
			_label(grid, ("%s원" % Props.money_text(n * int(r[5]))) if n > 0 else "-", 17, UI.TEXT if n > 0 else UI.MUTED)
	# 합계 줄: 가진 돈 - 합계 = 남는 돈
	var total := _cart_total()
	var sum := UI.card(_footer)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	sum.add_child(line)
	_label(line, "가진 돈", 16, UI.MUTED)
	UI.money(line, money, 20)
	_label(line, "−  합계", 16, UI.MUTED)
	UI.money(line, total, 22)
	_label(line, "=  남는 돈", 16, UI.MUTED)
	var left := UI.money(line, money - total, 22)
	left.add_theme_color_override("font_color", UI.MINUS if money - total < 0 else UI.PLUS)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(sp2)
	var go := _button(line, "  주문하기  ", _cart_buy)
	go.add_theme_font_size_override("font_size", 20)
	go.disabled = total <= 0 or total > money
	if total > money:
		_label(sum, "돈이 %s원 모자라요" % Props.money_text(total - money), 16, UI.MINUS)


func _cart_add(id: String, d: int) -> void:
	_cart[id] = maxi(int(_cart.get(id, 0)) + d, 0)
	_show("order")


func _cart_total() -> int:
	var supplies: Dictionary = _shop.call("supplies")
	var total := 0
	for id in _cart:
		if id == "bags":
			total += int(_cart[id]) * int((GameData.section("service").get("bags", {}) as Dictionary).get("price", 0))
		else:
			total += int(_cart[id]) * int((supplies.get(id, {}) as Dictionary).get("price", 0))
	return total


func _cart_buy() -> void:
	if _cart_total() > int(_shop.get("money")):
		_msg.text = "돈이 모자라요"
		return
	var done := PackedStringArray()
	var calls: Array = []
	for id in _cart.keys():
		var n := int(_cart[id])
		if n <= 0:
			continue
		if id == "bags":
			for k in n:
				calls.append(["buy_bags", []])
		else:
			calls.append(["buy", [id, n]])
		done.append("%s %d" % ["봉투" if id == "bags" else str((GameData.section("ingredients").get(id, {}) as Dictionary).get("name", id)), n])
	_cart.clear()
	_do(calls, "", func(_r: Array) -> void:
		_show("order")
		_msg.text = "주문했어요: " + ", ".join(done)
		_msg.add_theme_color_override("font_color", UI.PLUS))


# ---------------------------------------------------------------- 알바 (모니터)

func _build_staff() -> void:
	_label(_body, "알바 구하기 · 가진 돈 %s원 · %s" % [Props.money_text(int(_shop.get("money"))), str(_shop.call("rating_text"))], 22, UI.TEXT)
	_label(_body, "홀·주방 알바는 오늘 온 지원자 중에서 골라요 (날마다 새 지원자, 날이 지나고 평판이 오를수록 중수·고수가 자주 와요). 청소부는 숙련도만 골라요. 고용하면 다음 날 아침부터 출근하고, 일당은 일한 날 밤에 나가요. 숙련도가 높을수록 빠르고 정확하며(주방은 할 수 있는 일도 늘어요) 일당이 비싸요. 주방에서 쓴 기구·작업대·철판은 직접 청소해요.", 16, UI.MUTED)
	var jobs: Dictionary = _shop.call("staff_jobs")
	var skills: Dictionary = _shop.call("skill_specs")
	for job in jobs:
		var j: Dictionary = jobs[job]
		var key: String = job
		if bool(_shop.call("is_candidate_job", key)):
			_candidate_rows(key, j)
			continue
		var hired := bool(_shop.call("has_staff", key))
		var fresh := (_shop.get("new_hires") as Array).has(key)
		var cur := str(_shop.call("staff_skill", key))
		var pend := str((_shop.get("pending_skills") as Dictionary).get(key, ""))
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_body.add_child(row)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		row.add_child(h)
		var state := ""
		if hired:
			state = " · %s · 일당 %s원 · %s" % [str((skills.get(cur, {}) as Dictionary).get("name", cur)), Props.money_text(int(_shop.call("wage_of", key, cur))), "내일부터 출근" if fresh else "일하는 중"]
			if pend != "":
				state += " → 내일부터 %s 바뀜" % _ro(str((skills.get(pend, {}) as Dictionary).get("name", pend)))
		var l := _label(h, str(j.get("name", key)) + " 알바" + state, 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if str(j.get("desc", "")) != "":
			_label(row, str(j.get("desc", "")), 15, UI.MUTED)
		if not bool(_shop.call("unlocked", j)):
			_label(h, "%d일차부터" % int(j.get("unlock_day", 1)), 16, UI.MUTED)
			continue
		if hired:
			_button(h, " 내보내기 ", func() -> void:
				_do([["set_hired", [key, false]]], "알바 내보내기: %s" % str(j.get("name", key)), func(_r: Array) -> void:
					_show("staff")
					_msg.text = "내보냈어요"))
		# 숙련도별 지원자
		var opts := HBoxContainer.new()
		opts.add_theme_constant_override("separation", 8)
		row.add_child(opts)
		for s in skills:
			var sk: String = s
			var spec: Dictionary = skills[s]
			var nm := str(spec.get("name", sk))
			var wage := int(_shop.call("wage_of", key, sk))
			# 일 속도 (초보 대비 몇 배 빠른지)
			var sp := float((_shop.call("skill_spec", key, sk) as Dictionary).get("speed", 1.0))
			var sp0 := float((_shop.call("skill_spec", key, "beginner") as Dictionary).get("speed", 1.0))
			var spd := "보통 속도" if absf(sp - sp0) < 0.01 else "%.1f배 빠름" % (sp0 / maxf(sp, 0.05))
			if not bool(_shop.call("skill_available", sk)):
				_label(opts, "%s · 평판 %.1f부터" % [nm, float(spec.get("min_reputation", 0)) / 20.0], 15, Color("#9a9080"))
				continue
			if hired and pend != "" and sk == pend:
				_label(opts, "%s · %s원 · %s (내일부터)" % [nm, Props.money_text(wage), spd], 15, Color("#2f6a3e"))
				continue
			if hired and pend == "" and sk == cur:
				_label(opts, "%s · %s원 · %s (지금)" % [nm, Props.money_text(wage), spd], 15, Color("#2f6a3e"))
				continue
			var text := " %s · %s원 · %s " % [_ro(nm) + " 바꾸기" if hired else nm + " 고용", Props.money_text(wage), spd]
			if hired and pend != "" and sk == cur:
				text = " 지금 사람(%s) 그대로 두기 " % nm
			_button(opts, text, func() -> void:
				_do([["hire", [key, sk]]], "알바: %s %s (일당 %s원)" % [str(j.get("name", key)), nm, Props.money_text(wage)], func(r: Array) -> void:
					var why := str(r[0])
					_show("staff")
					if why != "":
						_msg.text = why
					elif hired and not fresh:
						_msg.text = "내일 아침부터 %s 알바로 바뀌어요" % nm
					else:
						_msg.text = "%s 알바를 고용했어요. 내일 아침부터 와요" % nm))


## 홀·주방: 지금 일하는 사람 + 오늘의 지원자 카드 (이름·숙련도·특징·일당)
func _candidate_rows(key: String, j: Dictionary) -> void:
	var skills: Dictionary = _shop.call("skill_specs")
	var hired := bool(_shop.call("has_staff", key))
	var fresh := (_shop.get("new_hires") as Array).has(key)
	var person: Dictionary = _shop.call("staff_person", key)
	var pend: Dictionary = (_shop.get("pending_people") as Dictionary).get(key, {})
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_body.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	row.add_child(h)
	var state := " · 아직 없음"
	if hired:
		state = " · %s 님 (%s) · 일당 %s원 · %s" % [str(person.get("name", "")), str(_shop.call("person_text", key, person)), Props.money_text(int(_shop.call("wage_of", key))), "내일부터 출근" if fresh else "일하는 중"]
		if not pend.is_empty():
			state += " → 내일부터 %s 님" % str(pend.get("name", ""))
	var l := _label(h, str(j.get("name", key)) + " 알바" + state, 18)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not bool(_shop.call("unlocked", j)):
		_label(h, "%d일차부터" % int(j.get("unlock_day", 1)), 16, UI.MUTED)
		if str(j.get("desc", "")) != "":
			_label(row, str(j.get("desc", "")), 15, UI.MUTED)
		return
	if hired and not pend.is_empty():
		_button(h, " 지금 사람 그대로 두기 ", func() -> void:
			_do([["keep_person", [key]]], "", func(_r: Array) -> void:
				_show("staff")
				_msg.text = "%s 님이 계속 일해요" % str(person.get("name", ""))))
	if hired:
		_button(h, " 내보내기 ", func() -> void:
			_do([["set_hired", [key, false]]], "알바 내보내기: %s %s" % [str(j.get("name", key)), str(person.get("name", ""))], func(_r: Array) -> void:
				_show("staff")
				_msg.text = "내보냈어요"))
	if str(j.get("desc", "")) != "":
		_label(row, str(j.get("desc", "")), 15, UI.MUTED)
	var list: Array = (_shop.get("candidates") as Dictionary).get(key, [])
	if list.is_empty():
		_label(row, "오늘은 지원자가 더 없어요. 내일 새 지원자가 와요", 15, UI.MUTED)
		return
	_label(row, "오늘의 지원자 (내일이면 바뀌어요)", 15, UI.MUTED)
	var cards := HFlowContainer.new()
	cards.add_theme_constant_override("h_separation", 8)
	cards.add_theme_constant_override("v_separation", 8)
	row.add_child(cards)
	var base_speed := float((_shop.call("skill_spec", key, "beginner") as Dictionary).get("speed", 1.0))
	for i in list.size():
		var idx: int = i
		var p: Dictionary = list[i]
		var sk := str(p.get("skill", "beginner"))
		var tr: Dictionary = _shop.call("trait_spec", key, str(p.get("trait", "")))
		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color("#fdf0d8") if sk == "expert" else (Color("#f6f0e6") if sk == "intermediate" else Color(1, 1, 1, 0.55))
		cs.border_color = Color("#c9a27a")
		cs.set_border_width_all(1 if sk == "beginner" else 2)
		cs.set_corner_radius_all(8)
		cs.set_content_margin_all(10)
		card.add_theme_stylebox_override("panel", cs)
		card.custom_minimum_size = Vector2(250, 0)
		cards.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 3)
		card.add_child(v)
		var sk_name := str((skills.get(sk, {}) as Dictionary).get("name", sk))
		_label(v, "%s · %s" % [str(p.get("name", "")), sk_name], 19, UI.TEXT)
		if not tr.is_empty():
			_label(v, "%s: %s" % [str(tr.get("name", "")), str(tr.get("desc", ""))], 15, Color("#7a4a22"))
		var sp := float((_shop.call("skill_spec", key, sk) as Dictionary).get("speed", 1.0)) * float(tr.get("speed_mult", 1.0))
		var spd := "보통 속도" if absf(sp - base_speed) < 0.01 else ("%.1f배 빠름" % (base_speed / maxf(sp, 0.05)) if sp < base_speed else "%.1f배 느림" % (sp / maxf(base_speed, 0.05)))
		var tasks := ""
		if key == "kitchen":
			var names := {"measure": "계량", "knead": "반죽", "divide": "분할", "display": "진열"}
			var tl: PackedStringArray = []
			for t in ((j.get("tasks", {}) as Dictionary).get(sk, []) as Array):
				tl.append(str(names.get(str(t), str(t))))
			tasks = " · " + "·".join(tl)
		_label(v, "일당 %s원 · %s%s" % [Props.money_text(int(p.get("wage", 0))), spd, tasks], 15, UI.MUTED)
		var nm := str(p.get("name", ""))
		var btn := _button(v, " %s 님 고용 " % nm if not hired or fresh else " %s 님으로 바꾸기 " % nm, func() -> void:
			_do([["hire_candidate", [key, idx]]], "알바 %s: %s %s (일당 %s원)" % [str(j.get("name", key)), nm, sk_name, Props.money_text(int(p.get("wage", 0)))], func(r: Array) -> void:
				var why := str(r[0])
				_show("staff")
				if why != "":
					_msg.text = why
				elif hired and not fresh:
					_msg.text = "내일 아침부터 %s 님이 일해요" % nm
				else:
					_msg.text = "%s 님을 고용했어요. 내일 아침부터 와요" % nm))
		btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


## "초보로" / "중급으로" (받침 있으면 으로, ㄹ받침·받침 없으면 로)
func _ro(word: String) -> String:
	if word.is_empty():
		return word
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return word + "로"
	var jong := (c - 0xAC00) % 28
	return word + ("로" if jong == 0 or jong == 8 else "으로")


# ---------------------------------------------------------------- 레시피 (계산대 컴퓨터)

func _build_recipes() -> void:
	_label(_body, "레시피 · 가진 돈 %s원" % Props.money_text(int(_shop.get("money"))), 22, UI.TEXT)
	_label(_body, "새 레시피는 날이 지나면 나와요. 사면 벽 레시피 종이를 크게 볼 때 위쪽 탭에서 고를 수 있어요. 배합은 레시피에 적힌 기본 배합 그대로예요.", 16, UI.MUTED)
	for id in GameData.recipe_ids():
		var rid: String = id
		var r := GameData.recipe(rid)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		_body.add_child(h)
		var released := bool(_shop.call("recipe_released", rid))
		var owned := bool(_shop.call("owns_recipe", rid))
		if not released:
			var l0 := _label(h, "?  ·  %d일차에 나와요" % int(r.get("unlock_day", 1)), 18, UI.MUTED)
			l0.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			continue
		var name_text := str(r.get("name", rid))
		var desc := " · 한 개 %s원" % Props.money_text(int(_shop.call("bread_price", {"cheese_g": 1.0} if r.has("cheese_per_piece") else {})))
		var l := _label(h, name_text + desc, 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if owned:
			_label(h, "가진 레시피", 16, Color("#2f6a3e"))
			continue
		var tag := _label(h, "NEW", 15, Color("#ffffff"))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#c0392b")
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		tag.add_theme_stylebox_override("normal", sb)
		var price := int(_shop.call("recipe_price", rid))
		var b := _button(h, " 사기 · %s원 " % Props.money_text(price), func() -> void:
			_do([["buy_recipe", [rid]]], "", func(r: Array) -> void:
				var why := str(r[0])
				_show("recipe")
				_msg.text = why if why != "" else "%s 레시피를 샀어요. 벽 레시피 종이에서 골라 만들어요" % name_text))
		b.disabled = int(_shop.get("money")) < price


# ---------------------------------------------------------------- 멀티: 같이 쓰기

## 가게를 바꾸는 일 (사기·가격·알바·광고·예약). 방장·혼자면 바로, 들어온 사람이면 방장 화면에서 (모니터는 방장 승인)
## calls = [[메서드, [인자...]], ...], desc = 방장에게 보여 줄 설명 (모니터), done(결과 배열)
func _do(calls: Array, desc: String, done: Callable) -> void:
	if not _guest:
		var out: Array = []
		for c in calls:
			out.append(_shop.callv(str(c[0]), c[1]))
		done.call(out)
		return
	var sync := get_tree().current_scene.get_node_or_null("NetSync")
	if sync == null:
		return
	_msg.add_theme_color_override("font_color", UI.WARN)
	var asks := mode == "monitor" and str(NetScript.get_net(get_tree()).call("monitor_perm")) == "ask"
	_msg.text = "방장에게 보냈어요 · 방장이 허락하면 돼요" if asks else "보내는 중…"
	sync.call("request_shop", calls, desc if desc != "" else _desc_of(calls), mode, func(ok: bool, res: Array, why: String) -> void:
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if ok:
			done.call(res)
		else:
			_show(_tab)
			_msg.text = why)


func _desc_of(calls: Array) -> String:
	var parts := PackedStringArray()
	for c in calls:
		parts.append(str(c[0]))
	return ", ".join(parts)


## 방장 모니터 맨 위: 들어온 사람이 모니터를 쓸 때 어떻게 할지 고르기 (들어온 사람에겐 지금 규칙만 보임)
func _build_perm() -> void:
	for c in _perm_row.get_children():
		c.queue_free()
	var net := NetScript.get_net(get_tree())
	var cur := str(net.call("monitor_perm"))
	var names := {"ask": "방장 허락 받기", "allow": "바로 쓰기", "view": "보기만"}
	if _guest:
		_label(_perm_row, "같이 하기 · 모니터 사용: %s (방장이 정해요)" % str(names.get(cur, cur)), 15, UI.MUTED)
		return
	_label(_perm_row, "같이 하는 사람이 모니터를 쓰면:", 15, UI.MUTED)
	for k in ["ask", "allow", "view"]:
		var key: String = k
		var b := _button(_perm_row, " %s " % str(names[key]), func() -> void:
			net.call("set_monitor_perm", key)
			_build_perm())
		UI.tab_button(b, key == cur)


var _refresh_want := false
var _refresh_t := 0.0


## 다른 사람이 가게를 바꿨을 때 (멀티): 지금 탭을 새 값으로 다시 그림 (너무 자주는 안 함, 안내 글은 그대로)
func net_refresh() -> void:
	_refresh_want = true


func _process(delta: float) -> void:
	_refresh_t -= delta
	if not _refresh_want or _refresh_t > 0.0 or _body == null:
		return
	_refresh_want = false
	_refresh_t = 0.8
	var keep := _msg.text
	var col: Color = _msg.get_theme_color("font_color")
	_show(_tab)
	_msg.text = keep
	_msg.add_theme_color_override("font_color", col)
