extends Node3D
## 얼룩 (청소할 곳). 기구·철판·테이블 몸통의 자식으로 붙거나(윗면에 얼룩 무늬), 바닥에 따로 놓인다(바닥 얼룩).
## level 0~1: 0이면 깨끗. 맞는 도구(tool: scrubber 수세미 / cloth 행주 / mop 밀대 걸레)를 들고 누른 채 문지르면 줄어든다.
## 값은 data cleaning 에.

const Sfx := preload("res://scripts/sfx.gd")

signal cleaned

var kind := "fixture"   ## pan / bench / fixture / table / floor
var tool := "cloth"
var label := ""          ## "작업대" 같은 이름 (안내 글에 씀)
var area := Vector2(0.4, 0.4)   ## 얼룩이 퍼지는 넓이 (x, z)
var top_y := 0.0         ## 부모 기준 윗면 높이
var level := 0.0
var _spots: Array[MeshInstance3D] = []
var _mat: StandardMaterial3D
var _mats: Array[StandardMaterial3D] = []
## 얼룩 무늬 그림 (종류·무늬 번호마다 한 번만 만듦)
static var _blobs: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _scrub_sound_t := 0.0


static func spec() -> Dictionary:
	return GameData.section("cleaning")


func _ready() -> void:
	add_to_group("dirt")
	_rng.randomize()
	var kinds: Dictionary = spec().get("kinds", {})
	var k: Dictionary = kinds.get(kind, {})
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = GameData.color(k.get("color"), Color(0.35, 0.25, 0.15))
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.roughness = float(k.get("roughness", 0.8))
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	var n := int(k.get("spots", 5))
	var r_lo := float(k.get("spot_min", 0.03))
	var r_hi := float(k.get("spot_max", 0.08))
	# 얼룩 무늬 (가장자리가 불규칙하게 번진 그림, 종류마다 다름) — 점마다 무늬 3가지 중 하나
	var mats: Array[StandardMaterial3D] = []
	for v in 3:
		var mv := _mat.duplicate() as StandardMaterial3D
		mv.albedo_texture = blob_texture(kind, v)
		mv.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mats.append(mv)
	_mats = mats
	for i in n:
		var mi := MeshInstance3D.new()
		var m := PlaneMesh.new()
		var r := _rng.randf_range(r_lo, r_hi)
		m.size = Vector2(r * 2.4, r * 2.4)
		mi.mesh = m
		mi.material_override = mats[i % 3]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var half := area * 0.5 - Vector2(r, r)
		mi.position = Vector3(_rng.randf_range(-maxf(half.x, 0.0), maxf(half.x, 0.0)), top_y + 0.0012 + 0.0003 * i,
				_rng.randf_range(-maxf(half.y, 0.0), maxf(half.y, 0.0)))
		mi.scale = Vector3(_rng.randf_range(0.7, 1.3), 1.0, _rng.randf_range(0.7, 1.3))
		mi.rotation.y = _rng.randf() * TAU
		add_child(mi)
		_spots.append(mi)
	_refresh()


## 더러운 것으로 치는 진하기 (kind 의 dirty_from, 기본 0.02). 계산대처럼 쓸 때마다 조금씩 묻는 곳은 어느 정도 쌓여야 보임
func is_dirty() -> bool:
	return level > float((spec().get("kinds", {}) as Dictionary).get(kind, {}).get("dirty_from", 0.02))


## 더러워짐 (amount 만큼, 최대 1)
func soil(amount: float = 1.0) -> void:
	level = clampf(level + amount, 0.0, 1.0)
	_refresh()


## 문지름. 다 지워지면 true
func scrub(amount: float) -> bool:
	if not is_dirty():
		return true
	level = maxf(level - amount, 0.0)
	_scrub_sound_t -= amount
	if _scrub_sound_t <= 0.0:
		_scrub_sound_t = 0.06
		var vol := -14.0 if tool == "mop" else -16.0
		Sfx.play_at(self, Sfx.noise_burst(0.09, 0.03, 0.55 if tool == "scrubber" else 0.35), vol, _rng.randf_range(0.85, 1.2))
	_refresh()
	if not is_dirty():
		level = 0.0
		_refresh()
		cleaned.emit()
		if kind == "floor":
			queue_free()
		return true
	return false


func _refresh() -> void:
	if _mat == null:
		return
	var a := float((spec().get("kinds", {}) as Dictionary).get(kind, {}).get("alpha", 0.6))
	# 더러운 것으로 치는 동안(is_dirty)에는 눈에 보일 만큼은 진하게
	var al := a * clampf(0.35 + level * 0.9, 0.0, 1.0) if is_dirty() else 0.0
	_mat.albedo_color.a = al
	for mv in _mats:
		mv.albedo_color.a = al
	for i in _spots.size():
		# 덜 더러우면 얼룩 수도 줄어 보이게
		_spots[i].visible = level > float(i) / float(maxi(_spots.size(), 1)) * 0.8 + 0.01


