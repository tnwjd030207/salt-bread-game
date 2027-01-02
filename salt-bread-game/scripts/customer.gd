extends AnimatableBody3D
## 손님. 기본 도형으로 만든 사람 모양.
## 들어옴 → 진열대 앞에서 빵 고르기 → 계산 줄 → (플레이어가 계산) → 한마디 하고 나감.
## 빵이 없으면 잠깐 기다리다 그냥 나가고, 줄에서 너무 오래 기다려도 나간다.

const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const DirtScript := preload("res://scripts/dirt.gd")

var shop: Node
var seed_value := 0

## 산 빵 정보 (dough_item.bread_info())
var breads: Array = []

var _state := "to_display"
var _path: Array[Vector3] = []
var _timer := 0.0
var _want := 1
## 치즈 소금빵을 먼저 고르는 손님 (customers.cheese_fan_chance)
var likes_cheese := false
## 좋아하는 빵 종류 (진열대에 있으면 그걸 먼저, customers.kind_fans). "" 면 없음
var fav_kind := ""
## 사고 싶은 종류별 개수 (종류 id -> 개수). 파는 종류가 늘면 자동으로 섞임
var _wish: Dictionary = {}
var _res_said := false
var _speed := 1.1
var _walk_phase := 0.0
var _rng := RandomNumberGenerator.new()

var _legs: Array[Node3D] = []
var _knees: Array[Node3D] = []
## 매장에서 먹고 가는 손님 (아니면 포장)
var eat_in := false
var _seat: Dictionary = {}
var _sitting := false
var _sit_amount := 0.0
var _plate: Node3D
var _plate_breads: Array[Node3D] = []
var _eat_total := 0.0
var _review_lines: Array = []
var _review_wait := 0.0
var _speech_queue: Array = []
var _tray: Node3D
var _height := 1.0
var _col: CollisionShape3D
var _arms: Array[Node3D] = []
var _bag: Node3D
var _speech: Label3D
## 계산할 때·받을 때 머리 위 주문 카드 (아이콘 · 포장/매장 · 산 빵 · 지금 할 일). 2D 화면을 그려 3D 에 띄움
var _order_tag: Sprite3D
var _order_vp: SubViewport
var _order_panel: PanelContainer
var _order_strip: PanelContainer
var _order_icon: OrderIcon
var _order_title: Label
var _order_detail: Label
var _order_step: Label
var _order_sig := ""
var _speech_time := 0.0
var _retry := 1.0
var _body: Node3D
var _head: Node3D
var _eyes: Array[Node3D] = []
var _mouth: MeshInstance3D
var _blink := 2.0
var _idle_t := 0.0

## 예약 손님이면 shop.reservations 의 항목 (빵은 이미 준비돼 있음)
var reservation: Dictionary = {}
## 손님 종류 (data customer_types): normal hurry regular picky, 나이대: student adult elder
var ctype := "normal"
var age := "adult"
var _type_spec: Dictionary = {}
var _drink := false
## 계산 뒤 받아야 하는 것: "bag" / "plate" / "drink"
var _need: Array = []
var _assigned: Dictionary = {}  ## 종류 -> 만들어 둔 물건 (계산대·커피머신이 만듦)
var _hand_timer := 0.0
## 표정 -1(찡그림) ~ 1(웃음)
var _mood := 0.0
var _mood_goal := 0.0
var _mouth_l: Node3D
var _mouth_r: Node3D
var _brows: Array[Node3D] = []
var _look: Dictionary = {}
var _mouth_w := 1.0
var _mouth_curve0 := 0.0  ## 입 모양 기본 곡선 (꾸미기 "웃는" 입)
var _mouth_h := 1.0  ## 입 두께 (꾸미기 "도톰한" 입)
var _mouth_in: MeshInstance3D
var _wallet: Node3D
var _wallet_t := 0.0
var _bow_t := 0.0
var _browse_t := 0.0
var _hunch := 0.0
var _carry_plate: Node3D
var _cup: Node3D
var _say_later := ""

## 멀티: 들어온 사람 화면의 손님·알바는 방장 화면을 따라 움직이기만 한다 (net_sync.gd 가 값을 넣음)
var net_puppet := false
## 가게 손님: 몸(부품 70여 개)을 한 프레임에 다 만들면 웹에서 수십 ms 멈칫하므로 몇 프레임에 나눠 만든다.
## 다 만들 때까진 안 보이고 움직이지 않는다 (밖 길에서 나타나므로 티가 안 남). 알바·같이 하는 사람·친구 화면 손님은 한 번에.
var build_spread := false
var _building := false
var net_id := 0
var net_ctype := ""
var net_age := ""
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_has := false
var _net_front := false
var _net_say := -1
var say_count := 0  ## 말할 때마다 +1 (방장이 보내서 같은 말을 한 번만 하게)


