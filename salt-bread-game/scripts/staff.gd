extends "res://scripts/customer.gd"
## 알바. 손님과 같은 몸에 앞치마를 두르고 자기 자리(data staff.jobs.<job>.spot)에 서서 한 가지 일만 한다.
##   cashier 계산·포장: 계산대 앞 손님을 계산하고, 기다리는 손님에게 봉투·접시를 건넴
##   barista 음료: 음료를 기다리는 손님에게 아메리카노를 만들어 건넴
##   measure 계량: 새벽에 빈 볼에 레시피대로 재료를 계량해 둠 (하루 한 번)
##   divide 분할: 작업대에 꺼낸 큰 반죽을 레시피 개수에 맞는 무게로 나눔
##   clean 청소: 바닥에 떨어진 도구·재료는 제자리로, 떨어진 반죽·빵·봉투는 버림
## 플레이어와 부딪히지 않는다 (몸 충돌 없음).

const BowlScript := preload("res://scripts/bowl_item.gd")
const ItemBase := preload("res://scripts/pickable_item.gd")

var job := ""
var _job_spec: Dictionary = {}
var _wait := 0.0
var _measured := false
var _work_anim := 0.0


func _ready() -> void:
	_rng.seed = hash(job) + 7
	sync_to_physics = false
	_job_spec = (shop.call("staff_jobs") as Dictionary).get(job, {})
	set_meta("fixture_name", "알바 (%s)" % str(_job_spec.get("name", job)))
	ctype = "normal"
	age = "staff"
	_build_body(shop.call("cfg"))
	# 앞치마
	var apron := Props.mi_("sleeve", GameData.color(GameData.section("staff").get("apron_color"), Color("#2f4a3a")))
	Props.box(_body, Vector3(0.3, 0.6, 0.012), Vector3(0, 1.02, 0.118), apron, 0.004)
	Props.box(_body, Vector3(0.36, 0.03, 0.2), Vector3(0, 1.0, 0), apron, 0.008)
	var tag := Props.label(_body, str(_job_spec.get("name", job)), Vector3(0.08, 1.3, 0.126), 26, Color("#ffffff"))
	tag.pixel_size = 0.0004
	global_position = GameData.vec3(_job_spec.get("spot"), Vector3.ZERO)
	rotation.y = deg_to_rad(float(_job_spec.get("yaw_deg", 0.0)))
	_state = "staff"
	_mood_goal = 0.4


func _physics_process(delta: float) -> void:
	_animate(delta, false)
	_animate_detail(delta)
	if _work_anim > 0.0:
		_work_anim -= delta
		_arms[0].rotation.x = lerpf(_arms[0].rotation.x, -1.0 - 0.3 * sin(_work_anim * 12.0), clampf(delta * 10.0, 0.0, 1.0))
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
	match job:
		"cashier": _do_cashier(delta)
		"barista": _do_barista(delta)
		"measure": _do_measure(delta)
		"divide": _do_divide(delta)
		"clean": _do_clean(delta)


func _delay() -> float:
	return float(_job_spec.get("delay_sec", 3.0))


## 일을 할 거리가 있는 동안 기다렸다가 true 를 한 번 돌려준다
func _ready_to_act(has_work: bool, delta: float, wait: float) -> bool:
	if not has_work:
		_wait = 0.0
		return false
	_wait += delta
	if _wait < wait:
		return false
	_wait = 0.0
	_work_anim = 0.8
	return true


## 손님에게 바로 건넬 물건 (화면에 안 보이는 빈 노드에 종류만 붙임)
func _hand(c: Node, kind: String) -> void:
	var token := Node.new()
	token.set_meta("service_kind", kind)
	c.call("receive", token)
	if is_instance_valid(token) and not token.is_queued_for_deletion():
		token.free()


