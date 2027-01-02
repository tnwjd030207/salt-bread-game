extends "res://scripts/customer.gd"
## 알바. 손님과 같은 몸에 앞치마를 두르고, 할 일이 생기면 그 자리까지 걸어가 손을 움직여 일하고 자기 자리로 돌아온다.
## 머리 위 글씨로 지금 하는 일을 보여 준다. 일은 할 거리가 있는 동안 계속 반복한다.
## 역할은 셋 (data staff.jobs.*.tasks: 숙련도별로 하는 일, 앞에 있는 일부터 찾음)
##   hall 홀: cashier 계산·포장 + barista 음료 (커피머신을 사면)
##   kitchen 주방: 초보 measure 계량·knead 반죽 / 중급 + divide 분할 / 숙련 + display 빵 진열 (진열대가 비면 완성 빵 채움)
##   clean 청소: pickup 떨어진 물건 제자리에·상한 빵 버리기, wipe 바닥·진열대·계산대·테이블 닦기
##   (주방에서 쓴 기구·작업대·철판은 플레이어가 직접 청소)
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
	sync_to_physics = false
	_job_spec = (shop.call("staff_jobs") as Dictionary).get(job, {})
	var sk: Dictionary = shop.call("skill_spec", job)
	# 홀·주방은 고른 사람 (이름·특징), 청소부는 숙련도만
	var person: Dictionary = shop.call("staff_person", job)
	var pname := str(person.get("name", ""))
	_rng.seed = hash(job + pname) + 7  # 사람이 바뀌면 생김새도 바뀜
	var desc := str(shop.call("person_text", job, person)) if not person.is_empty() else str(sk.get("name", "초보"))
	if pname != "":
		set_meta("fixture_name", "%s 알바 %s (%s)" % [str(_job_spec.get("name", job)), pname, desc])
	else:
		set_meta("fixture_name", "%s (%s)" % [str(_job_spec.get("name", job)) if job == "clean" else "알바 " + str(_job_spec.get("name", job)), desc])
	ctype = "normal"
	age = "staff"
	_build_body(shop.call("cfg"))
	_speed = float(GameData.section("staff").get("walk_speed", 1.3)) * float(sk.get("walk_mult", 1.0))
	# 앞치마
	var apron := Props.mi_("sleeve", GameData.color(GameData.section("staff").get("apron_color"), Color("#2f4a3a")))
	Props.box(_body, Vector3(0.3, 0.6, 0.012), Vector3(0, 1.02, 0.118), apron, 0.004)
	Props.box(_body, Vector3(0.36, 0.03, 0.2), Vector3(0, 1.0, 0), apron, 0.008)
	var tag := Props.label(_body, pname if pname != "" else "%s·%s" % [str(_job_spec.get("name", job)), str(sk.get("name", "초보"))], Vector3(0.08, 1.3, 0.126), 26, Color("#ffffff"))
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
	if net_puppet:
		_puppet_process(delta)
		_animate_work(delta)
		_carry.visible = _net_carry
		return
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
	for t in tasks():
		match str(t):
			"cashier": _plan_cashier()
			"barista": _plan_barista()
			"measure": _plan_measure()
			"knead": _plan_knead()
			"divide": _plan_divide()
			"display": _plan_display()
			"pickup": _plan_pickup()
			"wipe": _plan_wipe()
		if not _steps.is_empty():
			break
	if _steps.is_empty():
		_set_status("대기 중")


## 지금 숙련도로 하는 일 (필요한 기구가 없으면 뺌)
func tasks() -> Array:
	var by: Dictionary = _job_spec.get("tasks", {})
	var out: Array = []
	var needs: Dictionary = _job_spec.get("needs", {})
	for t in (by.get(str(shop.call("staff_skill", job)), by.get("beginner", [])) as Array):
		var need := str(needs.get(str(t), ""))
		if need != "" and not bool(shop.call("owns", need)):
			continue
		out.append(str(t))
	return out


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
				# 숙련도가 높을수록 빨리 (분할은 숙련도별 시간을 따로 씀)
				_step_t = float(s[1]) * (1.0 if str(s[2]) == "cut" else float(_skill().get("speed", 1.0)))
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
		"until":  # 조건이 될 때까지 기다림 (s[2] 초 넘으면 그만): ["until", Callable, 최대 초, 동작]
			if first:
				_step_t = float(s[2])
				_anim = str(s[3]) if s.size() > 3 else ""
			_step_t -= delta
			if bool((s[1] as Callable).call()) or _step_t <= 0.0:
				_anim = ""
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