func _ready() -> void:
	_rng.seed = seed_value
	sync_to_physics = false
	set_meta("fixture_name", "손님")
	var c: Dictionary = shop.call("cfg")
	_pick_type()
	if net_puppet and net_ctype != "":
		ctype = net_ctype
		age = net_age
		_type_spec = GameData.section("customer_types").get(ctype, {})
	_speed = float(c.get("walk_speed", 1.1)) * _rng.randf_range(0.85, 1.15) * float(_type_spec.get("speed", 1.0))
	if age == "elder":
		_speed *= 0.8
	var want: Array = c.get("want_count", [1, 3])
	_want = _rng.randi_range(int(want[0]), int(want[1])) + int(_type_spec.get("want_bonus", 0))
	# 판매가: 많이 비싸면 하나 덜, 싸면 가끔 하나 더
	var pr: Dictionary = c.get("pricing", {})
	var ratio := float(shop.call("price_ratio"))
	if ratio >= float(pr.get("fewer_from", 1.3)):
		_want = maxi(_want - 1, 1)
	elif ratio <= float(pr.get("cheap_from", 0.85)) and _rng.randf() < float(pr.get("extra_chance", 0.4)):
		_want += 1
	# 좋아하는 종류: 가게에서 파는 종류 중에서 (kind_fans 확률, 순서는 섞어서)
	var fans: Dictionary = shop.call("cfg").get("kind_fans", {"cheese_salt_bread": shop.call("cfg").get("cheese_fan_chance", 0.4)})
	var fk: Array = fans.keys()
	for i in range(fk.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t: Variant = fk[i]
		fk[i] = fk[j]
		fk[j] = t
	for k in fk:
		if (shop.call("sale_kinds") as Array).has(str(k)) and _rng.randf() < float(fans[k]):
			fav_kind = str(k)
			break
	likes_cheese = fav_kind == "cheese_salt_bread"
	_wish = _make_wish()
	eat_in = _rng.randf() < float(c.get("eat_in_chance", 0.4))
	_drink = bool(shop.call("owns", "coffee_machine")) and _rng.randf() < float(GameData.section("coffee").get("drink_chance", 0.4))
	if not reservation.is_empty():
		eat_in = false
		_drink = false
		ctype = "normal"
	set_meta("logic", self)
	if build_spread:
		_building = true
		visible = false
		global_position = _v(c, "spawn")
		await _build_body(c)
		if not is_inside_tree():
			return
		_building = false
		visible = true
	else:
		_build_body(c)

	var shape := CapsuleShape3D.new()
	shape.radius = 0.24
	shape.height = 1.7
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.85
	add_child(col)
	_col = col

	global_position = _v(c, "spawn")
	var spread := float(c.get("display_spread", 0.5))
	var spot := _v(c, "display_spot") + Vector3(_rng.randf_range(-spread, spread), 0, _rng.randf_range(0.0, 0.25))
	_path = [_v(c, "entrance"), spot]
	if not reservation.is_empty():
		# 예약 손님: 진열대를 안 들르고 바로 계산 줄로
		_path = [_v(c, "entrance")]
		_state = "to_queue_reserved"
	var greet: Array = _type_spec.get("greet", [])
	if not greet.is_empty() and reservation.is_empty():
		_say_later = str(shop.call("pick_from", greet))


func _v(c: Dictionary, key: String) -> Vector3:
	return GameData.vec3(c.get(key), Vector3.ZERO)


# ---------------------------------------------------------------- 계산대에서 부르는 것

func is_ready_to_pay() -> bool:
	return _state == "queue" and _path.is_empty() and int(shop.call("queue_index", self)) == 0


func bread_count() -> int:
	return breads.size()


## 계산 화면 줄: [[종류 이름, 개수, 단가], ...] (종류별로 묶음)
func receipt_lines() -> Array:
	var order: Array = []
	var rows := {}
	for b in breads:
		var info: Dictionary = b if b is Dictionary else {}
		var k := str(preload("res://scripts/service.gd").kind_of(info))
		if not rows.has(k):
			order.append(k)
			rows[k] = [preload("res://scripts/service.gd").short_name(k), 0, int(shop.call("bread_price", info))]
		rows[k][1] = int(rows[k][1]) + 1
	var out: Array = []
	for k in order:
		out.append(rows[k])
	if _drink:
		out.append(["아메리카노", 1, int(shop.call("drink_price"))])
	return out


func total_price() -> int:
	if not reservation.is_empty():
		return int(shop.call("reservation_total", reservation))
	var sum := 0
	for b in breads:
		sum += int(shop.call("bread_price", b if b is Dictionary else {}))
	return sum + (int(shop.call("drink_price")) if _drink else 0)


func wants_eat_in() -> bool:
	return eat_in


func wants_drink() -> bool:
	return _drink


func score_bonus() -> float:
	return float(_type_spec.get("score_bonus", 0))


## 계산을 마치고 kind("bag"/"plate"/"drink")를 아직 못 받았고, 만들어 둔 것도 없는지
func needs(kind: String) -> bool:
	if _state != "wait_hand" and _state != "to_pickup":
		return false
	if not _need.has(kind):
		return false
	var a: Variant = _assigned.get(kind)
	return a == null or not is_instance_valid(a)


## 계산대·커피머신이 이 손님 몫으로 물건을 만들었을 때
func assign(kind: String, item: Node) -> void:
	_assigned[kind] = item


func receipt_text() -> String:
	if not reservation.is_empty():
		return "예약 %s · 빵 %d개" % [str(reservation.get("name", "")), int(reservation.get("count", 0))]
	var t := "%s · 빵 %d개" % [order_kind_text(), breads.size()]
	if _drink:
		t += " + 아메리카노"
	return t


## 플레이어가 물건을 들고 손님을 볼 때 (player.gd 가 meta "logic" 으로 부름)
func get_action(held: Object, _hit_pos: Vector3) -> String:
	if net_puppet:
		return ""
	if held == null or not (held as Node).has_meta("service_kind"):
		return ""
	if _state != "wait_hand" and _state != "to_pickup":
		return ""
	return "클릭: 건네기"


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if net_puppet:
		return {}
	if held == null or not (held as Node).has_meta("service_kind"):
		return {}
	if _state != "wait_hand" and _state != "to_pickup":
		return {}
	if receive(held as Node):
		return {"take": true}
	return {}


## 봉투·접시·커피를 받는다. 맞는 게 아니면 한마디 하고 false
func receive(item: Node) -> bool:
	var kind := str(item.get_meta("service_kind"))
	if kind == "box" and _need.has("box") and int(item.get_meta("res_id", -1)) != int(reservation.get("id", -2)):
		say(str(shop.call("pick_line", "wrong_box")))
		return false
	if not _need.has(kind):
		if _need.has("bag") and kind == "plate":
			say(str(shop.call("pick_line", "want_bag")))
		elif _need.has("plate") and kind == "bag":
			say(str(shop.call("pick_line", "want_plate")))
		else:
			say(str(shop.call("pick_line", "wrong_item")))
		return false
	_need.erase(kind)
	if kind == "bag" or kind == "plate":
		get_tree().call_group("tutorial", "on_event", "handed")
	Sfx.play_at(self, Sfx.paper(), -12.0, 1.2)
	match kind:
		"bag":
			_bag.visible = true
		"box":
			_bag.visible = true
		"plate":
			_show_plate()
		"drink":
			_cup.visible = true
	item.queue_free()
	if _need.is_empty():
		_all_received()
	return true


var _no_bag_t := 0.0
## 계산대에서 오래 기다리면 한마디 (상태마다 한 번)
var _wait_talk_t := 0.0
var _wait_talk_state := ""


func _impatience(delta: float, after_key: String, line_key: String) -> void:
	if _wait_talk_state != _state:
		_wait_talk_state = _state
		_wait_talk_t = 0.0
	if _wait_talk_t < 0.0:
		return  # 이미 말함
	_wait_talk_t += delta
	var after := float(shop.call("cfg").get(after_key, 15.0)) * float(_type_spec.get("patience", 1.0))
	if _wait_talk_t >= after:
		_wait_talk_t = -1.0
		_mood_goal = minf(_mood_goal, -0.4)
		say(str(shop.call("pick_line", line_key)))


## 봉투가 다 떨어져 줄 수 없으면 잠깐 보다가 빵을 그냥 들고 간다 (불만). 처리했으면 true
func _no_bag_check(delta: float) -> bool:
	if not needs("bag") or int(shop.get("bags")) > 0:
		_no_bag_t = 0.0
		return false
	_no_bag_t += delta
	if _no_bag_t < 2.5:
		return false
	_need.erase("bag")
	_mood_goal = -0.8
	# 빵을 맨손에 들고 간다
	_carry_bare_bread()
	say(str(shop.call("add_complaint", "no_bag")))
	if _need.is_empty():
		shop.call("leave_pickup", self)
		if not reservation.is_empty():
			reservation["status"] = "done"
		_state = "leave_wait"
		_timer = 1.8
	return true


func _carry_bare_bread() -> void:
	if _arms.size() < 2:
		return
	var n := mini(breads.size(), 2)
	for i in n:
		var mi := preload("res://scripts/service.gd")._bread_mesh(breads[i])
		mi.position = Vector3(0, -0.66 - i * 0.03, 0.05)
		mi.scale = Vector3.ONE * 0.9
		_arms[1].add_child(mi)


## 계산이 끝남. lines: 손님 반응 (한마디씩), seat: 잡힌 자리 (비었으면 포장)
func paid(lines: Array, seat: Dictionary) -> void:
	_review_lines = lines
	_seat = seat
	# 쟁반은 계산대에 내려놓고, 지갑을 꺼내 계산한 뒤 옆에서 봉투·접시를 기다린다
	_tray.visible = false
	_wallet_t = 1.4
	_need = ["plate" if not seat.is_empty() else "bag"]
	if not reservation.is_empty():
		_need = ["box"]
	if _drink:
		_need.append("drink")
	# 말은 꼭 필요할 때만 (자리가 없어 포장할 때)
	if eat_in and seat.is_empty():
		say(str(shop.call("pick_line", "no_seat")))
	_hand_timer = float(GameData.section("service").get("wait_hand_sec", 45.0)) * float(_type_spec.get("patience", 1.0))
	shop.call("join_pickup", self)
	_state = "to_pickup"
	_path = [_pickup_goal()]


func _pickup_goal() -> Vector3:
	var s := GameData.section("service")
	var idx := maxi(int(shop.call("pickup_index", self)), 0)
	return GameData.vec3(s.get("pickup_spot"), Vector3(0.7, 0, 4.75)) + GameData.vec3(s.get("pickup_step"), Vector3(0, 0, 0.55)) * float(idx)


## 다 받았다: 고개 숙여 인사하고, 매장 손님은 자리로, 포장 손님은 한마디 하고 나간다
func _all_received() -> void:
	shop.call("leave_pickup", self)
	_bow_t = 1.0
	if not reservation.is_empty():
		reservation["status"] = "done"
	if _seat.is_empty():
		# 포장 손님: 빵 반응 (없으면 고맙다는 말)
		var said: Array = _review_lines.duplicate() if not _review_lines.is_empty() else [str(shop.call("pick_line", "thanks"))]
		say_lines(said)
		_set_mood_from_review()
		_state = "leave_wait"
		_timer = 1.4 + 2.2 * float(said.size() - 1)
		return
	_state = "to_seat_wait"
	_timer = 0.9


func _set_mood_from_review() -> void:
	if _review_lines.is_empty():
		return
	# 칭찬만 했으면 웃고, 한 마디라도 불만(소금 없음 등)이 있으면 찡그린다
	var rx := GameData.section("reactions")
	var good: Array = []
	for k in ["good", "cheese_good", "sausage_good", "ink_good", "mentaiko_good", "choco_good", "cheap_good", "smile_good", "thanks"]:
		good.append_array(rx.get(k, []))
	var all_good := true
	for l in _review_lines:
		if not good.has(l):
			all_good = false
	_mood_goal = 1.0 if all_good else -0.8
	if all_good:
		_nod_t = 1.05
		if _rng.randf() < 0.5:
			_wow_t = 2.0


## 접시를 받아 들고 자리로 (접시에 산 빵 모형)
func _show_plate() -> void:
	_carry_plate.visible = true
	for ch in _carry_plate.get_children():
		if ch.has_meta("bread"):
			ch.queue_free()
	preload("res://scripts/service.gd").fill_plate(_carry_plate, breads, 0.012)


## 여러 마디를 차례로 말한다 (말풍선 + 화면 알림)
func say_lines(lines: Array) -> void:
	_speech_queue = lines.duplicate()
	_next_line()


func _next_line() -> void:
	if _speech_queue.is_empty():
		return
	var line := str(_speech_queue.pop_front())
	say(line)
	_speech_time = 2.4 if not _speech_queue.is_empty() else 4.0
	if is_instance_valid(shop):
		shop.call("notify", "손님: \"%s\"" % line)


func say(line: String) -> void:
	say_count += 1
	_speech.text = line
	_speech.visible = true
	_speech_time = 5.0


# ---------------------------------------------------------------- 움직임

## 포장 / 매장 표시: 맨 앞에서 계산을 기다릴 때와, 계산 뒤 봉투·접시를 기다릴 때
func order_kind_text() -> String:
	var ot: Dictionary = GameData.section("customers").get("order_tag", {})
	return str(ot.get("eat_in", "매장에서 먹기")) if eat_in else str(ot.get("takeout", "포장"))


func _update_order_tag() -> void:
	if _order_tag == null or not is_instance_valid(shop):
		return
	var handing := _need.has("bag") or _need.has("plate") or _need.has("drink")
	var show: bool = reservation.is_empty() and (handing \
		or (_state == "queue" and (_net_front if net_puppet else shop.call("front_customer_ready") == self)))
	_order_tag.visible = show
	# 카드가 있으면 말풍선은 그 위로
	_speech.position.y = 2.32 if show else 2.05
	if not show:
		return
	var ot: Dictionary = GameData.section("customers").get("order_tag", {})
	var eat := _need.has("plate") if (_need.has("bag") or _need.has("plate")) else eat_in
	var title := str(ot.get("eat_in", "매장에서 먹기")) if eat else str(ot.get("takeout", "포장"))
	var detail := preload("res://scripts/service.gd").kinds_text(breads)
	if wants_drink():
		detail += (" · " if detail != "" else "") + str(ot.get("drink", "아메리카노 1잔"))
	var step := str(ot.get("step_queue", "계산 차례예요 · 계산대를 클릭"))
	if _need.has("bag"):
		step = str(ot.get("step_bag", "봉투에 담아 건네 주세요"))
	elif _need.has("plate"):
		step = str(ot.get("step_plate", "접시에 담아 건네 주세요"))
	if _need.has("drink"):
		step = (step + " + 아메리카노") if (_need.has("bag") or _need.has("plate")) else str(ot.get("step_drink", "아메리카노 건네기"))
	var sig := "%s|%s|%s" % [title, detail, step]
	if sig == _order_sig:
		return
	_order_sig = sig
	var col := GameData.color(ot.get("eat_in_color" if eat else "takeout_color"), Color("#2f7a4a") if eat else Color("#c0601f"))
	_order_title.text = title
	_order_title.add_theme_color_override("font_color", col.darkened(0.15))
	_order_detail.text = detail
	_order_step.text = step
	_order_step.add_theme_color_override("font_color", col.darkened(0.3) if handing else Color("#6b5a4c"))
	(_order_strip.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = col
	(_order_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color = col
	_order_icon.eat = eat
	_order_icon.queue_redraw()
	_order_panel.reset_size()
	_order_vp.size = Vector2i(ceili(_order_panel.get_combined_minimum_size().x) + 8, ceili(_order_panel.get_combined_minimum_size().y) + 8)
	_order_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _physics_process(delta: float) -> void:
	if _building:
		return
	if net_puppet:
		_puppet_process(delta)
		return
	_update_order_tag()
	var c: Dictionary = shop.call("cfg") if is_instance_valid(shop) else {}
	if _state == "wait_hand":
		var pg := _pickup_goal()
		if pg.distance_to(global_position) > 0.03:
			_path = [pg]
	if _state == "queue":
		var idx := int(shop.call("queue_index", self))
		var goal := _v(c, "queue_start") + _v(c, "queue_step") * float(maxi(idx, 0))
		if goal.distance_to(global_position) > 0.03:
			_path = [goal]
	var moving := _move(delta)
	_animate(delta, moving)
	_animate_detail(delta)
	_footstep(delta)

	if _speech_time > 0.0:
		_speech_time -= delta
		_speech.modulate.a = clampf(_speech_time / 0.5, 0.0, 1.0)
		if _speech_time <= 0.0:
			if _speech_queue.is_empty():
				_speech.visible = false
			else:
				_next_line()

	if moving:
		return
	match _state:
		"to_display":
			if bool(shop.call("display_has_mold")):
				_mood_goal = -1.0
				say(str(shop.call("add_complaint", "mold_seen")))
				_leave()
				return
			# 가격표를 보고 너무 비싸면 그냥 나감 (예약 손님은 아님)
			var pr: Dictionary = (shop.call("cfg") as Dictionary).get("pricing", {})
			var over := float(shop.call("price_ratio")) - float(pr.get("walkout_from", 1.2))
			if reservation.is_empty() and over > 0.0 and _rng.randf() < minf(over * float(pr.get("walkout_per", 1.6)), float(pr.get("walkout_max", 0.8))):
				_mood_goal = -0.6
				say(str(shop.call("price_walkout")))
				_leave()
				return
			_state = "browse"
			_timer = _rng.randf_range(1.8, 3.2)
			# 탄 빵·덜 익은 빵이 진열대에 보이면 실망 (그 빵은 안 사고 평판 ↓)
			var disp_b: Node = shop.call("display")
			var bad: Array = disp_b.call("bad_kinds") if disp_b != null else []
			if reservation.is_empty() and (bad.has("burnt") or bad.has("undercooked")):
				_mood_goal = -0.7
				_surprise_t = 1.2
				say(str(shop.call("bad_seen", "burnt_seen" if bad.has("burnt") else "undercooked_seen")))
				_say_later = ""
			elif reservation.is_empty() and str(shop.call("dirty_line", _rng.randf())) != "":
				_mood_goal = -0.6
				say(str((shop.get("reviews") as Array).back().get("line", "")))
				_say_later = ""
			elif reservation.is_empty() and bool(shop.call("low_rep_grumble", _rng.randf())):
				_mood_goal = -0.5
				say(str(shop.call("pick_line", "low_rep")))
				_say_later = ""
			if _say_later != "":
				say(_say_later)
				_say_later = ""
		"to_queue_reserved":
			say(str(shop.call("pick_line", "reserve_ok")))
			_state = "wait_reserved"
			_timer = float(GameData.section("reservations").get("wait_sec", 60.0))
			_res_said = false
		"wait_reserved":
			# 상자가 다 차면 계산 줄로, 오래 안 되면 실패
			if str(reservation.get("status", "")) == "ready":
				breads = reservation.get("breads", [])
				_state = "queue"
				_timer = float(c.get("wait_pay_sec", 60.0)) * 1.5
				shop.call("join_queue", self)
			else:
				_timer -= delta
				if not _res_said and _timer < float(GameData.section("reservations").get("wait_sec", 60.0)) - 6.0:
					_res_said = true
					say(str(shop.call("pick_line", "reserve_wait")))
				if _timer <= 0.0:
					reservation["status"] = "failed"
					_mood_goal = -1.0
					say(str(shop.call("add_complaint", "reserve_fail")))
					_leave()
		"to_pickup":
			_state = "wait_hand"
		"wait_hand":
			_face(Vector3(0, 0, -1), delta)
			_hand_timer -= delta
			if _no_bag_check(delta):
				return
			_impatience(delta, "impatient_hand_after_sec", "impatient_hurry" if ctype == "hurry" else "impatient_hand")
			if _hand_timer <= 0.0:
				shop.call("leave_pickup", self)
				_mood_goal = -1.0
				say(str(shop.call("add_complaint", "no_hand")))
				_leave()
		"to_seat_wait":
			_timer -= delta
			if _timer <= 0.0:
				_state = "to_seat"
				_path = [_seat["lane"], _seat["approach"], _seat["pos"]]
		"browse":
			_face(Vector3(0, 0, -1), delta)
			_timer -= delta
			if _timer <= 0.0:
				_try_take()
		"wait_bread":
			_face(Vector3(0, 0, -1), delta)
			_timer -= delta
			_retry -= delta
			if _timer <= 0.0:
				say(str(shop.call("add_complaint", "no_bread")))
				_leave()
			elif _retry <= 0.0:
				_retry = 1.0
				_try_take(false)
		"queue":
			_face(Vector3(0, 0, -1), delta)
			_timer -= delta
			if is_ready_to_pay():
				_impatience(delta, "impatient_after_sec", "impatient_hurry" if ctype == "hurry" else "impatient")
			if _timer <= 0.0:
				shop.call("leave_queue", self)
				_mood_goal = -1.0
				var line := str(shop.call("add_complaint", "waited"))
				say(line)
				_leave()
		"to_seat":
			_sit_down()
		"eating":
			_eat(delta)
		"stand_up":
			_leave()
		"leave_wait":
			_timer -= delta
			if _timer <= 0.0:
				_leave()
		"leave":
			queue_free()


# ---------------------------------------------------------------- 매장에서 먹기

func _sit_down() -> void:
	_state = "eating"
	_sitting = true
	Sfx.play_at(self, Sfx.noise_burst(0.22, 0.08, 0.5), -16.0, 0.9)
	rotation.y = float(_seat.get("yaw", 0.0))
	global_position = _seat["pos"]
	if _col != null:
		_col.disabled = true  # 앉아 있는 동안 플레이어를 밀지 않게
	_tray.visible = false
	_carry_plate.visible = false
	# 테이블 위 접시와 빵 (실제로 산 빵의 구운 색)
	_plate = Node3D.new()
	_plate.position = Vector3(0, float(shop.call("cfg").get("table_top_y", 0.755)), 0.3)
	add_child(_plate)
	Props.cyl(_plate, 0.11, 0.008, Vector3.ZERO, Props.mi_("plastic_white"), Vector3.ZERO, 32)
	var n := breads.size()
	for mi in preload("res://scripts/service.gd").fill_plate(_plate, breads, 0.004):
		_plate_breads.append(mi)
	_eat_total = float(shop.call("cfg").get("eat_sec_per_bread", 7.0)) * float(maxi(n, 1))
	_timer = _eat_total
	_review_wait = float(shop.call("cfg").get("review_after_sec", 2.5))


## 산 빵 하나의 작은 모형 (구운 색 그대로)
static var _tray_bread_mesh: Mesh  ## 쟁반 빵 모양은 한 번만 만들어 같이 씀


static func _bread_mesh(info_v: Variant) -> MeshInstance3D:
	var info: Dictionary = info_v if info_v is Dictionary else {}
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DoughScript.info_color(info)
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	var mi := MeshInstance3D.new()
	if _tray_bread_mesh == null:
		_tray_bread_mesh = DoughScript._log_mesh(0.022, 0.1, 3.0)
	mi.mesh = _tray_bread_mesh
	mi.material_override = mat
	mi.scale = Vector3.ONE * 0.6
	preload("res://scripts/service.gd").decorate(mi, info)
	return mi


func _eat(delta: float) -> void:
	_timer -= delta
	# 바삭 한 입
	_bite_t -= delta
	if _bite_t <= 0.0 and _timer > 0.5:
		_bite_t = _rng.randf_range(1.4, 2.6)
		Sfx.play_at(self, Sfx.bite(_rng.randi() % 3), -14.0, _rng.randf_range(0.9, 1.15))
	# 한 입 먹어 보고 반응을 한마디씩
	if _review_wait > 0.0:
		_review_wait -= delta
		if _review_wait <= 0.0:
			say_lines(_review_lines)
			_set_mood_from_review()
	# 앞에서부터 빵이 줄어든다
	var eaten := clampf(1.0 - _timer / maxf(_eat_total, 0.01), 0.0, 1.0) * float(_plate_breads.size())
	for i in _plate_breads.size():
		var left := clampf(1.0 - (eaten - float(i)), 0.0, 1.0)
		_plate_breads[i].visible = left > 0.02
		_plate_breads[i].scale = Vector3(0.6, 0.6, 0.6 * maxf(left, 0.05))
	if _timer <= 0.0 and _speech_queue.is_empty():
		_stand_up()


func _stand_up() -> void:
	_sitting = false
	# 먹고 간 테이블은 바로 더러워짐 (data table_after_meal). 닦기 전엔 다른 손님이 안 앉음
	if not _seat.is_empty():
		DirtScript.soil_fixture(get_tree(), str(_seat.get("id", "")), "table", "홀 테이블", float(GameData.section("cleaning").get("table_after_meal", 0.0)), Vector2(0.42, 0.42))
	Sfx.play_at(self, Sfx.noise_burst(0.22, 0.08, 0.5), -16.0, 0.8)  # 의자 끄는 소리
	if _plate != null:
		_plate.queue_free()
		_plate = null
	_plate_breads.clear()
	if _col != null:
		_col.disabled = false
	shop.call("release_seat", self)
	_state = "stand_up"
	_path = [_seat["approach"], _seat["lane"]]


## 살 빵 고르기: 좋아하는 종류 하나를 정하고, 한 개씩 mix_chance 확률로 다른 종류를 섞는다
## (예: 플레인1+치즈1, 치즈3). 치즈 좋아하는 손님은 치즈가 좋아하는 종류
func _make_wish() -> Dictionary:
	var kinds: Array = shop.call("sale_kinds")
	# 진열대에 지금 있는 종류 중에서 고른다 (여러 종류가 있으면 이것저것 섞어 삼)
	var display: Node = shop.call("display")
	if display != null:
		var on_display: Array = (display.call("available_by_kind") as Dictionary).keys()
		if not on_display.is_empty():
			kinds = on_display
	var fav: String = str(kinds[_rng.randi_range(0, kinds.size() - 1)])
	if fav_kind != "" and kinds.has(fav_kind):
		fav = fav_kind
	elif fav_kind == "" and kinds.has("plain_salt_bread") and _rng.randf() < 0.6:
		fav = "plain_salt_bread"
	var c: Dictionary = shop.call("cfg")
	var w := {}
	# 골고루 사는 손님: 있는 종류를 하나씩 돌아가며 (좋아하는 것부터), 종류가 많으면 한두 개 더
	if kinds.size() > 1 and _rng.randf() < float(c.get("variety_chance", 0.55)):
		var order: Array = kinds.duplicate()
		order.shuffle()
		order.erase(fav)
		order.push_front(fav)
		var n := maxi(_want, 2)
		if _rng.randf() < float(c.get("variety_extra_chance", 0.4)):
			n += 1
		for i in n:
			var k0 := str(order[i % order.size()])
			w[k0] = int(w.get(k0, 0)) + 1
		return w
	var mix := float(c.get("mix_chance", 0.35))
	for i in _want:
		var k := fav
		if kinds.size() > 1 and _rng.randf() < mix:
			k = str(kinds[_rng.randi_range(0, kinds.size() - 1)])
		w[k] = int(w.get(k, 0)) + 1
	return w


func _try_take(first: bool = true) -> void:
	var display: Node = shop.call("display")
	if first:
		_wish = _make_wish()  # 진열대 앞에 와서 지금 있는 빵을 보고 고름
	var got: Array = []
	if display != null:
		var res: Dictionary = display.call("take_basket", _wish)
		got = res.get("taken", [])
		var short: Dictionary = res.get("short", {})
		var miss := 0
		for k in short:
			miss += int(short[k])
		# 원하는 종류가 없으면: 다른 종류로 채우거나(substitute_chance), 적게 사거나, (하나도 없으면) 기다리다 그냥 감
		if miss > 0 and not got.is_empty():
			if _rng.randf() < float(shop.call("cfg").get("substitute_chance", 0.5)):
				var avail: Dictionary = display.call("available_by_kind")
				var sub := {}
				for k in avail:
					if miss <= 0:
						break
					var n := mini(int(avail[k]), miss)
					sub[k] = n
					miss -= n
				if not sub.is_empty():
					got.append_array((display.call("take_basket", sub) as Dictionary).get("taken", []))
					say(str(shop.call("pick_line", "substitute")))
			else:
				say(str(shop.call("pick_line", "sold_out_less")))
		elif miss > 0 and got.is_empty() and not first:
			# 다시 봐도 원하는 게 없으면 있는 걸로 바꿔 볼지
			var avail2: Dictionary = display.call("available_by_kind")
			if not avail2.is_empty() and _rng.randf() < float(shop.call("cfg").get("substitute_chance", 0.5)):
				var k2: String = str(avail2.keys()[0])
				got = (display.call("take_basket", {k2: mini(int(avail2[k2]), _want)}) as Dictionary).get("taken", [])
				if not got.is_empty():
					say(str(shop.call("pick_line", "substitute")))
	if not got.is_empty():
		breads = got
		_show_tray()
		Sfx.play_at(self, Sfx.noise_burst(0.12, 0.02, 0.6), -12.0)
		_state = "queue"
		_timer = float(shop.call("cfg").get("wait_pay_sec", 60.0)) * float(_type_spec.get("patience", 1.0))
		shop.call("join_queue", self)
	elif first:
		_state = "wait_bread"
		_timer = float(shop.call("cfg").get("wait_display_sec", 15.0)) * float(_type_spec.get("patience", 1.0))


func _leave() -> void:
	var c: Dictionary = shop.call("cfg")
	_state = "leave"
	_path = [_v(c, "entrance"), _v(c, "spawn")]


## 경로를 따라 걷는다. 걷는 중이면 true.
func _move(delta: float) -> bool:
	if _path.is_empty():
		return false
	var goal := _path[0]
	var to := goal - global_position
	to.y = 0.0
	var dist := to.length()
	var step := _speed * delta
	if dist <= step:
		global_position = Vector3(goal.x, global_position.y, goal.z)
		_path.remove_at(0)
		return not _path.is_empty()
	var dir := to / dist
	global_position += dir * step
	_face(dir, delta)
	_walk_phase += step * 5.5
	return true


func _face(dir: Vector3, delta: float) -> void:
	if dir.length() < 0.001:
		return
	var yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 8.0, 0.0, 1.0))


func _animate(delta: float, moving: bool) -> void:
	var swing := sin(_walk_phase) * 0.45 if moving else 0.0
	var k := clampf(delta * 12.0, 0.0, 1.0)
	_sit_amount = lerpf(_sit_amount, 1.0 if _sitting else 0.0, clampf(delta * 5.0, 0.0, 1.0))
	for i in _legs.size():
		var target := swing * (1.0 if i == 0 else -1.0)
		# 앉으면 허벅지는 앞으로, 종아리는 아래로
		_legs[i].rotation.x = lerpf(lerpf(_legs[i].rotation.x, target, k), -PI * 0.5, _sit_amount)
		var knee_goal := maxf(target, 0.0) * 0.7  # 걸을 때 뒤로 간 다리 무릎이 살짝 굽음
		_knees[i].rotation.x = lerpf(lerpf(_knees[i].rotation.x, knee_goal, k), PI * 0.5, _sit_amount)
	for i in _arms.size():
		var target := -swing * 0.8 * (1.0 if i == 0 else -1.0)
		if i == 1 and (_bag.visible or _tray.visible or _carry_plate.visible):
			target = -0.9 if (_tray.visible or _carry_plate.visible) else 0.0  # 쟁반은 앞으로 들고, 봉투 든 손은 덜 흔든다
		if _sitting:
			target = -0.7
			if i == 0 and _state == "eating":
				target = -0.9 - 0.7 * maxf(sin(_idle_t * 2.2), 0.0)  # 빵을 입으로
		_arms[i].rotation.x = lerpf(_arms[i].rotation.x, target, k)
	# 쟁반은 팔이 기울어도 수평으로
	if _tray.visible:
		_tray.rotation.x = -_arms[1].rotation.x
	if _carry_plate != null and _carry_plate.visible:
		_carry_plate.rotation.x = -_arms[1].rotation.x
	_idle_t += delta
	if _body != null:
		# 걸을 때 위아래로 살짝, 서 있을 땐 숨쉬듯
		var bob := absf(sin(_walk_phase)) * 0.02 if moving else sin(_idle_t * 1.7) * 0.004
		var sit_y := (0.54 - 0.88 * _height) * _sit_amount
		_body.position.y = lerpf(_body.position.y, bob * (1.0 - _sit_amount) + sit_y, k)
	# 눈 깜빡임
	_blink -= delta
	var closed := _blink < 0.0
	if _blink < -0.12:
		_blink = _rng.randf_range(2.0, 5.0)
	_blink_closed = closed
	# 가까이 있거나 말할 때 플레이어 쪽으로 고개를 돌린다
	if _head != null:
		var yaw_goal := 0.0
		var cam := get_viewport().get_camera_3d()
		if cam != null and not moving:
			var to_cam := cam.global_position - _head.global_position
			if to_cam.length() < 3.0 or (_speech != null and _speech.visible):
				var local := global_basis.inverse() * to_cam
				yaw_goal = clampf(atan2(local.x, local.z), -0.9, 0.9)
		_head.rotation.y = lerp_angle(_head.rotation.y, yaw_goal, clampf(delta * 5.0, 0.0, 1.0))


# ---------------------------------------------------------------- 몸

func _pick_color(c: Dictionary, key: String, fallback: String) -> Color:
	var list: Array = c.get(key, [fallback])
	return GameData.color(list[_rng.randi_range(0, list.size() - 1)], Color(fallback))


## 지금 계절 (한 달 = days_per_month 일, 봄→여름→가을→겨울)
func _season() -> String:
	var dpm := maxi(int(GameData.section("day").get("days_per_month", 7)), 1)
	var d := int(shop.get("day")) if shop != null else 1
	return ["spring", "summer", "autumn", "winter"][((d - 1) / dpm) % 4]


func _pick_one(list: Array, fallback: Variant) -> Variant:
	return list[_rng.randi_range(0, list.size() - 1)] if not list.is_empty() else fallback


## 겉모습 고르기: 얼굴형·눈·눈썹·입·피부·머리·계절 옷·소품. 바로 앞 손님들과 너무 비슷하면 다시 고름
func _roll_look(c: Dictionary) -> Dictionary:
	var looks: Dictionary = c.get("looks", {})
	var seasons: Dictionary = looks.get("seasons", {})
	var season := _season()
	var sp: Dictionary = seasons.get(season, {})
	var recent: Array = shop.get("recent_looks") if shop != null and shop.get("recent_looks") is Array else []
	var lk := {}
	for attempt in 8:
		lk = {"season": season}
		lk["face"] = str(_pick_one(looks.get("faces", ["oval"]), "oval"))
		lk["eye"] = str(_pick_one(looks.get("eyes", ["round"]), "round"))
		lk["brow"] = str(_pick_one(looks.get("brows", ["straight"]), "straight"))
		lk["eye_gap"] = _rng.randf_range(0.044, 0.052)
		lk["mouth_w"] = _rng.randf_range(0.8, 1.2)
		lk["eye_color"] = str(_pick_one(looks.get("eye_colors", ["#1c1612"]), "#1c1612"))
		lk["skin"] = _pick_color(c, "skin_colors", "#e8c3a4")
		var hc := _pick_color(c, "hair_colors", "#2a2a2a")
		if age == "elder":
			hc = Color(str(_pick_one(looks.get("elder_hair", ["#b9b4ad"]), "#b9b4ad")))
		lk["hair_c"] = hc
		# 머리 모양: 나이대별 후보 + 계절 모자
		var styles: Array = (looks.get("hair_by_age", {}) as Dictionary).get(age, [0, 1, 2, 3, 4, 5, 7, 8, 9])
		var st := int(_pick_one(styles, 0))
		if _rng.randf() < float(sp.get("hat_chance", 0.1)):
			st = int(_pick_one(sp.get("hats", [3]), 3))
		lk["hair"] = st
		lk["shirt_c"] = Color(str(_pick_one(sp.get("shirt_colors", c.get("shirt_colors", ["#5b7aa6"])), "#5b7aa6")))
		lk["pants_c"] = _pick_color(c, "pants_colors", "#2f3640")
		lk["jacket"] = _rng.randf() < float(sp.get("jacket_chance", c.get("jacket_chance", 0.45)))
		lk["jacket_c"] = Color(str(_pick_one(sp.get("jacket_colors", c.get("jacket_colors", ["#6b5a48"])), "#6b5a48")))
		lk["coat"] = bool(lk["jacket"]) and _rng.randf() < float(sp.get("coat_chance", 0.0))  # 긴 코트 (겨울)
		lk["short_sleeve"] = not bool(lk["jacket"]) and _rng.randf() < float(sp.get("short_chance", 0.35))
		lk["scarf"] = _rng.randf() < float(sp.get("scarf_chance", c.get("scarf_chance", 0.15)))
		var gl := ""
		if _rng.randf() < float(c.get("glasses_chance", 0.25)) + (0.15 if age == "elder" else 0.0):
			gl = str(_pick_one(["round", "square", "square"], "square"))
		if gl == "" and _rng.randf() < float(sp.get("sunglasses_chance", 0.0)):
			gl = "sun"
		lk["glasses"] = gl
		lk["frame_color"] = str(_pick_one(looks.get("frame_colors", ["#1f1f1f"]), "#1f1f1f"))
		lk["bag"] = str(_pick_one(["", "", "cross", "tote", "shoulder"], "")) if _rng.randf() < float(c.get("bag_chance", 0.3)) * 2.0 else ""
		lk["blush"] = _rng.randf() < 0.45
		lk["freckles"] = _rng.randf() < 0.12
		lk["beard"] = age != "student" and _rng.randf() < float(looks.get("beard_chance", 0.12))
		lk["tie_color"] = str(_pick_one(["#c0392b", "#2d4a6b", "#f2c14e", "#1f1f1f"], "#c0392b"))
		var key := "%s|%d|%s|%s|%s" % [lk["face"], lk["hair"], (lk["hair_c"] as Color).to_html(false), (lk["shirt_c"] as Color).to_html(false), lk["glasses"]]
		lk["key"] = key
		var too_close := recent.has(key) and unique_look
		if not recent.is_empty():
			var last: Dictionary = recent.back() if recent.back() is Dictionary else {}
			var same := 0
			for f in ["face", "hair", "hair_c", "shirt_c", "glasses"]:
				if last.get(f) == lk.get(f):
					same += 1
			too_close = too_close or (same >= 3 and unique_look)
		if not too_close:
			break
	lk.merge(look_override, true)
	if shop != null and shop.get("recent_looks") is Array:
		var rl: Array = shop.get("recent_looks")
		rl.append(lk["key"])
		rl.append(lk)
		while rl.size() > 12:
			rl.remove_at(0)
	return lk


func _build_pause() -> void:
	if build_spread and is_inside_tree():
		await get_tree().process_frame


func _build_body(c: Dictionary) -> void:
	_look = _roll_look(c)
	_rng.seed = seed_value + 7919  # 키·체격은 씨앗만으로 (멀티에서 두 화면이 같게)
	var shirt_c: Color = _look["shirt_c"]
	var shirt := Props.mi_("sleeve", shirt_c)
	var pants := Props.mi_("sleeve", _look["pants_c"])
	var skin_c: Color = _look["skin"]
	var skin := Props.mi_("skin", skin_c)
	var hair_c: Color = _look["hair_c"]
	var hair := Props.mi_("sleeve", hair_c)
	var shoe := Props.mi_("rubber", Color("#3a3a3a") if uniform else _pick_color(c, "shoe_colors", "#3a3a3a"))  # 같이 하는 사람 신발은 늘 같은 색
	var sole := Props.mi_("plastic_white")
	var lip := Props.mi_("skin", skin_c.darkened(0.4).lerp(Color("#9a3f3a"), 0.45))
	var has_jacket: bool = _look["jacket"]
	var jacket := Props.mi_("sleeve", _look["jacket_c"])
	var short_sleeve: bool = _look["short_sleeve"]
	var height := _rng.randf_range(0.94, 1.06)
	if age == "student":
		height = _rng.randf_range(0.88, 0.97)
	elif age == "elder":
		height = _rng.randf_range(0.9, 1.0)
	_height = height
	var build := _rng.randf_range(0.92, 1.1)  # 체격 (옆으로)
	if _look.has("av_height"):
		# 같이 하기 꾸미기: 고른 키·체격 (살짝만 차이)
		height = 1.0 + 0.02 * float(_look["av_height"])
		build = 1.0 + 0.03 * float(_look["av_build"])
		_height = height
	var body := Node3D.new()
	body.scale = Vector3(build, 1.0, lerpf(1.0, build, 0.5)) * height
	add_child(body)
	_body = body

	# 다리: 허벅지·종아리 (무릎에서 살짝 좁아짐), 밑창 있는 신발
	for side: float in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(0.09 * side, 0.88, 0)
		body.add_child(hip)
		Props.box(hip, Vector3(0.14, 0.44, 0.16), Vector3(0, -0.21, 0), pants, 0.035)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.42, 0)
		hip.add_child(knee)
		_knees.append(knee)
		Props.box(knee, Vector3(0.12, 0.42, 0.135), Vector3(0, -0.18, -0.005), pants, 0.03)
		Props.box(knee, Vector3(0.115, 0.07, 0.24), Vector3(0, -0.405, 0.04), shoe, 0.025)
		Props.box(knee, Vector3(0.12, 0.022, 0.25), Vector3(0, -0.448, 0.04), sole, 0.006)
		_legs.append(hip)

	# 몸통: 허리·가슴 두 덩어리, 목둘레 깃
	Props.box(body, Vector3(0.34, 0.26, 0.2), Vector3(0, 0.99, 0), shirt, 0.06)
	Props.box(body, Vector3(0.39, 0.36, 0.22), Vector3(0, 1.26, 0), shirt, 0.07)
	Props.box(body, Vector3(0.36, 0.04, 0.205), Vector3(0, 0.885, 0), pants, 0.015)  # 허리춤
	if _rng.randf() < 0.4 and not uniform:
		Props.box(body, Vector3(0.345, 0.035, 0.21), Vector3(0, 0.89, 0), Props.mi_("rubber", "#3a2a20"), 0.01)  # 벨트
		Props.box(body, Vector3(0.04, 0.03, 0.01), Vector3(0, 0.89, 0.107), Props.mi_("steel"), 0.003)
	Props.box(body, Vector3(0.16, 0.035, 0.15), Vector3(0, 1.44, 0), shirt, 0.015)
	if has_jacket:
		# 앞이 열린 겉옷: 양옆·뒤를 덮고 가운데로 안쪽 옷이 보인다
		for side: float in [-1.0, 1.0]:
			Props.box(body, Vector3(0.14, 0.62, 0.235), Vector3(side * 0.13, 1.14, 0), jacket, 0.05)
			Props.box(body, Vector3(0.05, 0.2, 0.01), Vector3(side * 0.085, 1.34, 0.118), jacket, 0.005, Vector3(0, 0, side * 18.0))  # 옷깃
		Props.box(body, Vector3(0.39, 0.62, 0.04), Vector3(0, 1.14, -0.1), jacket, 0.02)
	elif _rng.randf() < 0.35 and not uniform:
		# 셔츠 단추·주머니
		for k in 3:
			Props.box(body, Vector3(0.012, 0.012, 0.006), Vector3(0, 1.36 - k * 0.12, 0.112), Props.mi_("plastic_white"), 0.003)
		Props.box(body, Vector3(0.08, 0.07, 0.006), Vector3(0.09, 1.3, 0.112), Props.mi_("sleeve", shirt_c.darkened(0.12)), 0.004)
	if bool(_look.get("coat", false)):
		# 긴 겨울 코트: 무릎 위까지
		Props.box(body, Vector3(0.41, 0.34, 0.25), Vector3(0, 0.72, 0), jacket, 0.05)
	if bool(_look.get("scarf", false)):
		var scarf := Props.mi_("sleeve", _pick_color(c, "scarf_colors", "#b04a3a"))
		Props.box(body, Vector3(0.2, 0.07, 0.19), Vector3(0, 1.47, 0), scarf, 0.03)
		Props.box(body, Vector3(0.06, 0.22, 0.02), Vector3(0.06, 1.35, 0.115), scarf, 0.01)

	await _build_pause()
	# 팔: 윗팔·아랫팔·손 (엄지)
	var sleeve := jacket if has_jacket else shirt
	for side: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.245 * side, 1.4, 0)
		body.add_child(shoulder)
		Props.box(shoulder, Vector3(0.1, 0.3, 0.11), Vector3(0, -0.13, 0), sleeve, 0.04)
		if short_sleeve:
			Props.box(shoulder, Vector3(0.075, 0.28, 0.08), Vector3(0, -0.4, 0), skin, 0.035)
		else:
			Props.box(shoulder, Vector3(0.09, 0.28, 0.1), Vector3(0, -0.4, 0), sleeve, 0.035)
			Props.box(shoulder, Vector3(0.092, 0.03, 0.102), Vector3(0, -0.53, 0), Props.mi_("sleeve", (shirt_c if has_jacket else shirt_c.darkened(0.15))), 0.01)  # 소맷부리
		Props.box(shoulder, Vector3(0.07, 0.09, 0.08), Vector3(0, -0.6, 0.005), skin, 0.03)
		Props.box(shoulder, Vector3(0.022, 0.045, 0.025), Vector3(-side * 0.035, -0.58, 0.035), skin, 0.01)
		_arms.append(shoulder)

	await _build_pause()
	# 머리: 고개를 돌릴 수 있게 따로
	var lk := _look
	Props.cyl(body, 0.048, 0.08, Vector3(0, 1.49, 0), skin)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.53, 0)
	body.add_child(_head)
	var hd := _head
	# 얼굴형: 둥근 / 갸름한 / 각진 / 긴 (머리 크기·턱·모서리 둥글기가 다름)
	var face := str(lk.get("face", "oval"))
	var fw := 0.2
	var fh := 0.245
	var fr := 0.075
	var chin_w := 0.17
	var chin_r := 0.03
	match face:
		"round":
			fw = 0.212; fh = 0.232; fr = 0.095; chin_w = 0.18; chin_r = 0.05
		"square":
			fw = 0.208; fh = 0.24; fr = 0.045; chin_w = 0.19; chin_r = 0.015
		"long":
			fw = 0.19; fh = 0.262; fr = 0.07; chin_w = 0.15; chin_r = 0.03
	Props.box(hd, Vector3(fw, fh, 0.215), Vector3(0, 0.115 + (fh - 0.245) * 0.3, 0), skin, fr)
	Props.box(hd, Vector3(chin_w, 0.06, 0.19), Vector3(0, 0.015 - (0.012 if face == "long" else 0.0), 0.01), skin, chin_r)  # 턱
	var eye_gap := float(lk.get("eye_gap", 0.048))
	var eye_shape := str(lk.get("eye", "round"))
	var brow_shape := str(lk.get("brow", "straight"))
	var pupil_c := Props.mi_("plastic_dark", str(lk.get("eye_color", "#1c1612")))
	for side: float in [-1.0, 1.0]:
		Props.box(hd, Vector3(0.025, 0.06, 0.04), Vector3(side * (fw * 0.5 + 0.004), 0.11, -0.005), skin, 0.012)  # 귀
		# 눈: 흰자 + 눈동자(+반짝임), 모양마다 크기·기울기가 다름
		var eye := Node3D.new()
		eye.position = Vector3(side * eye_gap, 0.135, 0.107)
		hd.add_child(eye)
		var ew := 0.032
		var eh := 0.02
		var tilt := 0.0
		match eye_shape:
			"big": ew = 0.036; eh = 0.026
			"narrow": ew = 0.034; eh = 0.012
			"droopy": tilt = side * -9.0
			"upturned": tilt = side * 9.0; eh = 0.017
		eye.rotation_degrees.z = tilt
		Props.box(eye, Vector3(ew, eh, 0.006), Vector3.ZERO, Props.mi_("plastic_white"), minf(eh * 0.45, 0.006))
		var pupil := Props.box(eye, Vector3(ew * 0.5, minf(eh * 0.95, 0.019), 0.006), Vector3(0, -0.001, 0.003), pupil_c, 0.004)
		pupil.name = "Pupil"
		Props.box(eye, Vector3(0.004, 0.004, 0.002), Vector3(ew * 0.1, eh * 0.2, 0.0065), Props.mi_("plastic_white"), 0.001)
		if bool(lk.get("av", false)):
			# 같이 하는 사람 얼굴 조금 더 자세히: 눈동자 가운데·윗눈꺼풀 선·속눈썹, 귓속
			Props.box(pupil, Vector3(ew * 0.22, minf(eh * 0.55, 0.011), 0.001), Vector3(0, 0, 0.0032), Props.mi_("plastic_dark", "#0e0b09"), 0.001)
			var lid := Props.mi_("plastic_dark", skin_c.darkened(0.62))
			Props.box(eye, Vector3(ew + 0.004, 0.0035, 0.004), Vector3(0, eh * 0.5 + 0.0012, 0.002), lid, 0.001)
			if eye_shape != "narrow":
				Props.box(eye, Vector3(0.008, 0.003, 0.003), Vector3(side * (ew * 0.5 + 0.002), eh * 0.5 + 0.003, 0.002), lid, 0.001, Vector3(0, 0, side * 30.0))
			Props.box(hd, Vector3(0.006, 0.034, 0.02), Vector3(side * (fw * 0.5 + 0.0165), 0.11, -0.002), Props.mi_("skin", skin_c.darkened(0.16)), 0.002)
		_eyes.append(eye)
		# 눈썹: 곧은 / 둥근(아치) / 짙은 / 가는
		var brow := Node3D.new()
		brow.position = Vector3(side * eye_gap, 0.165, 0.106)
		hd.add_child(brow)
		var bw := 0.038
		var bh := 0.009
		match brow_shape:
			"thick": bh = 0.014; bw = 0.042
			"thin": bh = 0.005
		if brow_shape == "arched":
			Props.box(brow, Vector3(bw * 0.55, bh, 0.008), Vector3(side * 0.008, 0.002, 0), hair, 0.003, Vector3(0, 0, side * 14.0))
			Props.box(brow, Vector3(bw * 0.55, bh, 0.008), Vector3(-side * 0.009, 0.0, 0), hair, 0.003, Vector3(0, 0, -side * 10.0))
		else:
			Props.box(brow, Vector3(bw, bh, 0.008), Vector3.ZERO, hair, 0.003, Vector3(0, 0, -side * _rng.randf_range(-6.0, 8.0)))
		_brows.append(brow)
		if bool(lk.get("blush", false)):
			var bl := 0.6 if str(lk.get("blush_level", "")) == "strong" else 0.35
			Props.box(hd, Vector3(0.03, 0.018, 0.004), Vector3(side * 0.06, 0.085, 0.106), Props.mi_("skin", skin_c.lerp(Color("#e08a7a"), bl)), 0.006)  # 볼
		if bool(lk.get("freckles", false)):
			for fi in 3:
				Props.box(hd, Vector3(0.004, 0.004, 0.002), Vector3(side * (0.045 + fi * 0.009), 0.095 + (fi % 2) * 0.006, 0.108), Props.mi_("skin", skin_c.darkened(0.3)), 0.001)
	var nose_w := 0.026 if face != "round" else 0.03
	# 코: 꾸미기에서 고른 모양 (손님은 보통)
	var nose_sz := Vector3(nose_w, 0.045, 0.028)
	var nose_pos := Vector3(0, 0.1, 0.115)
	var nose_r := 0.01
	match str(lk.get("nose", "")):
		"small": nose_sz = Vector3(0.02, 0.032, 0.022); nose_pos = Vector3(0, 0.096, 0.113)
		"round": nose_sz = Vector3(0.034, 0.036, 0.03); nose_pos = Vector3(0, 0.096, 0.115); nose_r = 0.014
		"long": nose_sz = Vector3(0.022, 0.055, 0.034); nose_pos = Vector3(0, 0.102, 0.117)
		"wide": nose_sz = Vector3(0.038, 0.04, 0.026); nose_pos = Vector3(0, 0.097, 0.114)
	Props.box(hd, nose_sz, nose_pos, skin, nose_r)  # 코
	var nose_front := nose_pos.z + nose_sz.z * 0.5
	if bool(lk.get("av", false)):
		Props.box(hd, Vector3(0.01, 0.01, 0.002), Vector3(0, nose_pos.y - nose_sz.y * 0.22, nose_front + 0.0004), Props.mi_("skin", skin_c.lightened(0.12)), 0.003)  # 콧등 빛
	_mouth_w = float(lk.get("mouth_w", 1.0))
	match str(lk.get("mouth", "")):
		"smile": _mouth_curve0 = 0.55
		"pout": _mouth_h = 1.5
	_mouth = Props.box(hd, Vector3(0.05, 0.014, 0.008), Vector3(0, 0.055, 0.106), lip, 0.004)
	_mouth.scale = Vector3(_mouth_w, _mouth_h, 1.0)
	# 벌린 입 안쪽 (놀람·감탄 때 보임)
	_mouth_in = Props.box(hd, Vector3(0.03, 0.02, 0.004), Vector3(0, 0.053, 0.108), Props.mi_("plastic_dark", "#4a1f1a"), 0.006)
	_mouth_in.visible = false
	if bool(lk.get("beard", false)):
		Props.box(hd, Vector3(chin_w * 0.9, 0.04, 0.02), Vector3(0, 0.025, 0.1), hair, 0.012)
		Props.box(hd, Vector3(0.05, 0.012, 0.01), Vector3(0, 0.072, 0.11), hair, 0.004)  # 콧수염

	await _build_pause()
	# 머리 모양
	var style := int(lk.get("hair", 0))
	# 제빵 모자를 쓰는 같이 하는 사람: 모자 띠(y 0.22 위) 안에 머리카락이 다 들어가게 정수리·뒤·옆을 띠 아래까지만
	var capped := uniform
	if capped:
		if style != 6 and style != 9:
			Props.box(hd, Vector3(fw + 0.018, 0.04, 0.232), Vector3(0, 0.198, -0.005), hair, 0.018)  # 정수리 (모자 밑)
		Props.box(hd, Vector3(fw + 0.018, 0.14, 0.05), Vector3(0, 0.146, -0.098), hair, 0.02)  # 뒤
		for side: float in [-1.0, 1.0]:
			Props.box(hd, Vector3(0.02, 0.09, 0.12), Vector3(side * (fw * 0.5 + 0.004), 0.172, -0.04), hair, 0.008)  # 옆
	else:
		if style != 6 and style != 9:
			Props.box(hd, Vector3(fw + 0.018, 0.075, 0.232), Vector3(0, 0.235, -0.005), hair, 0.035)  # 정수리
		Props.box(hd, Vector3(fw + 0.018, 0.17, 0.05), Vector3(0, 0.16, -0.098), hair, 0.02)  # 뒤
		for side: float in [-1.0, 1.0]:
			Props.box(hd, Vector3(0.02, 0.1, 0.12), Vector3(side * (fw * 0.5 + 0.004), 0.18, -0.04), hair, 0.008)  # 옆
	match style:
		0:  # 짧은 머리 + 앞머리 살짝
			Props.box(hd, Vector3(0.2, 0.035, 0.03), Vector3(0, 0.205, 0.1), hair, 0.012, Vector3(-12, 0, 0))
		1:  # 긴 머리: 어깨까지
			Props.box(hd, Vector3(0.23, 0.32, 0.06), Vector3(0, 0.03, -0.1), hair, 0.025)
			for side: float in [-1.0, 1.0]:
				Props.box(hd, Vector3(0.03, 0.26, 0.1), Vector3(side * 0.11, 0.05, -0.03), hair, 0.012)
			Props.box(hd, Vector3(0.21, 0.05, 0.03), Vector3(0, 0.21, 0.1), hair, 0.015)
		2:  # 묶은 머리: 뒤통수 똥머리 (모자 쓰면 모자 띠 아래로)
			Props.cyl(hd, 0.055, 0.06, Vector3(0, 0.16 if capped else 0.22, -0.13), hair, Vector3(90, 0, 0), 16)
			Props.box(hd, Vector3(0.2, 0.03, 0.03), Vector3(0, 0.215, 0.1), hair, 0.012, Vector3(-15, 0, 0))
		3:  # 야구모자
			var cap := Props.mi_("sleeve", _pick_color(c, "cap_colors", "#2d4a6b"))
			Props.box(hd, Vector3(0.23, 0.09, 0.24), Vector3(0, 0.255, -0.005), cap, 0.04)
			Props.box(hd, Vector3(0.19, 0.012, 0.1), Vector3(0, 0.215, 0.15), cap, 0.005, Vector3(-8, 0, 0))
		4:  # 단발: 턱선까지 둥글게
			Props.box(hd, Vector3(0.235, 0.2, 0.08), Vector3(0, 0.1, -0.09), hair, 0.03)
			for side: float in [-1.0, 1.0]:
				Props.box(hd, Vector3(0.035, 0.19, 0.15), Vector3(side * 0.112, 0.1, -0.01), hair, 0.015)
			Props.box(hd, Vector3(0.21, 0.045, 0.035), Vector3(0, 0.205, 0.1), hair, 0.015, Vector3(-20, 0, 0))
		5:  # 파마: 동글동글
			for i in 14:
				var a := float(i) / 14.0 * TAU
				Props.box(hd, Vector3(0.06, 0.06, 0.06), Vector3(cos(a) * 0.1, (0.172 + 0.015 * sin(a * 3.0)) if capped else (0.2 + 0.03 * sin(a * 3.0)), sin(a) * 0.1 - 0.01), hair, 0.025)
		6:  # 정수리가 휑한 짧은 머리
			Props.box(hd, Vector3(0.2, 0.05, 0.2), Vector3(0, 0.195 if capped else 0.235, -0.005), Props.mi_("skin", skin_c), 0.03)
		7:  # 옆 가르마: 한쪽으로 넘긴 앞머리
			Props.box(hd, Vector3(0.16, 0.045, 0.04), Vector3(0.025, 0.215, 0.095), hair, 0.015, Vector3(-14, 0, -10))
			Props.box(hd, Vector3(0.05, 0.05 if not capped else 0.03, 0.2), Vector3(-0.07, 0.245 if not capped else 0.203, 0.0), hair, 0.02 if not capped else 0.012)
		8:  # 포니테일: 뒤로 묶어 늘어뜨림
			Props.box(hd, Vector3(0.2, 0.03, 0.03), Vector3(0, 0.212, 0.1), hair, 0.012, Vector3(-14, 0, 0))
			Props.cyl(hd, 0.02, 0.03, Vector3(0, 0.19, -0.13), Props.mi_("plastic", str(lk.get("tie_color", "#c0392b"))), Vector3(90, 0, 0), 12)
			Props.box(hd, Vector3(0.05, 0.2, 0.045), Vector3(0, 0.08, -0.15), hair, 0.02, Vector3(10, 0, 0))
		9:  # 아주 짧은 머리 (까까머리)
			Props.box(hd, Vector3(fw + 0.008, 0.05, 0.222), Vector3(0, 0.193 if capped else 0.235, -0.005), hair, 0.03)
		10:  # 비니 (겨울)
			var knit := Props.mi_("sleeve", _pick_color(c, "beanie_colors", "#8a3b36"))
			Props.box(hd, Vector3(0.232, 0.11, 0.242), Vector3(0, 0.255, -0.006), knit, 0.05)
			Props.box(hd, Vector3(0.236, 0.035, 0.246), Vector3(0, 0.2, -0.006), Props.mi_("sleeve", (knit.albedo_color as Color).darkened(0.15)), 0.015)
			Props.cyl(hd, 0.025, 0.04, Vector3(0, 0.32, -0.005), knit, Vector3.ZERO, 12)
		11:  # 벙거지 모자
			var bucket := Props.mi_("sleeve", _pick_color(c, "cap_colors", "#b8a888"))
			Props.box(hd, Vector3(0.22, 0.09, 0.23), Vector3(0, 0.262, -0.005), bucket, 0.045)
			Props.cyl(hd, 0.15, 0.012, Vector3(0, 0.225, -0.005), bucket, Vector3.ZERO, 24)
		12:  # 양갈래 (학생)
			Props.box(hd, Vector3(0.2, 0.035, 0.03), Vector3(0, 0.205, 0.1), hair, 0.012, Vector3(-12, 0, 0))
			for side: float in [-1.0, 1.0]:
				Props.cyl(hd, 0.03, 0.12, Vector3(side * 0.12, 0.1, -0.06), hair, Vector3(0, 0, side * 10.0), 12)
	# 안경: 동그란 / 네모 / 선글라스
	var glasses := str(lk.get("glasses", ""))
	if glasses != "":
		var frame := Props.mi_("plastic_dark", str(lk.get("frame_color", "#1f1f1f")))
		var lens := Props.m("glass_clear") if glasses != "sun" else Props.mi_("plastic_dark", "#1a1a1a")
		if glasses == "heart":
			lens = Props.mi_("plastic", "#e0507a")
			frame = Props.mi_("plastic", "#b02a52")
		for side: float in [-1.0, 1.0]:
			var ex := side * eye_gap
			if glasses == "heart":
				# 하트: 위 동그라미 둘 + 아래 뾰족 (45° 돌린 네모)
				for hs: float in [-1.0, 1.0]:
					Props.cyl(hd, 0.0125, 0.005, Vector3(ex + hs * 0.0105, 0.142, 0.114), lens, Vector3(90, 0, 0), 14)
				Props.box(hd, Vector3(0.026, 0.026, 0.005), Vector3(ex, 0.13, 0.114), lens, 0.002, Vector3(0, 0, 45))
			elif glasses == "round":
				Props.cyl(hd, 0.024, 0.005, Vector3(ex, 0.135, 0.114), lens, Vector3(90, 0, 0), 16)
				Props.cyl(hd, 0.026, 0.004, Vector3(ex, 0.135, 0.113), frame, Vector3(90, 0, 0), 16)
			elif glasses == "horn":
				# 뿔테: 두꺼운 갈색 테, 위가 더 굵음
				Props.box(hd, Vector3(0.05, 0.03, 0.005), Vector3(ex, 0.135, 0.114), lens, 0.003)
				Props.box(hd, Vector3(0.056, 0.012, 0.008), Vector3(ex, 0.153, 0.116), frame, 0.003)
				Props.box(hd, Vector3(0.056, 0.006, 0.007), Vector3(ex, 0.119, 0.116), frame, 0.002)
				for es: float in [-1.0, 1.0]:
					Props.box(hd, Vector3(0.006, 0.036, 0.007), Vector3(ex + es * 0.026, 0.136, 0.116), frame, 0.002)
			else:
				Props.box(hd, Vector3(0.05, 0.034 if glasses == "square" else 0.03, 0.005), Vector3(ex, 0.135, 0.114), lens, 0.003)
				Props.box(hd, Vector3(0.054, 0.006, 0.006), Vector3(ex, 0.153, 0.115), frame, 0.002)
				Props.box(hd, Vector3(0.054, 0.005, 0.006), Vector3(ex, 0.118, 0.115), frame, 0.002)
			Props.box(hd, Vector3(0.005, 0.005, 0.11), Vector3(side * (fw * 0.5 + 0.003), 0.145, 0.06), frame, 0.002)
		Props.box(hd, Vector3(eye_gap * 2.0 - 0.05, 0.005, 0.006), Vector3(0, 0.145, 0.115), frame, 0.002)
	if bool(lk.get("av", false)):
		_build_avatar_acc(hd, body, lk, fw, chin_w, hair, skin_c, nose_front)

	await _build_pause()
	_build_extras(c, hd, body, hair, skin_c)
	await _build_pause()
	if _rng.randf() < 0.22 and age != "elder" and not uniform:
		# 치마
		Props.box(body, Vector3(0.38, 0.3, 0.27), Vector3(0, 0.76, 0), Props.mi_("sleeve", _pick_color(c, "pants_colors", "#2f3640").lightened(0.15)), 0.04)
	if age == "student" and _rng.randf() < 0.5:
		# 후드 모자 (등 뒤로)
		Props.box(body, Vector3(0.24, 0.12, 0.1), Vector3(0, 1.47, -0.12), sleeve, 0.04)
	# 가방: 크로스백 / 에코백(어깨에) / 숄더백
	var bag_kind := str(_look.get("bag", ""))
	if bag_kind != "" and age != "student":
		var leather := Props.mi_("sleeve", _pick_color(c, "bag_colors", "#7a5236"))
		match bag_kind:
			"cross":
				Props.box(body, Vector3(0.03, 0.62, 0.008), Vector3(0, 1.2, 0.118), leather, 0.003, Vector3(0, 0, 38))
				Props.box(body, Vector3(0.03, 0.62, 0.008), Vector3(0, 1.2, -0.118), leather, 0.003, Vector3(0, 0, 38))
				Props.box(body, Vector3(0.05, 0.17, 0.13), Vector3(-0.2, 0.98, 0.0), leather, 0.02)
			"tote":
				var canvas := Props.mi_("sleeve", str(_pick_one(["#e8dcc4", "#d9c8a8", "#c4d0c0", "#f0e6d6"], "#e8dcc4")))
				Props.box(body, Vector3(0.02, 0.36, 0.01), Vector3(0.23, 1.25, 0.05), canvas, 0.003, Vector3(0, 0, -6))
				Props.box(body, Vector3(0.02, 0.36, 0.01), Vector3(0.23, 1.25, -0.05), canvas, 0.003, Vector3(0, 0, -6))
				Props.box(body, Vector3(0.05, 0.3, 0.28), Vector3(0.26, 0.98, 0.0), canvas, 0.01)
			"shoulder":
				Props.box(body, Vector3(0.02, 0.22, 0.01), Vector3(-0.23, 1.32, 0.0), leather, 0.003)
				Props.box(body, Vector3(0.07, 0.14, 0.2), Vector3(-0.25, 1.16, 0.0), leather, 0.025)

	# 종이봉투 (빵을 사면 보임)
	_bag = Node3D.new()
	_bag.position = Vector3(0, -0.72, 0.02)
	_arms[1].add_child(_bag)
	Props.box(_bag, Vector3(0.2, 0.24, 0.11), Vector3(0, -0.06, 0), Props.mi_("kraft"), 0.004)
	_bag.visible = false
	# 쟁반 (매장에서 먹는 손님이 빵을 담아 듦)
	_tray = Node3D.new()
	_tray.position = Vector3(0, -0.66, 0.16)
	_arms[1].add_child(_tray)
	Props.box(_tray, Vector3(0.24, 0.012, 0.3), Vector3.ZERO, Props.mi_("wood"), 0.003)
	Props.box(_tray, Vector3(0.2, 0.002, 0.26), Vector3(0, 0.007, 0), Props.mi_("parchment"), 0.0005)
	_tray.visible = false

	_speech = Label3D.new()
	if Props.font != null:
		_speech.font = Props.font
	_speech.font_size = 44
	_speech.pixel_size = 0.0022
	_speech.outline_size = 12
	_speech.outline_modulate = Color(0, 0, 0, 0.85)
	_speech.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_speech.no_depth_test = true
	_speech.position = Vector3(0, 2.05, 0)
	_speech.visible = false
	add_child(_speech)

	await _build_pause()
	var ot: Dictionary = GameData.section("customers").get("order_tag", {})
	_order_vp = SubViewport.new()
	_order_vp.transparent_bg = true
	_order_vp.size = Vector2i(560, 170)
	_order_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_order_vp)
	_order_panel = PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color("#fff8ec")
	ps.set_corner_radius_all(22)
	ps.set_border_width_all(5)
	ps.set_content_margin_all(0)
	ps.anti_aliasing = true
	_order_panel.add_theme_stylebox_override("panel", ps)
	_order_panel.position = Vector2(4, 4)
	_order_vp.add_child(_order_panel)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 0)
	_order_panel.add_child(hb)
	_order_strip = PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.corner_radius_top_left = 18
	ss.corner_radius_bottom_left = 18
	ss.set_content_margin_all(14)
	_order_strip.add_theme_stylebox_override("panel", ss)
	hb.add_child(_order_strip)
	_order_icon = OrderIcon.new()
	_order_icon.custom_minimum_size = Vector2(104, 104)
	_order_strip.add_child(_order_icon)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 18 if side in ["left", "right"] else 10)
	hb.add_child(pad)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	pad.add_child(vb)
	_order_title = _card_label(vb, int(ot.get("font_size", 52)), Color("#3a2a20"))
	_order_detail = _card_label(vb, int(ot.get("detail_size", 28)), Color("#3a2a20"))
	_order_step = _card_label(vb, int(ot.get("step_size", 26)), Color("#6b5a4c"))
	_order_tag = Sprite3D.new()
	_order_tag.texture = _order_vp.get_texture()
	_order_tag.pixel_size = float(ot.get("pixel_size", 0.00075))
	_order_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_order_tag.no_depth_test = true
	_order_tag.shaded = false
	_order_tag.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_order_tag.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_order_tag.render_priority = 2
	_order_tag.position = Vector3(0, float(ot.get("height", 1.95)), 0)
	_order_tag.visible = false
	add_child(_order_tag)


