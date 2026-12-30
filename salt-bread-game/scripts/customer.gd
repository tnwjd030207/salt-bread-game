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
var _wallet: Node3D
var _wallet_t := 0.0
var _bow_t := 0.0
var _browse_t := 0.0
var _hunch := 0.0
var _carry_plate: Node3D
var _cup: Node3D
var _say_later := ""


func _ready() -> void:
	_rng.seed = seed_value
	sync_to_physics = false
	set_meta("fixture_name", "손님")
	var c: Dictionary = shop.call("cfg")
	_pick_type()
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
	likes_cheese = _rng.randf() < float(shop.call("cfg").get("cheese_fan_chance", 0.4))
	eat_in = _rng.randf() < float(c.get("eat_in_chance", 0.4))
	_drink = bool(shop.call("owns", "coffee_machine")) and _rng.randf() < float(GameData.section("coffee").get("drink_chance", 0.4))
	if not reservation.is_empty():
		eat_in = false
		_drink = false
		ctype = "normal"
	set_meta("logic", self)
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
	var t := "빵 %d개" % breads.size()
	if _drink:
		t += " + 아메리카노"
	return t


## 플레이어가 물건을 들고 손님을 볼 때 (player.gd 가 meta "logic" 으로 부름)
func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held == null or not (held as Node).has_meta("service_kind"):
		return ""
	if _state != "wait_hand" and _state != "to_pickup":
		return ""
	return "클릭: 건네기"


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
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
	var good: Array = GameData.section("reactions").get("good", [])
	_mood_goal = 1.0 if good.has(_review_lines[0]) else -0.8


## 접시를 받아 들고 자리로 (접시에 산 빵 모형)
func _show_plate() -> void:
	_carry_plate.visible = true
	for ch in _carry_plate.get_children():
		if ch.has_meta("bread"):
			ch.queue_free()
	for i in mini(breads.size(), 3):
		var tb := _bread_mesh(breads[i])
		tb.position = Vector3((float(i) - 1.0) * 0.065, 0.012, 0)
		tb.rotation.y = PI * 0.5
		tb.set_meta("bread", true)
		_carry_plate.add_child(tb)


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
	_speech.text = line
	_speech.visible = true
	_speech_time = 5.0


# ---------------------------------------------------------------- 움직임

func _physics_process(delta: float) -> void:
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
	var n := mini(breads.size(), 3)
	for i in n:
		var mi := _bread_mesh(breads[i])
		mi.position = Vector3((float(i) - float(n - 1) * 0.5) * 0.06, 0.004, 0.0)
		mi.rotation.y = PI * 0.5 + _rng.randf_range(-0.3, 0.3)
		_plate.add_child(mi)
		_plate_breads.append(mi)
	_eat_total = float(shop.call("cfg").get("eat_sec_per_bread", 7.0)) * float(maxi(n, 1))
	_timer = _eat_total
	_review_wait = float(shop.call("cfg").get("review_after_sec", 2.5))


## 산 빵 하나의 작은 모형 (구운 색 그대로)
func _bread_mesh(info_v: Variant) -> MeshInstance3D:
	var info: Dictionary = info_v if info_v is Dictionary else {}
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DoughScript.bake_color(float(info.get("baked_sec", 30.0)))
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	var mi := MeshInstance3D.new()
	mi.mesh = DoughScript._log_mesh(0.022, 0.1, 3.0)
	mi.material_override = mat
	mi.scale = Vector3.ONE * 0.6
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
	# 먹고 간 테이블 얼룩 (data table_after_meal, 기본 0: 테이블 얼룩은 하루 동안 조금씩 랜덤으로)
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


func _try_take(first: bool = true) -> void:
	var display: Node = shop.call("display")
	var got: Array = display.call("take_for_customer", _want, likes_cheese) if display != null else []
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
	for e in _eyes:
		e.scale.y = 0.15 if closed else 1.0
	# 말할 때 입이 움직인다
	if _mouth != null:
		var talking := _speech != null and _speech.visible
		_mouth.scale.y = (1.0 + 1.8 * absf(sin(_idle_t * 14.0))) if talking else 1.0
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