func tool_name() -> String:
	return str((spec().get("tool_names", {}) as Dictionary).get(tool, tool))


## 손에 든 도구로 할 수 있는지와 안내 글
func hint() -> String:
	return "%s · %s로 문지르기 (누른 채 마우스를 움직여요) %d%%" % [label, tool_name(), roundi((1.0 - level) * 100.0)]


## 이 얼룩이 붙은 몸통 (바닥이면 null)
func host() -> Node:
	return null if kind == "floor" else get_parent()


# ---------------------------------------------------------------- 찾기

## 조준한 곳에서 손에 든 도구로 닦을 얼룩. 없으면 null. tool 이 "" 이면 도구 상관없이.
static func find(tree: SceneTree, collider: Variant, hit_pos: Vector3, tool_kind: String = "") -> Node:
	var best: Node = null
	var best_d := 1e9
	for n in tree.get_nodes_in_group("dirt"):
		var d := n as Node3D
		if not is_instance_valid(d) or not bool(d.call("is_dirty")) or d.is_queued_for_deletion():
			continue
		if tool_kind != "" and str(d.get("tool")) != tool_kind:
			continue
		var on_host: bool = collider != null and d.get_parent() == collider
		if str(d.get("kind")) == "floor":
			var dist := Vector2(d.global_position.x - hit_pos.x, d.global_position.z - hit_pos.z).length()
			var r := float((spec().get("kinds", {}) as Dictionary).get("floor", {}).get("reach", 0.45))
			if hit_pos.y < 0.15 and dist < r and dist < best_d:
				best = d
				best_d = dist
		elif on_host and _on_surface(d, hit_pos):
			return d
	return best


## 겨눈 곳이 얼룩 면인지: 기구 윗면보다 위(그 위에 쌓인 접시·봉투 등)를 겨눴으면 아님
## 그리고 얼룩이 있는 윗면(높이·넓이 안)을 겨눴을 때만 (진열대 앞 유리·선반을 봐도 윗면 얼룩이 잡히지 않게)
static func _on_surface(d: Node3D, hit_pos: Vector3) -> bool:
	var local := d.to_local(hit_pos)
	var top := float(d.get("top_y"))
	var area: Vector2 = d.get("area")
	return local.y <= top + 0.02 and local.y >= top - 0.05 \
		and absf(local.x) <= area.x * 0.5 + 0.05 and absf(local.z) <= area.y * 0.5 + 0.05


## 이 몸통에 붙은 얼룩 (없으면 null)
static func of(body: Node) -> Node:
	if body == null:
		return null
	for c in body.get_children():
		if c.is_in_group("dirt"):
			return c
	return null


## 몸통에 얼룩을 붙인다 (이미 있으면 그것). kind 의 도구·넓이는 data cleaning.kinds
static func attach(body: Node3D, kind_id: String, label_text: String, area_xz: Vector2, top: float, offset_xz: Vector2 = Vector2.ZERO) -> Node:
	var have := of(body)
	if have != null:
		return have
	var d: Node3D = (load("res://scripts/dirt.gd") as GDScript).new()
	d.name = "Dirt"
	d.set("kind", kind_id)
	d.set("tool", str((spec().get("kinds", {}) as Dictionary).get(kind_id, {}).get("tool", "cloth")))
	d.set("label", label_text)
	d.set("area", area_xz)
	d.set("top_y", top)
	d.position = Vector3(offset_xz.x, 0.0, offset_xz.y)  # 윗면 중 얼룩이 생기는 자리 (물건에 안 가려지게)
	body.add_child(d)
	return d


## 바닥 얼룩 하나를 pos 에 만든다. 가까이 이미 있으면 그걸 더 더럽힌다.
static func floor_spot(tree: SceneTree, pos: Vector3, amount: float = 1.0) -> Node:
	for n in tree.get_nodes_in_group("dirt"):
		if str(n.get("kind")) == "floor" and Vector2((n as Node3D).global_position.x - pos.x, (n as Node3D).global_position.z - pos.z).length() < 0.4:
			n.call("soil", amount * 0.5)
			return n
	var k: Dictionary = (spec().get("kinds", {}) as Dictionary).get("floor", {})
	var d: Node3D = (load("res://scripts/dirt.gd") as GDScript).new()
	d.name = "FloorDirt"
	d.set("kind", "floor")
	d.set("tool", str(k.get("tool", "mop")))
	d.set("label", "바닥 얼룩")
	var a := float(k.get("size", 0.5))
	d.set("area", Vector2(a, a))
	d.set("top_y", 0.0)
	tree.current_scene.add_child(d)
	d.global_position = Vector3(pos.x, 0.0, pos.z)
	d.call("soil", amount)
	return d


