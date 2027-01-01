extends "res://scripts/fixture_logic.gd"
## 데크 오븐 (2단). 항상 예열되어 있다.
## 단마다: 클릭으로 문 열기/닫기, 문이 열려 있으면 팬 넣기/꺼내기.
## 넣은 팬 위의 반죽이 구워진다 (문이 열려 있으면 열이 빠져 천천히).
## 남은 시간은 보여주지 않는다 — 문을 열어 색을 보고 판단한다.

const Props := preload("res://scripts/props.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const DirtScript := preload("res://scripts/dirt.gd")
const Sfx := preload("res://scripts/sfx.gd")
const PourAudio := preload("res://scripts/pour_audio.gd")

const DOOR_OPEN_DEG := 88.0

var _decks: Array[Dictionary] = []
## 단마다 상태: {"open": bool, "pan": PanScript, "door": Node3D, "seat": Transform3D, "tween": Tween}
var _state: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("oven")
	_decks = Props.oven_decks(size)
	# 늘 켜져 있는 오븐: 낮은 팬 소리 + 열기 웅웅
	var hum := Sfx.attach_loop(self, Sfx.hum_loop(50.0, 0.25, 0.22), -10.0, 2.5)
	hum.position = Vector3(0, size.y * 0.3, size.z * 0.4)
	var model := get_parent().get_node_or_null("Model")
	for i in _decks.size():
		var seat := Transform3D.IDENTITY
		var door: Node3D = null
		if model != null:
			var marker := model.get_node_or_null("Deck%d" % i) as Node3D
			if marker != null:
				seat = marker.transform
			door = model.get_node_or_null("Door%d" % i) as Node3D
		# 버터가 녹아 철판에서 지글지글: 소리 + 튀는 기름 방울
		var sz := PourAudio.new()
		sz.kind = "sizzle"
		add_child(sz)
		sz.position = seat.origin + Vector3(0, 0.04, 0)
		var drops := _make_drops()
		drops.position = seat.origin + Vector3(0, 0.03, 0)
		add_child(drops)
		_state.append({"open": false, "pan": null, "door": door, "seat": seat, "tween": null, "sizzle": sz, "drops": drops})
		if door != null:
			var door_body := door.get_node_or_null("DoorBody")
			if door_body != null:
				door_body.set_meta("logic", self)


## 바라본 곳 → {"index": 단 번호(-1 = 없음), "door": 문을 직접 봤는지}
## 문은 몸통 앞면보다 바깥에 있어서, 앞면보다 앞쪽에 맞았으면 문이다 (닫힌 문·열려 누운 문 모두).
func _deck_at(hit_pos: Vector3) -> Dictionary:
	var local := body().to_local(hit_pos)
	var front := size.z * 0.5
	if local.z < front - 0.05:
		return {"index": -1}
	if local.z > front + 0.004:
		# 문: 경첩(아래 끝) 높이가 맞은 곳보다 낮은 것 중 가장 높은 문
		var best := -1
		for i in _decks.size():
			var hinge: float = float(_decks[i]["open_bottom"]) - 0.04
			if local.y >= hinge - 0.03:
				best = i
		return {"index": best, "door": true}
	for i in _decks.size():
		var d := _decks[i]
		if absf(local.x - float(d["x"])) > float(d["panel_w"]) * 0.5:
			continue
		if local.y >= float(d["open_bottom"]) - 0.06 and local.y <= float(d["open_top"]) + 0.08:
			return {"index": i, "door": false}
	return {"index": -1}


func get_action(held: Object, hit_pos: Vector3) -> String:
	var at := _deck_at(hit_pos)
	var i: int = at["index"]
	if i < 0:
		return ""
	var st := _state[i]
	var open := bool(st["open"])
	if bool(at["door"]) or not open:
		return "클릭: 문 닫기" if open else "클릭: 문 열기"
	if held != null:
		if held is PanScript and st["pan"] == null and _dirty(held):
			return "기름때 낀 철판이에요 · 싱크대에서 수세미로 씻어요"
		return "클릭: 팬 넣기" if held is PanScript and st["pan"] == null else ""
	if st["pan"] != null:
		return "클릭: 팬 꺼내기"
	return "클릭: 문 닫기"


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	var at := _deck_at(hit_pos)
	var i: int = at["index"]
	if i < 0:
		return {}
	var st := _state[i]
	var open := bool(st["open"])
	if bool(at["door"]) or not open:
		_set_door(i, not open)
		return {}
	if held != null:
		if held is PanScript and st["pan"] == null and _dirty(held):
			hud_toast("기름때 낀 철판은 못 넣어요. 싱크대에서 수세미로 씻어요")
			return {}
		if held is PanScript and st["pan"] == null:
			var pan := held as PanScript
			st["pan"] = pan
			st["closed_once"] = false  # 문을 닫기 전까지는 굽지 않음
			var seat: Transform3D = st["seat"]
			seat.origin.y += pan.half_extents.y
			hold_item(pan, seat)
			Sfx.play_at(self, Sfx.noise_burst(0.18, 0.05, 0.5), -6.0)
			Sfx.play_at(self, Sfx.knock(760.0, 0.12, 0.4, 0.6), -8.0)
			get_tree().call_group("tutorial", "on_event", "oven_in")
			return {"take": true}
		return {}
	if st["pan"] != null:
		var out: PanScript = st["pan"]
		st["pan"] = null
		release_item(out)
		for dough in out.carried_items():
			if dough.has_method("finish_bake"):
				dough.call("finish_bake")
		# 구운 철판엔 기름때가 낀다: 빵을 다 내린 뒤에 보임 (그 전엔 다시 오븐에 넣어 더 구울 수 있음)
		if not out.carried_items().is_empty():
			out.greasy_pending = true
		Sfx.play_at(self, Sfx.noise_burst(0.18, 0.05, 0.5), -6.0)
		Sfx.play_at(self, Sfx.knock(760.0, 0.12, 0.4, 0.6), -8.0)
		get_tree().call_group("tutorial", "on_event", "oven_out")
		return {"give": out}
	_set_door(i, false)
	return {}


func _set_door(i: int, open: bool) -> void:
	var st := _state[i]
	st["open"] = open
	if not open and st["pan"] != null and is_instance_valid(st["pan"]) and not net_view_only():
		var raw := 0
		for d in (st["pan"] as PanScript).carried_items():
			if d.get("rolled") == false and float(d.get("baked_sec")) <= 0.0:
				raw += 1
		if raw > 0:
			hud_toast("성형하지 않은 반죽 %d개는 구워지지 않아요 (밀고 끝까지 말아서 모양을 만든 뒤 구워요)" % raw)
	if not open and st["pan"] != null:
		st["closed_once"] = true
	Sfx.play_at(self, Sfx.noise_burst(0.12 if open else 0.08, 0.2, 0.35), -8.0)
	# 문 경첩 삐걱 + 닫힐 때 철컥
	if open:
		Sfx.play_at(self, Sfx.knock(330.0, 0.06, 0.3, 0.2), -12.0, 1.3)
	else:
		get_tree().create_timer(0.33).timeout.connect(func() -> void: Sfx.play_at(self, Sfx.knock(980.0, 0.08, 0.5, 0.8), -6.0))
	if open:
		Sfx.play_at(self, Sfx.noise_burst(0.5, 0.3, 0.12), -14.0)  # 열기가 훅 빠지는 소리
	var door: Node3D = st["door"]
	if door == null:
		return
	var old: Variant = st["tween"]
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := create_tween()
	tw.tween_property(door, "rotation:x", deg_to_rad(DOOR_OPEN_DEG) if open else 0.0, 0.35) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT if open else Tween.EASE_IN)
	st["tween"] = tw


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var open_rate := float(GameData.section("process").get("bake_open_rate", 0.3))
	for st in _state:
		var pan: Variant = st["pan"]
		if pan == null or not is_instance_valid(pan):
			_set_sizzle(st, 0.0)
			continue
		# 넣고 문을 닫는 순간부터 굽는다. 굽는 중에 문을 열어 보면 천천히(open_rate)
		var rate := 1.0
		if bool(st["open"]):
			rate = open_rate if bool(st.get("closed_once", false)) else 0.0
		var hot := 0.0
		if rate <= 0.0:
			# 문을 닫기 전: 굽기를 아예 안 부른다 (부르기만 해도 반죽 재질이 구운 빵용으로 바뀌어 어두워짐)
			_set_sizzle(st, 0.0)
			continue
		for dough in (pan as PanScript).carried_items():
			# 성형(끝까지 말기)하지 않은 반죽은 굽지 않음 (철판에 올리는 건 됨). 이미 구운 빵은 계속 익음
			if dough.has_method("bake") and not net_view_only() and (bool(dough.get("rolled")) or float(dough.get("baked_sec")) > 0.0):
				dough.call("bake", delta * rate)
				if float(dough.get("butter_g")) > 0.0 and bool(dough.get("rolled")):
					hot = maxf(hot, sizzle_amount(float(dough.get("baked_sec"))))
		_set_sizzle(st, hot * (1.0 if bool(st["open"]) else 0.5))


