extends "res://scripts/customer.gd"
## 알바. 손님과 같은 몸에 앞치마를 두르고, 할 일이 생기면 그 자리까지 걸어가 손을 움직여 일하고 자기 자리로 돌아온다.
## 머리 위 글씨로 지금 하는 일을 보여 준다. 일은 할 거리가 있는 동안 계속 반복한다.
##   cashier 계산·포장: 계산대 앞 손님을 계산하고, 기다리는 손님에게 봉투·접시를 싸서 건넴
##   barista 음료: 커피머신에서 아메리카노를 내려 음료를 기다리는 손님에게 건넴
##   measure 계량: 새벽에 빈 볼이 있으면 재료 선반에 다녀와 레시피대로 하나씩 계량해 넣음
##   divide 분할: 작업대에 꺼낸 큰 반죽을 레시피 개수만큼 썰어 나눔
##   clean 청소: 바닥에 떨어진 도구·재료는 주워서 제자리로, 떨어진 반죽·빵·봉투는 쓰레기통에
## 플레이어와 부딪히지 않는다 (몸 충돌 없음). 걸을 길은 data staff.stations 의 점들로 잡는다.

const BowlScript := preload("res://scripts/bowl_item.gd")
const ItemBase := preload("res://scripts/pickable_item.gd")

## 주방과 홀 사이 벽 (z). 넘어갈 땐 문으로 돈다
const WALL_Z := 2.5
## 홀 안에서 계산대·진열대 줄 (z). 이 앞뒤를 오갈 땐 둘 사이 틈으로
const COUNTER_Z := 3.7

var job := ""
var _job_spec: Dictionary = {}
var _home := Vector3.ZERO
var _home_yaw := 0.0
## 할 일 순서: ["walk", 위치] ["face", 위치] ["face_home"] ["work", 초, 동작, (소리 Callable, 소리 간격)] ["do", Callable] ["status", 글]
var _steps: Array = []
var _step_started := false
var _step_t := 0.0
var _sound_t := 0.0
var _anim := ""
var _look_t := 0.0
var _status: Label3D
var _carry: Node3D
## 청소 알바가 들고 가는 물건과, 원래 상태 (내려놓을 때 되돌림)
var _carried: RigidBody3D
var _carried_layer := 0
var _carried_freeze := false
## 이번 일의 대상 (볼·반죽·손님·물건)
var _target: Node
var _cuts := 0
var _idle_check := 0.0


func _ready() -> void:
	_rng.seed = hash(job) + 7
	sync_to_physics = false
	_job_spec = (shop.call("staff_jobs") as Dictionary).get(job, {})
	set_meta("fixture_name", "알바 (%s)" % str(_job_spec.get("name", job)))
	ctype = "normal"
	age = "staff"
	_build_body(shop.call("cfg"))
	_speed = float(GameData.section("staff").get("walk_speed", 1.3))
	# 앞치마
	var apron := Props.mi_("sleeve", GameData.color(GameData.section("staff").get("apron_color"), Color("#2f4a3a")))
	Props.box(_body, Vector3(0.3, 0.6, 0.012), Vector3(0, 1.02, 0.118), apron, 0.004)
	Props.box(_body, Vector3(0.36, 0.03, 0.2), Vector3(0, 1.0, 0), apron, 0.008)
	var tag := Props.label(_body, str(_job_spec.get("name", job)), Vector3(0.08, 1.3, 0.126), 26, Color("#ffffff"))
	tag.pixel_size = 0.0004
	# 머리 위: 지금 하는 일
	_status = Label3D.new()
	_status.position = Vector3(0, 1.98 * _height, 0)
	_status.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status.font_size = 44
	_status.pixel_size = 0.0019
	_status.outline_size = 8
	_status.modulate = Color("#fff6dc")
	_status.outline_modulate = Color(0.15, 0.12, 0.1, 0.9)
	add_child(_status)
	# 손에 드는 것 (재료 봉지·컵·접시·스크래퍼)
	_carry = Node3D.new()
	_carry.position = Vector3(0, -0.68, 0.05)
	_arms[0].add_child(_carry)
	_carry.visible = false
	_home = GameData.vec3(_job_spec.get("spot"), Vector3.ZERO)
	_home_yaw = deg_to_rad(float(_job_spec.get("yaw_deg", 0.0)))
	global_position = _home
	rotation.y = _home_yaw
	_state = "staff"
	_mood_goal = 0.4
	_set_status("대기 중")


