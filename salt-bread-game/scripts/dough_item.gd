extends "res://scripts/pickable_item.gd"
## 작업대에 꺼낸 반죽 조각. 순서대로 모양이 바뀐다.
##   덩어리 → (스크래퍼로 자르기) → (밀대로 밀기) 길쭉한 삼각형 → (버터 올리기) → (빈손으로 말기) 소금빵 모양
## 덩어리일 때는 저울에 달 수 있고, 볼을 보며 클릭하면 다시 볼에 담긴다.
## 끝까지 말지 않고 손을 떼면 말린 부분이 다시 풀린다.

const Kit := preload("res://scripts/mesh_kit.gd")
const BowlScript := preload("res://scripts/bowl_item.gd")
const SELF_PATH := "res://scripts/dough_item.gd"

## 볼록한 모양(반죽·밀린 반죽)의 단면: 바깥 테두리를 얼마나 줄이고(s) 어느 높이(y)에 두는지
const RING_S := [1.0, 1.0, 0.94, 0.8, 0.55, 0.25, 0.0]
const RING_Y := [0.0, 0.35, 0.68, 0.88, 0.97, 1.0, 1.0]
## 볼록한 모양의 부피 / (바닥 넓이 × 높이)
const PILLOW_FILL := 0.8
const OUTLINE_POINTS := 48

var grams := 0.0
## 발효 정도 (부피 계산용)
var proof := 1.0
## 치댄 정도
var knead := 1.0
## 재료 구성 (볼에 다시 담을 때 필요). 합계 = grams
var contents: Dictionary = {}
var measure_result: Dictionary = {}
## 품질 점수 {"measure", "knead", "proof", "shape"} — 나중 단계(맛 점수)에서 쓴다
var quality: Dictionary = {}

## 성형 상태
var flatten := 0.0  ## 0 = 덩어리, 1 = 길쭉한 삼각형으로 다 밀림
var butter_g := 0.0
var cheese_g := 0.0  ## 치즈 소금빵: 말 때 넣은 치즈 (g)
var sausage_g := 0.0  ## 소시지 소금빵: 말 때 넣은 소시지 (g)
var brush := 0.0  ## 명란 소금빵: 구운 뒤 붓으로 바른 명란버터 (0~1, 1 이면 다 바름)
var recipe_id := ""  ## 어느 레시피 볼에서 나온 반죽인지 (치즈 소금빵 반죽이면 치즈를 올리라고 알려 줌)
var res_info: Dictionary = {}  ## 예약 주문용으로 만든 반죽이면 그 주문 {id, label, ...}
var roll := 0.0  ## 0 → 1 넓은 쪽부터 말린 정도
var rolled := false  ## 끝까지 말아서 모양이 굳음
var rolling_now := false  ## 지금 손으로 말고 있음 (아니면 덜 말린 부분이 풀린다)
## 오븐에서 구운 시간(초). 0 이면 아직 안 구움
var baked_sec := 0.0
var _bake_mat: StandardMaterial3D
## 구운 뒤 위에 소금을 뿌렸는지
var salted := false
var bake_day := -1  ## 구운 날 (처음 오븐에 들어간 날)
var age_days := 0  ## 구운 지 며칠 (1 = 딱딱, 2 = 곰팡이)
var _flies: Array[Node3D] = []
var _fly_t := 0.0
var _log_r := 0.0
var _log_len := 0.0
var _skirt_mi: MeshInstance3D  ## 바닥에 버터가 녹아 튀겨진 바삭한 테두리 (구울 때 생김)
var _skirt_mat: StandardMaterial3D
var _tail_mi: MeshInstance3D  ## 다 말고 남은 삼각형 끝자락 (빵 뒤쪽 아래에 깔림)

## 지금 모양의 반지름(덩어리일 때)과 높이 — 자르기·놓기 계산에 쓴다
var radius := 0.05
var dome_height := 0.03

var _shape_root: Node3D
var _sheet_mi: MeshInstance3D
var _log_mi: MeshInstance3D
var _butter_mi: MeshInstance3D
var _cheese_mi: MeshInstance3D
var _cheese_ends: Array[MeshInstance3D] = []
static var _cheese_mat: StandardMaterial3D
var _sausage_mi: MeshInstance3D  ## 밀어 편 반죽 위에 올린 소시지 (말면 안에 감기고 양 끝이 보임)
static var _sausage_mat: StandardMaterial3D
var _roe: Array[MeshInstance3D] = []  ## 명란버터 알갱이 (바를수록 늘어남)
static var _roe_mat: StandardMaterial3D
var _box: BoxShape3D
var _col: CollisionShape3D
var _key := ""

static var _material: StandardMaterial3D
static var _butter_mat: StandardMaterial3D


## 반죽 덩어리를 만들어 parent 에 넣는다.
## data: bowl.take_dough() 형식 (grams, contents, knead, proof, measure_result, quality)
## bottom_pos: 바닥 가운데 위치
static func spawn(parent: Node, data: Dictionary, bottom_pos: Vector3) -> RigidBody3D:
	var d: RigidBody3D = load(SELF_PATH).new()
	d.set("grams", float(data.get("grams", 0.0)))
	d.set("proof", float(data.get("proof", 0.0)))
	d.set("knead", float(data.get("knead", 1.0)))
	var c: Dictionary = data.get("contents", {})
	var mr: Dictionary = data.get("measure_result", {})
	var q: Dictionary = data.get("quality", {})
	d.set("contents", c.duplicate())
	d.set("measure_result", mr.duplicate(true))
	d.set("quality", q.duplicate())
	d.set("recipe_id", str(data.get("recipe_id", "")))
	d.set("res_info", (data.get("res_info", {}) as Dictionary).duplicate(true))
	d.set("impact_sound", str((GameData.section("sounds").get("impact_by_model", {}) as Dictionary).get("dough", "")))
	d.call("_build")
	d.position = bottom_pos + Vector3.UP * (float(d.get("dome_height")) * 0.5 + 0.002)
	parent.add_child(d)
	return d


## 이 반죽을 frac(0~1) 만큼 떼어낸 데이터
func portion(frac: float) -> Dictionary:
	var part := {}
	for id in contents:
		part[id] = float(contents[id]) * frac
	return {
		"grams": grams * frac,
		"contents": part,
		"knead": knead,
		"proof": proof,
		"measure_result": measure_result,
		"quality": quality,
		"recipe_id": recipe_id,
		"res_info": res_info,
	}


## 무게 → 반지름 (낮게 퍼진 둔덕 모양)
static func radius_for(g: float, proof_value: float) -> float:
	var ml := g / 1.05 * BowlScript.rise_factor(proof_value)
	return pow(ml / (2.0 / 3.0 * PI * 0.6), 1.0 / 3.0) / 100.0


# ---------------------------------------------------------------- 상태

## 자르기·볼에 담기가 되는 덩어리 상태
func is_piece() -> bool:
	return flatten <= 0.001 and roll <= 0.001 and not rolled and baked_sec <= 0.0


## 다 밀린 삼각형 (버터 올리기·말기 가능)
func is_sheet() -> bool:
	return flatten >= 1.0 and not rolled and baked_sec <= 0.0


## 집을 수 있는지 (밀다 만 반죽·펼친 반죽은 흐물거려서 못 든다)
func can_pick() -> bool:
	return is_piece() or rolled or baked_sec > 0.0