func net_state() -> Dictionary:
	var decks: Array = []
	for st in _state:
		decks.append({"open": bool(st["open"]), "pan": st["pan"] if st["pan"] != null and is_instance_valid(st["pan"]) else null, "closed_once": bool(st.get("closed_once", false))})
	return {"decks": decks}


func apply_net(d: Dictionary) -> void:
	var decks: Array = d.get("decks", [])
	for i in mini(decks.size(), _state.size()):
		var dd: Dictionary = decks[i]
		_state[i]["pan"] = dd.get("pan")
		_state[i]["closed_once"] = bool(dd.get("closed_once", false))
		if bool(dd.get("open", false)) != bool(_state[i]["open"]):
			_set_door(i, bool(dd.get("open", false)))


## 이 철판을 오븐 칸에 넣어 두었는지
func holds_pan(pan: Object) -> bool:
	for st in _state:
		if st["pan"] == pan:
			return true
	return false


func _dirty(pan: Object) -> bool:
	var d := DirtScript.of(pan as Node)
	return d != null and bool(d.call("is_dirty"))


## 구운 시간 → 지글거림 세기 0~1: 버터가 녹기 시작하면(약 6초) 커지고, 다 배어 나오면(50초 넘어) 잦아든다
static func sizzle_amount(sec: float) -> float:
	var sp: Dictionary = GameData.section("process").get("sizzle", {})
	var on := smoothstep(float(sp.get("start_sec", 6.0)), float(sp.get("full_sec", 16.0)), sec)
	var off := 1.0 - smoothstep(float(sp.get("fade_sec", 48.0)), float(sp.get("end_sec", 70.0)), sec)
	return on * off


func _set_sizzle(st: Dictionary, amount: float) -> void:
	var sz: Variant = st.get("sizzle")
	if sz != null:
		(sz as Node).set("intensity", amount)
	var drops: Variant = st.get("drops")
	if drops is CPUParticles3D:
		var p := drops as CPUParticles3D
		p.emitting = amount > 0.15
		p.speed_scale = lerpf(0.6, 1.2, clampf(amount, 0.0, 1.0))


## 철판 위에서 톡톡 튀는 작은 버터 방울
func _make_drops() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 14
	p.lifetime = 0.35
	p.emitting = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.2, 0.004, 0.14)
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 0.15
	p.initial_velocity_max = 0.4
	p.gravity = Vector3(0, -3.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var m := SphereMesh.new()
	m.radius = 0.0022
	m.height = 0.0044
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#ffe9a8")
	mat.emission_enabled = true
	mat.emission = Color("#ffcf70")
	mat.emission_energy_multiplier = 0.4
	mat.roughness = 0.2
	m.material = mat
	p.mesh = m
	return p
