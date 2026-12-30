extends CanvasLayer
## 모니터 화면. 게임을 멈추고 마우스로 누른다.
##   mode "monitor" (산 모니터): 예약 주문 · 광고 · 알바 · 리뷰 · 인터넷(PC 버전에서)
##   mode "pos" (계산대 컴퓨터, 처음부터 있음): 재료·봉투 발주 (언제든, 바로 들어옴)
## 닫기 버튼이나 Esc 로 닫는다.

const Props := preload("res://scripts/props.gd")


## "monitor" 또는 "pos"
var mode := "monitor"
var _shop: Node
var _tab := "reserve"
var _body: VBoxContainer
var _msg: Label


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal")
	add_to_group("monitor_panel")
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
	var new_n := int(_shop.call("new_recipe_count")) if _shop != null else 0
	var tab_list := [["order", "재료·봉투 발주"], ["price", "판매가"], ["recipe", "레시피" + ("  NEW" if new_n > 0 else "")]] if mode == "pos" else [["reserve", "예약 주문"], ["ads", "광고"], ["staff", "알바"], ["reviews", "리뷰"], ["internet", "인터넷"]]
	for t in tab_list:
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
	_show(str(tab_list[0][0]))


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
	get_tree().call_group("tutorial", "on_event", "monitor_" + tab)
	_msg.text = ""
	for c in _body.get_children():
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
			_label(_body, "인터넷 (구글 검색·유튜브)", 22, Color("#2a2420"))
			_label(_body, "인터넷은 PC 버전에서 넣을 예정이에요. 웹 버전에서는 쓸 수 없어요.", 17, Color("#5a5f66"))


# ---------------------------------------------------------------- 예약 주문

func _build_reserve() -> void:
	var day := int(_shop.get("day"))
	_label(_body, "예약 주문 · 지금 %s · 예약 선반 %d칸" % [str(_shop.call("clock_text")), int(_shop.call("reserve_slots"))], 22, Color("#2a2420"))
	_label(_body, "예약은 모두 내일 찾으러 와요. 수락하면 내일 아침 예약 선반에 이름표 붙은 상자가 놓여요. 벽 레시피 종이에서 예약을 골라 만들고 (맞춤·단체만 맛 조절), 상자에 담아 두었다가 손님에게 상자를 건네요. 거절해도 벌점은 없어요.", 15, Color("#5a5f66"))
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
		_label(_body, "아직 들어온 예약이 없어요. 새 문의가 오면 띵 소리와 함께 알려 줘요.", 17, Color("#5a5f66"))


const RES_STATUS := {
	"accepted": "수락함 · 상자에 담는 중", "ready": "상자 다 참 · 손님 기다리는 중",
	"done": "건넴", "declined": "거절함", "expired": "하루 동안 답이 없어 거절됨", "failed": "준비 못 함",
}


func _reserve_row(rd: Dictionary) -> void:
	var id := int(rd.get("id", 0))
	var row := PanelContainer.new()
	var st := StyleBoxFlat.new()
	var kind := str(rd.get("kind", "normal"))
	st.bg_color = Color("#fff8e8") if kind == "group" else (Color("#f4f8ff") if kind == "custom" else Color("#ffffff"))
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
	var l := _label(h, text, 16, Color("#2a2420") if status in ["new", "accepted", "ready"] else Color("#8a9099"))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if status == "new":
		_button(h, " 수락 ", func() -> void:
			var why := str(_shop.call("answer_reservation", id, true))
			_show("reserve")
			_msg.text = why if why != "" else "수락했어요. 내일 아침 예약 선반에 상자가 놓여요")
		_button(h, " 거절 ", func() -> void:
			_shop.call("answer_reservation", id, false)
			_show("reserve"))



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
		if not bool(_shop.call("unlocked", s)):
			_label(h, "%d일차부터" % int(s.get("unlock_day", 1)), 16, Color("#8a8070"))
			continue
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
	_label(_body, "온라인 리뷰 · 평균 %s %.1f / 5.0 (%d개) · 가게 %s" % [_stars(roundi(avg)), avg, log.size(), str(_shop.call("rating_text"))] if not log.is_empty() else "온라인 리뷰 · 가게 %s" % str(_shop.call("rating_text")), 22, Color("#2a2420"))
	_label(_body, "가게 평판과 리뷰는 둘 다 5.0 만점이에요. 평판은 손님 반응이 쌓여 조금씩 움직여요.", 15, Color("#5a5f66"))
	if log.is_empty():
		_label(_body, "아직 리뷰가 없어요.", 17, Color("#5a5f66"))
	for r in log:
		var rd: Dictionary = r
		_label(_body, "%s %d.0  %d일차\n%s" % [_stars(int(rd.get("stars", 3))), clampi(int(rd.get("stars", 3)), 0, 5), int(rd.get("day", 1)), str(rd.get("text", ""))], 17)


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