## 밀기·말기를 시작할 때: 고정하고, 아직 덩어리면 넓은 쪽(+Z)이 플레이어를 보게 돌려 놓는다
func face_toward(from_pos: Vector3) -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	if not is_piece():
		return
	var to_player := from_pos - global_position
	to_player.y = 0.0
	if to_player.length() < 0.01:
		return
	global_basis = Basis(Vector3.UP, atan2(to_player.x, to_player.z))


func add_flatten(amount: float) -> void:
	if rolled or roll > 0.001 or baked_sec > 0.0:
		return
	flatten = clampf(flatten + amount, 0.0, 1.0)
	_soon_rebuild()


## 밀린 반죽 넓은 쪽에 버터 올리기. 올릴 수 없으면 false.
func add_butter(g: float) -> bool:
	if not is_sheet() or butter_g > 0.0 or roll > 0.001:
		return false
	butter_g = g
	_rebuild()
	return true


## 밀린 반죽에 치즈 올리기 (치즈 소금빵). 버터와 같이, 말기 전에. 올릴 수 없으면 false.
func add_cheese(g: float) -> bool:
	if not is_sheet() or cheese_g > 0.0 or sausage_g > 0.0 or roll > 0.001:
		return false
	cheese_g = g
	_rebuild()
	return true


## 치즈 소금빵인지
func is_cheese() -> bool:
	return cheese_g > 0.0


## 밀린 반죽에 소시지 올리기 (소시지 소금빵). 치즈와 같이 말기 전에, 한 반죽에 속재료는 하나만
func add_sausage(g: float) -> bool:
	if not is_sheet() or cheese_g > 0.0 or sausage_g > 0.0 or roll > 0.001:
		return false
	sausage_g = g
	_rebuild()
	return true


func has_filling() -> bool:
	return cheese_g > 0.0 or sausage_g > 0.0


## 명란버터를 바를 수 있는 빵인지: 구웠고, 속재료·색 반죽이 아니고(플레인·명란 반죽), 아직 다 안 바름, 상하지 않음
func can_brush() -> bool:
	if baked_sec <= 0.0 or not rolled or has_filling() or brush >= 1.0 or age_days > 0:
		return false
	return recipe_id == "" or not GameData.recipe(recipe_id).has("tint")


func is_brushed() -> bool:
	return brush >= 1.0


## 붓질 한 번 (amount 0~1 만큼 더 바름). 다 바르면 true
func add_brush(amount: float) -> bool:
	if not can_brush():
		return false
	brush = minf(brush + amount, 1.0)
	_apply_brush()
	if brush >= 1.0:
		display_name = bread_name()
	return brush >= 1.0


## 바른 만큼 겉이 주홍빛으로 반질반질 + 명란 알갱이
func _apply_brush() -> void:
	if _bake_mat == null or brush <= 0.0:
		return
	_bake_mat.albedo_color = bread_color(recipe_id, baked_sec).lerp(GameData.color(GameData.section("ingredients").get("mentaiko", {}).get("glaze"), Color("#e07a56")), 0.62 * brush)
	_bake_mat.clearcoat = maxf(_bake_mat.clearcoat, 0.75 * brush)
	if _roe_mat == null:
		_roe_mat = StandardMaterial3D.new()
		_roe_mat.albedo_color = GameData.color(GameData.section("ingredients").get("mentaiko", {}).get("color"), Color("#d8563e"))
		_roe_mat.roughness = 0.3
	var want := int(roundf(float(GameData.section("process").get("roe_dots", 16)) * brush))
	if _roe.size() >= want or not rolled or _log_r <= 0.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = get_instance_id() + 31
	var dot := BoxMesh.new()
	dot.size = Vector3(0.0028, 0.0018, 0.0028)
	for i in want:
		var t := clampf(0.5 + rng.randfn(0.0, 0.16), 0.15, 0.85)
		var a := PI * 0.5 + rng.randfn(0.0, 0.45)
		var sc := rng.randf_range(0.7, 1.3)
		if i < _roe.size():
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = dot
		mi.material_override = _roe_mat
		mi.scale = Vector3.ONE * sc
		mi.position = log_point(t, a, _log_r, _log_len, 3.0) + Vector3.UP * 0.001
		_shape_root.add_child(mi)
		_roe.append(mi)


func add_roll(amount: float) -> void:
	if not is_sheet():
		return
	roll = clampf(roll + amount, 0.0, 1.0)
	if roll >= 1.0:
		_finish_roll()
		_rebuild()
	else:
		_soon_rebuild()


func _finish_roll() -> void:
	# 말린 모양이 몸통 한가운데 오도록 옮긴다 (집었을 때 손앞에 바로 오게)
	var log_r := _log_radius(1.0)
	var z_log := _log_z(1.0, log_r)
	rolled = true
	rolling_now = false
	quality["shape"] = shape_score()
	global_position += global_basis * Vector3(0, 0, z_log)


## 성형 점수: 조각 무게가 목표에 가까운지 + 버터를 넣었는지
func shape_score() -> float:
	var target := piece_target_g()
	var w := clampf(100.0 - absf(grams - target) / maxf(target, 1.0) * 200.0, 0.0, 100.0)
	var b := 100.0 if butter_g > 0.0 else 40.0
	return w * 0.6 + b * 0.4


## 레시피 기준 한 조각 목표 무게
static func piece_target_g() -> float:
	var recipe_id := GameData.selected_id()
	var recipe: Dictionary = GameData.recipe(recipe_id)
	var ing: Dictionary = GameData.recipe_targets(recipe)
	var sum := 0.0
	for id in ing:
		sum += float(ing[id])
	return sum / maxf(float(GameData.pieces(recipe)), 1.0)


func weight_grams() -> float:
	return grams + butter_g + cheese_g


func _physics_process(delta: float) -> void:
	_steam_tick(delta)
	super._physics_process(delta)
	# 겹쳐 있다 튕겨 나가도 멀리 날아가 사라지지 않게 속도를 묶는다
	if not freeze and linear_velocity.length() > 3.0:
		linear_velocity = linear_velocity.normalized() * 3.0
	# 끝까지 안 말고 손을 떼면 말린 부분이 스르르 풀린다
	if not rolled and roll > 0.0 and not rolling_now and baked_sec <= 0.0:
		roll = move_toward(roll, 0.0, delta * float(GameData.section("process").get("unroll_speed", 0.6)))
		_rebuild()


# ---------------------------------------------------------------- 모양