var _net_carry := false


## 멀티: 방장이 보내는 알바 모습 (손님과 같고 + 하는 일)
func net_state() -> Dictionary:
	var d := super.net_state()
	d["job"] = job
	d["status"] = _status.text if _status != null else ""
	d["anim"] = _anim
	d["carry"] = _carry != null and _carry.visible or _carried != null
	return d


func apply_net(d: Dictionary) -> void:
	super.apply_net(d)
	_set_status(str(d.get("status", "")))
	_anim = str(d.get("anim", ""))
	_net_carry = bool(d.get("carry", false))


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
		"wipe":  # 행주로 둥글게 닦기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.0 - 0.18 * sin(t * 6.0), k)
			_arms[0].rotation.z = lerpf(_arms[0].rotation.z, 0.25 * cos(t * 6.0), k)
		"mop":  # 걸레 자루를 앞뒤로 밀기
			_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -0.7 - 0.3 * sin(t * 4.0), k)
			_arms[1].rotation.x = lerpf(_arms[1].rotation.x, -0.6 - 0.3 * sin(t * 4.0), k)
	if _anim != "pour" and _anim != "wipe":
		_arms[0].rotation.z = lerpf(_arms[0].rotation.z, 0.0, k)
	var bend := 0.55 if _anim == "bend" else (0.12 if _anim in ["cut", "pour", "wrap", "pay", "mop"] else (0.3 if _anim == "wipe" else 0.0))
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
		"cloth":
			Props.box(_carry, Vector3(0.14, 0.014, 0.1), Vector3(0, -0.02, 0.03), Props.mi_("plastic_white", Color("#f4f1ea")), 0.004)
		"mop":
			Props.cyl(_carry, 0.012, 1.0, Vector3(0, -0.3, 0.12), Props.mi_("plastic_white", Color("#3a6fa8")), Vector3(-25, 0, 0), 10)
			Props.box(_carry, Vector3(0.34, 0.04, 0.1), Vector3(0, -0.78, 0.34), Props.mi_("plastic_white", Color("#b9b5ad")), 0.008)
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
				if bool(shop.call("checkout", job)):
					# 친절한 알바: 손님 만족이 조금 오름
					say(["좋은 하루 보내세요!", "또 오세요~ 늘 감사해요!", "오늘 빵 정말 잘 나왔어요, 맛있게 드세요!"][_rng.randi_range(0, 2)])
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
			# 사람 손이라 조금씩 틀린다 (숙련도별 measure_spread)
			var sp := float(_skill().get("measure_spread", 0.02))
			# 빠른 알바는 가끔 크게 틀린다 (숙련도가 높을수록 덜)
			if _rng.randf() < float(_skill().get("mistake_chance", 0.0)):
				sp *= float(_skill().get("mistake_mult", 1.0))
			var got := float(shop.call("consume", ing, want * _rng.randf_range(1.0 - sp, 1.0 + sp)))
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

## 숙련도 (data staff.skills)
func _skill() -> Dictionary:
	return shop.call("skill_spec", job)


func _divider() -> Node:
	var d := get_tree().current_scene.get_node_or_null("divider")
	return d.get_node_or_null("Logic") if d != null else null


var _fracs: Array = []
var _slots: Array = []