## 걸을 때 발소리 (플레이어보다 작게)
var _step_from := Vector3.INF
var _step_acc := 0.0
var _step_i := 0
var _bite_t := 1.0


func _footstep(_delta: float) -> void:
	var p := global_position
	if _step_from == Vector3.INF:
		_step_from = p
		return
	_step_acc += Vector2(p.x - _step_from.x, p.z - _step_from.z).length()
	_step_from = p
	if _step_acc >= 0.55:
		_step_acc = 0.0
		_step_i += 1
		Sfx.play_at(self, Sfx.step(_step_i % 4), -28.0, _rng.randf_range(1.0, 1.2))


# ---------------------------------------------------------------- 손님 종류·나이대

func _pick_type() -> void:
	var types := GameData.section("customer_types")
	var rep := float(shop.get("reputation")) / 100.0
	var weights := {}
	var total := 0.0
	for k in types:
		if not (types[k] is Dictionary):
			continue
		var w := float((types[k] as Dictionary).get("chance", 0.0))
		if k == "regular":
			w *= rep * 1.5  # 평판이 높을수록 단골이 자주 온다
		weights[k] = w
		total += w
	var pick := _rng.randf() * total
	for k in weights:
		pick -= float(weights[k])
		if pick <= 0.0:
			ctype = str(k)
			break
	_type_spec = types.get(ctype, {})
	var ages: Dictionary = types.get("ages", {"adult": 1.0})
	var at := 0.0
	for k in ages:
		at += float(ages[k])
	var ap := _rng.randf() * at
	for k in ages:
		ap -= float(ages[k])
		if ap <= 0.0:
			age = str(k)
			break