func _build() -> void:
	mass = maxf(grams / 1000.0, 0.01)
	anchor_when_resting = true
	if _material == null:
		_material = BowlScript.dough_material()
		_material.normal_scale = 0.2
		_material.roughness = 0.55
		_material.albedo_color = Color("#f2e7cf")
		_material.vertex_color_use_as_albedo = false  # 결 명암은 구울 때부터 (bake)
		_butter_mat = Kit.material("butter", null, false)
		_cheese_mat = StandardMaterial3D.new()
		_cheese_mat.albedo_color = GameData.color(GameData.section("ingredients").get("cheese", {}).get("color"), Color("#f2b84b"))
		_cheese_mat.roughness = 0.4
	if _sausage_mat == null:
		_sausage_mat = StandardMaterial3D.new()
		_sausage_mat.albedo_color = GameData.color(GameData.section("ingredients").get("sausage", {}).get("color"), Color("#b5563c"))
		_sausage_mat.roughness = 0.35
	_material.albedo_color = Color("#f2e7cf") * tint()

	_shape_root = Node3D.new()
	add_child(_shape_root)
	_sheet_mi = MeshInstance3D.new()
	_sheet_mi.material_override = _material
	_shape_root.add_child(_sheet_mi)
	_log_mi = MeshInstance3D.new()
	_log_mi.material_override = _material

	_shape_root.add_child(_log_mi)
	_butter_mi = MeshInstance3D.new()
	_butter_mi.mesh = Kit.bevel_box(Vector3(0.07, 0.014, 0.016), 0.004)
	_butter_mi.material_override = _butter_mat
	_shape_root.add_child(_butter_mi)
	_cheese_mi = MeshInstance3D.new()
	_cheese_mi.mesh = Kit.bevel_box(Vector3(0.055, 0.008, 0.03), 0.003)
	_cheese_mi.material_override = _cheese_mat
	_shape_root.add_child(_cheese_mi)
	# 다 말면 양 끝으로 치즈가 살짝 삐져나온다 (구우면 녹아 흘러내린 모양)
	for i in 2:
		var e := MeshInstance3D.new()
		e.mesh = Kit.bevel_box(Vector3(0.02, 0.016, 0.03), 0.006)
		e.material_override = _cheese_mat
		_shape_root.add_child(e)
		_cheese_ends.append(e)

	# 소시지: 밀어 편 반죽 위엔 가로로 한 줄, 다 말면 양 끝이 삐져나옴
	_sausage_mi = MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.0105
	sm.bottom_radius = 0.0105
	sm.height = 1.0
	sm.radial_segments = 12
	sm.rings = 1
	_sausage_mi.mesh = sm
	_sausage_mi.material_override = _sausage_mat
	_sausage_mi.rotation_degrees = Vector3(0, 0, 90)
	_sausage_mi.visible = false
	_shape_root.add_child(_sausage_mi)

	_box = BoxShape3D.new()
	_col = CollisionShape3D.new()
	_col.shape = _box
	add_child(_col)
	_rebuild()


func _volume_m3() -> float:
	return grams / 1.05 * lerpf(BowlScript.rise_factor(proof), 1.3, clampf(flatten, 0.0, 1.0)) * 1e-6


## 다 밀었을 때 삼각형 크기 (길이, 넓은 쪽 폭). 무게에 따라 조금 달라진다.
func _sheet_dims() -> Vector2:
	var p := GameData.section("process")
	var s := sqrt(maxf(grams, 1.0) / maxf(piece_target_g(), 1.0))
	return Vector2(float(p.get("sheet_length", 0.26)) * s, float(p.get("sheet_width", 0.11)) * s)


## 다 밀린 삼각형 반죽의 두께
func _sheet_height() -> float:
	var d := _sheet_dims()
	return maxf(_volume_m3() / (d.x * d.y * 0.5 * PILLOW_FILL), 0.004)


## 말린 부분(통나무 모양)의 반지름
func _log_radius(r: float) -> float:
	var d := _sheet_dims()
	var rolled_vol := _volume_m3() * (1.0 - pow(1.0 - r, 2.0))
	return maxf(sqrt(rolled_vol / (PI * d.y * 0.95 * 0.75)), _sheet_height() * 0.6)


## 말린 부분이 놓이는 z (넓은 쪽 +Z 에서 뾰족한 끝 -Z 쪽으로 굴러감)
func _log_z(r: float, log_r: float) -> float:
	var d := _sheet_dims()
	return lerpf(d.x / 3.0, -d.x * 2.0 / 3.0, r) + log_r * 0.5


## 밀기·말기처럼 한 프레임에 여러 번 바뀔 때: 모양은 프레임마다 한 번만 다시 만든다 (멈칫 줄이기)
var _rebuild_queued := false


func _soon_rebuild() -> void:
	if not is_inside_tree():
		_rebuild()
		return
	if _rebuild_queued:
		return
	_rebuild_queued = true
	_do_rebuild.call_deferred()


func _do_rebuild() -> void:
	_rebuild_queued = false
	if is_instance_valid(self):
		_rebuild()


func _rebuild() -> void:
	var key := "%d_%d_%d_%d" % [roundi(flatten * 120.0), roundi(roll * 120.0), int(butter_g > 0.0), int(rolled)] + "_%d_%d" % [int(cheese_g > 0.0), int(sausage_g > 0.0)]
	if key == _key:
		return
	_key = key
	var bounds := AABB()
	var d := _sheet_dims()
	var width := d.y
	var z_wide := d.x / 3.0
	var z_tip := -d.x * 2.0 / 3.0

	# 1) 펼쳐진 부분 (덩어리 → 삼각형, 말기 중에는 남은 삼각형)
	var sheet_h := 0.0
	if not rolled and roll < 0.985:
		var outline: PackedVector2Array
		if roll <= 0.001:
			var r0 := radius_for(grams, proof)
			outline = _blend_outline(r0, z_wide, width, z_tip, flatten)
			sheet_h = maxf(_volume_m3() / (_area(outline) * PILLOW_FILL), 0.004)
			radius = r0
		else:
			var z_cut := lerpf(z_wide, z_tip, roll)
			var w_cut := width * (z_cut - z_tip) / (z_wide - z_tip)
			outline = _triangle_outline(z_cut, w_cut, z_tip, OUTLINE_POINTS)
			sheet_h = _sheet_height()
		_sheet_mi.mesh = _pillow(outline, sheet_h)
		_sheet_mi.visible = true
		bounds = _outline_aabb(outline, sheet_h)
	else:
		_sheet_mi.visible = false

	# 2) 말린 부분
	var top := sheet_h
	if roll > 0.001 or rolled:
		var r := 1.0 if rolled else roll
		var log_r := _log_radius(r)
		var log_len := width * 0.95
		_log_r = log_r
		_log_len = log_len
		_log_mi.mesh = _log_mesh(log_r, log_len, 1.0 + 2.5 * r, rolled)
		var z := 0.0 if rolled else _log_z(r, log_r)
		_log_mi.position = Vector3(0, 0, z)
		_log_mi.visible = true
		_update_tail(rolled)
		var log_box := AABB(Vector3(-log_len * 0.5, 0, z - log_r * 1.1), Vector3(log_len, log_r * 1.8, log_r * 2.4))
		bounds = bounds.merge(log_box) if _sheet_mi.visible else log_box
		top = maxf(top, log_r * 1.8)
	else:
		_log_mi.visible = false
		_update_tail(false)

	# 3) 버터: 넓은 쪽에 가로로. 말리기 시작해 그 자리를 지나면 안에 감긴다.
	var butter_z := z_wide - 0.03
	var z_cut_now := lerpf(z_wide, z_tip, roll)
	_butter_mi.visible = butter_g > 0.0 and not rolled and z_cut_now > butter_z - 0.005
	_butter_mi.position = Vector3(0, sheet_h + 0.006, butter_z)
	var cheese_z := z_wide - 0.065
	_cheese_mi.visible = cheese_g > 0.0 and not rolled and z_cut_now > cheese_z - 0.005
	_cheese_mi.position = Vector3(0, sheet_h + 0.004, cheese_z)
	for i in _cheese_ends.size():
		var e := _cheese_ends[i]
		e.visible = cheese_g > 0.0 and rolled
		if e.visible:
			var sx := -1.0 if i == 0 else 1.0
			e.position = Vector3(sx * (_log_len * 0.5 - 0.004), _log_r * 0.55, 0.0)
	var sausage_z := z_wide - 0.05
	if sausage_g > 0.0 and rolled:
		_sausage_mi.visible = true
		_sausage_mi.position = Vector3(0, _log_r * 0.7, _log_mi.position.z)
		_sausage_mi.scale = Vector3(1.0, _log_len + 0.03, 1.0)  # 원기둥 높이 방향이 가로 (양 끝 1.5cm씩 보임)
	elif sausage_g > 0.0 and z_cut_now > sausage_z - 0.005:
		_sausage_mi.visible = true
		_sausage_mi.position = Vector3(0, sheet_h + 0.011, sausage_z)
		_sausage_mi.scale = Vector3(1.0, minf(width * 0.8, 0.11), 1.0)
	else:
		_sausage_mi.visible = false

	# 높이·충돌 맞추기 (바닥 높이는 그대로 두고 위로만 커지거나 줄어듦)
	var old_half := half_extents.y if _box.size.y > 0.0 else -1.0
	var h := maxf(top, 0.004)
	_shape_root.position = Vector3(0, -h * 0.5, 0)
	_box.size = Vector3(maxf(bounds.size.x, 0.01), h, maxf(bounds.size.z, 0.01))
	var c := bounds.get_center()
	_col.position = Vector3(c.x, 0, c.z)
	half_extents = Vector3(maxf(absf(bounds.position.x), absf(bounds.end.x)), h * 0.5,
		maxf(absf(bounds.position.z), absf(bounds.end.z)))
	dome_height = h
	if old_half > 0.0 and is_inside_tree() and absf(h * 0.5 - old_half) > 0.0001:
		global_position += global_basis.y * (h * 0.5 - old_half)

	if rolled:
		display_name = "성형한 %s반죽" % _kind_prefix()
	elif cheese_g > 0.0:
		display_name = "치즈 넣은 반죽"
	elif sausage_g > 0.0:
		display_name = "소시지 넣은 반죽"
	elif butter_g > 0.0:
		display_name = "버터 올린 반죽"
	elif flatten >= 1.0:
		display_name = "밀린 반죽"
	elif flatten > 0.001:
		display_name = "미는 중인 반죽"
	else:
		display_name = "반죽"