func _physics_process(delta: float) -> void:
	var walking := _move(delta)
	_animate(delta, walking)
	_animate_detail(delta)
	_animate_work(delta)
	if _carried != null:
		if is_instance_valid(_carried):
			_carried.global_position = _arms[0].global_transform * Vector3(0, -0.72, 0.08)
		else:
			_carried = null
	if _speech_time > 0.0:
		_speech_time -= delta
		_speech.modulate.a = clampf(_speech_time / 0.5, 0.0, 1.0)
		if _speech_time <= 0.0:
			if _speech_queue.is_empty():
				_speech.visible = false
			else:
				_next_line()
	if not is_instance_valid(shop) or str(shop.get("phase")) == "settle":
		return
	if not _steps.is_empty():
		_run_step(delta)
		return
	# 자리에서 할 일을 찾는다 (0.4초마다)
	_idle_check -= delta
	if _idle_check > 0.0:
		return
	_idle_check = 0.4
	match job:
		"cashier": _plan_cashier()
		"barista": _plan_barista()
		"measure": _plan_measure()
		"divide": _plan_divide()
		"clean": _plan_clean()
	if _steps.is_empty():
		_set_status("대기 중")


# ---------------------------------------------------------------- 순서대로 하기

func _run_step(delta: float) -> void:
	var s: Array = _steps[0]
	var first := not _step_started
	_step_started = true
	match str(s[0]):
		"walk":
			if first:
				_path.clear()
				for p in _route(global_position, s[1]):
					_path.append(p)
			if _path.is_empty():
				_next_step()
		"face":
			var to: Vector3 = (s[1] as Vector3) - global_position
			to.y = 0.0
			if first:
				_step_t = 0.0
			_step_t += delta
			if to.length() > 0.01:
				_face(to, delta * 1.5)
			if _step_t > 0.35:
				_next_step()
		"face_home":
			if first:
				_step_t = 0.0
			_step_t += delta
			rotation.y = lerp_angle(rotation.y, _home_yaw, clampf(delta * 8.0, 0.0, 1.0))
			if _step_t > 0.4:
				_next_step()
		"work":
			if first:
				_step_t = float(s[1])
				_anim = str(s[2])
				_sound_t = 0.0
			_step_t -= delta
			if s.size() > 3 and s[3] is Callable:
				_sound_t -= delta
				if _sound_t <= 0.0:
					_sound_t = float(s[4]) if s.size() > 4 else 0.5
					(s[3] as Callable).call()
			if _step_t <= 0.0:
				_anim = ""
				_next_step()
		"do":
			var ok: Variant = (s[1] as Callable).call()
			if ok is bool and not ok:
				_abort()
				return
			_next_step()
		"status":
			_set_status(str(s[1]))
			_next_step()
		_:
			_next_step()


func _next_step() -> void:
	if not _steps.is_empty():
		_steps.remove_at(0)
	_step_started = false


## 일이 틀어지면 (대상이 사라짐 등) 들고 있던 걸 놓고 자리로
func _abort() -> void:
	_steps.clear()
	_step_started = false
	_anim = ""
	_hold("")
	_bag.visible = false
	_drop_carried(null)
	_go_home()


func _go_home() -> void:
	_steps.append(["status", "자리로"])
	_steps.append(["walk", _home])
	_steps.append(["face_home"])
	_steps.append(["status", "대기 중"])


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