## 진열대에서 고른 빵을 쟁반에 담아 든다
func _show_tray() -> void:
	_tray.visible = true
	for ch in _tray.get_children():
		if ch.has_meta("bread"):
			ch.queue_free()
	for i in mini(breads.size(), 4):
		var tb := _bread_mesh(breads[i])
		tb.position = Vector3((float(i % 2) - 0.5) * 0.09, 0.012, (float(i / 2) - 0.5) * 0.1)
		tb.rotation.y = PI * 0.5 + _rng.randf_range(-0.2, 0.2)
		tb.set_meta("bread", true)
		_tray.add_child(tb)


## 동작·표정 (매 프레임 _animate 뒤에): 고르며 숙이기·가리키기, 지갑, 인사, 웃음·찡그림
func _animate_detail(delta: float) -> void:
	var k := clampf(delta * 6.0, 0.0, 1.0)
	_browse_t += delta
	var browsing := _state == "browse" or _state == "wait_bread"
	# 몸 숙이기: 고를 때·인사할 때, 어르신은 늘 살짝 굽음
	var pitch := _hunch
	if browsing:
		pitch += 0.05 + 0.02 * sin(_browse_t * 1.3)
	if _bow_t > 0.0:
		_bow_t -= delta
		pitch += 0.2 * sin(clampf(1.0 - _bow_t, 0.0, 1.0) * PI)
	if _body != null and not _sitting:
		_body.rotation.x = lerpf(_body.rotation.x, pitch, k)
	if _head != null:
		var head_pitch := 0.4 if browsing else (0.35 * sin(clampf(1.0 - _bow_t, 0.0, 1.0) * PI) if _bow_t > 0.0 else 0.0)
		_head.rotation.x = lerpf(_head.rotation.x, head_pitch, k)
	# 고를 때 오른손으로 빵을 가리킨다
	if browsing and _arms.size() > 0 and fmod(_browse_t, 3.0) < 1.4:
		_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.25, k)
	# 계산할 때 지갑을 꺼낸다
	if _wallet != null:
		if _wallet_t > 0.0:
			_wallet_t -= delta
			_wallet.visible = true
			if _arms.size() > 0:
				_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.1, k)
		else:
			_wallet.visible = false
	# 표정: 기분(_mood)과 상황으로 고른 표정의 눈·눈썹·입 모양을 부드럽게 따라감
	_mood = lerpf(_mood, _mood_goal, clampf(delta * 3.0, 0.0, 1.0))
	_apply_expression(delta)
	_gestures(delta, browsing)