## 덩어리(원)와 삼각형 사이를 t 만큼 섞은 테두리
static func _blend_outline(r0: float, z_wide: float, width: float, z_tip: float, t: float) -> PackedVector2Array:
	var tri := _triangle_outline(z_wide, width, z_tip, OUTLINE_POINTS)
	var out := PackedVector2Array()
	for p in tri:
		var c := p.normalized() * r0 if p.length() > 0.0001 else Vector2.ZERO
		out.append(c.lerp(p, clampf(t, 0.0, 1.0)))
	return out


## 넓은 쪽(z_wide, 폭 w) → 뾰족한 끝(z_tip) 삼각형 테두리. 모서리를 둥글린다.
static func _triangle_outline(z_wide: float, w: float, z_tip: float, n: int) -> PackedVector2Array:
	var corners: Array[Vector2] = [Vector2(-w * 0.5, z_wide), Vector2(w * 0.5, z_wide), Vector2(0, z_tip)]
	var lens: Array[float] = []
	var total := 0.0
	for i in 3:
		var l := corners[(i + 1) % 3].distance_to(corners[i])
		lens.append(l)
		total += l
	var pts := PackedVector2Array()
	for k in n:
		var s := total * float(k) / float(n)
		var e := 0
		while e < 2 and s > lens[e]:
			s -= lens[e]
			e += 1
		pts.append(corners[e].lerp(corners[(e + 1) % 3], clampf(s / maxf(lens[e], 0.00001), 0.0, 1.0)))
	for _pass in 3:
		var smoothed := PackedVector2Array()
		for i in n:
			smoothed.append((pts[(i - 1 + n) % n] + pts[i] * 2.0 + pts[(i + 1) % n]) * 0.25)
		pts = smoothed
	return pts


static func _area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return maxf(absf(a) * 0.5, 0.00001)


static func _outline_aabb(pts: PackedVector2Array, h: float) -> AABB:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return AABB(Vector3(lo.x, 0, lo.y), Vector3(hi.x - lo.x, h, hi.y - lo.y))


## 테두리 모양 그대로 위가 볼록한 반죽 (바닥 y = 0, 꼭대기 y = h)
static func _pillow(outline: PackedVector2Array, h: float) -> ArrayMesh:
	var n := outline.size()
	var center := Vector2.ZERO
	for p in outline:
		center += p
	center /= float(n)
	var rings: Array[PackedVector3Array] = []
	for j in RING_S.size():
		var s: float = RING_S[j]
		var y: float = h * float(RING_Y[j])
		var ring := PackedVector3Array()
		for i in n:
			var p := center + (outline[i] - center) * s
			ring.append(Vector3(p.x, y, p.y))
		rings.append(ring)
	var inside := Vector3(center.x, h * 0.3, center.y)
	var last := rings.size() - 1
	var normals: Array[PackedVector3Array] = []
	for j in rings.size():
		var nr := PackedVector3Array()
		for i in n:
			var du := rings[j][(i + 1) % n] - rings[j][(i - 1 + n) % n]
			var dv := rings[mini(j + 1, last)][i] - rings[maxi(j - 1, 0)][i]
			var nn := du.cross(dv)
			var out := rings[j][i] - inside
			if nn.length_squared() < 1e-14:
				nn = out
			if nn.dot(out) < 0.0:
				nn = -nn
			nr.append(nn.normalized())
		normals.append(nr)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in last:
		for i in n:
			var i2 := (i + 1) % n
			Kit._tri(st, rings[j][i], rings[j][i2], rings[j + 1][i2], normals[j][i], normals[j][i2], normals[j + 1][i2])
			Kit._tri(st, rings[j][i], rings[j + 1][i2], rings[j + 1][i], normals[j][i], normals[j + 1][i2], normals[j + 1][i])
	var bottom := Vector3(center.x, 0, center.y)
	for i in n:
		Kit._tri(st, bottom, rings[0][(i + 1) % n], rings[0][i], Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)
	return st.commit()


## 말린 반죽 = 소금빵 모양. X 축으로 길게 누워 있고 바닥(y = 0)은 평평하다.
## 가운데가 통통하고 양 끝이 뭉툭하게 가늘어지며, 감긴 결(turns)이 비스듬한 띠로 보인다.
## t: 0~1 길이 방향, a: 단면 각도 (PI/2 = 꼭대기)
static func log_point(t: float, a: float, r: float, length: float, turns: float) -> Vector3:
	var taper := pow(maxf(sin(PI * t), 0.0), 0.42)
	var phase := TAU * turns * t + a
	# 감긴 반죽 한 겹 한 겹이 둥근 마디로 볼록하고, 겹 사이 경계는 깊게 파인다
	var f := fposmod(phase / TAU, 1.0)
	var lobe := pow(maxf(sin(PI * f), 0.0), 0.38)
	# 마디의 앞쪽(다음 겹에 덮이는 쪽)이 조금 더 부풀어 겹친 느낌
	var lean := 0.05 * sin(PI * f) * (1.0 - f)
	var rr := r * taper * (0.74 + 0.28 * lobe + lean)
	var center_y := r * 0.78 * taper
	var y := maxf(center_y + rr * 0.95 * sin(a), 0.0)
	var bend := r * 0.3 * pow(2.0 * t - 1.0, 2.0)  # 양 끝이 살짝 앞으로 휘는 초승달 느낌
	return Vector3((t - 0.5) * length, y, rr * 1.08 * cos(a) + bend)