func _do_cashier(delta: float) -> void:
	var front: Variant = shop.call("front_customer_ready")
	var bag_wait: Array = shop.call("waiting_for", "bag")
	var plate_wait: Array = shop.call("waiting_for", "plate")
	if not _ready_to_act(front != null or not bag_wait.is_empty() or not plate_wait.is_empty(), delta, _delay()):
		return
	if front != null:
		shop.call("checkout")
		return
	if not bag_wait.is_empty():
		Sfx.play_at(self, Sfx.paper(), -10.0)
		_hand(bag_wait[0], "bag")
	elif not plate_wait.is_empty():
		Sfx.play_at(self, Sfx.knock(2600.0, 0.05, 0.25, 0.3), -14.0)
		_hand(plate_wait[0], "plate")


func _do_barista(delta: float) -> void:
	var wait: Array = shop.call("waiting_for", "drink")
	var brew := float(GameData.section("coffee").get("brew_sec", 5.0))
	if not _ready_to_act(not wait.is_empty(), delta, brew + _delay()):
		return
	shop.set("money", int(shop.get("money")) - int(GameData.section("coffee").get("cup_cost", 0)))
	Sfx.play_at(self, Sfx.tone(1560.0, 0.15, 0.25), -12.0)
	_hand(wait[0], "drink")


func _do_measure(delta: float) -> void:
	if _measured or str(shop.get("phase")) != "prep":
		return
	var bowl := _empty_bowl()
	if not _ready_to_act(bowl != null, delta, _delay()):
		return
	_measured = true
	var targets: Dictionary = GameData.recipe_targets()
	for id in targets:
		# 사람 손이라 조금씩 틀린다 (±2%)
		var want := float(targets[id]) * _rng.randf_range(0.98, 1.02)
		var got := float(shop.call("consume", id, want))
		if got > 0.0:
			bowl.add(id, got)
	Sfx.play_at(bowl, Sfx.noise_burst(0.4, 0.05, 0.5), -10.0)
	say("볼에 재료 계량해 뒀어요!")
	shop.call("notify", "알바(계량): 볼에 재료를 레시피대로 계량해 뒀어요")


func _empty_bowl() -> BowlScript:
	for n in get_tree().get_nodes_in_group("items"):
		if n is BowlScript and not (n as BowlScript).is_held and (n as BowlScript).total() <= 0.0 and not (n as BowlScript).has_dough():
			return n
	return null


func _do_divide(delta: float) -> void:
	var dough := _big_piece()
	if not _ready_to_act(dough != null, delta, _delay()):
		return
	var target := DoughScript.piece_target_g()
	var n := clampi(roundi(dough.grams / maxf(target, 1.0)), 2, 24)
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
	Sfx.play_at(self, Sfx.knock(1900.0, 0.03, 0.3, 0.7), -10.0)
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


func _do_clean(delta: float) -> void:
	var fallen := _fallen_items()
	if not _ready_to_act(not fallen.is_empty(), delta, _delay()):
		return
	var item: RigidBody3D = fallen[0]
	if item is DoughScript or item.has_meta("service_kind") or str(item.get("display_name")) == "종이컵":
		item.queue_free()
		say("바닥에 떨어진 건 버렸어요")
	else:
		item.linear_velocity = Vector3.ZERO
		item.angular_velocity = Vector3.ZERO
		item.global_transform = item.get("home_transform")
		say("%s 제자리에 뒀어요" % str(item.get("display_name")))
	Sfx.play_at(self, Sfx.noise_burst(0.3, 0.1, 0.5), -14.0)


## 바닥(높이 0.25m 아래)에 멈춰 있는 물건
func _fallen_items() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("items"):
		if not (n is ItemBase):
			continue
		var it := n as RigidBody3D
		if bool(it.get("is_held")) or it.get("holder") != null:
			continue
		if it.global_position.y < 0.25 and it.linear_velocity.length() < 0.1:
			if it is DoughScript or it.has_meta("service_kind") or bool(it.get("has_home")):
				out.append(it)
	return out