func _plan_divide() -> void:
	var dough := _big_piece()
	if dough == null:
		return
	_target = dough
	var n := clampi(roundi(dough.grams / maxf(DoughScript.piece_target_g(), 1.0)), 2, 24)
	_cuts = n
	var sk := _skill()
	var dv := _divider()
	# 분할기가 있으면: 반죽을 들고 가서 분할기로 (누구든 정확, 숙련도에 따라 시간만 조금 다름)
	if dv != null and not bool(dv.call("busy")) and str(dv.call("reject_reason", dough)) == "":
		var dv_pos := (dv.get_parent() as Node3D).global_position
		var sec := float(sk.get("divider_sec", 10.0))
		_steps = [
			["status", "반죽을 분할기로 옮기는 중"],
			["walk", _approach(dough.global_position, 0.55)],
			["face", dough.global_position],
			["work", 0.7, "bend"],
			["do", func() -> bool:
				if not is_instance_valid(_target) or bool(_target.get("is_held")) or _target.get("holder") != null:
					return false
				_pick(_target as RigidBody3D)
				return true],
			["walk", _approach(dv_pos, 0.6)],
			["face", dv_pos],
			["work", 0.5, "reach"],
			["do", func() -> bool:
				if _carried == null or not is_instance_valid(_carried) or str(dv.call("reject_reason", _carried)) != "":
					return false
				var d := _carried
				_carried = null
				d.collision_layer = _carried_layer
				dv.call("insert", d)
				dv.call("start", sec)
				return true],
			["status", "분할기 돌리는 중 · %d개" % n],
			["work", sec, "brew"],
			["do", func() -> bool:
				_set_status("분할기로 %d개 나눴어요" % n)
				return true],
		]
		_go_home()
		return
	# 손으로: 숙련도에 따라 오래 걸리고, 낮을수록 조각 무게가 들쭉날쭉
	var total := float(sk.get("divide_sec", 60.0)) * float(n) / 12.0
	var per := total / float(maxi(n - 1, 1))
	var spread := float(sk.get("divide_spread", 0.1))
	if _rng.randf() < float(sk.get("mistake_chance", 0.0)):
		spread *= float(sk.get("mistake_mult", 1.0))  # 빠른 알바의 실수: 이번엔 크기가 많이 들쭉날쭉
	_fracs.clear()
	var sum := 0.0
	for i in n:
		var f := maxf(1.0 + _rng.randfn(0.0, spread), 0.4)
		_fracs.append(f)
		sum += f
	for i in n:
		_fracs[i] = float(_fracs[i]) / sum
	_slots = _piece_slots(dough, n)
	_steps = [
		["status", "분할하러 가는 중"],
		["walk", _approach(dough.global_position, 0.55)],
		["face", dough.global_position],
		["do", func() -> bool:
			_hold("scraper")
			return true],
	]
	for k in n - 1:
		var kk := k
		_steps.append(["status", "분할 중 · %d / %d개" % [k + 1, n]])
		_steps.append(["work", per, "cut", func() -> void: Sfx.play_at(self, Sfx.dough_cut(_rng.randi() % 3), -10.0), per + 1.0])
		_steps.append(["do", func() -> bool: return _cut_one(kk)])
	_steps.append(["do", func() -> bool:
		_hold("")
		_set_status("%d개로 나눴어요" % n)
		get_tree().call_group("tutorial", "on_event", "cut")
		return true])
	_go_home()


## 큰 반죽에서 k 번째 조각을 떼어 자리에 놓는다. 마지막 자르기면 남은 것도 마지막 자리로.
func _cut_one(k: int) -> bool:
	if not is_instance_valid(_target) or bool(_target.get("is_held")) or _target.get("holder") != null:
		return false
	var d := _target as DoughScript
	var rem := 0.0
	for i in range(k, _fracs.size()):
		rem += float(_fracs[i])
	var take := float(_fracs[k]) / maxf(rem, 0.0001)
	var piece: Dictionary = d.portion(take)
	var rest: Dictionary = d.portion(1.0 - take)
	var center := d.global_position - Vector3.UP * d.dome_height * 0.5
	d.queue_free()
	var scene := get_tree().current_scene
	DoughScript.spawn(scene, piece, _slots[k])
	DirtScript.soil_fixture(get_tree(), "workbench", "bench", "작업대 밀가루", float(GameData.section("cleaning").get("bench_per_cut", 0.05)))
	if k + 1 >= _fracs.size() - 1:
		DoughScript.spawn(scene, rest, _slots[k + 1])
		_target = null
	else:
		_target = DoughScript.spawn(scene, rest, center)
	return true


## 조각을 놓을 자리: 큰 반죽 옆, 작업대에서 남은 자리가 더 넓은 쪽에 4줄로
func _piece_slots(dough: DoughScript, n: int) -> Array:
	var center := dough.global_position - Vector3.UP * dough.dome_height * 0.5
	var bench := get_tree().current_scene.get_node_or_null("workbench") as Node3D
	var bx := bench.global_position.x if bench != null else center.x
	var bz := bench.global_position.z if bench != null else center.z
	var side := 1.0 if center.x < bx else -1.0
	var r_big := DoughScript.radius_for(dough.grams, dough.proof)
	var r := DoughScript.radius_for(dough.grams / float(n), dough.proof)
	var gap := r * 2.0 + 0.015
	var rows := 4
	var out: Array = []
	for i in n:
		var col := i / rows
		var row := i % rows
		var x := center.x + side * (r_big + 0.04 + r + float(col) * gap)
		var z := bz + (float(row) - float(rows - 1) * 0.5) * gap
		out.append(Vector3(x, center.y, z))
	return out