static func _log_mesh(r: float, length: float, turns: float, fine: bool = false) -> ArrayMesh:
	var nt := 56 if fine else 40
	var na := 40 if fine else 32
	var grid: Array[PackedVector3Array] = []
	var shade: Array[PackedFloat32Array] = []
	for i in nt + 1:
		var t := float(i) / float(nt)
		var row := PackedVector3Array()
		var srow := PackedFloat32Array()
		for j in na:
			var a := TAU * float(j) / float(na)
			row.append(log_point(t, a, r, length, turns))
			# 결 띠의 볼록한 곳·윗면·양 끝은 진하게, 결 사이 홈은 밝게, 바닥은 버터에 튀겨져 진하게
			# (구우면 겉색에 곱해져 결이 보인다)
			var fph := fposmod((TAU * turns * t + a) / TAU, 1.0)
			var ridge := pow(maxf(sin(PI * fph), 0.0), 1.5)
			var p := row[row.size() - 1]
			var tip := pow(absf(2.0 * t - 1.0), 3.0)
			var bottom := 1.0 - clampf(p.y / maxf(r * 0.25, 0.0001), 0.0, 1.0)
			# 결 사이로 살짝 벌어진 속살(밝은 줄)과 고르지 않게 구워진 얼룩
			var groove := pow(1.0 - maxf(sin(PI * fph), 0.0), 3.0) * clampf(0.3 + sin(a), 0.0, 1.0)
			var mottle := 0.05 * sin(t * 37.0 + a * 5.0) * sin(t * 13.0 - a * 3.0 + 1.3) + 0.03 * sin(t * 91.0 + a * 11.0)
			# 겹 꼭대기는 진하게 구워지고, 겹 사이 갈라진 틈은 하얀 속살
			srow.append(clampf(0.92 - 0.38 * ridge * maxf(sin(a), 0.25) - 0.08 * maxf(sin(a), 0.0) - 0.22 * tip - 0.12 * bottom + 0.6 * groove + mottle, 0.3, 1.35))
		grid.append(row)
		shade.append(srow)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var normals: Array[PackedVector3Array] = []
	for i in nt + 1:
		var nrow := PackedVector3Array()
		var t := float(i) / float(nt)
		var axis := Vector3((t - 0.5) * length, r * 0.78 * pow(maxf(sin(PI * t), 0.0), 0.42), r * 0.3 * pow(2.0 * t - 1.0, 2.0))
		for j in na:
			var du := grid[mini(i + 1, nt)][j] - grid[maxi(i - 1, 0)][j]
			var dv := grid[i][(j + 1) % na] - grid[i][(j - 1 + na) % na]
			var n := du.cross(dv)
			var out := grid[i][j] - axis
			if grid[i][j].y <= 0.0001:
				out = Vector3.DOWN
			if n.length_squared() < 1e-14:
				n = out if out.length_squared() > 1e-12 else Vector3(signf(t - 0.5), 0, 0)
			if n.dot(out) < 0.0:
				n = -n
			nrow.append(n.normalized())
		normals.append(nrow)
	for i in nt:
		for j in na:
			var j2 := (j + 1) % na
			var a := grid[i][j]
			var b := grid[i + 1][j]
			var c := grid[i + 1][j2]
			var d := grid[i][j2]
			_tri_c(st, a, b, c, normals[i][j], normals[i + 1][j], normals[i + 1][j2], shade[i][j], shade[i + 1][j], shade[i + 1][j2])
			_tri_c(st, a, c, d, normals[i][j], normals[i + 1][j2], normals[i][j2], shade[i][j], shade[i + 1][j2], shade[i][j2])
	return st.commit()


## 밝기 → 꼭짓점 색: 어두운 곳(겹 꼭대기·바닥)은 더 붉은 갈색, 1 넘는 곳(겹 사이 틈)은 크림색 속살
static func _tint(s: float) -> Color:
	if s > 1.0:
		var k := (s - 1.0) / 0.35
		var kk := clampf(k, 0.0, 1.0)
		return Color(0.84 + 0.16 * kk, 0.8 + 0.2 * kk, 0.72 + 0.28 * kk)
	# 꼭짓점 색은 1 을 못 넘어서, 전체를 조금 어둡게 두고 틈만 원래 밝기(= 구운 색 그대로)로
	return Color(s * 0.84, pow(s, 1.18) * 0.8, pow(s, 1.5) * 0.72)


## 꼭짓점 색(밝기)이 있는 삼각형. 면 방향은 법선에 맞춰 뒤집는다 (Kit._tri 와 같은 규칙).
static func _tri_c(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, sa: float, sb: float, sc: float) -> void:
	var face_n := (b - a).cross(c - a)
	if face_n.length_squared() < 1e-16:
		return
	if face_n.dot(na + nb + nc) > 0.0:
		var tp := b
		b = c
		c = tp
		var tn := nb
		nb = nc
		nc = tn
		var ts := sb
		sb = sc
		sc = ts
	st.set_color(_tint(sa))
	st.set_normal(na)
	st.add_vertex(a)
	st.set_color(_tint(sb))
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_color(_tint(sc))
	st.set_normal(nc)
	st.add_vertex(c)


# ---------------------------------------------------------------- 굽기

## 오븐이 매 프레임 부른다. 색이 진해지고 처음 20초 동안 부푼다.
func bake(dt: float) -> void:
	baked_sec += dt
	if bake_day < 0:
		var shop := get_tree().get_first_node_in_group("shop") if is_inside_tree() else null
		bake_day = int(shop.get("day")) if shop != null else 1
	if _bake_mat == null:
		_bake_mat = _material.duplicate() as StandardMaterial3D
		_sheet_mi.material_override = _bake_mat
		_log_mi.material_override = _bake_mat
		if _tail_mi != null:
			_tail_mi.material_override = _bake_mat
	# 오븐 열에 반죽이 부푼다: 처음엔 빠르게, 점점 느리게 (rise_sec 동안)
	var rise_t := clampf(baked_sec / float(GameData.section("process").get("bake_rise_sec", 24.0)), 0.0, 1.0)
	var rise := 1.0 + float(GameData.section("process").get("bake_rise", 0.22)) * (1.0 - pow(1.0 - rise_t, 2.0))
	# 오븐에서 위로 더 부풀고 길이는 조금만 늘어난다
	var k := rise - 1.0
	_shape_root.scale = Vector3(1.0 + k * 0.4, 1.0 + k * 1.3, 1.0 + k * 0.9)
	_bake_mat.albedo_color = bread_color(recipe_id, baked_sec)
	_bake_mat.vertex_color_use_as_albedo = true
	if rolled:
		_update_skirt()
	var brown := clampf((baked_sec - 20.0) / 25.0, 0.0, 1.0)
	var burn := clampf((baked_sec - 45.0) / 15.0, 0.0, 1.0)
	_bake_mat.roughness = lerpf(0.6, 0.45, brown) + 0.25 * burn
	# 겉껍질이 바삭하게 굳으면서 잔결(노멀)이 또렷해진다
	_bake_mat.normal_scale = lerpf(0.2, 0.75, brown)
	# 버터가 배어 나와 겉이 반질반질해진다 (타면 윤기가 죽음)
	_bake_mat.clearcoat_enabled = true
	_bake_mat.clearcoat = lerpf(0.0, 0.55, brown) * (1.0 - 0.7 * burn)
	_bake_mat.clearcoat_roughness = lerpf(0.5, 0.28, brown)
	_bake_mat.metallic_specular = lerpf(0.5, 0.65, brown)
	_bake_mat.subsurf_scatter_strength = lerpf(0.3, 0.05, brown)
	if brush > 0.0:
		_apply_brush()
	if not rolled:
		display_name = "굽는 반죽"
	else:
		display_name = bread_name()