## from → to 걸을 점들. 주방↔홀은 문으로, 홀에서 계산대 뒤↔손님 쪽은 진열대와 계산대 사이 틈으로
func _route(from: Vector3, to: Vector3) -> Array[Vector3]:
	var door_in := _station("door_in", Vector3(1.2, 0, 2.1))
	var door_out := _station("door_out", Vector3(1.2, 0, 2.9))
	var gap := _station("hall_gap", Vector3(0.3, 0, 3.3))
	var front := _station("hall_front", Vector3(0.3, 0, 4.6))
	var out: Array[Vector3] = []
	var from_kitchen := from.z < WALL_Z
	var to_kitchen := to.z < WALL_Z
	var at := from
	if to_kitchen != from_kitchen:
		if not from_kitchen and from.z > COUNTER_Z:
			out.append_array([front, gap])
		out.append_array([door_in, door_out] if from_kitchen else [door_out, door_in])
		at = out[out.size() - 1]
	if not to_kitchen and not (at.z < WALL_Z) and ((at.z < COUNTER_Z) != (to.z < COUNTER_Z)):
		out.append_array([gap, front] if at.z < COUNTER_Z else [front, gap])
	elif not to_kitchen and at.z < WALL_Z and to.z > COUNTER_Z:
		out.append_array([gap, front])
	out.append(to)
	for i in out.size():
		out[i] = Vector3(out[i].x, global_position.y, out[i].z)
	return out


## 물건 앞에 설 자리: 물건에서 자기 자리 쪽으로 dist 만큼
func _approach(p: Vector3, dist: float) -> Vector3:
	var d := Vector3(_home.x - p.x, 0, _home.z - p.z)
	if d.length() < 0.01:
		d = Vector3(0, 0, 1)
	var a := Vector3(p.x, 0, p.z) + d.normalized() * dist
	a.x = clampf(a.x, -2.65, 2.65)
	return a


func _station(key: String, fallback: Vector3) -> Vector3:
	return GameData.vec3((GameData.section("staff").get("stations", {}) as Dictionary).get(key), fallback)


# ---------------------------------------------------------------- 손 동작

func _animate_work(delta: float) -> void:
	var k := clampf(delta * 10.0, 0.0, 1.0)
	_look_t += delta
	var t := _look_t
	match _anim:
		"reach":  # 오른손을 앞으로 뻗어 건넴·집음
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.35, k)
		"pour":  # 들고 기울여 붓기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.2 - 0.25 * sin(t * 5.0), k)
			_arms[0].rotation.z = lerpf(_arms[0].rotation.z, 0.35, k)
		"cut":  # 스크래퍼로 위아래로 썰기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.0 - 0.45 * maxf(sin(t * 14.0), 0.0), clampf(delta * 18.0, 0.0, 1.0))
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -0.8, k)
		"wrap":  # 두 손으로 종이를 접어 싸기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.0 - 0.2 * sin(t * 7.0), k)
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -1.0 - 0.2 * sin(t * 7.0 + PI), k)
		"brew":  # 머신 버튼 누르고 기다리기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.1 - 0.15 * sin(t * 2.0), k)
		"pay":  # 계산기 두드리기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -0.9 - 0.12 * absf(sin(t * 14.0)), k)
		"bend":  # 허리 숙여 줍기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -0.5, k)
	if _anim != "pour":
		_arms[0].rotation.z = lerpf(_arms[0].rotation.z, 0.0, k)
	var bend := 0.55 if _anim == "bend" else (0.12 if _anim in ["cut", "pour", "wrap", "pay"] else 0.0)
	_hunch = lerpf(_hunch, bend, clampf(delta * 5.0, 0.0, 1.0))
	# 할 일이 없으면 가끔 두리번
	if _head != null:
		var look := 0.5 * sin(t * 0.6) if _steps.is_empty() and fmod(t, 9.0) < 3.0 else 0.0
		_head.rotation.y = lerpf(_head.rotation.y, look, clampf(delta * 3.0, 0.0, 1.0))