# ---------------------------------------------------------------- 표정·몸짓

var _blink_closed := false
var forced_expr := ""  ## 비교 화면·테스트용: 정하면 이 표정으로 고정
var look_override: Dictionary = {}  ## 비교 화면용: 겉모습 일부를 고정
var uniform := false  ## 같이 하는 사람: 제빵사 옷이라 벨트·단추·치마·서류가방·넥타이 같은 옷 장식은 빼고 얼굴·체격만 다르게
var unique_look := true  ## false 면 앞 손님과 비슷해도 다시 고르지 않음 (비교 화면에서 같은 얼굴)
var _surprise_t := 0.0
var _wow_t := 0.0
var _nod_t := 0.0
var _watch_t := 0.0
var _sniff_t := 0.0
var _tilt_t := 0.0
var _queue_t := 0.0
var _expr_cur: Dictionary = {}

## 표정 9가지: 눈 크기(ex, ey), 눈썹 안쪽 올림(br, +면 걱정·슬픔, -면 찡그림)·높이(by), 입꼬리(mc, +웃음), 입 벌림(mo), 입 폭(mw), 눈동자 옆보기(px)
const EXPRESSIONS := {
	"neutral": {"ex": 1.0, "ey": 1.0, "br": 0.0, "by": 0.0, "mc": 0.0, "mo": 0.0, "mw": 1.0, "px": 0.0},
	"expect": {"ex": 1.05, "ey": 1.2, "br": 0.08, "by": 0.006, "mc": 0.35, "mo": 0.15, "mw": 1.0, "px": 0.0},
	"wow": {"ex": 1.1, "ey": 1.45, "br": 0.1, "by": 0.013, "mc": 0.7, "mo": 0.85, "mw": 1.15, "px": 0.0},
	"satisfied": {"ex": 1.05, "ey": 0.45, "br": 0.05, "by": 0.005, "mc": 1.0, "mo": 0.1, "mw": 1.2, "px": 0.0},
	"meh": {"ex": 1.0, "ey": 0.8, "br": 0.0, "by": -0.002, "mc": -0.2, "mo": 0.0, "mw": 0.75, "px": 0.35},
	"disappointed": {"ex": 0.95, "ey": 0.75, "br": 0.42, "by": -0.002, "mc": -0.75, "mo": 0.0, "mw": 0.9, "px": 0.0},
	"angry": {"ex": 1.0, "ey": 0.7, "br": -0.5, "by": -0.008, "mc": -0.9, "mo": 0.2, "mw": 1.1, "px": 0.0},
	"surprised": {"ex": 1.15, "ey": 1.55, "br": 0.15, "by": 0.017, "mc": 0.0, "mo": 1.0, "mw": 0.7, "px": 0.0},
	"bored": {"ex": 1.0, "ey": 0.42, "br": -0.05, "by": -0.004, "mc": -0.25, "mo": 0.0, "mw": 0.85, "px": -0.5},
}