## 끝까지 말면 삼각형의 뾰족한 끝이 빵 뒤쪽 아래에 혀처럼 납작하게 붙는다
func _update_tail(on: bool) -> void:
	if not on:
		if _tail_mi != null:
			_tail_mi.visible = false
		return
	if _tail_mi == null:
		_tail_mi = MeshInstance3D.new()
		_tail_mi.material_override = _bake_mat if _bake_mat != null else _material
		_shape_root.add_child(_tail_mi)
	var r := _log_r
	var half_w := _log_len * 0.11
	var outline := PackedVector2Array()
	var n := 20
	for i in n:
		var s := float(i) / float(n - 1)
		# 반타원: 밑변은 빵 아래 안쪽, 둥근 끝이 바깥으로
		var a := PI * s
		var x := cos(a) * half_w
		var z := -r * 0.5 - sin(a) * r * 0.85
		outline.append(Vector2(x, z))
	_tail_mi.mesh = _pillow(outline, r * 0.2)
	_tail_mi.position = _log_mi.position
	_tail_mi.visible = true


## 소금빵 바닥: 말아 넣은 버터가 녹아 흘러나와 철판에서 튀겨진 얇고 바삭한 테두리.
## 빵보다 조금 넓게 깔리고, 빵보다 먼저·진하게 구워진다.
var _rim_mat: StandardMaterial3D


## 테두리 outline 의 안쪽(k_in)~바깥(k_out) 띠 모양 고리 (높이 h 의 윗면 + 바깥 옆면)
static func _ring(outline: PackedVector2Array, k_in: float, k_out: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := outline.size()
	for i in n:
		var a := outline[i]
		var b := outline[(i + 1) % n]
		var ai := Vector3(a.x * k_in, h, a.y * k_in)
		var bi := Vector3(b.x * k_in, h, b.y * k_in)
		var ao := Vector3(a.x * k_out, h * 0.5, a.y * k_out)
		var bo := Vector3(b.x * k_out, h * 0.5, b.y * k_out)
		var ag := Vector3(a.x * k_out, 0.0, a.y * k_out)
		var bg := Vector3(b.x * k_out, 0.0, b.y * k_out)
		Kit._tri(st, ai, bi, bo, Vector3.UP, Vector3.UP, Vector3.UP)
		Kit._tri(st, ai, bo, ao, Vector3.UP, Vector3.UP, Vector3.UP)
		var out := Vector3(a.x, 0, a.y).normalized()
		Kit._tri(st, ao, bo, bg, out, out, out)
		Kit._tri(st, ao, bg, ag, out, out, out)
		# 바닥면 (뒤집었을 때 보이는 쪽)
		var ain := Vector3(a.x * k_in, 0.0, a.y * k_in)
		var bin := Vector3(b.x * k_in, 0.0, b.y * k_in)
		Kit._tri(st, ain, bg, bin, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)
		Kit._tri(st, ain, ag, bg, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)
	return st.commit()


func _update_skirt() -> void:
	if _log_r <= 0.0:
		return
	if _skirt_mi == null:
		var outline := PackedVector2Array()
		var n := 48
		for i in n:
			var a := TAU * float(i) / float(n)
			# 가장자리가 들쭉날쭉 (버터가 흘러나온 모양)
			var wob := 1.0 + 0.05 * sin(a * 5.0 + 0.7) + 0.03 * sin(a * 11.0 + 2.1) + 0.015 * sin(a * 17.0)
			var x := cos(a) * _log_len * 0.44 * wob
			var z := sin(a) * _log_r * 1.12 * wob + _log_r * 0.12 * pow(cos(a), 2.0)
			outline.append(Vector2(x, z))
		_skirt_mat = StandardMaterial3D.new()
		_skirt_mat.roughness = 0.3
		_skirt_mat.clearcoat_enabled = true
		_skirt_mat.clearcoat = 0.7
		_skirt_mat.clearcoat_roughness = 0.2
		_skirt_mi = MeshInstance3D.new()
		_skirt_mi.mesh = _pillow(outline, 0.0016)
		_skirt_mi.material_override = _skirt_mat
		_shape_root.add_child(_skirt_mi)
		# 가장자리: 버터가 얇게 퍼져 먼저 튀겨진 바삭한 테두리 (더 진하고 거칠게)
		_rim_mat = StandardMaterial3D.new()
		_rim_mat.roughness = 0.55
		var rim_mi := MeshInstance3D.new()
		rim_mi.mesh = _ring(outline, 0.9, 1.07, 0.0012)
		rim_mi.material_override = _rim_mat
		_skirt_mi.add_child(rim_mi)
	var grow := clampf(baked_sec / 18.0, 0.0, 1.0)
	_skirt_mi.visible = baked_sec > 3.0 and butter_g > 0.0
	_skirt_mi.position = _log_mi.position
	# 빵이 위로 부푸는 만큼(_shape_root 스케일) 테두리는 납작하게 남도록 되돌린다
	var sr := _shape_root.scale
	_skirt_mi.scale = Vector3(lerpf(0.75, 1.0, grow), 1.0 / maxf(sr.y, 0.01), lerpf(0.75, 1.0, grow))
	if GameData.recipe(recipe_id).has("bake_palette"):
		# 먹물처럼 어두운 반죽: 테두리도 같은 색 계열로 조금 더 진하게 (주황빛이 돌지 않게)
		_skirt_mat.albedo_color = bread_color(recipe_id, baked_sec).darkened(0.2)
		if _rim_mat != null:
			_rim_mat.albedo_color = bread_color(recipe_id, baked_sec).darkened(0.35)
		return
	var c := bread_color(recipe_id, baked_sec + 14.0)
	_skirt_mat.albedo_color = Color(c.r * 0.92, c.g * 0.8, c.b * 0.62)
	if _rim_mat != null:
		var c2 := bread_color(recipe_id, baked_sec + 24.0)
		_rim_mat.albedo_color = Color(c2.r * 0.85, c2.g * 0.7, c2.b * 0.5)


## 갓 구운 빵에서 김이 모락모락: 꺼낸 뒤 steam_sec 동안 점점 옅어지다 사라진다
var _steam: CPUParticles3D
var _steam_t := 0.0


func start_steam() -> void:
	var sec := float(GameData.section("process").get("steam_sec", 45.0))
	if sec <= 0.0 or not is_inside_tree():
		return
	if _steam == null:
		_steam = CPUParticles3D.new()
		_steam.amount = 12
		_steam.lifetime = 1.8
		_steam.local_coords = false
		_steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_steam.emission_sphere_radius = maxf(half_extents.x, 0.03) * 0.6
		_steam.direction = Vector3.UP
		_steam.spread = 12.0
		_steam.initial_velocity_min = 0.03
		_steam.initial_velocity_max = 0.07
		_steam.gravity = Vector3(0, 0.02, 0)
		_steam.damping_min = 0.01
		_steam.damping_max = 0.03
		_steam.scale_amount_min = 0.6
		_steam.scale_amount_max = 1.2
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.3))
		curve.add_point(Vector2(1, 1.6))
		_steam.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.0))
		grad.add_point(0.2, Color(1, 1, 1, 0.38))
		grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0.0))
		_steam.color_ramp = grad
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.07)
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.vertex_color_use_as_albedo = true
		mat.albedo_texture = _soft_dot()
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		q.material = mat
		_steam.mesh = q
		add_child(_steam)
		_steam.position = Vector3(0, half_extents.y * 0.8, 0)
	_steam_t = sec
	_steam.emitting = true
	_set_steam_alpha(1.0)


static var _dot_tex: Texture2D


## 가운데가 진하고 가장자리로 흐려지는 둥근 점 (김 한 조각)
static func _soft_dot() -> Texture2D:
	if _dot_tex != null:
		return _dot_tex
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 16.0
			img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) ** 2.0))
	_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex


func _set_steam_alpha(a: float) -> void:
	var mat := (_steam.mesh as QuadMesh).material as StandardMaterial3D
	mat.albedo_color = Color(1, 1, 1, a)


func _steam_tick(delta: float) -> void:
	if _steam == null or _steam_t <= 0.0:
		return
	_steam_t -= delta
	var total := float(GameData.section("process").get("steam_sec", 45.0))
	var k := clampf(_steam_t / maxf(total, 0.01), 0.0, 1.0)
	_set_steam_alpha(clampf(k * 1.3, 0.0, 1.0))
	if _steam_t <= 0.0:
		_steam.emitting = false


## 오븐에서 꺼낼 때: 굽기 결과를 품질에 저장
func finish_bake() -> void:
	if baked_sec <= 0.0:
		return
	var r := bake_result(baked_sec)
	if baked_sec > 20.0:
		start_steam()
	quality["bake"] = float(r.get("score", 0.0))
	quality["bake_result"] = str(r.get("result", ""))
	quality["bake_sec"] = baked_sec


## 구운 시간 → bake_colors 의 구간 (색 이름·결과·점수)
static func bake_result(sec: float) -> Dictionary:
	for entry in GameData.list("bake_colors"):
		if entry is Dictionary and sec < float((entry as Dictionary).get("until_sec", 0.0)):
			return entry
	var all := GameData.list("bake_colors")
	return all[all.size() - 1] if not all.is_empty() else {}


## 구운 시간 → 겉색. 각 구간 가운데에서 그 구간 색이 되고, 사이는 부드럽게 이어진다.
## 레시피 색 (초코 소금빵이면 코코아 빛). 반죽·구운 색에 곱함
func tint() -> Color:
	return GameData.color(GameData.recipe(recipe_id).get("tint"), Color.WHITE) if recipe_id != "" else Color.WHITE


## 이름 앞에 붙는 종류 ("초코 ", "치즈 ", "소시지 ", "먹물 ", "명란 "). 플레인은 없음
func _kind_prefix() -> String:
	var k := preload("res://scripts/service.gd").kind_of(bread_info())
	if k == "" or k == "plain_salt_bread":
		return ""
	return str(GameData.recipe(k).get("name", "")).replace("소금빵", "")


## 구운 빵 이름 ("명란 소금빵", 안 바른 명란 반죽은 "소금빵")
func bread_name() -> String:
	return "%s소금빵" % _kind_prefix()


static func bake_color(sec: float) -> Color:
	return _palette_color([], sec)


## 레시피별 구운 색: bake_palette 가 있으면 그 색들(먹물처럼 어두운 반죽도 덜 익음·황금·탐이 보이게), 없으면 기본 색 × tint
static func bread_color(rid: String, sec: float) -> Color:
	var r: Dictionary = GameData.recipe(rid) if rid != "" else {}
	var pal: Array = r.get("bake_palette", [])
	if not pal.is_empty():
		return _palette_color(pal, sec)
	return bake_color(sec) * GameData.color(r.get("tint"), Color.WHITE)


## 손님 쟁반·봉투 속 작은 빵 색 (바른 명란버터 포함)
static func info_color(info: Dictionary) -> Color:
	var c := bread_color(str(info.get("recipe_id", "")), float(info.get("baked_sec", 30.0)))
	var b := float(info.get("brush", 0.0))
	if b > 0.0:
		c = c.lerp(GameData.color(GameData.section("ingredients").get("mentaiko", {}).get("glaze"), Color("#e07a56")), 0.5 * b)
	return c


## pal: bake_colors 구간마다 바꿀 색 (비면 bake_colors 색 그대로)
static func _palette_color(pal: Array, sec: float) -> Color:
	var keys: Array[Vector2] = []  # (시간, 구간 번호)
	var colors: Array[Color] = []
	var start := 0.0
	var entries := GameData.list("bake_colors")
	for i in entries.size():
		var e: Dictionary = entries[i]
		var until := float(e.get("until_sec", 0.0))
		var c := GameData.color(pal[i] if i < pal.size() else e.get("color"), Color.WHITE)
		if i == 0:
			keys.append(Vector2(0.0, i))
			colors.append(c)
			keys.append(Vector2(until * 0.6, i))
			colors.append(c)
		elif i == entries.size() - 1:
			keys.append(Vector2(start + 6.0, i))
			colors.append(c)
		else:
			keys.append(Vector2((start + until) * 0.5, i))
			colors.append(c)
		start = until
	if keys.is_empty():
		return Color.WHITE
	if sec <= keys[0].x:
		return colors[0]
	for k in range(1, keys.size()):
		if sec <= keys[k].x:
			var t := (sec - keys[k - 1].x) / maxf(keys[k].x - keys[k - 1].x, 0.001)
			return colors[k - 1].lerp(colors[k], t)
	return colors[colors.size() - 1]


# ---------------------------------------------------------------- 토핑

## 구운 빵 위에 굵은 소금 뿌리기. 이미 뿌렸거나 안 구웠으면 false.
func add_salt_topping() -> bool:
	if baked_sec <= 0.0 or salted:
		return false
	salted = true
	quality["salt_topping"] = true
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#ffffff")
	mat.roughness = 0.45
	mat.metallic_specular = 0.6
	mat.emission_enabled = true
	mat.emission = Color("#5a5650")  # 그늘에서도 하얗게 보이게 (굵은 소금 결정)
	var flake := BoxMesh.new()
	flake.size = Vector3(0.0042, 0.0026, 0.0036)  # 굵은 소금 알갱이 (납작한 결정)
	var rng := RandomNumberGenerator.new()
	rng.seed = get_instance_id()
	for i in int(GameData.section("process").get("salt_flakes", 9)):
		var mi := MeshInstance3D.new()
		mi.mesh = flake
		mi.material_override = mat
		mi.scale = Vector3.ONE * rng.randf_range(0.6, 1.3)
		mi.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))
		if rolled and _log_r > 0.0:
			# 빵 윗면 가운데에만 조금 (길이 방향 가운데 1/4, 꼭대기 근처)
			var t := clampf(0.5 + rng.randfn(0.0, 0.11), 0.25, 0.75)
			var a := PI * 0.5 + rng.randfn(0.0, 0.3)
			mi.position = log_point(t, a, _log_r, _log_len, 3.0) + Vector3.UP * 0.0015
		else:
			var hh := dome_height
			mi.position = Vector3(rng.randf_range(-0.2, 0.2) * half_extents.x, hh, rng.randf_range(-0.2, 0.2) * half_extents.z)
		_shape_root.add_child(mi)
	return true


## 손님이 사 갈 때 넘기는 정보 (반응 고르기·평판에 씀)
func bread_info() -> Dictionary:
	return {
		"grams": grams,
		"butter_g": butter_g,
		"cheese_g": cheese_g,
		"sausage_g": sausage_g,
		"brush": brush,
		"recipe_id": recipe_id,
		"res_info": res_info,
		"rolled": rolled,
		"baked_sec": baked_sec,
		"salted": salted,
		"age_days": age_days,
		"bake_day": bake_day,
		"knead": knead,
		"proof": proof,
		"measure_result": measure_result.duplicate(true),
		"quality": quality.duplicate(),
	}


## 냉동실에 넣을 때: 성형을 마친 반죽 상태
func freeze_data() -> Dictionary:
	var d := portion(1.0)
	d["butter_g"] = butter_g
	d["cheese_g"] = cheese_g
	d["sausage_g"] = sausage_g
	d["frozen"] = true
	return d