func _hold(kind: String) -> void:
	for c in _carry.get_children():
		c.queue_free()
	match kind:
		"sack":
			Props.box(_carry, Vector3(0.12, 0.16, 0.08), Vector3(0, -0.05, 0), Props.mi_("kraft"), 0.02)
		"cup":
			Props.cyl(_carry, 0.038, 0.1, Vector3(0, 0.03, 0), Props.mi_("paper", "#f4efe4"), Vector3.ZERO, 16)
			Props.cyl(_carry, 0.04, 0.012, Vector3(0, 0.085, 0), Props.mi_("plastic_dark"), Vector3.ZERO, 16)
		"plate":
			Props.cyl(_carry, 0.11, 0.015, Vector3(0, 0.0, 0.05), Props.mi_("paper", "#f4f1ea"), Vector3.ZERO, 20)
		"scraper":
			Props.box(_carry, Vector3(0.12, 0.08, 0.006), Vector3(0, -0.04, 0.02), Props.mi_("steel"), 0.002)
	_carry.visible = kind != ""


# ---------------------------------------------------------------- 계산·포장

func _plan_cashier() -> void:
	var front: Variant = shop.call("front_customer_ready")
	if front != null:
		_target = front
		_steps = [
			["status", "계산 중"],
			["walk", _home],
			["face", (front as Node3D).global_position],
			["work", float(_job_spec.get("delay_sec", 3.0)), "pay", func() -> void: Sfx.play_at(self, Sfx.knock(2400.0, 0.02, 0.2, 0.3), -22.0), 0.2],
			["do", func() -> bool:
				if shop.call("front_customer_ready") != _target:
					return false
				shop.call("checkout")
				return true],
			["face_home"],
		]
		return
	for kind in ["bag", "plate"]:
		var wait: Array = shop.call("waiting_for", kind)
		if wait.is_empty():
			continue
		if kind == "bag" and int(shop.get("bags")) <= 0:
			continue
		var c: Node3D = wait[0]
		_target = c
		var k: String = kind
		var stack := _station("bag_stack", _home)
		_steps = [
			["status", "봉투에 포장 중" if k == "bag" else "접시에 담는 중"],
			["walk", stack],
			["face", stack + Vector3(0, 0, 1)],
			["work", 1.6, "wrap", func() -> void: Sfx.play_at(self, Sfx.paper(), -14.0, randf_range(0.9, 1.2)), 0.55],
			["do", func() -> bool:
				if not is_instance_valid(_target) or not bool(_target.call("needs", k)):
					return false
				if k == "bag":
					if not bool(shop.call("use_bag")):
						return false
					_bag.visible = true
				else:
					_hold("plate")
				return true],
			["status", "건네는 중"],
			["walk", _station("hand_over", _home)],
			["face", c.global_position],
			["work", 0.7, "reach"],
			["do", func() -> bool:
				_bag.visible = false
				_hold("")
				if not is_instance_valid(_target) or not bool(_target.call("needs", k)):
					return false
				_hand(_target, k)
				say("맛있게 드세요!" if k == "plate" else "감사합니다!")
				return true],
		]
		_go_home()
		return


## 손님에게 바로 건넬 물건 (화면에 안 보이는 빈 노드에 종류만 붙임)
func _hand(c: Node, kind: String) -> void:
	var token := Node.new()
	token.set_meta("service_kind", kind)
	c.call("receive", token)
	if is_instance_valid(token) and not token.is_queued_for_deletion():
		token.free()


# ---------------------------------------------------------------- 음료

func _plan_barista() -> void:
	var wait: Array = shop.call("waiting_for", "drink")
	if wait.is_empty():
		return
	var c: Node3D = wait[0]
	_target = c
	var brew := float(GameData.section("coffee").get("brew_sec", 5.0))
	var machine := _station("coffee", _home)
	_steps = [
		["status", "커피 내리는 중"],
		["walk", machine],
		["face", machine + Vector3(1, 0, 0)],
		["work", 0.6, "reach", func() -> void: Sfx.play_at(self, Sfx.knock(1800.0, 0.02, 0.2, 0.4), -14.0), 1.0],
		["work", brew, "brew", func() -> void: Sfx.play_at(self, Sfx.noise_burst(0.5, 0.12, 0.25), -22.0), 0.9],
		["do", func() -> bool:
			shop.set("money", int(shop.get("money")) - int(GameData.section("coffee").get("cup_cost", 0)))
			Sfx.play_at(self, Sfx.tone(1560.0, 0.15, 0.25), -16.0)
			_hold("cup")
			return true],
		["status", "음료 건네는 중"],
		["walk", _station("hand_over", _home)],
		["face", c.global_position],
		["work", 0.7, "reach"],
		["do", func() -> bool:
			_hold("")
			if not is_instance_valid(_target) or not bool(_target.call("needs", "drink")):
				return false
			_hand(_target, "drink")
			say("아메리카노 나왔습니다!")
			return true],
	]
	_go_home()