## 지금 표정 이름 (기분 + 상황)
func current_expression() -> String:
	if forced_expr != "":
		return forced_expr
	if _surprise_t > 0.0:
		return "surprised"
	if _wow_t > 0.0:
		return "wow"
	if _mood_goal <= -0.9:
		return "angry"
	if _mood_goal <= -0.65:
		return "disappointed"
	if _mood_goal <= -0.3:
		return "meh"
	if _mood_goal >= 0.6:
		return "satisfied"
	if _state == "browse" or _state == "to_display":
		return "expect"
	if (_state == "queue" or _state == "wait_hand" or _state == "wait_bread") and _queue_t > 9.0:
		return "bored"
	return "neutral"


## 표정 이름 하나를 정해 기분을 맞춘다 (밖에서 부를 때)
func feel(name: String) -> void:
	match name:
		"surprised": _surprise_t = 1.2
		"wow": _wow_t = 2.2; _mood_goal = 1.0
		"satisfied": _mood_goal = 1.0
		"meh": _mood_goal = -0.4
		"disappointed": _mood_goal = -0.75
		"angry": _mood_goal = -1.0


func _apply_expression(delta: float) -> void:
	_surprise_t = maxf(_surprise_t - delta, 0.0)
	_wow_t = maxf(_wow_t - delta, 0.0)
	var goal: Dictionary = EXPRESSIONS.get(current_expression(), EXPRESSIONS["neutral"])
	var k := clampf(delta * 8.0, 0.0, 1.0)
	if _expr_cur.is_empty():
		_expr_cur = (EXPRESSIONS["neutral"] as Dictionary).duplicate()
	for key in goal:
		_expr_cur[key] = lerpf(float(_expr_cur.get(key, 0.0)), float(goal[key]), k)
	var e := _expr_cur
	var talking := _speech != null and _speech.visible
	for i in _eyes.size():
		var ey := float(e["ey"]) * (0.12 if _blink_closed else 1.0)
		_eyes[i].scale = Vector3(float(e["ex"]), ey, 1.0)
		var pupil := _eyes[i].get_node_or_null("Pupil") as Node3D
		if pupil != null:
			pupil.position.x = float(e["px"]) * 0.006
	for i in _brows.size():
		var side := -1.0 if i == 0 else 1.0
		_brows[i].rotation.z = -side * float(e["br"]) * 1.5
		_brows[i].position.y = 0.165 + float(e["by"]) * 1.4
	var curve := float(e["mc"]) + _mouth_curve0
	var open := float(e["mo"])
	if talking:
		open = maxf(open, 0.35 + 0.45 * absf(sin(_idle_t * 14.0)))
	if _mouth != null:
		_mouth.scale = Vector3(_mouth_w * float(e["mw"]), (1.0 + open * 1.2) * _mouth_h, 1.0)
		_mouth.position.y = 0.055 + curve * 0.002 - open * 0.004
	if _mouth_in != null:
		_mouth_in.visible = open > 0.12
		_mouth_in.scale = Vector3(clampf(float(e["mw"]) * 0.9, 0.5, 1.3), clampf(open * 1.2, 0.1, 1.3), 1.0)
		_mouth_in.position.y = 0.05 - open * 0.004
	if _mouth_l != null:
		var mw := 0.025 * _mouth_w * float(e["mw"])
		_mouth_l.position = Vector3(-mw, 0.055 + curve * 0.008, 0.107)
		_mouth_r.position = Vector3(mw, 0.055 + curve * 0.008, 0.107)
		_mouth_l.rotation.z = -0.9 * curve
		_mouth_r.rotation.z = 0.9 * curve


