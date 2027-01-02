extends Node3D
## 붓기: 얼마나 기울였는지(0~1)를 받아 쏟아지는 양을 계산하고 볼에 담는다.
## 화면에는 물줄기/가루 줄기와 흩날리는 가루, 소리를 낸다.

const PourAudio := preload("res://scripts/pour_audio.gd")

## 이번 붓기에서 볼 밖으로 흘린 양 (g)
var spilled_g := 0.0
var _warned_empty := false
var _warned_full := false
var _warned_kneaded := false
var _warned_shaping := false
var _floor_spill_g := 0.0

var _stream: MeshInstance3D
var _stream_mat: StandardMaterial3D
var _dust: CPUParticles3D
var _dust_mat: StandardMaterial3D
var _audio: PourAudio
var last_flow := 0.0  ## 멀티: 지금 나오는 세기 (다른 사람 화면에 같은 줄기를 그리려고)


func _ready() -> void:
	top_level = true

	_stream_mat = StandardMaterial3D.new()
	_stream_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_stream_mat.roughness = 0.1
	_stream = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 12
	cyl.rings = 1
	_stream.mesh = cyl
	_stream.material_override = _stream_mat
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stream.visible = false
	add_child(_stream)

	_dust_mat = StandardMaterial3D.new()
	_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_mat.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.006, 0.006)
	quad.material = _dust_mat
	_dust = CPUParticles3D.new()
	_dust.mesh = quad
	_dust.amount = 180
	_dust.lifetime = 0.45
	_dust.local_coords = false
	_dust.direction = Vector3.DOWN
	_dust.spread = 10.0
	_dust.initial_velocity_min = 0.15
	_dust.initial_velocity_max = 0.5
	_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_dust.emission_sphere_radius = 0.012
	_dust.scale_amount_min = 0.5
	_dust.scale_amount_max = 1.4
	_dust.emitting = false
	add_child(_dust)

	_audio = PourAudio.new()
	add_child(_audio)


## 매 물리 프레임 호출. tilt_ratio: 0~1 (끌어서 기울인 정도). 이번 프레임에 쏟은 g 을 돌려준다.
func update_pour(item: Node3D, bowl: Node3D, ingredient_id: String, pour_offset: Vector3, tilt_ratio: float, delta: float) -> float:
	var info: Dictionary = GameData.section("ingredients").get(ingredient_id, {})
	var kind := str(info.get("kind", "powder"))
	var lip := float(info.get("flow_start", 0.35))
	var flow := 0.0
	if tilt_ratio > lip:
		flow = pow((tilt_ratio - lip) / (1.0 - lip), float(info.get("flow_curve", 1.5)))
	var pour_point := item.global_transform * pour_offset
	global_position = pour_point
	_audio.kind = kind
	_audio.ingredient = ingredient_id
	_audio.intensity = flow

	last_flow = 0.0
	if flow <= 0.0:
		_show(false, kind)
		return 0.0

	# 성형 때만 쓰는 재료(치즈)는 볼에 안 들어간다
	if bool(info.get("shaping_only", false)) and bowl != null and bowl.has_method("dough_room_g"):
		_audio.intensity = 0.0
		_show(false, kind)
		if not _warned_shaping:
			_warned_shaping = true
			var hud_s := get_tree().get_first_node_in_group("hud")
			if hud_s != null:
				hud_s.call("toast", str(info.get("bowl_note", "%s는 반죽에 넣지 않아요. 성형할 때 밀어 편 반죽 위에 올려요" % str(info.get("name", "치즈")))), 3.5)
		return 0.0
	_warned_shaping = false
	# 반죽을 시작한 볼에는 재료를 더 못 넣는다 (계량은 반죽 전에 끝내기)
	if bowl != null and "knead" in bowl and float(bowl.get("knead")) > 0.02:
		_audio.intensity = 0.0
		_show(false, kind)
		if not _warned_kneaded:
			_warned_kneaded = true
			var hud_k := get_tree().get_first_node_in_group("hud")
			if hud_k != null:
				hud_k.call("toast", "반죽을 시작한 볼에는 재료를 더 넣을 수 없어요 (계량은 반죽 전에)", 3.5)
		return 0.0
	_warned_kneaded = false
	var rate := lerpf(float(info.get("min_rate", 5.0)), float(info.get("max_rate", 50.0)), flow)
	var grams := rate * delta
	# 볼이 가득 차면 더 안 들어간다 (최대 개수 분량, process.bowl_max_pieces)
	if bowl != null and bowl.has_method("dough_room_g"):
		var room := float(bowl.call("dough_room_g"))
		if room <= 0.0:
			if not _warned_full:
				_warned_full = true
				var hud_f := get_tree().get_first_node_in_group("hud")
				if hud_f != null:
					hud_f.call("toast", "볼이 가득 찼어요 (볼 하나에 최대 %d개 분량)" % int(GameData.section("process").get("bowl_max_pieces", 24)), 3.5)
			_audio.intensity = 0.0
			_show(false, kind)
			return 0.0
		_warned_full = false
		grams = minf(grams, room)
	# 물 주전자는 든 물에서 뺀다 (비면 싱크대에서 받아야 함)
	var cap := float(item.get("capacity_g")) if "capacity_g" in item else 0.0
	# 싱크대를 압류당해 물을 받을 곳이 없으면 주전자 물은 줄지 않는다
	if get_tree().get_first_node_in_group("sink") == null:
		cap = 0.0
	if cap > 0.0:
		grams = minf(grams, float(item.get("amount_g")))
		item.call("set_amount", float(item.get("amount_g")) - grams)
		if grams <= 0.0:
			_audio.intensity = 0.0
			_show(false, kind)
			if not _warned_empty:
				_warned_empty = true
				var hud := get_tree().get_first_node_in_group("hud")
				if hud != null:
					hud.call("toast", "주전자가 비었어요. 싱크대 수도꼭지 아래에 두고 물을 받으세요", 3.5)
			return 0.0
		_warned_empty = false
	# 재고에서 뺀다 (다 떨어지면 안 나옴)
	var shop := get_tree().get_first_node_in_group("shop")
	if shop != null and cap <= 0.0:
		grams = float(shop.call("consume", ingredient_id, grams))
		if grams <= 0.0:
			_audio.intensity = 0.0
			_show(false, kind)
			return 0.0

	# 볼 위에서 쏟았는지 확인 (입구가 볼 테두리 안쪽 위에 있어야 담긴다)
	var local := bowl.to_local(pour_point)
	var inside := false
	if bowl.has_method("inner_radius_at"):
		var r: float = bowl.call("inner_radius_at", float(bowl.get("height")) * 0.5)
		inside = Vector2(local.x, local.z).length() < r and local.y > 0.0
	var land_y: float
	if inside:
		bowl.call("add", ingredient_id, grams)
		land_y = (bowl.call("surface_global") as Vector3).y
	else:
		spilled_g += grams
		land_y = _floor_below(pour_point, item)
		# 바닥에 많이 흘리면 그 자리에 얼룩 (밀대 걸레로 닦기)
		if land_y < 0.1:
			_floor_spill_g += grams
			if _floor_spill_g >= float(GameData.section("cleaning").get("spill_floor_g", 4.0)):
				_floor_spill_g = 0.0
				preload("res://scripts/dirt.gd").floor_spot(get_tree(), pour_point, 0.7)

	last_flow = flow
	_draw(kind, info, pour_point, land_y, flow)
	return grams