# ---------------------------------------------------------------- 계량

func _plan_measure() -> void:
	if str(shop.get("phase")) != "prep":
		return
	var bowl := _empty_bowl()
	if bowl == null:
		return
	_target = bowl
	var targets: Dictionary = GameData.recipe_targets()
	var shelf := _station("shelf", _home)
	_steps = [
		["status", "재료 가지러 가는 중"],
		["walk", shelf],
		["face", shelf + Vector3(-1, 0, 0)],
		["work", 1.2, "reach", func() -> void: Sfx.play_at(self, Sfx.paper(), -16.0, 0.8), 0.6],
		["do", func() -> bool:
			_hold("sack")
			return true],
		["status", "볼로 가는 중"],
		["walk", _approach(bowl.global_position, 0.6)],
		["face", bowl.global_position],
	]
	for id in targets:
		var ing := str(id)
		var ing_name := str((GameData.section("ingredients").get(ing, {}) as Dictionary).get("name", ing))
		var want := float(targets[id])
		_steps.append(["status", "계량 중 · %s %sg" % [ing_name, Props.num(want)]])
		_steps.append(["work", 1.1, "pour", func() -> void: Sfx.play_at(self, Sfx.noise_burst(0.35, 0.05, 0.4), -16.0), 0.35])
		_steps.append(["do", func() -> bool:
			if not is_instance_valid(_target) or bool(_target.get("is_held")) or (_target as BowlScript).has_dough():
				return false
			# 사람 손이라 조금씩 틀린다 (±2%)
			var got := float(shop.call("consume", ing, want * _rng.randf_range(0.98, 1.02)))
			if got > 0.0:
				(_target as BowlScript).add(ing, got)
			return true])
	_steps.append(["do", func() -> bool:
		_hold("")
		say("볼에 재료 계량해 뒀어요!")
		shop.call("notify", "알바(계량): 볼에 재료를 레시피대로 계량해 뒀어요")
		return true])
	_go_home()


## 비어 있고 바닥에 떨어지지 않은 볼
func _empty_bowl() -> BowlScript:
	for n in get_tree().get_nodes_in_group("items"):
		if n is BowlScript and not (n as BowlScript).is_held and (n as BowlScript).total() <= 0.0 and not (n as BowlScript).has_dough():
			if (n as Node3D).global_position.y > 0.5:
				return n
	return null


# ---------------------------------------------------------------- 분할

func _plan_divide() -> void:
	var dough := _big_piece()
	if dough == null:
		return
	_target = dough
	var n := clampi(roundi(dough.grams / maxf(DoughScript.piece_target_g(), 1.0)), 2, 24)
	_cuts = n
	_steps = [
		["status", "분할하러 가는 중"],
		["walk", _approach(dough.global_position, 0.55)],
		["face", dough.global_position],
		["do", func() -> bool:
			_hold("scraper")
			return true],
		["status", "분할 중 · %d개" % n],
		["work", 0.45 * float(n), "cut", func() -> void: Sfx.play_at(self, Sfx.dough_cut(_rng.randi() % 3), -10.0), 0.45],
		["do", func() -> bool:
			_hold("")
			if not is_instance_valid(_target) or bool(_target.get("is_held")):
				return false
			_split(_target as DoughScript, _cuts)
			return true],
	]
	_go_home()


func _split(dough: DoughScript, n: int) -> void:
	var center := dough.global_position - Vector3.UP * dough.dome_height * 0.5
	var r := DoughScript.radius_for(dough.grams / float(n), dough.proof)
	var data: Dictionary = dough.portion(1.0 / float(n))
	dough.queue_free()
	var cols := ceili(sqrt(float(n) * 1.6))
	var gap := r * 2.0 + 0.02
	for i in n:
		var cx := float(i % cols) - float(cols - 1) * 0.5
		var cz := float(i / cols) - float(ceili(float(n) / float(cols)) - 1) * 0.5
		DoughScript.spawn(get_tree().current_scene, data, center + Vector3(cx * gap, 0, cz * gap))
	say("%d개로 나눴어요" % n)
	get_tree().call_group("tutorial", "on_event", "cut")