## 몸짓: 고를 때 갸웃·냄새 맡기, 오래 기다리면 시계 보기, 만족하면 고개 끄덕이기
func _gestures(delta: float, browsing: bool) -> void:
	if _head == null:
		return
	var k := clampf(delta * 6.0, 0.0, 1.0)
	var waiting := _state == "queue" or _state == "wait_hand" or _state == "wait_bread" or _state == "wait_reserved"
	_queue_t = _queue_t + delta if waiting else 0.0
	# 고르기 시작할 때 냄새 맡기 (고개를 살짝 들고 킁킁)
	if _state == "browse" and _sniff_t <= 0.0 and _browse_t < 0.2:
		_sniff_t = 1.3
	if _sniff_t > 0.0:
		_sniff_t -= delta
		_head.rotation.x = lerpf(_head.rotation.x, -0.18 + 0.05 * sin(_sniff_t * 30.0), k)
	# 고르는 중 가끔 고개를 갸웃
	var tilt_goal := 0.0
	if browsing:
		_tilt_t += delta
		if fmod(_tilt_t, 4.5) > 2.8:
			tilt_goal = 0.2 * (1.0 if int(_tilt_t / 4.5) % 2 == 0 else -1.0)
	_head.rotation.z = lerpf(_head.rotation.z, tilt_goal, k)
	# 오래 기다리면 손목시계를 본다 (왼팔을 들어 올리고 고개를 숙임)
	if waiting and _queue_t > 8.0 and not (_tray.visible or _carry_plate.visible or _bag.visible):
		_watch_t += delta
		if fmod(_watch_t, 7.0) < 1.6 and _arms.size() > 1:
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -1.5, k)
			_arms[1].rotation.z = lerpf(_arms[1].rotation.z, 0.5, k)
			_head.rotation.x = lerpf(_head.rotation.x, 0.45, k)
		elif _arms.size() > 1:
			_arms[1].rotation.z = lerpf(_arms[1].rotation.z, 0.0, k)
	elif _arms.size() > 1:
		_arms[1].rotation.z = lerpf(_arms[1].rotation.z, 0.0, k)
	# 만족하면 고개를 두 번 끄덕
	if _nod_t > 0.0:
		_nod_t -= delta
		_head.rotation.x = 0.22 * maxf(sin(_nod_t * 12.0), 0.0)


## 나이대·종류에 따른 겉모습 (몸을 만든 뒤 덧붙임)
## 같이 하기 꾸미기 악세서리 (수염·머리 장식·귀걸이·얼굴·목·마스크). 제빵 모자 띠는 y 0.22 위라 머리 장식은 그 아래에.
## 머리카락이 옆을 덮는 모양(긴·단발·파마)은 장식·귀걸이를 머리카락 바깥에 붙여 파묻히거나 뚫고 나오지 않게.
func _build_avatar_acc(hd: Node3D, body: Node3D, lk: Dictionary, fw: float, chin_w: float, hair: Material, skin_c: Color, nose_front: float) -> void:
	var style := int(lk.get("hair", 0))
	# 귀 높이(y 0.03~0.1)에서 머리카락 바깥 x
	var side_out := fw * 0.5 + 0.017
	match style:
		1: side_out = 0.128
		4: side_out = 0.132
	# 머리 장식 높이(y 0.17~0.2)에서 머리카락 바깥 x
	var top_out := fw * 0.5 + 0.016
	match style:
		1: top_out = maxf(top_out, 0.128)
		4: top_out = maxf(top_out, 0.132)
		5: top_out = 0.135
	# 수염
	var bk := str(lk.get("beard_kind", ""))
	match bk:
		"mustache":
			Props.box(hd, Vector3(0.05, 0.012, 0.01), Vector3(0, 0.072, 0.11), hair, 0.004)
		"mustache_thin":
			Props.box(hd, Vector3(0.046, 0.006, 0.008), Vector3(0, 0.073, 0.11), hair, 0.002)
		"mustache_thick":
			Props.box(hd, Vector3(0.062, 0.02, 0.014), Vector3(0, 0.07, 0.111), hair, 0.007)
		"mustache_curl":
			Props.box(hd, Vector3(0.036, 0.012, 0.01), Vector3(0, 0.072, 0.111), hair, 0.004)
			for sd: float in [-1.0, 1.0]:
				Props.box(hd, Vector3(0.022, 0.008, 0.008), Vector3(sd * 0.025, 0.077, 0.11), hair, 0.003, Vector3(0, 0, sd * 35.0))
				Props.cyl(hd, 0.006, 0.008, Vector3(sd * 0.036, 0.086, 0.11), hair, Vector3(90, 0, 0), 10)
		"goatee":
			Props.box(hd, Vector3(0.036, 0.036, 0.016), Vector3(0, 0.012, 0.102), hair, 0.01)
			Props.box(hd, Vector3(0.044, 0.01, 0.008), Vector3(0, 0.072, 0.11), hair, 0.003)
		"full":
			Props.box(hd, Vector3(chin_w * 0.9, 0.04, 0.02), Vector3(0, 0.025, 0.1), hair, 0.012)
			Props.box(hd, Vector3(0.05, 0.012, 0.01), Vector3(0, 0.072, 0.11), hair, 0.004)
			for sd: float in [-1.0, 1.0]:
				Props.box(hd, Vector3(0.018, 0.075, 0.045), Vector3(sd * (fw * 0.5 - 0.002), 0.07, 0.03), hair, 0.008)  # 구레나룻 (귀 앞)
	# 머리 장식 (왼쪽 옆머리, 모자 띠 아래)
	var hc := Props.mi_("plastic", str(lk.get("head_c", "#d9534f")))
	var hx := -(top_out + 0.004)
	match str(lk.get("head_acc", "")):
		"ribbon":
			var rb := Node3D.new()
			rb.position = Vector3(hx, 0.185, 0.0)
			rb.rotation_degrees = Vector3(0, -90, 0)
			hd.add_child(rb)
			for sd: float in [-1.0, 1.0]:
				Props.box(rb, Vector3(0.036, 0.03, 0.008), Vector3(sd * 0.02, 0, 0), hc, 0.006, Vector3(0, 0, sd * 12.0))
				Props.box(rb, Vector3(0.01, 0.026, 0.006), Vector3(sd * 0.012, -0.022, -0.001), hc, 0.002, Vector3(0, 0, sd * 20.0))  # 늘어진 끈
			Props.box(rb, Vector3(0.014, 0.016, 0.012), Vector3.ZERO, Props.mi_("plastic", Color(str(lk.get("head_c", "#d9534f"))).darkened(0.18)), 0.004)
		"pin":
			for k in 2:
				Props.box(hd, Vector3(0.006, 0.006, 0.05), Vector3(hx, 0.182 - k * 0.014, 0.03), hc, 0.002, Vector3(0, 0, 0) + Vector3(-18.0, 0, 0))
		"flower":
			var fl := Node3D.new()
			fl.position = Vector3(hx, 0.185, 0.02)
			fl.rotation_degrees = Vector3(0, 0, 90)
			hd.add_child(fl)
			for i in 5:
				var a := float(i) / 5.0 * TAU
				Props.cyl(fl, 0.009, 0.005, Vector3(cos(a) * 0.011, 0, sin(a) * 0.011), hc, Vector3.ZERO, 10)
			Props.cyl(fl, 0.006, 0.007, Vector3.ZERO, Props.mi_("plastic", "#f2c14e"), Vector3.ZERO, 10)
	# 귀걸이 (귀 아래, 머리카락이 덮으면 그 바깥에)
	var ear_kind := str(lk.get("ear_acc", ""))
	if ear_kind != "":
		var gold := Props.mi_("steel", "#d8b45a")
		for sd: float in [-1.0, 1.0]:
			var ex := sd * maxf(fw * 0.5 + 0.006, side_out - 0.006 if style in [1, 4] else 0.0)
			match ear_kind:
				"stud":
					Props.cyl(hd, 0.006, 0.006, Vector3(ex + sd * 0.004, 0.076, -0.002), gold, Vector3(0, 0, 90), 10)
				"hoop":
					Props.cyl(hd, 0.014, 0.003, Vector3(ex + sd * 0.004, 0.062, -0.002), gold, Vector3(0, 0, 90), 16)
					Props.cyl(hd, 0.011, 0.004, Vector3(ex + sd * 0.004, 0.062, -0.002), Props.mi_("skin", skin_c), Vector3(0, 0, 90), 16)
				"pearl":
					Props.cyl(hd, 0.002, 0.012, Vector3(ex + sd * 0.004, 0.07, -0.002), gold, Vector3.ZERO, 6)
					Props.cyl(hd, 0.008, 0.012, Vector3(ex + sd * 0.004, 0.058, -0.002), Props.mi_("plastic_white", "#f6f1e6"), Vector3.ZERO, 12)
	# 얼굴 장식
	match str(lk.get("mark", "")):
		"bandage":
			var bd := Props.mi_("paper", "#e8c8a0")
			Props.box(hd, Vector3(0.036, 0.013, 0.004), Vector3(0.058, 0.088, 0.109), bd, 0.003, Vector3(0, 0, 18))
			Props.box(hd, Vector3(0.012, 0.011, 0.002), Vector3(0.058, 0.088, 0.1115), Props.mi_("paper", "#f4e2c8"), 0.002, Vector3(0, 0, 18))
		"flour":
			Props.box(hd, Vector3(0.016, 0.012, 0.003), Vector3(0.002, 0.092, nose_front + 0.001), Props.mi_("plastic_white", "#fbfaf4"), 0.004)
		"flour_cheek":
			Props.box(hd, Vector3(0.026, 0.016, 0.003), Vector3(-0.058, 0.09, 0.108), Props.mi_("plastic_white", "#fbfaf4"), 0.006, Vector3(0, 0, -15))
			Props.box(hd, Vector3(0.012, 0.01, 0.003), Vector3(-0.042, 0.077, 0.108), Props.mi_("plastic_white", "#fbfaf4"), 0.004)
	# 위생 마스크 (코·입을 덮음, 귀에 끈)
	if bool(lk.get("mask", false)):
		var mk := Props.mi_("paper", "#eef2f4")
		var front := nose_front + 0.006
		Props.box(hd, Vector3(fw * 0.8, 0.082, front - 0.096), Vector3(0, 0.075, (front + 0.096) * 0.5), mk, 0.018)
		for sd: float in [-1.0, 1.0]:
			Props.box(hd, Vector3(0.004, 0.005, 0.11), Vector3(sd * (fw * 0.5 + 0.002), 0.095, 0.05), mk, 0.001, Vector3(8, 0, 0))
	# 목: 스카프 / 나비넥타이 (몸에 붙음, 키에 맞춰 같이 커짐)
	var nc := Props.mi_("sleeve", str(lk.get("neck_c", "#d9534f")))
	match str(lk.get("neck", "")):
		"scarf":
			Props.box(body, Vector3(0.2, 0.06, 0.19), Vector3(0, 1.465, 0), nc, 0.025)
			Props.box(body, Vector3(0.055, 0.16, 0.02), Vector3(0.05, 1.37, 0.118), nc, 0.01, Vector3(0, 0, -6))
		"bowtie":
			for sd: float in [-1.0, 1.0]:
				Props.box(body, Vector3(0.036, 0.03, 0.012), Vector3(sd * 0.02, 1.43, 0.116), nc, 0.006, Vector3(0, 0, sd * -10.0))
			Props.box(body, Vector3(0.014, 0.016, 0.014), Vector3(0, 1.43, 0.118), Props.mi_("sleeve", Color(str(lk.get("neck_c", "#d9534f"))).darkened(0.2)), 0.004)