## 줄기·가루 그리기 (update_pour 와 다른 사람 붓기 보여 주기가 같이 씀)
func _draw(kind: String, info: Dictionary, pour_point: Vector3, land_y: float, flow: float) -> void:
	var color := GameData.color(info.get("color"), Color.WHITE)
	var fall := maxf(pour_point.y - land_y, 0.01)
	match kind:
		"liquid":
			_stream.visible = true
			_stream_mat.albedo_color = Color(color.r, color.g, color.b, 0.55)
			var w := 0.002 + 0.005 * flow
			_stream.global_position = Vector3(pour_point.x, pour_point.y - fall * 0.5, pour_point.z)
			_stream.scale = Vector3(w, fall, w)
			_dust.emitting = false
		"chunk":
			_show(false, kind)
		_:
			_stream.visible = true
			_stream_mat.albedo_color = Color(color.r, color.g, color.b, 0.35 + 0.4 * flow)
			var w := 0.003 + 0.01 * flow
			_stream.global_position = Vector3(pour_point.x, pour_point.y - fall * 0.5, pour_point.z)
			_stream.scale = Vector3(w, fall, w)
			_dust.color = color
			var life := clampf(sqrt(2.0 * fall / 9.8) + 0.05, 0.1, 0.8)
			if absf(_dust.lifetime - life) > 0.08:
				_dust.lifetime = life
			_dust.emitting = true


## 멀티: 다른 사람이 붓는 모습만 보여 줌 (양·재고는 방장 화면에서 계산). flow 0 이면 멈춤
func show_remote(item: Node3D, bowl: Node3D, ingredient_id: String, pour_offset: Vector3, flow: float) -> void:
	var info: Dictionary = GameData.section("ingredients").get(ingredient_id, {})
	var kind := str(info.get("kind", "powder"))
	_audio.kind = kind
	_audio.ingredient = ingredient_id
	_audio.intensity = flow
	if flow <= 0.0 or item == null:
		_show(false, kind)
		return
	var pour_point := item.global_transform * pour_offset
	global_position = pour_point
	var land_y := _floor_below(pour_point, item)
	if bowl != null and bowl.has_method("surface_global"):
		var local := bowl.to_local(pour_point)
		var r: float = bowl.call("inner_radius_at", float(bowl.get("height")) * 0.5)
		if Vector2(local.x, local.z).length() < r and local.y > 0.0:
			land_y = (bowl.call("surface_global") as Vector3).y
	_draw(kind, info, pour_point, land_y, flow)


func stop() -> void:
	_show(false, "")
	if _audio != null:
		_audio.intensity = 0.0


func _show(on: bool, _kind: String) -> void:
	_stream.visible = on
	_dust.emitting = on


func _floor_below(from: Vector3, exclude: Node3D) -> float:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0)
	if exclude is CollisionObject3D:
		var ex: Array[RID] = [(exclude as CollisionObject3D).get_rid()]
		query.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return 0.0
	return (hit["position"] as Vector3).y