## 작업대 위의 아직 안 나눈 큰 반죽 (목표 무게의 1.6배 이상)
func _big_piece() -> DoughScript:
	var target := DoughScript.piece_target_g()
	for n in get_tree().get_nodes_in_group("items"):
		if n is DoughScript:
			var d := n as DoughScript
			if d.is_piece() and not d.is_held and d.grams >= target * 1.6 and d.global_position.y > 0.85 and d.linear_velocity.length() < 0.05:
				return d
	return null


# ---------------------------------------------------------------- 청소

func _plan_clean() -> void:
	var fallen := _fallen_items()
	if fallen.is_empty():
		return
	var item: RigidBody3D = fallen[0]
	_target = item
	var throw := item is DoughScript or item.has_meta("service_kind") or str(item.get("display_name")) == "종이컵"
	var item_name := str(item.get("display_name"))
	_steps = [
		["status", "줍는 중 · %s" % item_name],
		["walk", _approach(item.global_position, 0.38)],
		["face", item.global_position],
		["work", 0.9, "bend"],
		["do", func() -> bool:
			if not is_instance_valid(_target) or bool(_target.get("is_held")) or _target.get("holder") != null:
				return false
			_pick(_target as RigidBody3D)
			return true],
	]
	if throw:
		var bin := _station("trash", _home)
		_steps.append_array([
			["status", "버리러 가는 중"],
			["walk", bin],
			["face", bin + Vector3(-1, 0, 0)],
			["work", 0.5, "reach"],
			["do", func() -> bool:
				Sfx.play_at(self, Sfx.noise_burst(0.3, 0.1, 0.5), -12.0)
				_drop_carried(null, true)
				say("바닥에 떨어진 건 버렸어요")
				return true],
		])
	else:
		var home_t: Transform3D = item.get("home_transform")
		_steps.append_array([
			["status", "제자리에 갖다 두는 중"],
			["walk", _approach(home_t.origin, 0.5)],
			["face", home_t.origin],
			["work", 0.6, "reach"],
			["do", func() -> bool:
				_drop_carried(home_t)
				Sfx.play_at(self, Sfx.knock(900.0, 0.03, 0.3, 0.5), -14.0)
				say("%s 제자리에 뒀어요" % item_name)
				return true],
		])
	_go_home()


func _pick(item: RigidBody3D) -> void:
	_carried = item
	_carried_layer = item.collision_layer
	_carried_freeze = item.freeze
	item.collision_layer = 0
	item.freeze = true
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO


## 들고 있던 물건을 내려놓는다. at 이 Transform3D 면 그 자리에, throw 면 버림, 아니면 발 앞에
func _drop_carried(at: Variant, throw: bool = false) -> void:
	if _carried == null or not is_instance_valid(_carried):
		_carried = null
		return
	var it := _carried
	_carried = null
	if throw:
		it.queue_free()
		return
	it.collision_layer = _carried_layer
	if at is Transform3D:
		it.global_transform = at
	else:
		it.global_position = global_position + global_basis.z * 0.3 + Vector3(0, 0.05, 0)
	it.freeze = _carried_freeze
	it.linear_velocity = Vector3.ZERO
	it.angular_velocity = Vector3.ZERO


## 바닥(높이 0.25m 아래)에 멈춰 있는 물건
func _fallen_items() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("items"):
		if not (n is ItemBase):
			continue
		var it := n as RigidBody3D
		if bool(it.get("is_held")) or it.get("holder") != null or it == _carried:
			continue
		if it.global_position.y < 0.25 and it.linear_velocity.length() < 0.1:
			if it is DoughScript or it.has_meta("service_kind") or bool(it.get("has_home")):
				out.append(it)
	return out