func _build_body(c: Dictionary) -> void:
	var shirt_c := _pick_color(c, "shirt_colors", "#5b7aa6")
	var shirt := Props.mi_("sleeve", shirt_c)
	var pants := Props.mi_("sleeve", _pick_color(c, "pants_colors", "#2f3640"))
	var skin_c := _pick_color(c, "skin_colors", "#e8c3a4")
	var skin := Props.mi_("skin", skin_c)
	var hair_c := _pick_color(c, "hair_colors", "#2a2a2a")
	if age == "elder":
		hair_c = Color(["#b9b4ad", "#d8d4cc", "#8f8a84", "#e6e2da"][_rng.randi() % 4])
	var hair := Props.mi_("sleeve", hair_c)
	var shoe := Props.mi_("rubber", _pick_color(c, "shoe_colors", "#3a3a3a"))
	var sole := Props.mi_("plastic_white")
	var dark := Props.mi_("plastic_dark")
	var lip := Props.mi_("skin", skin_c.darkened(0.25).lerp(Color("#b5615a"), 0.35))
	var has_jacket := _rng.randf() < float(c.get("jacket_chance", 0.45))
	var jacket := Props.mi_("sleeve", _pick_color(c, "jacket_colors", "#6b5a48"))
	var short_sleeve := not has_jacket and _rng.randf() < 0.35
	var height := _rng.randf_range(0.94, 1.06)
	if age == "student":
		height = _rng.randf_range(0.88, 0.97)
	elif age == "elder":
		height = _rng.randf_range(0.9, 1.0)
	_height = height
	var build := _rng.randf_range(0.92, 1.1)  # 체격 (옆으로)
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
	if _rng.randf() < 0.4:
		Props.box(body, Vector3(0.345, 0.035, 0.21), Vector3(0, 0.89, 0), Props.mi_("rubber", "#3a2a20"), 0.01)  # 벨트
		Props.box(body, Vector3(0.04, 0.03, 0.01), Vector3(0, 0.89, 0.107), Props.mi_("steel"), 0.003)
	Props.box(body, Vector3(0.16, 0.035, 0.15), Vector3(0, 1.44, 0), shirt, 0.015)
	if has_jacket:
		# 앞이 열린 겉옷: 양옆·뒤를 덮고 가운데로 안쪽 옷이 보인다
		for side: float in [-1.0, 1.0]:
			Props.box(body, Vector3(0.14, 0.62, 0.235), Vector3(side * 0.13, 1.14, 0), jacket, 0.05)
			Props.box(body, Vector3(0.05, 0.2, 0.01), Vector3(side * 0.085, 1.34, 0.118), jacket, 0.005, Vector3(0, 0, side * 18.0))  # 옷깃
		Props.box(body, Vector3(0.39, 0.62, 0.04), Vector3(0, 1.14, -0.1), jacket, 0.02)
	elif _rng.randf() < 0.35:
		# 셔츠 단추·주머니
		for k in 3:
			Props.box(body, Vector3(0.012, 0.012, 0.006), Vector3(0, 1.36 - k * 0.12, 0.112), Props.mi_("plastic_white"), 0.003)
		Props.box(body, Vector3(0.08, 0.07, 0.006), Vector3(0.09, 1.3, 0.112), Props.mi_("sleeve", shirt_c.darkened(0.12)), 0.004)
	if _rng.randf() < float(c.get("scarf_chance", 0.15)):
		var scarf := Props.mi_("sleeve", _pick_color(c, "scarf_colors", "#b04a3a"))
		Props.box(body, Vector3(0.2, 0.07, 0.19), Vector3(0, 1.47, 0), scarf, 0.03)
		Props.box(body, Vector3(0.06, 0.22, 0.02), Vector3(0.06, 1.35, 0.115), scarf, 0.01)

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

	# 머리: 고개를 돌릴 수 있게 따로
	Props.cyl(body, 0.048, 0.08, Vector3(0, 1.49, 0), skin)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.53, 0)
	body.add_child(_head)
	var hd := _head
	Props.box(hd, Vector3(0.2, 0.245, 0.215), Vector3(0, 0.115, 0), skin, 0.075)
	Props.box(hd, Vector3(0.17, 0.06, 0.19), Vector3(0, 0.015, 0.01), skin, 0.03)  # 턱
	for side: float in [-1.0, 1.0]:
		Props.box(hd, Vector3(0.025, 0.06, 0.04), Vector3(side * 0.104, 0.11, -0.005), skin, 0.012)  # 귀
		# 눈: 흰자 + 눈동자, 눈썹
		var eye := Node3D.new()
		eye.position = Vector3(side * 0.048, 0.135, 0.107)
		hd.add_child(eye)
		Props.box(eye, Vector3(0.032, 0.02, 0.006), Vector3.ZERO, Props.mi_("plastic_white"), 0.004)
		Props.box(eye, Vector3(0.016, 0.018, 0.006), Vector3(0, -0.001, 0.003), dark, 0.004)
		_eyes.append(eye)
		var brow := Node3D.new()
		brow.position = Vector3(side * 0.048, 0.165, 0.106)
		hd.add_child(brow)
		Props.box(brow, Vector3(0.038, 0.009, 0.008), Vector3.ZERO, hair, 0.003, Vector3(0, 0, -side * _rng.randf_range(-6.0, 10.0)))
		_brows.append(brow)
		if _rng.randf() < 0.5:
			Props.box(hd, Vector3(0.03, 0.018, 0.004), Vector3(side * 0.06, 0.085, 0.106), Props.mi_("skin", skin_c.lerp(Color("#e08a7a"), 0.35)), 0.006)  # 볼
	Props.box(hd, Vector3(0.026, 0.045, 0.028), Vector3(0, 0.1, 0.115), skin, 0.01)  # 코
	_mouth = Props.box(hd, Vector3(0.05, 0.012, 0.008), Vector3(0, 0.055, 0.106), lip, 0.004)

	# 머리 모양 (짧은 머리 / 긴 머리 / 묶은 머리 / 모자)
	var style := _rng.randi_range(0, 5)
	if age == "elder" and _rng.randf() < 0.4:
		style = 6
	Props.box(hd, Vector3(0.218, 0.075, 0.232), Vector3(0, 0.235, -0.005), hair, 0.035)  # 정수리
	Props.box(hd, Vector3(0.218, 0.17, 0.05), Vector3(0, 0.16, -0.098), hair, 0.02)  # 뒤
	for side: float in [-1.0, 1.0]:
		Props.box(hd, Vector3(0.02, 0.1, 0.12), Vector3(side * 0.104, 0.18, -0.04), hair, 0.008)  # 옆
	match style:
		0:  # 짧은 머리 + 앞머리 살짝
			Props.box(hd, Vector3(0.2, 0.035, 0.03), Vector3(0, 0.205, 0.1), hair, 0.012, Vector3(-12, 0, 0))
		1:  # 긴 머리: 어깨까지
			Props.box(hd, Vector3(0.23, 0.32, 0.06), Vector3(0, 0.03, -0.1), hair, 0.025)
			for side: float in [-1.0, 1.0]:
				Props.box(hd, Vector3(0.03, 0.26, 0.1), Vector3(side * 0.11, 0.05, -0.03), hair, 0.012)
			Props.box(hd, Vector3(0.21, 0.05, 0.03), Vector3(0, 0.21, 0.1), hair, 0.015)
		2:  # 묶은 머리: 뒤통수 똥머리
			Props.cyl(hd, 0.055, 0.06, Vector3(0, 0.22, -0.13), hair, Vector3(90, 0, 0), 16)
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
				Props.box(hd, Vector3(0.06, 0.06, 0.06), Vector3(cos(a) * 0.1, 0.2 + 0.03 * sin(a * 3.0), sin(a) * 0.1 - 0.01), hair, 0.025)
		6:  # 정수리가 휑한 짧은 머리
			Props.box(hd, Vector3(0.2, 0.05, 0.2), Vector3(0, 0.235, -0.005), Props.mi_("skin", skin_c), 0.03)
	if _rng.randf() < float(c.get("glasses_chance", 0.25)):
		var frame := Props.mi_("plastic_dark")
		for side: float in [-1.0, 1.0]:
			Props.box(hd, Vector3(0.05, 0.034, 0.005), Vector3(side * 0.048, 0.135, 0.114), Props.m("glass_clear"), 0.003)
			Props.box(hd, Vector3(0.054, 0.006, 0.006), Vector3(side * 0.048, 0.153, 0.115), frame, 0.002)
			Props.box(hd, Vector3(0.054, 0.005, 0.006), Vector3(side * 0.048, 0.118, 0.115), frame, 0.002)
			Props.box(hd, Vector3(0.005, 0.005, 0.11), Vector3(side * 0.103, 0.145, 0.06), frame, 0.002)
		Props.box(hd, Vector3(0.02, 0.005, 0.006), Vector3(0, 0.145, 0.115), frame, 0.002)

	_build_extras(c, hd, body, hair, skin_c)
	if _rng.randf() < 0.22 and age != "elder":
		# 치마
		Props.box(body, Vector3(0.38, 0.3, 0.27), Vector3(0, 0.76, 0), Props.mi_("sleeve", _pick_color(c, "pants_colors", "#2f3640").lightened(0.15)), 0.04)
	if age == "student" and _rng.randf() < 0.5:
		# 후드 모자 (등 뒤로)
		Props.box(body, Vector3(0.24, 0.12, 0.1), Vector3(0, 1.47, -0.12), sleeve, 0.04)
	# 크로스백
	if _rng.randf() < float(c.get("bag_chance", 0.3)):
		var leather := Props.mi_("sleeve", _pick_color(c, "bag_colors", "#7a5236"))
		Props.box(body, Vector3(0.03, 0.62, 0.008), Vector3(0, 1.2, 0.118), leather, 0.003, Vector3(0, 0, 38))
		Props.box(body, Vector3(0.03, 0.62, 0.008), Vector3(0, 1.2, -0.118), leather, 0.003, Vector3(0, 0, 38))
		Props.box(body, Vector3(0.05, 0.17, 0.13), Vector3(-0.2, 0.98, 0.0), leather, 0.02)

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
	# 표정
	_mood = lerpf(_mood, _mood_goal, clampf(delta * 3.0, 0.0, 1.0))
	if _mouth_l != null:
		_mouth_l.rotation.z = -0.5 * _mood
		_mouth_r.rotation.z = 0.5 * _mood
	for i in _brows.size():
		var side := -1.0 if i == 0 else 1.0
		_brows[i].rotation.z = side * 0.35 * minf(_mood, 0.0)
		_brows[i].position.y = 0.165 + 0.006 * maxf(_mood, 0.0)


## 나이대·종류에 따른 겉모습 (몸을 만든 뒤 덧붙임)
func _build_extras(c: Dictionary, hd: Node3D, body: Node3D, hair: Material, skin_c: Color) -> void:
	var lip := Props.mi_("skin", skin_c.darkened(0.25).lerp(Color("#b5615a"), 0.35))
	# 입꼬리 (웃으면 올라가고 찡그리면 내려감)
	for side: float in [-1.0, 1.0]:
		var corner := Node3D.new()
		corner.position = Vector3(side * 0.025, 0.055, 0.106)
		hd.add_child(corner)
		Props.box(corner, Vector3(0.016, 0.01, 0.008), Vector3(side * 0.007, 0, 0), lip, 0.003)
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
			if ctype == "hurry" or _rng.randf() < 0.3:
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