func _build_extras(c: Dictionary, hd: Node3D, body: Node3D, hair: Material, skin_c: Color) -> void:
	var lip := Props.mi_("skin", skin_c.darkened(0.4).lerp(Color("#9a3f3a"), 0.45))
	# 입꼬리 (웃으면 올라가고 찡그리면 내려감)
	for side: float in [-1.0, 1.0]:
		var corner := Node3D.new()
		corner.position = Vector3(side * 0.025, 0.055, 0.106)
		hd.add_child(corner)
		Props.box(corner, Vector3(0.02, 0.011, 0.008), Vector3(side * 0.009, 0, 0), lip, 0.003)
		if side < 0.0:
			_mouth_l = corner
		else:
			_mouth_r = corner
	# 지갑 (계산할 때 오른손에)
	_wallet = Node3D.new()
	_wallet.position = Vector3(0, -0.66, 0.05)
	_arms[0].add_child(_wallet)
	Props.box(_wallet, Vector3(0.1, 0.02, 0.07), Vector3.ZERO, Props.mi_("rubber", ["#5a3a24", "#1f1f1f", "#8a2a2a"][_rng.randi() % 3]), 0.006)
	_wallet.visible = false
	# 커피 (받으면 왼손에)
	_cup = Node3D.new()
	_cup.position = Vector3(0, -0.66, 0.06)
	_arms[0].add_child(_cup)
	Props.cyl(_cup, 0.038, 0.1, Vector3(0, 0.03, 0), Props.mi_("paper", "#f4efe4"), Vector3.ZERO, 16)
	Props.cyl(_cup, 0.04, 0.012, Vector3(0, 0.085, 0), Props.mi_("plastic_dark"), Vector3.ZERO, 16)
	Props.cyl(_cup, 0.039, 0.035, Vector3(0, 0.035, 0), Props.mi_("kraft"), Vector3.ZERO, 16)
	_cup.visible = false
	# 접시 (매장 손님이 받아 듦)
	_carry_plate = Node3D.new()
	_carry_plate.position = Vector3(0, -0.66, 0.16)
	_arms[1].add_child(_carry_plate)
	Props.cyl(_carry_plate, 0.11, 0.008, Vector3.ZERO, Props.mi_("plastic_white"), Vector3.ZERO, 28)
	_carry_plate.visible = false
	match age:
		"student":
			# 책가방 (등)
			var bag_c := Props.mi_("sleeve", ["#2d4a6b", "#7a2e2e", "#3d6b4a", "#d9822b"][_rng.randi() % 4])
			Props.box(body, Vector3(0.3, 0.36, 0.13), Vector3(0, 1.18, -0.17), bag_c, 0.04)
			Props.box(body, Vector3(0.22, 0.12, 0.04), Vector3(0, 1.08, -0.245), bag_c, 0.02)
			for side: float in [-1.0, 1.0]:
				Props.box(body, Vector3(0.035, 0.36, 0.015), Vector3(side * 0.1, 1.24, 0.115), bag_c, 0.005)
		"elder":
			_hunch = 0.06
			# 지팡이 (왼손)
			var cane := Node3D.new()
			cane.position = Vector3(0, -0.62, 0.02)
			_arms[1].add_child(cane)
			Props.cyl(cane, 0.012, 0.78, Vector3(0, -0.36, 0.05), Props.mi_("wood", "#4a2e1c"), Vector3(-6, 0, 0), 10)
			Props.box(cane, Vector3(0.025, 0.025, 0.1), Vector3(0, 0.02, 0.03), Props.mi_("wood", "#4a2e1c"), 0.01)
			# 흰머리 띠
			Props.box(hd, Vector3(0.224, 0.03, 0.236), Vector3(0, 0.2, -0.005), Props.mi_("sleeve", "#d8d4cc"), 0.012)
		"adult":
			if (ctype == "hurry" or _rng.randf() < 0.3) and not uniform:
				# 서류가방 (왼손) + 넥타이
				var case_n := Node3D.new()
				case_n.position = Vector3(0, -0.7, 0)
				_arms[1].add_child(case_n)
				Props.box(case_n, Vector3(0.32, 0.22, 0.07), Vector3(0, -0.1, 0), Props.mi_("rubber", "#2b2420"), 0.01)
				Props.box(case_n, Vector3(0.08, 0.03, 0.02), Vector3(0, 0.025, 0), Props.mi_("rubber", "#2b2420"), 0.006)
				Props.box(body, Vector3(0.04, 0.26, 0.01), Vector3(0, 1.3, 0.114), Props.mi_("sleeve", ["#7a2e2e", "#2d4a6b", "#3d3d3d"][_rng.randi() % 3]), 0.004)
	# 단골은 가게 쿠폰 도장 카드를 목에 (작은 표시)
	if ctype == "regular":
		Props.box(body, Vector3(0.06, 0.04, 0.006), Vector3(0.1, 1.33, 0.115), Props.mi_("plastic", "#d9822b"), 0.004)


func _card_label(parent: Node, size: int, col: Color) -> Label:
	var l := Label.new()
	if Props.font != null:
		l.add_theme_font_override("font", Props.font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


## 주문 카드 왼쪽 아이콘: 포장이면 종이봉투, 매장이면 접시 위 빵
class OrderIcon extends Control:
	var eat := false

	func _draw() -> void:
		var s := size
		var w := Color.WHITE
		if not eat:
			# 종이봉투: 몸통 + 접힌 윗단 + 손잡이
			var bw := s.x * 0.62
			var bh := s.y * 0.58
			var x0 := (s.x - bw) * 0.5
			var y0 := s.y * 0.34
			draw_arc(Vector2(s.x * 0.5, y0 + 2.0), bw * 0.24, PI, TAU, 20, w, 6.0, true)
			draw_rect(Rect2(x0, y0, bw, bh), w)
			draw_rect(Rect2(x0, y0, bw, bh * 0.16), Color(1, 1, 1, 0.75))
			draw_line(Vector2(x0, y0 + bh * 0.16), Vector2(x0 + bw, y0 + bh * 0.16), Color(0, 0, 0, 0.18), 3.0)
			# 봉투 속 빵 한 개가 살짝 보임
			draw_set_transform(Vector2(s.x * 0.5, y0 + bh * 0.6), 0.0, Vector2(1.0, 0.55))
			draw_circle(Vector2.ZERO, bw * 0.22, Color(0, 0, 0, 0.16))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			# 접시 (타원 두 겹) + 위에 빵 + 옆에 포크
			draw_set_transform(Vector2(s.x * 0.5, s.y * 0.62), 0.0, Vector2(1.0, 0.42))
			draw_circle(Vector2.ZERO, s.x * 0.42, w)
			draw_circle(Vector2.ZERO, s.x * 0.3, Color(0, 0, 0, 0.12))
			draw_set_transform(Vector2(s.x * 0.5, s.y * 0.53), -0.25, Vector2(1.0, 0.5))
			draw_circle(Vector2.ZERO, s.x * 0.22, w)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			draw_line(Vector2(s.x * 0.5 - s.x * 0.1, s.y * 0.5), Vector2(s.x * 0.5 + s.x * 0.1, s.y * 0.47), Color(0, 0, 0, 0.18), 3.0)
			# 김 세 줄
			for i in 3:
				var x := s.x * (0.36 + 0.14 * float(i))
				draw_line(Vector2(x, s.y * 0.14), Vector2(x + 4.0, s.y * 0.3), w, 4.0, true)


# ---------------------------------------------------------------- 멀티 (방장 화면 따라 하기)

const _NET_COLORS := ["shirt_c", "pants_c", "skin", "hair_c", "jacket_c"]


## 겉모습을 보낼 수 있게 (색은 글자로)
static func look_to_net(lk: Dictionary) -> Dictionary:
	var out := {}
	for k in lk:
		var v: Variant = lk[k]
		out[k] = "#" + (v as Color).to_html(false) if v is Color else v
	return out


static func look_from_net(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		var v: Variant = d[k]
		if _NET_COLORS.has(str(k)):
			out[k] = Color(str(v))
		elif str(k) == "hair":
			out[k] = int(v)
		else:
			out[k] = v
	return out


static func _r(v: float) -> float:
	return snappedf(v, 0.01)


## 방장: 이 손님 지금 모습 (10번/초 보냄)
func net_state() -> Dictionary:
	var small: Array = []
	for b in breads:
		var bd: Dictionary = b if b is Dictionary else {}
		small.append({"recipe_id": str(bd.get("recipe_id", "")), "cheese_g": float(bd.get("cheese_g", 0.0)), "sausage_g": float(bd.get("sausage_g", 0.0)), "brush": float(bd.get("brush", 0.0)), "baked_sec": _r(float(bd.get("baked_sec", 30.0)))})
	var p := global_position
	return {
		"id": net_id, "p": [_r(p.x), _r(p.y), _r(p.z)], "y": _r(rotation.y), "st": _state, "sit": _sitting,
		"tray": _tray != null and _tray.visible, "bag": _bag != null and _bag.visible,
		"plate": _carry_plate != null and _carry_plate.visible, "tplate": _plate != null and is_instance_valid(_plate),
		"b": small, "need": _need, "eat": eat_in, "dr": _drink, "res": not reservation.is_empty(),
		"front": is_instance_valid(shop) and shop.call("front_customer_ready") == self,
		"say": [say_count, _speech.text if _speech != null else ""], "mood": _r(_mood_goal),
	}


## 방장이 처음 보낼 때 같이 보내는 겉모습
func net_spawn_info() -> Dictionary:
	return {"seed": seed_value, "ctype": ctype, "age": age, "look": look_to_net(_look)}


## 들어온 사람: 받은 모습 적용
func apply_net(d: Dictionary) -> void:
	var pa: Array = d.get("p", [0, 0, 0])
	_net_pos = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	_net_yaw = float(d.get("y", 0.0))
	if not _net_has:
		_net_has = true
		global_position = _net_pos
		rotation.y = _net_yaw
	_state = str(d.get("st", _state))
	var was_tray := _tray.visible
	breads = d.get("b", [])
	_need = d.get("need", [])
	eat_in = bool(d.get("eat", false))
	_drink = bool(d.get("dr", false))
	_net_front = bool(d.get("front", false))
	_mood_goal = float(d.get("mood", 0.0))
	_tray.visible = bool(d.get("tray", false))
	if _tray.visible and not was_tray:
		_show_tray()
	_bag.visible = bool(d.get("bag", false))
	var want_plate := bool(d.get("plate", false))
	if want_plate and not _carry_plate.visible:
		_show_plate()
	_carry_plate.visible = want_plate
	var sit := bool(d.get("sit", false))
	if sit != _sitting:
		_sitting = sit
		if _col != null:
			_col.disabled = sit
	var tplate := bool(d.get("tplate", false))
	if tplate and (_plate == null or not is_instance_valid(_plate)):
		_plate = Node3D.new()
		_plate.position = Vector3(0, float(shop.call("cfg").get("table_top_y", 0.755)), 0.3)
		add_child(_plate)
		Props.cyl(_plate, 0.11, 0.008, Vector3.ZERO, Props.mi_("plastic_white"), Vector3.ZERO, 32)
		for mi in preload("res://scripts/service.gd").fill_plate(_plate, breads, 0.004):
			_plate_breads.append(mi)
	elif not tplate and _plate != null and is_instance_valid(_plate):
		_plate.queue_free()
		_plate = null
		_plate_breads.clear()
	var sy: Array = d.get("say", [])
	if sy.size() == 2 and int(sy[0]) != _net_say:
		var first := _net_say < 0
		_net_say = int(sy[0])
		if not first and str(sy[1]) != "":
			say(str(sy[1]))


func _puppet_process(delta: float) -> void:
	_update_order_tag()
	var to := _net_pos - global_position
	to.y = 0.0
	var moving := to.length() > 0.03
	if to.length() > 2.5:
		global_position = _net_pos
	else:
		var before := global_position
		global_position = global_position.lerp(_net_pos, clampf(delta * 8.0, 0.0, 1.0))
		_walk_phase += (global_position - before).length() * 5.5
	rotation.y = lerp_angle(rotation.y, _net_yaw, clampf(delta * 8.0, 0.0, 1.0))
	_animate(delta, moving)
	_animate_detail(delta)
	_footstep(delta)
	if _speech_time > 0.0:
		_speech_time -= delta
		_speech.modulate.a = clampf(_speech_time / 0.5, 0.0, 1.0)
		if _speech_time <= 0.0:
			_speech.visible = false
