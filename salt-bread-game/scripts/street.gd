extends Node3D
## 가게 앞 거리 (창밖 풍경): 보도·차도·맞은편 가게와 간판·가로수·가로등·지나가는 사람과 차·시간 따라 바뀌는 하늘.
## 웹에서도 가볍게: 그림자 없음, 단색 재질, 움직이는 건 몇 개만. 값은 data street.

const Props := preload("res://scripts/props.gd")

var _cfg: Dictionary
var _sky_mat: StandardMaterial3D
var _sky_grad: Gradient
var _glow: Array[StandardMaterial3D] = []  ## 밤에 켜지는 것 (간판·가로등·창)
var _walkers: Array[Dictionary] = []
var _cars: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _sky_t := 0.0
var _night := 0.0
var _busy := 1.0
var _test_minutes := -1.0  ## 테스트용: 0 이상이면 이 시각으로


func _ready() -> void:
	_cfg = GameData.section("street")
	_rng.seed = 7
	var z0 := float(_cfg.get("near_walk_z", 7.16))
	var road_z: Array = _cfg.get("road_z", [9.8, 16.2])
	var far_z := float(_cfg.get("far_walk_end_z", 18.4))
	var span := float(_cfg.get("span_x", 44.0))
	# 보도 (가게 쪽은 main 이 이미 깔아 둠 → 양옆으로 넓힘), 연석, 차도, 차선, 맞은편 보도
	_box(Vector3(span, 0.1, float(road_z[0]) - z0), Vector3(0, -0.06, (z0 + float(road_z[0])) * 0.5), _flat("#8a8178"))
	for x in range(-int(span * 0.5), int(span * 0.5), 2):
		_box(Vector3(0.02, 0.005, float(road_z[0]) - z0), Vector3(x, -0.008, (z0 + float(road_z[0])) * 0.5), _flat("#6f675f"))  # 보도블록 줄
	_box(Vector3(span, 0.16, 0.18), Vector3(0, 0.0, float(road_z[0])), _flat("#b7b1a8"))
	_box(Vector3(span, 0.16, 0.18), Vector3(0, 0.0, float(road_z[1])), _flat("#b7b1a8"))
	_box(Vector3(span, 0.05, float(road_z[1]) - float(road_z[0])), Vector3(0, -0.1, (float(road_z[0]) + float(road_z[1])) * 0.5), _flat("#3b3d42"))
	var mid := (float(road_z[0]) + float(road_z[1])) * 0.5
	for x in range(-int(span * 0.5), int(span * 0.5), 4):
		_box(Vector3(1.8, 0.01, 0.12), Vector3(x, -0.07, mid), _flat("#e8d27a"))
	# 횡단보도 (가게 문 앞)
	for k in 6:
		_box(Vector3(0.5, 0.01, float(road_z[1]) - float(road_z[0]) - 0.4), Vector3(-1.8 - 2.5 + k * 0.9 - 3.0, -0.07, mid), _flat("#e6e3dc"))
	_box(Vector3(span, 0.1, far_z - float(road_z[1])), Vector3(0, -0.06, (float(road_z[1]) + far_z) * 0.5), _flat("#8a8178"))
	_build_shops(far_z)
	_build_neighbors(z0)
	for x in _cfg.get("tree_x", [-4.5, 0.4, 4.2]):
		_tree(Vector3(float(x), 0, float(road_z[0]) - 0.45))
	for x in _cfg.get("far_tree_x", [-7.0, 2.5, 9.0]):
		_tree(Vector3(float(x), 0, float(road_z[1]) + 0.5))
	for x in _cfg.get("lamp_x", [-6.5, 2.4, 7.5]):
		_lamp(Vector3(float(x), 0, float(road_z[0]) - 0.25), 1.0)
		_lamp(Vector3(float(x) + 3.0, 0, float(road_z[1]) + 0.25), -1.0)
	_build_sky()
	for i in int(_cfg.get("walkers", 7)):
		_add_walker(i)
	for i in int(_cfg.get("cars", 3)):
		_add_car(i)
	_update_time(0.0)