## 작업대 위의 아직 안 나눈 큰 반죽 (목표 무게의 1.6배 이상, 기구에 안 끼운 것)
func _big_piece() -> DoughScript:
	var target := DoughScript.piece_target_g()
	for n in get_tree().get_nodes_in_group("items"):
		if n is DoughScript:
			var d := n as DoughScript
			if d.is_piece() and not d.is_held and d.get("holder") == null and d.grams >= target * 1.6 and d.global_position.y > 0.85 and d.linear_velocity.length() < 0.05:
				return d
	return null


# ---------------------------------------------------------------- 청소

var _threw_spoiled := false


func _plan_pickup() -> void:
	var fallen := _fallen_items()
	if fallen.is_empty():
		return
	var item: RigidBody3D = fallen[0]
	_target = item
	_threw_spoiled = item is DoughScript and (item as DoughScript).is_moldy()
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
			# 철판에 실린 상한 빵이면 철판에서 먼저 떼어 낸다 (안 그러면 철판이 계속 붙잡음)
			for p in get_tree().get_nodes_in_group("items"):
				if p.has_method("carried_items") and (p.call("carried_items") as Array).has(_target):
					p.call("release_carried", _target)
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
				say("상한 빵은 버렸어요" if _threw_spoiled else "바닥에 떨어진 건 버렸어요")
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
	# 철판에 실린 빵·반죽(팬 랙 아래 칸 등)은 떨어진 게 아님
	var on_pans := {}
	for p in get_tree().get_nodes_in_group("items"):
		if p.has_method("carried_items"):
			for c in p.call("carried_items"):
				on_pans[c] = true
			for c in p.call("items_on_top"):
				on_pans[c] = true
	for n in get_tree().get_nodes_in_group("items"):
		if not (n is ItemBase):
			continue
		var it := n as RigidBody3D
		if bool(it.get("is_held")) or it.get("holder") != null or it == _carried:
			continue
		# 상한 빵은 어디 있든(작업대·철판·바닥) 버린다. 진열대 빵(진열대가 잡고 있음)·예약 상자는 안 건드림
		if it is DoughScript and (it as DoughScript).is_moldy() and it.linear_velocity.length() < 0.1:
			out.push_front(it)
			continue
		if on_pans.has(it):
			continue
		if it.global_position.y < 0.25 and it.linear_velocity.length() < 0.1:
			if it is DoughScript or it.has_meta("service_kind") or bool(it.get("has_home")):
				out.append(it)
	return out


# ---------------------------------------------------------------- 청소 (테이블·바닥)

## 먹고 간 홀 테이블·진열대·계산대를 행주로, 바닥 얼룩을 밀대 걸레로 (주방 기구·작업대·철판은 안 함)
func _plan_wipe() -> void:
	var hosts: Array = _job_spec.get("wipe_hosts", ["display_case", "counter"])
	var cl := GameData.section("cleaning")
	var best: Node3D = null
	var best_d := 1e9
	for n in get_tree().get_nodes_in_group("dirt"):
		var d := n as Node3D
		if not is_instance_valid(d) or d.is_queued_for_deletion() or not bool(d.call("is_dirty")):
			continue
		var k := str(d.get("kind"))
		var host := d.get_parent()
		var hosted := host != null and hosts.has(str(host.name))
		if k != "table" and k != "floor" and not hosted:
			continue
		var dist := d.global_position.distance_to(global_position) - (2.0 if k != "floor" else 0.0)
		if dist < best_d:
			best_d = dist
			best = d
	if best == null:
		return
	var is_table := str(best.get("kind")) != "floor"  # 테이블·진열대·계산대는 행주로
	var spot := (best.get_parent() as Node3D).global_position if is_table else best.global_position
	# 바닥 얼룩은 다 닦이면 없어지므로 약한 참조로 들고 있는다
	var dref: WeakRef = weakref(best)
	var sec := float(cl.get("staff_table_sec" if is_table else "staff_mop_sec", 3.0))
	var tick := 0.25
	var per := tick / maxf(sec * float(_skill().get("speed", 1.0)), 0.1)
	_steps = [
		["status", ("%s 닦으러 가는 중" % _host_name(best)) if is_table else "바닥 닦으러 가는 중"],
		["do", func() -> bool:
			_hold("cloth" if is_table else "mop")
			return true],
		["walk", _approach(spot, 0.62 if is_table else 0.45)],
		["face", spot],
		["status", ("%s 닦는 중" % _host_name(best)) if is_table else "걸레질 중"],
		["work", sec, "wipe" if is_table else "mop", func() -> void:
			var dd: Object = dref.get_ref()
			if dd != null:
				dd.call("scrub", per), tick],
		["do", func() -> bool:
			var dd: Object = dref.get_ref()
			if dd != null and bool(dd.call("is_dirty")):
				dd.call("scrub", 1.0)
			_hold("")
			return true],
	]
	_go_home()