## 지금 더러운 곳 {label: 개수}
static func dirty_summary(tree: SceneTree) -> Dictionary:
	var out := {}
	for n in tree.get_nodes_in_group("dirt"):
		if is_instance_valid(n) and bool(n.call("is_dirty")) and not n.is_queued_for_deletion():
			var l := str(n.get("label"))
			out[l] = int(out.get(l, 0)) + 1
	return out


## 기구(장면의 id 노드)에 얼룩을 붙이고 amount 만큼 더럽힌다. 기구가 없으면 null.
## area 를 안 주면 기구 크기(data fixtures size)에서 4 cm 씩 안쪽.
static func soil_fixture(tree: SceneTree, id: String, kind_id: String, label_text: String, amount: float, area_xz: Vector2 = Vector2.ZERO, offset_xz: Vector2 = Vector2.ZERO) -> Node:
	if amount <= 0.0:
		return null
	var body := tree.current_scene.get_node_or_null(id) as Node3D
	if body == null:
		return null
	var size := Vector3.ONE
	for f in GameData.list("fixtures"):
		if str(f.get("id", "")) == id:
			size = GameData.vec3(f.get("size"), Vector3.ONE)
	if area_xz == Vector2.ZERO:
		area_xz = Vector2(size.x - 0.08, size.z - 0.08)
	var d := attach(body, kind_id, label_text, area_xz, size.y * 0.5, offset_xz)
	d.call("soil", amount)
	return d


static func is_fixture_dirty(tree: SceneTree, id: String) -> bool:
	var body := tree.current_scene.get_node_or_null(id)
	var d := of(body)
	return d != null and bool(d.call("is_dirty"))


# ---------------------------------------------------------------- 얼룩 무늬

## 종류에 맞는 얼룩 무늬 (흰색 + 투명도). 색은 재질 색으로 입힌다.
##  bench: 밀가루 가루가 흩뿌려진 모양 / pan·fixture·table: 가장자리가 진한 기름·음료 자국 / floor: 길게 끌린 발자국 얼룩
static func blob_texture(kind_id: String, variant: int) -> ImageTexture:
	var key := "%s_%d" % [kind_id, variant]
	if _blobs.has(key):
		return _blobs[key]
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var shape := FastNoiseLite.new()
	shape.seed = 1000 + variant * 37 + kind_id.hash() % 997
	shape.frequency = 0.035
	shape.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = shape.seed + 1
	fine.frequency = 0.22
	var stretch := 1.6 if kind_id == "floor" else 1.0
	for py in n:
		for px in n:
			var u := (float(px) + 0.5) / n * 2.0 - 1.0
			var v := (float(py) + 0.5) / n * 2.0 - 1.0
			var d := Vector2(u, v * stretch).length()
			var edge := 0.62 + 0.3 * shape.get_noise_2d(px, py)
			var inside := clampf((edge - d) / 0.18, 0.0, 1.0)
			var a := 0.0
			match kind_id:
				"bench":
					# 가루: 가운데가 진하고 바깥으로 갈수록 알갱이만 드문드문
					var grain := clampf(fine.get_noise_2d(px, py) * 2.0 + 0.4, 0.0, 1.0)
					a = clampf(inside * 0.7 + clampf((edge + 0.25 - d) / 0.25, 0.0, 1.0) * grain * 0.6, 0.0, 1.0)
				"floor":
					a = inside * (0.55 + 0.45 * clampf(fine.get_noise_2d(px * 0.5, py) + 0.5, 0.0, 1.0))
				"counter":
					# 흘린 커피·소스 자국: 속이 꽉 차고 가장자리가 더 진함 (밝은 나무 위에서도 잘 보이게)
					var rim2 := clampf(1.0 - absf(edge - 0.05 - d) / 0.07, 0.0, 1.0)
					a = inside * (0.78 + 0.18 * fine.get_noise_2d(px, py)) + rim2 * 0.3 * inside
				_:
					# 마른 자국: 가장자리 테두리가 진하고 안쪽은 옅게
					var rim := clampf(1.0 - absf(edge - 0.06 - d) / 0.08, 0.0, 1.0)
					a = inside * (0.45 + 0.25 * fine.get_noise_2d(px, py)) + rim * 0.5 * inside
			img.set_pixel(px, py, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_blobs[key] = tex
	return tex