# ---------------------------------------------------------------- 만들기

var _flats: Array[StandardMaterial3D] = []  ## 낮엔 밝고 밤엔 어두워지는 재질
var _labels: Array[Label3D] = []


## 단색 재질. 빛 계산 없이(가볍게) 시간 따라 밝기만 바꾼다
func _flat(hex: String, _rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(hex)
	m.set_meta("base", Color(hex))
	_flats.append(m)
	return m


## 밤에 불이 켜지는 재질 (간판·가로등·창·전조등). day: 낮에도 켜져 있는 정도 0~1
func _glow_mat(hex: String, day_energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(hex)
	m.set_meta("base", Color(hex))
	m.set_meta("day", day_energy)
	_glow.append(m)
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


func _sign(text: String, pos: Vector3, size: int, col: Color, parent: Node3D = null) -> Label3D:
	var l := Label3D.new()
	l.text = text
	if Props.font != null:
		l.font = Props.font
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = col
	l.outline_size = 0
	l.rotation_degrees.y = 180.0  # 가게 쪽(-Z)을 보게
	l.position = pos
	l.set_meta("base", col)
	_labels.append(l)
	(parent if parent != null else self).add_child(l)
	return l


## 맞은편 가게들: 1층 가게(유리창·차양·간판) + 위층 창문
func _build_shops(z: float) -> void:
	var shops: Array = _cfg.get("shops", [])
	var x := -float(_cfg.get("span_x", 44.0)) * 0.5 + 1.0
	var i := 0
	while x < float(_cfg.get("span_x", 44.0)) * 0.5 - 1.0:
		var s: Dictionary = shops[i % shops.size()] if not shops.is_empty() else {}
		var w := float(s.get("width", 5.0))
		var floors := int(s.get("floors", 3))
		var h := 3.2 + (floors - 1) * 2.8
		var root := Node3D.new()
		root.position = Vector3(x + w * 0.5, 0, z)
		add_child(root)
		_box(Vector3(w - 0.08, h, 0.6), Vector3(0, h * 0.5, 0.3), _flat(str(s.get("wall", "#c9b8a0"))), root)
		# 1층 유리창 + 문
		var glass := _glow_mat(str(s.get("inside", "#f4dcb0")), 0.05)
		_box(Vector3(w * 0.62, 1.9, 0.04), Vector3(-w * 0.12, 1.2, -0.01), glass, root)
		_box(Vector3(0.9, 2.2, 0.05), Vector3(w * 0.3, 1.1, -0.01), _flat("#4a3a30"), root)
		# 차양 (비스듬히)
		var awn := _box(Vector3(w * 0.9, 0.06, 1.1), Vector3(0, 2.55, -0.5), _flat(str(s.get("awning", "#b5483a")), 0.8), root)
		awn.rotation_degrees.x = -14.0
		# 간판
		_box(Vector3(w * 0.8, 0.6, 0.1), Vector3(0, 2.95, -0.04), _glow_mat(str(s.get("board", "#2f3b4c")), 0.0), root)
		_sign(str(s.get("name", "가게")), Vector3(0, 2.95, -0.1), 64, Color(str(s.get("text", "#ffffff"))), root)
		# 위층 창문 (밤엔 몇 개가 켜짐)
		for fl in range(1, floors):
			for k in 3:
				var lit := _rng.randf() < 0.5
				var wm := _glow_mat("#ffd89a" if lit else "#46556a", 0.0) if lit else _flat("#46556a", 0.2)
				_box(Vector3(w * 0.2, 1.2, 0.04), Vector3(-w * 0.3 + k * w * 0.3, 3.2 + (fl - 1) * 2.8 + 1.3, -0.01), wm, root)
		x += w
		i += 1


## 우리 가게 양옆 건물 (창에서 비스듬히 보이는 곳이 비지 않게)
func _build_neighbors(z0: float) -> void:
	for side: float in [-1.0, 1.0]:
		var nx := side * (3.2 + 4.0)
		_box(Vector3(8.0, 9.0, 0.5), Vector3(nx, 4.5, z0 - 0.3), _flat("#b0a595" if side < 0 else "#9aa4a8"))
		_box(Vector3(5.0, 1.8, 0.04), Vector3(nx - side * 0.5, 1.3, z0 - 0.04), _glow_mat("#e8d2a8", 0.05))
		_box(Vector3(5.5, 0.5, 0.1), Vector3(nx - side * 0.5, 2.7, z0 - 0.02), _glow_mat("#5a3a2a", 0.0))
		_sign(str((_cfg.get("neighbor_names", ["세탁소", "문구점"]) as Array)[0 if side < 0 else 1]), Vector3(nx - side * 0.5, 2.7, z0 + 0.04), 48, Color("#fff4e0"))


func _tree(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var trunk := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.08
	cm.bottom_radius = 0.11
	cm.height = 2.4
	cm.radial_segments = 8
	trunk.mesh = cm
	trunk.material_override = _flat("#5a4030")
	trunk.position.y = 1.2
	trunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(trunk)
	var leaf := _flat(str(_pick(_cfg.get("leaf_colors", ["#5b8a4a"]))), 1.0)
	for k in 4:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := _rng.randf_range(0.6, 0.9)
		sm.radius = r
		sm.height = r * 1.8
		sm.radial_segments = 10
		sm.rings = 6
		s.mesh = sm
		s.material_override = leaf
		s.position = Vector3(_rng.randf_range(-0.4, 0.4), 2.5 + _rng.randf_range(0.0, 0.7), _rng.randf_range(-0.3, 0.3))
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(s)
	# 나무 둘레 흙 자리
	_box(Vector3(1.0, 0.02, 1.0), Vector3(0, 0.0, 0), _flat("#4a3a2c"), root)


func _lamp(pos: Vector3, face: float) -> void:
	_box(Vector3(0.1, 4.2, 0.1), pos + Vector3(0, 2.1, 0), _flat("#2d3136", 0.5))
	_box(Vector3(0.08, 0.08, 0.9), pos + Vector3(0, 4.2, 0.4 * face), _flat("#2d3136", 0.5))
	_box(Vector3(0.36, 0.1, 0.24), pos + Vector3(0, 4.12, 0.8 * face), _glow_mat("#ffe2a8", 0.0))


func _pick(list: Array) -> Variant:
	return list[_rng.randi_range(0, list.size() - 1)]


## 하늘: 멀리 큰 판 (시간 따라 색이 바뀜) + 구름 몇 조각
func _build_sky() -> void:
	_sky_grad = Gradient.new()
	_sky_grad.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = _sky_grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	_sky_mat = StandardMaterial3D.new()
	_sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sky_mat.albedo_texture = tex
	var sky := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(160, 60)
	sky.mesh = q
	sky.material_override = _sky_mat
	sky.rotation_degrees.y = 180.0
	sky.position = Vector3(0, 24, 60)
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sky)
	var cloud := StandardMaterial3D.new()
	cloud.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cloud.albedo_color = Color(1, 1, 1, 0.55)
	cloud.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cloud.set_meta("cloud", true)
	_glow.append(cloud)
	for k in 6:
		var c := _box(Vector3(_rng.randf_range(6, 12), _rng.randf_range(0.8, 1.6), 0.1), Vector3(_rng.randf_range(-40, 40), _rng.randf_range(18, 30), 58), cloud)
		c.set_meta("drift", _rng.randf_range(0.2, 0.5))


# ---------------------------------------------------------------- 지나가는 사람·차

func _add_walker(i: int) -> void:
	var root := Node3D.new()
	add_child(root)
	var road_z: Array = _cfg.get("road_z", [9.8, 16.2])
	var far := i % 2 == 1
	var z := float(road_z[1]) + 1.0 + _rng.randf_range(-0.3, 0.5) if far else float(road_z[0]) - 1.1 + _rng.randf_range(-0.3, 0.3)
	var dir := 1.0 if _rng.randf() < 0.5 else -1.0
	root.position = Vector3(_rng.randf_range(-20, 20), 0, z)
	root.rotation.y = PI * 0.5 * dir
	var coat := _flat(str(_pick(["#5b7aa6", "#a65b5b", "#6a8f5e", "#c9a24a", "#3d3f44", "#d0c2a8", "#7d6aa0"])))
	var pants := _flat(str(_pick(["#2f3640", "#4a3f35", "#1f2226"])))
	var skin := _flat(str(_pick(["#e8c3a4", "#d9a988", "#c69276", "#a87556"])))
	var legs: Array[Node3D] = []
	for side: float in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(0.09 * side, 0.85, 0)
		root.add_child(hip)
		_box(Vector3(0.13, 0.85, 0.14), Vector3(0, -0.42, 0), pants, hip)
		legs.append(hip)
	_box(Vector3(0.38, 0.62, 0.22), Vector3(0, 1.17, 0), coat, root)
	_box(Vector3(0.2, 0.24, 0.21), Vector3(0, 1.63, 0), skin, root)
	_box(Vector3(0.22, 0.08, 0.23), Vector3(0, 1.76, -0.01), _flat(str(_pick(["#1e1713", "#3b2a1e", "#6b4a2e", "#b9b4ad"]))), root)
	if _rng.randf() < 0.3:
		_box(Vector3(0.06, 0.16, 0.3), Vector3(0.24, 0.95, 0), _flat("#e8dcc4"), root)  # 장바구니·가방
	var w := {"node": root, "legs": legs, "dir": dir, "speed": _rng.randf_range(0.9, 1.4), "phase": _rng.randf() * TAU, "min_busy": _rng.randf()}
	_walkers.append(w)


func _add_car(i: int) -> void:
	var root := Node3D.new()
	add_child(root)
	var road_z: Array = _cfg.get("road_z", [9.8, 16.2])
	var lane := i % 2
	var dir := 1.0 if lane == 0 else -1.0
	var z := float(road_z[0]) + 1.6 if lane == 0 else float(road_z[1]) - 1.6
	root.position = Vector3(_rng.randf_range(-30, 30), 0, z)
	root.rotation.y = 0.0 if dir > 0.0 else PI
	var paint := _flat(str(_pick(_cfg.get("car_colors", ["#c0392b", "#ecf0f1", "#2c3e50", "#7f8c8d", "#2d6a4f"]))), 0.35)
	_box(Vector3(4.0, 0.6, 1.75), Vector3(0, 0.55, 0), paint, root)
	_box(Vector3(2.2, 0.55, 1.6), Vector3(-0.2, 1.1, 0), paint, root)
	_box(Vector3(2.1, 0.45, 1.62), Vector3(-0.2, 1.1, 0), _flat("#2a3440", 0.1), root)  # 창
	for wx: float in [-1.3, 1.3]:
		for wz: float in [-0.85, 0.85]:
			var wheel := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.32
			cm.bottom_radius = 0.32
			cm.height = 0.22
			cm.radial_segments = 12
			wheel.mesh = cm
			wheel.material_override = _flat("#1a1a1a")
			wheel.rotation_degrees.x = 90.0
			wheel.position = Vector3(wx, 0.32, wz)
			wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(wheel)
	var head := _glow_mat("#fff3d0", 0.0)
	for wz: float in [-0.6, 0.6]:
		_box(Vector3(0.05, 0.14, 0.3), Vector3(2.01, 0.62, wz), head, root)
		_box(Vector3(0.05, 0.12, 0.28), Vector3(-2.01, 0.62, wz), _glow_mat("#d22f2f", 0.2), root)
	_cars.append({"node": root, "dir": dir, "speed": _rng.randf_range(6.0, 9.0), "wait": _rng.randf_range(0.0, 6.0)})


# ---------------------------------------------------------------- 움직임·시간

func _process(delta: float) -> void:
	_sky_t -= delta
	if _sky_t <= 0.0:
		_sky_t = 1.0
		_update_time(delta)
	var half := float(_cfg.get("span_x", 44.0)) * 0.5
	for w in _walkers:
		var n: Node3D = w["node"]
		n.visible = _busy >= float(w["min_busy"])
		if not n.visible:
			continue
		n.position.x += float(w["dir"]) * float(w["speed"]) * delta
		if absf(n.position.x) > half:
			n.position.x = -signf(n.position.x) * half
		w["phase"] = float(w["phase"]) + delta * float(w["speed"]) * 5.5
		var sw := sin(float(w["phase"])) * 0.45
		(w["legs"][0] as Node3D).rotation.x = sw
		(w["legs"][1] as Node3D).rotation.x = -sw
		n.position.y = absf(sin(float(w["phase"]))) * 0.025
	for c in _cars:
		var n: Node3D = c["node"]
		if float(c["wait"]) > 0.0:
			c["wait"] = float(c["wait"]) - delta
			n.visible = false
			continue
		n.visible = true
		n.position.x += float(c["dir"]) * float(c["speed"]) * delta
		if absf(n.position.x) > half + 8.0:
			n.position.x = -signf(n.position.x) * (half + 8.0)
			# 한산할 때는 차가 드물게 온다
			c["wait"] = _rng.randf_range(1.0, 5.0) + (1.0 - _busy) * 14.0
			c["speed"] = _rng.randf_range(6.0, 9.0)


## 게임 시각(분) → 하늘 색·밤 정도·거리 붐빔
func _update_time(_delta: float) -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	var minutes := float(shop.call("clock_minutes")) if shop != null else 300.0
	if _test_minutes >= 0.0:
		minutes = _test_minutes
	var keys: Array = _cfg.get("sky_keys", [])
	if keys.is_empty():
		return
	var a: Array = keys[0]
	var b: Array = keys[keys.size() - 1]
	for i in keys.size() - 1:
		if minutes >= float(keys[i][0]) and minutes <= float(keys[i + 1][0]):
			a = keys[i]
			b = keys[i + 1]
			break
	if minutes < float(keys[0][0]):
		b = a
	var t := 0.0 if float(b[0]) == float(a[0]) else clampf((minutes - float(a[0])) / (float(b[0]) - float(a[0])), 0.0, 1.0)
	var top := Color(str(a[1])).lerp(Color(str(b[1])), t)
	var midc := Color(str(a[2])).lerp(Color(str(b[2])), t)
	var hor := Color(str(a[3])).lerp(Color(str(b[3])), t)
	_sky_grad.colors = PackedColorArray([top, midc, hor])
	_night = lerpf(float(a[4]), float(b[4]), t)
	_busy = lerpf(float(a[5]), float(b[5]), t)
	# 바깥 밝기: 낮 1, 밤 night_light. 지평선 색이 살짝 묻어남 (노을·새벽빛)
	var light := lerpf(1.0, float(_cfg.get("night_light", 0.22)), _night)
	var tint := Color(1, 1, 1).lerp(hor, 0.25 * (1.0 - absf(_night - 0.5) * 2.0) + 0.1)
	for m in _flats:
		var base: Color = m.get_meta("base")
		m.albedo_color = Color(base.r * light * tint.r, base.g * light * tint.g, base.b * light * tint.b)
	for l in _labels:
		var base: Color = l.get_meta("base")
		l.modulate = base * Color(maxf(light, 0.85), maxf(light, 0.85), maxf(light, 0.85))
	for m in _glow:
		if m.has_meta("cloud"):
			m.albedo_color = Color(light, light, light * 1.05, 0.5)
			continue
		var base: Color = m.get_meta("base")
		# 불 켜짐 정도: 낮엔 day 만큼, 밤엔 환하게
		var on := lerpf(float(m.get_meta("day", 0.0)), 1.0, _night)
		var off := Color(base.r * light * 0.55, base.g * light * 0.55, base.b * light * 0.55)
		m.albedo_color = off.lerp(base * 0.82, on)