func _host_name(d: Node) -> String:
	var host := d.get_parent()
	if host == null:
		return "테이블"
	match str(host.name):
		"display_case": return "진열대"
		"counter": return "계산대"
	return "테이블"


# ---------------------------------------------------------------- 반죽 (주방)

## 계량을 다 한 볼을 반죽기에 끼워 돌리고, 다 되면 꺼내서 제자리에
func _plan_knead() -> void:
	if str(shop.get("phase")) != "prep":
		return
	var mx := _mixer()
	if mx == null or bool(mx.get("running")):
		return
	var seated: Variant = mx.get("bowl")
	var bowl: BowlScript = null
	if seated != null and is_instance_valid(seated) and _needs_knead(seated as BowlScript):
		bowl = seated  # 이미 끼워져 있으면 켜기만
	elif seated == null:
		bowl = _measured_bowl()
	if bowl == null:
		return
	_target = bowl
	var mx_pos := (mx.get_parent() as Node3D).global_position
	var sec := float(GameData.section("process").get("knead_seconds", 30.0))
	_steps = []
	if seated == null:
		_steps.append_array([
			["status", "볼을 반죽기로 옮기는 중"],
			["walk", _approach(bowl.global_position, 0.55)],
			["face", bowl.global_position],
			["work", 0.6, "reach"],
			["do", func() -> bool:
				if not is_instance_valid(_target) or bool(_target.get("is_held")) or _target.get("holder") != null or mx.get("bowl") != null:
					return false
				_pick(_target as RigidBody3D)
				return true],
		])
	_steps.append_array([
		["walk", _approach(mx_pos, 0.62)],
		["face", mx_pos],
		["work", 0.6, "reach"],
		["do", func() -> bool:
			if _carried != null and is_instance_valid(_carried):
				var b := _carried
				_carried = null
				b.collision_layer = _carried_layer
				b.freeze = _carried_freeze
				if mx.get("bowl") != null:
					_carried = b
					return false
				mx.call("interact", b, Vector3.ZERO)
			if mx.get("bowl") != _target:
				return false
			mx.call("_set_running", true)
			return true],
		["status", "반죽기 돌리는 중"],
		["until", func() -> bool: return not is_instance_valid(_target) or float(_target.get("knead")) >= 1.0 or not bool(mx.get("running")), sec * 2.0 + 5.0, "brew"],
		["do", func() -> bool:
			if bool(mx.get("running")):
				mx.call("_set_running", false)
			if mx.get("bowl") != _target or not is_instance_valid(_target):
				return false
			var b := _target as BowlScript
			mx.set("bowl", null)
			mx.call("release_item", b)
			_pick(b)
			return true],
		["status", "반죽 다 된 볼 갖다 두는 중"],
		["walk", _approach((_target as ItemBase).home_transform.origin, 0.55)],
		["face", (_target as ItemBase).home_transform.origin],
		["work", 0.5, "reach"],
		["do", func() -> bool:
			_drop_carried((_target as ItemBase).home_transform if _target is ItemBase and (_target as ItemBase).has_home else null)
			say("반죽 다 됐어요! 발효시켜 주세요")
			shop.call("notify", "알바(주방): 볼 반죽을 다 쳐서 작업대에 뒀어요 · 발효는 직접")
			return true],
	])
	_go_home()


