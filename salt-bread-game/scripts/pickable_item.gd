extends RigidBody3D

const Sfx := preload("res://scripts/sfx.gd")
## 집을 수 있는 물건.
## 들고 있을 때 player.gd 가 위치를 순간이동시키지 않고 속도로 끌고 다닌다.
## 그래서 물리 엔진이 충돌을 계속 처리하고, 벽·기구를 뚫지 않는다.

var display_name := ""
var is_held := false
## 붓거나 넣을 수 있는 재료 id (data 의 ingredients). 빈 문자열이면 재료가 아님.
var ingredient := ""
## 도구 종류 ("scraper" 등). 빈 문자열이면 도구 아님.
var tool_kind := ""
## 붓는 입구 위치 (물건 기준 로컬 좌표)
var pour_offset := Vector3.ZERO
## 충돌 모양의 반 크기 (로컬). 놓을 높이·저울 판정에 쓴다.
var half_extents := Vector3(0.05, 0.05, 0.05)
## 들었을 때의 자세 (나를 기준으로). 떨어뜨려 뒤집혀도 집으면 이 자세로 돌아온다.
var upright_basis := Basis.IDENTITY
## 내려놓을 때 자세 (hold_rotation_deg 로 든 자세를 따로 정한 물건만: 스크래퍼는 들 땐 세우고 놓을 땐 눕힘)
var rest_basis := Basis.IDENTITY
var lay_on_drop := false
## true 면 내려놓고 멈춘 뒤 그 자리에 고정된다 (다른 물건에 부딪혀도 안 움직임). 다시 집으면 풀림.
var anchor_when_resting := false
## true 면 내려놓았을 때 굴러가지 않는다 (밀대처럼 둥근 물건). 미끄러지기만 하고 멈춘다.
var no_roll := false
## 처음 놓여 있던 자리. 바닥 밑으로 빠지는 등 사라지면 여기로 돌아온다.
var home_transform := Transform3D.IDENTITY
var has_home := false
## 반죽기·발효기 등에 끼워져 있으면 그 기구의 Logic 노드. 빈손으로 클릭하면 기구가 처리한다.
var holder: Node = null
## 물을 담는 그릇 (물 주전자): 담을 수 있는 양과 지금 든 양 (g). 0 이면 담는 그릇이 아님.
var capacity_g := 0.0
var amount_g := 0.0
## 부딪힐 때 소리 종류 (data sounds.impacts 의 키). 빈 문자열이면 소리 없음
var impact_sound := ""
var _prev_speed := 0.0
var _hit_cool := 0.0
## 들고 있는 동안은 아주 가볍게 (다른 물건을 세게 밀어 날리지 않도록). 놓으면 원래 무게로
var _rest_mass := -1.0

var _rest_time := 0.0


func _physics_process(delta: float) -> void:
	_hit_cool = maxf(_hit_cool - delta, 0.0)
	if not _passing.is_empty() and not is_held:
		_unpass_far()
	_prev_speed = linear_velocity.length()
	# 바닥 밑으로 빠졌으면 처음 자리로 돌려놓는다
	if has_home and not is_held and global_position.y < -0.5:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		global_transform = home_transform
		return
	if not anchor_when_resting or is_held or freeze:
		return
	if linear_velocity.length() < 0.03 and angular_velocity.length() < 0.1:
		_rest_time += delta
		if _rest_time > 0.25:
			freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			freeze = true
	else:
		_rest_time = 0.0


func _ready() -> void:
	add_to_group("items")
	continuous_cd = true
	var ph := GameData.section("item_physics")
	linear_damp = float(ph.get("linear_damp", 0.3))
	angular_damp = float(ph.get("angular_damp", 1.5))
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.0
	mat.friction = 0.9
	physics_material_override = mat
	axis_lock_angular_x = no_roll
	axis_lock_angular_y = no_roll
	axis_lock_angular_z = no_roll
	if impact_sound != "":
		contact_monitor = true
		max_contacts_reported = 2
		body_entered.connect(_on_body_entered)
		_hit_cool = 1.0  # 처음 놓일 때는 소리 없이


func set_held(held: bool) -> void:
	is_held = held
	if held:
		_pass_players()
	_rest_time = 0.0
	var ph := GameData.section("item_physics")
	if held:
		if _rest_mass < 0.0:
			_rest_mass = mass
		mass = minf(mass, float(ph.get("held_mass", mass)))
	elif _rest_mass > 0.0:
		mass = _rest_mass
		_rest_mass = -1.0
	if held:
		freeze = false
	gravity_scale = 0.0 if held else 1.0
	angular_damp = 6.0 if held else float(ph.get("angular_damp", 1.5))
	# 둥근 물건은 놓은 동안 회전을 잠가서 굴러떨어지지 않게
	var lock := no_roll and not held
	axis_lock_angular_x = lock
	axis_lock_angular_y = lock
	axis_lock_angular_z = lock
	sleeping = false