# ---------------------------------------------------------------- 발주 (계산대 컴퓨터)

func _build_price() -> void:
	var p := int(_shop.get("price"))
	var base := int(_shop.call("price_of", "plain_salt_bread"))
	_label(_body, "소금빵 판매가 · 지금 %s원 (기본 %s원)" % [Props.money_text(p), Props.money_text(base)], 22, Color("#2a2420"))
	_label(_body, "언제든 바꿀 수 있고, 진열대 가격표도 바로 바뀌어요. 치즈 소금빵은 판매가에 치즈값이 더해져요.", 16, Color("#5a5f66"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_body.add_child(row)
	for d in [-500, -100, 100, 500]:
		var step: int = d
		_button(row, " %s%d " % ["+" if step > 0 else "", step], func() -> void:
			_shop.set("price", clampi(int(_shop.get("price")) + step, 500, 20000))
			_show("price"))
	_button(row, " 기본값 ", func() -> void:
		_shop.set("price", base)
		_show("price"))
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
	_label(_body, note, 18, Color("#8a2a1e") if r > 1.0 else Color("#33302c"))


func _build_order() -> void:
	_label(_body, "재료·봉투 발주 · 가진 돈 %s원" % Props.money_text(int(_shop.get("money"))), 22, Color("#2a2420"))
	_label(_body, "주문하면 바로 들어와요. 재료는 유통기한이 있으니 쓸 만큼만.", 16, Color("#5a5f66"))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for head in ["재료", "재고", "한 봉", ""]:
		_label(grid, head, 15, Color("#8a8070"))
	var names := GameData.section("ingredients")
	var supplies: Dictionary = _shop.call("supplies")
	for id in supplies:
		if not bool(_shop.call("supply_available", id)):
			continue
		var s: Dictionary = supplies[id]
		var key: String = id
		_label(grid, str((names.get(id, {}) as Dictionary).get("name", id)), 17)
		var stock_text := "%sg" % Props.num(float(_shop.call("stock_g", id)))
		var expiring := float(_shop.call("expiring_g", id))
		if expiring > 0.0:
			stock_text += " (오늘 지나면 %sg 버림)" % Props.num(expiring)
		_label(grid, stock_text, 16, Color("#8a2a1e") if expiring > 0.0 else Color("#33302c"))
		_label(grid, "%sg · %s원" % [Props.num(float(s.get("pack_g", 0))), Props.money_text(int(s.get("price", 0)))], 16)
		var b := _button(grid, " 한 봉 주문 ", func() -> void:
			if bool(_shop.call("buy", key, 1)):
				_show("order")
				_msg.text = "주문했어요"
			else:
				_msg.text = "돈이 모자라요")
		b.disabled = int(_shop.get("money")) < int(s.get("price", 0))
	# 종이봉투
	var bspec: Dictionary = GameData.section("service").get("bags", {})
	_label(grid, "종이봉투", 17)
	_label(grid, "%d장" % int(_shop.get("bags")), 16, Color("#8a2a1e") if int(_shop.get("bags")) < 5 else Color("#33302c"))
	_label(grid, "%d장 · %s원" % [int(bspec.get("pack", 0)), Props.money_text(int(bspec.get("price", 0)))], 16)
	var bb := _button(grid, " 한 묶음 주문 ", func() -> void:
		if bool(_shop.call("buy_bags")):
			_show("order")
			_msg.text = "봉투를 주문했어요"
		else:
			_msg.text = "돈이 모자라요")
	bb.disabled = int(_shop.get("money")) < int(bspec.get("price", 0))


# ---------------------------------------------------------------- 알바 (모니터)

func _build_staff() -> void:
	_label(_body, "알바 구하기 · 가진 돈 %s원 · %s" % [Props.money_text(int(_shop.get("money"))), str(_shop.call("rating_text"))], 22, Color("#2a2420"))
	_label(_body, "한 명에 한 가지 일. 고용하면 다음 날 아침부터 출근하고, 일당은 일한 날 밤에 나가요. 숙련도가 높을수록 빠르고 정확하지만 일당이 비싸요. 중급·숙련 지원자는 평판이 오르면 와요.", 16, Color("#5a5f66"))
	var jobs: Dictionary = _shop.call("staff_jobs")
	var skills: Dictionary = _shop.call("skill_specs")
	for job in jobs:
		var j: Dictionary = jobs[job]
		var key: String = job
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
		var l := _label(h, str(j.get("name", key)) + state, 18)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if not bool(_shop.call("unlocked", j)):
			_label(h, "%d일차부터" % int(j.get("unlock_day", 1)), 16, Color("#8a8070"))
			continue
		if key == "barista" and not bool(_shop.call("owns", "coffee_machine")):
			_label(h, "커피머신 필요", 16, Color("#8a8070"))
			continue
		if hired:
			_button(h, " 내보내기 ", func() -> void:
				_shop.call("set_hired", key, false)
				_show("staff")
				_msg.text = "내보냈어요")
		# 숙련도별 지원자
		var opts := HBoxContainer.new()
		opts.add_theme_constant_override("separation", 8)
		row.add_child(opts)
		for s in skills:
			var sk: String = s
			var spec: Dictionary = skills[s]
			var nm := str(spec.get("name", sk))
			var wage := int(_shop.call("wage_of", key, sk))
			if not bool(_shop.call("skill_available", sk)):
				_label(opts, "%s · 평판 %.1f부터" % [nm, float(spec.get("min_reputation", 0)) / 20.0], 15, Color("#9a9080"))
				continue
			if hired and pend != "" and sk == pend:
				_label(opts, "%s · %s원 (내일부터)" % [nm, Props.money_text(wage)], 15, Color("#2f6a3e"))
				continue
			if hired and pend == "" and sk == cur:
				_label(opts, "%s · %s원 (지금)" % [nm, Props.money_text(wage)], 15, Color("#2f6a3e"))
				continue
			var text := " %s · %s원 " % [_ro(nm) + " 바꾸기" if hired else nm + " 고용", Props.money_text(wage)]
			if hired and pend != "" and sk == cur:
				text = " 지금 사람(%s) 그대로 두기 " % nm
			_button(opts, text, func() -> void:
				var why := str(_shop.call("hire", key, sk))
				_show("staff")
				if why != "":
					_msg.text = why
				elif hired and not fresh:
					_msg.text = "내일 아침부터 %s 알바로 바뀌어요" % nm
				else:
					_msg.text = "%s 알바를 고용했어요. 내일 아침부터 와요" % nm)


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
	_label(_body, "레시피 · 가진 돈 %s원" % Props.money_text(int(_shop.get("money"))), 22, Color("#2a2420"))
	_label(_body, "새 레시피는 날이 지나면 나와요. 사면 벽 레시피 종이를 크게 볼 때 위쪽 탭에서 고를 수 있어요. 배합은 레시피에 적힌 기본 배합 그대로예요.", 16, Color("#5a5f66"))
	for id in GameData.recipe_ids():
		var rid: String = id
		var r := GameData.recipe(rid)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		_body.add_child(h)
		var released := bool(_shop.call("recipe_released", rid))
		var owned := bool(_shop.call("owns_recipe", rid))
		if not released:
			var l0 := _label(h, "?  ·  %d일차에 나와요" % int(r.get("unlock_day", 1)), 18, Color("#8a8070"))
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
			var why := str(_shop.call("buy_recipe", rid))
			_show("recipe")
			_msg.text = why if why != "" else "%s 레시피를 샀어요. 벽 레시피 종이에서 골라 만들어요" % name_text)
		b.disabled = int(_shop.get("money")) < price