## 냉동실에서 꺼낼 때: spawn 한 덩어리를 다 만 모양으로 되돌린다
func thaw(data: Dictionary) -> void:
	flatten = 1.0
	butter_g = float(data.get("butter_g", 0.0))
	cheese_g = float(data.get("cheese_g", 0.0))
	sausage_g = float(data.get("sausage_g", 0.0))
	roll = 1.0
	rolled = true
	rolling_now = false
	_rebuild()


## 다 구운 빵인지 (진열·판매 대상)
func is_bread() -> bool:
	return baked_sec > 0.0


# ---------------------------------------------------------------- 남은 빵 (다음 날로)

## 하루를 마칠 때 저장하는 빵 상태 (다음 날 restore 로 되살림)
func save_data() -> Dictionary:
	var d := bread_info()
	d["contents"] = contents.duplicate()
	d["bake_day"] = bake_day
	return d


## 저장한 빵을 되살린다. age: 구운 지 며칠
static func restore(parent: Node, d: Dictionary, xf: Transform3D, age: int) -> RigidBody3D:
	var b: RigidBody3D = spawn(parent, d, xf.origin)
	b.set("butter_g", float(d.get("butter_g", 0.0)))
	b.set("cheese_g", float(d.get("cheese_g", 0.0)))
	b.set("sausage_g", float(d.get("sausage_g", 0.0)))
	b.set("flatten", 1.0 if bool(d.get("rolled", false)) else 0.0)
	b.set("roll", 1.0 if bool(d.get("rolled", false)) else 0.0)
	b.set("rolled", bool(d.get("rolled", false)))
	b.call("_rebuild")
	b.set("bake_day", int(d.get("bake_day", 0)))
	b.call("bake", float(d.get("baked_sec", 0.0)))
	if bool(d.get("salted", false)):
		b.call("add_salt_topping")
	if float(d.get("brush", 0.0)) > 0.0:
		b.set("brush", float(d.get("brush", 0.0)))
		b.call("_apply_brush")
		b.set("display_name", b.call("bread_name"))
	b.set("quality", (d.get("quality", {}) as Dictionary).duplicate())
	b.global_transform = xf
	b.call("set_age", age)
	return b


func is_stale() -> bool:
	return age_days >= int(GameData.section("spoilage").get("stale_days", 1))


func is_moldy() -> bool:
	return age_days >= int(GameData.section("spoilage").get("mold_days", 2))


## 구운 지 며칠인지 정하고 모양을 바꾼다: 딱딱하면 색이 어둡고 푸석, 곰팡이면 초록 얼룩 + 날파리
func set_age(age: int) -> void:
	age_days = age
	if _bake_mat == null or age <= 0:
		return
	var sp := GameData.section("spoilage")
	_bake_mat.albedo_color = _bake_mat.albedo_color.lerp(GameData.color(sp.get("stale_color"), Color("#8a7a62")), 0.6)
	_bake_mat.clearcoat = 0.0
	_bake_mat.roughness = 0.95
	if is_moldy():
		_add_mold(sp)
		display_name = "상한 " + bread_name()
	else:
		display_name = "딱딱해진 " + bread_name()


## 곰팡이: 빵 겉면 색에 얼룩덜룩 번진 옅은 회녹색 반점을 섞는다 (튀어나온 덩어리 없이, 겉면 무늬로)
static var _mold_mask: NoiseTexture2D


func _add_mold(sp: Dictionary) -> void:
	if _bake_mat == null:
		return
	if _mold_mask == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = float(sp.get("mold_noise_freq", 0.012))
		n.fractal_octaves = 4
		var ramp := Gradient.new()
		# 잡음의 높은 곳만 얼룩으로: 가장자리는 부드럽게 흐려짐
		var cut := float(sp.get("mold_cover", 0.62))
		ramp.set_color(0, Color(0, 0, 0, 0))
		ramp.set_offset(0, cut)
		ramp.set_color(1, Color(1, 1, 1, 1))
		ramp.set_offset(1, minf(cut + 0.2, 1.0))
		_mold_mask = NoiseTexture2D.new()
		_mold_mask.width = 256
		_mold_mask.height = 256
		_mold_mask.seamless = true
		_mold_mask.noise = n
		_mold_mask.color_ramp = ramp
	var plain := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	plain.fill(GameData.color(sp.get("mold_color"), Color("#a7ad98")))
	_bake_mat.detail_enabled = true
	_bake_mat.detail_mask = _mold_mask
	_bake_mat.detail_albedo = ImageTexture.create_from_image(plain)
	_bake_mat.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_bake_mat.detail_uv_layer = BaseMaterial3D.DETAIL_UV_1
	var fly_mat := StandardMaterial3D.new()
	fly_mat.albedo_color = Color("#151515")
	var fly_mesh := SphereMesh.new()
	fly_mesh.radius = 0.0045
	fly_mesh.height = 0.006
	for i in int(sp.get("flies", 3)):
		var f := MeshInstance3D.new()
		f.mesh = fly_mesh
		f.material_override = fly_mat
		add_child(f)
		_flies.append(f)
	set_process(true)


func _process(delta: float) -> void:
	if _flies.is_empty():
		return
	_fly_t += delta
	for i in _flies.size():
		var ph := _fly_t * (3.0 + float(i) * 0.7) + float(i) * 2.1
		var rr := 0.05 + 0.02 * sin(_fly_t * 1.3 + float(i))
		_flies[i].global_position = global_position + Vector3(cos(ph) * rr, 0.07 + 0.03 * sin(ph * 1.7), sin(ph) * rr)



# ---------------------------------------------------------------- 멀티 2단계

func net_state() -> Dictionary:
	return {"n": display_name, "h": is_held, "grams": snappedf(grams, 0.1), "proof": snappedf(proof, 0.01), "knead": snappedf(knead, 0.01),
		"contents": contents, "recipe_id": recipe_id, "quality": quality, "res_info": res_info, "butter_g": butter_g, "cheese_g": cheese_g, "sausage_g": sausage_g, "brush": snappedf(brush, 0.05),
		"flatten": snappedf(flatten, 0.02), "roll": snappedf(roll, 0.02), "rolled": rolled, "baked": snappedf(baked_sec, 0.25),
		"salted": salted, "age": age_days}


func apply_net_state(d: Dictionary) -> void:
	grams = float(d.get("grams", grams))
	proof = float(d.get("proof", proof))
	knead = float(d.get("knead", knead))
	contents = (d.get("contents", contents) as Dictionary).duplicate()
	recipe_id = str(d.get("recipe_id", recipe_id))
	quality = (d.get("quality", quality) as Dictionary).duplicate()
	res_info = (d.get("res_info", res_info) as Dictionary).duplicate(true)
	butter_g = float(d.get("butter_g", butter_g))
	cheese_g = float(d.get("cheese_g", cheese_g))
	sausage_g = float(d.get("sausage_g", sausage_g))
	flatten = float(d.get("flatten", flatten))
	roll = float(d.get("roll", roll))
	rolled = bool(d.get("rolled", rolled))
	_rebuild()
	var b := float(d.get("baked", 0.0))
	if b > baked_sec + 0.001:
		bake(b - baked_sec)
	if bool(d.get("salted", false)) and not salted:
		add_salt_topping()
	if float(d.get("brush", 0.0)) > brush + 0.001:
		brush = float(d.get("brush", 0.0))
		_apply_brush()
	var age := int(d.get("age", 0))
	if age != age_days:
		set_age(age)
	is_held = bool(d.get("h", false))
	if is_held:
		_pass_players()
	display_name = str(d.get("n", display_name))