## 저울에 올렸을 때 무게 (g)
func weight_grams() -> float:
	return mass * 1000.0 + amount_g


## 지금 자세에서 중심~바닥 높이
func vertical_half_extent() -> float:
	var b := global_basis
	return absf(b.x.y) * half_extents.x + absf(b.y.y) * half_extents.y + absf(b.z.y) * half_extents.z


## 든 물 양을 바꾸고 안쪽 물 높이를 맞춘다
func set_amount(g: float) -> void:
	amount_g = clampf(g, 0.0, capacity_g)
	var water := find_child("Water", true, false) as Node3D
	if water == null:
		return
	var frac := amount_g / maxf(capacity_g, 1.0)
	var h := maxf(float(water.get_meta("max_h", 0.17)) * frac, 0.001)
	water.visible = amount_g > 0.5
	water.scale.y = h
	water.position.y = float(water.get_meta("floor_y", 0.0)) + h * 0.5


## 물 높이 (월드 좌표 y). 싱크대 물줄기가 여기까지 떨어진다.
func water_surface_y() -> float:
	var water := find_child("Water", true, false) as Node3D
	if water == null:
		return global_position.y
	return (water.global_transform * Vector3(0, 0.5, 0)).y


## 내려놓거나 떨어뜨려 부딪히면 재질에 맞는 소리 (빠를수록 크게)
func _on_body_entered(_other: Node) -> void:
	if _hit_cool > 0.0 or is_held or freeze:
		return
	var snd := GameData.section("sounds")
	var min_speed := float(snd.get("impact_min_speed", 0.35))
	if _prev_speed < min_speed:
		return
	var p: Variant = (snd.get("impacts", {}) as Dictionary).get(impact_sound)
	if not (p is Array) or (p as Array).size() < 4:
		return
	_hit_cool = 0.15
	var a: Array = p
	var loud := clampf((_prev_speed - min_speed) / 2.0, 0.0, 1.0)
	Sfx.play_at(self, Sfx.knock(float(a[0]), float(a[1]), float(a[2]), float(a[3])), lerpf(-16.0, -2.0, loud), randf_range(0.92, 1.08))


# ---------------------------------------------------------------- 멀티 2단계 (net_world.gd)

## 친구 화면에 보여 줄 상태 (바뀔 때만 보냄)
func net_state() -> Dictionary:
	var d := {"n": display_name, "h": is_held}
	if capacity_g > 0.0 or amount_g > 0.0:
		d["a"] = snappedf(amount_g, 0.5)
	if has_meta("svc"):
		d["svc"] = str(get_meta("svc"))
		d["breads"] = get_meta("svc_breads", [])
		d["drink"] = str(get_meta("service_kind", "")) == "drink"
	return d


func apply_net_state(d: Dictionary) -> void:
	display_name = str(d.get("n", display_name))
	is_held = bool(d.get("h", false))
	if is_held:
		_pass_players()
	if d.has("a") and absf(float(d["a"]) - amount_g) > 0.01:
		set_amount(float(d["a"]))
	if bool(d.get("drink", false)) and str(get_meta("service_kind", "")) != "drink":
		preload("res://scripts/service.gd").fill_cup(self)


# ---------------------------------------------------------------- 든 물건은 사람 몸과 안 부딪힘 (멀티: 상대가 든 물건에 길이 막히거나 밀리지 않게)

var _passing: Array = []  ## 충돌 예외를 건 사람 몸들 (놓은 뒤 멀어지면 풂)


func _pass_players() -> void:
	if not is_inside_tree():
		return
	for b in get_tree().get_nodes_in_group("player_body"):
		if b is PhysicsBody3D and not _passing.has(b):
			add_collision_exception_with(b)
			(b as PhysicsBody3D).add_collision_exception_with(self)
			_passing.append(b)


func _unpass_far() -> void:
	for i in range(_passing.size() - 1, -1, -1):
		var b: Variant = _passing[i]
		if not is_instance_valid(b):
			_passing.remove_at(i)
			continue
		# 든 사람은 player.gd 가 따로 풂 (_released). 다른 사람은 몸에서 충분히 멀어지면
		if (b as Node3D).global_position.distance_to(global_position) > 1.0:
			var rel: Array = b.get("_released") if b.get("_released") != null else []
			if not rel.has(self) and b.get("held") != self:
				remove_collision_exception_with(b)
				(b as PhysicsBody3D).remove_collision_exception_with(self)
			_passing.remove_at(i)