func _mixer() -> Node:
	var m := get_tree().current_scene.get_node_or_null("mixer")
	return m.get_node_or_null("Logic") if m != null else null


func _needs_knead(b: BowlScript) -> bool:
	return b.is_doughable() and b.knead < 1.0 and b.proof <= 0.01


## 계량이 다 된(레시피 양의 90% 넘게 들어간) 아직 안 친 볼
func _measured_bowl() -> BowlScript:
	var want := 0.0
	for v in (GameData.recipe_targets() as Dictionary).values():
		want += float(v)
	for n in get_tree().get_nodes_in_group("items"):
		if n is BowlScript:
			var b := n as BowlScript
			if b.is_held or b.get("holder") != null or b.global_position.y < 0.5:
				continue
			if b.knead <= 0.05 and _needs_knead(b) and b.total() >= want * 0.9:
				return b
	return null


# ---------------------------------------------------------------- 빵 진열 (주방 · 숙련)

## 진열대가 비면: 철판·작업대의 완성된 빵(소금까지 뿌린, 타거나 덜 익지 않은)을 한 번에 들고 가 채운다
func _plan_display() -> void:
	var disp: Node = shop.call("display")
	if disp == null or int(disp.call("available_count")) > 0 or int(disp.call("_free_slot")) < 0:
		return
	var breads := _ready_breads()
	if breads.is_empty():
		return
	var n := mini(breads.size(), int(GameData.section("staff").get("display_carry", 8)))
	breads = breads.slice(0, n)
	var from := (breads[0] as Node3D).global_position
	var dpos := (disp.get_parent() as Node3D).global_position
	var taken: Array = []
	_steps = [
		["status", "진열할 빵 가지러 가는 중"],
		["walk", _approach(from, 0.55)],
		["face", from],
		["work", 0.9, "reach"],
		["do", func() -> bool:
			for b in breads:
				if not is_instance_valid(b) or bool(b.get("is_held")):
					continue
				for p in get_tree().get_nodes_in_group("items"):
					if p.has_method("carried_items") and (p.call("carried_items") as Array).has(b):
						p.call("release_carried", b)
				(b as RigidBody3D).freeze = true
				(b as RigidBody3D).collision_layer = 0
				(b as Node3D).visible = false
				taken.append(b)
			if taken.is_empty():
				return false
			_hold("plate")
			return true],
		["status", "빵 진열하러 가는 중"],
		["walk", _approach(dpos, 0.62)],
		["face", dpos],
		["work", 1.2, "reach", func() -> void: Sfx.play_at(self, Sfx.noise_burst(0.06, 0.02, 0.5), -12.0), 0.4],
		["do", func() -> bool:
			_hold("")
			var put := 0
			for b in taken:
				if not is_instance_valid(b):
					continue
				(b as Node3D).visible = true
				(b as RigidBody3D).collision_layer = 1
				if int(disp.call("_free_slot")) >= 0:
					disp.call("_place", b)
					put += 1
				else:
					(b as RigidBody3D).global_position = global_position + global_basis.z * 0.3 + Vector3(0, 1.0, 0)
					(b as RigidBody3D).freeze = false
			say("빵 %d개 진열했어요!" % put)
			shop.call("notify", "알바(주방): 진열대가 비어서 빵 %d개 채웠어요" % put)
			return true],
	]
	_go_home()


## 팔 수 있게 다 된 빵 (소금 뿌림, 안 탐·안 덜 익음·안 상함), 오븐·진열대·손에 있는 것 빼고
func _ready_breads() -> Array:
	var out: Array = []
	var DL := preload("res://scripts/display_logic.gd")
	for n in get_tree().get_nodes_in_group("items"):
		if not (n is DoughScript):
			continue
		var d := n as DoughScript
		if not d.is_bread() or not d.salted or d.is_held or d.is_stale() or DL.bad_reason(d) != "":
			continue
		var h: Variant = d.get("holder")
		if h != null:
			continue  # 진열대·예약 상자 등에 있음
		var pan: Variant = preload("res://scripts/pan_item.gd").pan_of(d)
		if pan != null and (bool(pan.get("is_held")) or bool(pan.call("_in_oven"))):
			continue
		if d.global_position.y < 0.5:
			continue
		out.append(d)
	return out
