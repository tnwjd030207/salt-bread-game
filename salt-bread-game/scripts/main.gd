extends Node3D
## 1단계: 주방 한 칸.
## 배치·크기·재질은 data/game_data.json 에서 읽고, 모양은 props.gd 가 기본 도형을 조립해 만든다.

const PlayerScript := preload("res://scripts/player.gd")
const HudScript := preload("res://scripts/hud.gd")
const ItemScript := preload("res://scripts/pickable_item.gd")
const Kit := preload("res://scripts/mesh_kit.gd")
const Props := preload("res://scripts/props.gd")
const BowlScript := preload("res://scripts/bowl_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const ShopScript := preload("res://scripts/shop.gd")
const AmbientScript := preload("res://scripts/ambient.gd")
const TutorialScript := preload("res://scripts/tutorial.gd")
const StaffScript := preload("res://scripts/staff.gd")
const LOGIC_SCRIPTS := {
	"scale": preload("res://scripts/scale_logic.gd"),
	"trash": preload("res://scripts/trash_logic.gd"),
	"mixer": preload("res://scripts/mixer_logic.gd"),
	"proofer": preload("res://scripts/proofer_logic.gd"),
	"workbench": preload("res://scripts/workbench_logic.gd"),
	"oven": preload("res://scripts/oven_logic.gd"),
	"recipe": preload("res://scripts/recipe_logic.gd"),
	"display": preload("res://scripts/display_logic.gd"),
	"counter": preload("res://scripts/counter_logic.gd"),
	"sign": preload("res://scripts/sign_logic.gd"),
	"clock": preload("res://scripts/clock_logic.gd"),
	"sink": preload("res://scripts/sink_logic.gd"),
	"coffee": preload("res://scripts/coffee_logic.gd"),
	"freezer": preload("res://scripts/freezer_logic.gd"),
	"monitor": preload("res://scripts/monitor_logic.gd"),
	"pan_rack": preload("res://scripts/pan_rack_logic.gd"),
	"divider": preload("res://scripts/divider_logic.gd"),
	"reserve_shelf": preload("res://scripts/reserve_shelf_logic.gd"),
	"timer": preload("res://scripts/timer_logic.gd"),
}

const WALL_THICKNESS := 0.2


func _ready() -> void:
	# 게임에 넣은 한글 글꼴 (웹에서는 컴퓨터 글꼴을 못 씀). 없으면 컴퓨터 글꼴
	var font: Font = load("res://assets/fonts/noto_kr_medium.tres") as Font
	if font == null:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Malgun Gothic", "Apple SD Gothic Neo", "Noto Sans CJK KR", "Noto Sans KR", "sans-serif"])
		font = sys
	Props.font = _msdf_font(font)
	_prewarm_glyphs.call_deferred(font)

	_build_environment()
	_build_room()
	if bool(GameData.section("street").get("enabled", false)):
		var street := preload("res://scripts/street.gd").new()
		street.name = "Street"
		add_child(street)
	# 월세를 못 내 압류된 기구는 만들지 않는다
	var save := ShopScript.read_save()
	var taken: Array = save.get("taken", [])
	# 사야 하는 기구·도구(purchase)는 산 것만 놓는다
	var owned: Array = save.get("owned", [])
	for spec in GameData.list("fixtures"):
		var fid := str(spec.get("id", ""))
		if taken.has(fid) or (bool(spec.get("purchase", false)) and not owned.has(fid)):
			continue
		if str(spec.get("requires_owned", "")) != "" and not owned.has(str(spec.get("requires_owned", ""))):
			continue
		_build_fixture(spec)
	for spec in GameData.list("items"):
		if bool(spec.get("purchase", false)) and not owned.has(str(spec.get("id", ""))):
			continue
		# 레시피에 딸린 재료(치즈 등)는 그 레시피를 샀을 때만
		if str(spec.get("recipe", "")) != "" and not (save.get("recipes_owned", []) as Array).has(str(spec.get("recipe", ""))):
			continue
		_build_item(spec)

	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_lighten_for_web()
	else:
		# PC: 한 번 멈칫하면 다음 프레임에 물리를 최대 8번 몰아 계산해서 버벅임이 길어지던 것 → 몇 번까지만
		Engine.max_physics_steps_per_frame = int(GameData.section("desktop").get("max_physics_steps", 3))
	apply_quality()
	Settings.quality_changed.connect(apply_quality)

	var shop := ShopScript.new()
	shop.name = "Shop"
	add_child(shop)

	var hud := HudScript.new()
	hud.font = font
	add_child(hud)

	var player := PlayerScript.new()
	player.name = "Player"
	player.hud = hud
	add_child(player)

	var ambient := AmbientScript.new()
	ambient.name = "Ambient"
	add_child(ambient)

	# 고용한 알바 (홀·주방·청소, 예전 저장은 shop 이 새 역할로 바꿔 둠)
	var hired_now: Array = shop.get("hired") if (shop.get("hired") as Array).size() > 0 or save.get("hired", []).is_empty() else save.get("hired", [])
	for job in hired_now:
		var staff := StaffScript.new()
		staff.job = str(job)
		staff.shop = shop
		add_child(staff)
	_build_poster.call_deferred(shop)

	# 멀티: 방장 ↔ 들어온 사람 화면 맞추기 (net_sync.gd). 들어온 사람은 튜토리얼 없음
	var net_guest := bool(shop.get("net_guest"))
	if preload("res://scripts/net.gd").active(get_tree()):
		var sync := preload("res://scripts/net_sync.gd").new()
		sync.name = "NetSync"
		add_child(sync)
	if net_guest:
		return

	# 1일차를 처음 시작하면 튜토리얼을 할지 묻는다 (저장 파일이 없을 때)
	if ShopScript.read_save().is_empty():
		var tutorial := TutorialScript.new()
		tutorial.font = font
		add_child(tutorial)
	# 모니터를 처음 갖게 된 날: 예약·리뷰 보는 법 안내
	elif bool(shop.call("res_open")) and not (shop.get("tut_done") as Array).has("monitor"):
		var mt := TutorialScript.new()
		mt.font = font
		mt.steps_key = "monitor_steps"
		mt.ask = false
		mt.done_id = "monitor"
		add_child(mt)


# ---------------------------------------------------------------- 조명·환경

func _build_environment() -> void:
	var cfg := GameData.section("lighting")
	var room := GameData.section("room")
	var w := float(room.get("width", 6.0))
	var d := float(room.get("depth", 5.0))
	var h := float(room.get("height", 2.8))

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = GameData.color(cfg.get("background"), Color(0.08, 0.09, 0.1))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = GameData.color(cfg.get("ambient_color"), Color.WHITE)
	env.ambient_light_energy = float(cfg.get("ambient_energy", 0.2))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = float(cfg.get("exposure", 1.0))
	env.ssao_enabled = true
	env.ssao_radius = 0.5
	env.ssao_intensity = 1.8
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_intensity = 1.2
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.05
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.05
	if bool(cfg.get("volumetric_fog", true)):
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = float(cfg.get("fog_density", 0.012))
		env.volumetric_fog_albedo = Color(0.95, 0.93, 0.9)
		env.volumetric_fog_length = 12.0
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	for light_spec in cfg.get("lights", []):
		_build_ceiling_light(light_spec, h)

	# 금속에 방 안이 비치도록
	var probe := ReflectionProbe.new()
	probe.size = Vector3(w, h, d)
	probe.position = Vector3(0, h * 0.5, 0)
	probe.origin_offset = Vector3(0, 1.6 - h * 0.5, 0)
	probe.box_projection = true
	probe.interior = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	add_child(probe)


func _build_ceiling_light(spec: Dictionary, room_h: float) -> void:
	var pos := GameData.vec3(spec.get("position"), Vector3(0, room_h - 0.2, 0))
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = GameData.color(spec.get("color"), Color.WHITE)
	light.light_energy = float(spec.get("energy", 2.0))
	light.omni_range = float(spec.get("range", 6.0))
	light.omni_attenuation = 1.2
	light.light_size = float(spec.get("size", 0.15))
	light.shadow_enabled = true
	light.shadow_blur = 1.5
	# 홀 조명은 가게를 닫으면 어두워진다 (shop.gd)
	var in_hall := str(spec.get("room", "")) == "hall"
	if in_hall:
		light.add_to_group("hall_lights")
		light.set_meta("base_energy", light.light_energy)
	add_child(light)
	# 천장 매입등 (보이기만 함)
	var lamp := Node3D.new()
	lamp.position = Vector3(pos.x, room_h, pos.z)
	add_child(lamp)
	var frame := Props.box(lamp, Vector3(0.64, 0.03, 0.64), Vector3(0, -0.012, 0), Kit.material("plastic_white"), 0.004)
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var diffuser_mat := StandardMaterial3D.new()
	diffuser_mat.albedo_color = Color(1, 0.98, 0.94)
	diffuser_mat.emission_enabled = true
	diffuser_mat.emission = light.light_color
	diffuser_mat.emission_energy_multiplier = 3.0
	var diffuser := Props.box(lamp, Vector3(0.58, 0.01, 0.58), Vector3(0, -0.03, 0), diffuser_mat, 0.002)
	diffuser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if in_hall:
		diffuser_mat.set_meta("base_energy", diffuser_mat.emission_energy_multiplier)
		diffuser.add_to_group("hall_lamps")


# ---------------------------------------------------------------- 방

func _build_room() -> void:
	_build_space(GameData.section("room"), Vector3.ZERO, "kitchen")
	var hall := GameData.section("hall")
	if not hall.is_empty():
		var hc := GameData.vec3(hall.get("center"), Vector3(0, 0, 4.9))
		_build_space(hall, hc, "hall")
		_build_neon(hall, hc)


## 홀 앞 창문에 거는 네온 간판 ("준비 중" / 열면 "영업 중" 이 켜짐, shop.gd).
func _build_neon(hall: Dictionary, hc: Vector3) -> void:
	var neon_spec: Dictionary = hall.get("neon", {})
	if neon_spec.is_empty():
		return
	var pos := GameData.vec3(neon_spec.get("position"), hc)
	var neon := Label3D.new()
	neon.text = str(neon_spec.get("closed_text", "준비 중"))
	neon.set_meta("open_text", str(neon_spec.get("text", "영업 중")))
	neon.set_meta("closed_text", str(neon_spec.get("closed_text", "준비 중")))
	if Props.font != null:
		neon.font = Props.font
	neon.font_size = 120
	neon.pixel_size = 0.0016
	neon.outline_size = 14
	neon.shaded = false
	neon.double_sided = true
	neon.position = pos
	neon.rotation_degrees = Vector3(0, 180, 0)
	neon.add_to_group("open_neon")
	add_child(neon)
	var glow := OmniLight3D.new()
	glow.light_color = GameData.color(neon_spec.get("color"), Color("#ff8a3c"))
	glow.light_energy = 0.0
	glow.omni_range = 1.6
	glow.position = pos + Vector3(0, 0, -0.15)
	glow.add_to_group("open_neon_light")
	add_child(glow)


## 방 하나: 바닥·천장·벽(아래 타일, 위 미장), 창문과 출입구 자리는 비운다.
## room_id: windows·openings 의 "room" 과 맞춘다 (없으면 kitchen)
func _build_space(room: Dictionary, center: Vector3, room_id: String) -> void:
	var w := float(room.get("width", 6.0))
	var d := float(room.get("depth", 5.0))
	var h := float(room.get("height", 2.8))
	var t := WALL_THICKNESS
	var wainscot := float(room.get("wainscot_height", 1.4))
	var skip: Array = room.get("skip_walls", [])

	var floor_spec: Dictionary = (room.get("floor", {}) as Dictionary).duplicate()
	floor_spec["floor"] = true
	var floor_mat := Kit.tile_material(floor_spec)
	var tile_mat := Kit.tile_material(room.get("wall_tile", {}))
	var paint_mat := Kit.material(str(room.get("wall_paint", "plaster")))
	var ceiling_mat := Kit.material(str(room.get("ceiling", "plaster")))

	# 뒷벽을 이웃 방과 같이 쓰면 바닥·천장이 그 벽 밑으로 겹치지 않게 앞쪽으로만 늘린다
	var back_t := 0.0 if skip.has("back") else t
	var slab := Vector3(w + t * 2, t, d + t + back_t)
	var slab_z := (t - back_t) * 0.5
	_static_box("", slab, center + Vector3(0, -t * 0.5, slab_z), floor_mat)
	_static_box("", slab, center + Vector3(0, h + t * 0.5, slab_z), ceiling_mat)

	# [위치, Y회전, 길이, 몰딩 안쪽 여백] — 회전은 벽의 로컬 +Z 가 방 안을 보도록
	var walls := {
		"back": [Vector3(0, 0, -d * 0.5 - t * 0.5), 0.0, w + t * 2, t],
		"front": [Vector3(0, 0, d * 0.5 + t * 0.5), 180.0, w + t * 2, t],
		"left": [Vector3(-w * 0.5 - t * 0.5, 0, 0), 90.0, d, 0.0],
		"right": [Vector3(w * 0.5 + t * 0.5, 0, 0), -90.0, d, 0.0],
	}
	for wall_name: String in walls:
		if skip.has(wall_name):
			continue
		var info: Array = walls[wall_name]
		var wall := Node3D.new()
		wall.name = "Wall_%s_%s" % [room_id, wall_name]
		wall.position = center + (info[0] as Vector3)
		wall.rotation_degrees.y = info[1]
		add_child(wall)
		var length: float = info[2]
		var holes: Array[Rect2] = []
		for win in GameData.list("windows"):
			if str(win.get("room", "kitchen")) == room_id and str(win.get("wall", "")) == wall_name:
				var along := _wall_local_x(wall_name, float(win.get("center", 0.0)), center)
				var ww := float(win.get("width", 1.0))
				var wh := float(win.get("height", 1.0))
				var wb := float(win.get("bottom", 1.0))
				holes.append(Rect2(along - ww * 0.5, wb, ww, wh))
				_build_window(wall, Vector3(along, wb + wh * 0.5, 0), Vector2(ww, wh), t)
		for op in GameData.list("openings"):
			if str(op.get("room", "kitchen")) == room_id and str(op.get("wall", "")) == wall_name:
				var along := _wall_local_x(wall_name, float(op.get("center", 0.0)), center)
				var ow := float(op.get("width", 1.0))
				var oh := float(op.get("height", 2.1))
				var ob := float(op.get("bottom", 0.0))
				holes.append(Rect2(along - ow * 0.5, ob, ow, oh))
				_build_opening(wall, Vector3(along, ob + oh * 0.5, 0), Vector2(ow, oh), t, bool(op.get("exterior", false)))
		for piece in _carve(-length * 0.5, length * 0.5, 0.0, wainscot, holes):
			_wall_piece(wall, piece, t, tile_mat)
		for piece in _carve(-length * 0.5, length * 0.5, wainscot, h, holes):
			_wall_piece(wall, piece, t, paint_mat)
		var inset: float = info[3]
		_trim_strips(wall, -length * 0.5 + inset, length * 0.5 - inset, wainscot, holes, t)

	if room_id != "kitchen":
		var probe := ReflectionProbe.new()
		probe.size = Vector3(w, h, d)
		probe.position = center + Vector3(0, h * 0.5, 0)
		probe.origin_offset = Vector3(0, 1.6 - h * 0.5, 0)
		probe.box_projection = true
		probe.interior = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		add_child(probe)


## 출입구: 문틀만 두른다. exterior 면 바깥에 거리 바닥과 하늘을 둔다.
func _build_opening(wall: Node3D, center: Vector3, size: Vector2, t: float, exterior: bool) -> void:
	var frame_mat := Kit.material("window_frame")
	var fw := 0.06
	for sx: float in [-1.0, 1.0]:
		Props.box(wall, Vector3(fw, size.y + fw, t + 0.03), center + Vector3(sx * (size.x * 0.5 + fw * 0.5), fw * 0.5, 0), frame_mat, 0.005)
	Props.box(wall, Vector3(size.x + fw * 2, fw, t + 0.03), center + Vector3(0, size.y * 0.5 + fw * 0.5, 0), frame_mat, 0.005)
	if not exterior:
		return
	# 유리 출입문: 왼쪽 경첩, 가게를 열면 안쪽으로 열린다 (shop.gd 가 그룹 "entrance_door" 로 찾음)
	var hinge := Node3D.new()
	hinge.name = "EntranceDoor"
	hinge.position = Vector3(center.x - size.x * 0.5, 0.0, 0.0)
	hinge.add_to_group("entrance_door")
	wall.add_child(hinge)
	var dw := size.x - 0.02
	var dh := size.y - 0.02
	Props.box(hinge, Vector3(dw, 0.1, 0.045), Vector3(dw * 0.5, 0.05, 0), Kit.material("window_frame"), 0.006)
	Props.box(hinge, Vector3(dw, 0.07, 0.045), Vector3(dw * 0.5, dh - 0.035, 0), Kit.material("window_frame"), 0.006)
	for sx: float in [0.035, dw - 0.035]:
		Props.box(hinge, Vector3(0.07, dh, 0.045), Vector3(sx, dh * 0.5, 0), Kit.material("window_frame"), 0.006)
	var door_glass := Props.box(hinge, Vector3(dw - 0.12, dh - 0.16, 0.008), Vector3(dw * 0.5, dh * 0.5 + 0.015, 0), Kit.material("glass_clear"), 0.001)
	door_glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Props.cyl(hinge, 0.014, 0.5, Vector3(dw - 0.12, 1.05, 0.05), Kit.material("steel"))
	var door_body := StaticBody3D.new()
	var door_shape := BoxShape3D.new()
	door_shape.size = Vector3(dw, dh, 0.05)
	var door_col := CollisionShape3D.new()
	door_col.shape = door_shape
	door_col.position = Vector3(dw * 0.5, dh * 0.5, 0)
	door_body.add_child(door_col)
	hinge.add_child(door_body)
	# 문 자리에 보이지 않는 벽: 플레이어가 밖(거리)으로 나가 떨어지지 않게. 손님은 물리로 걷지 않아 그냥 지나감.
	# 문짝·이 벽을 클릭하면 하루 마감 (door_logic.gd)
	var door_logic := preload("res://scripts/door_logic.gd").new()
	door_logic.name = "DoorLogic"
	wall.add_child(door_logic)
	var block := StaticBody3D.new()
	var block_shape := BoxShape3D.new()
	block_shape.size = Vector3(size.x, size.y, 0.1)
	var block_col := CollisionShape3D.new()
	block_col.shape = block_shape
	block_col.position = center
	block.add_child(block_col)
	wall.add_child(block)
	for b: Node in [block, door_body]:
		b.set_meta("logic", door_logic)
		b.set_meta("fixture_name", "출입문")
	# 바깥 보도 (손님이 걸어 들어오는 곳)
	var walk := Props.box(wall, Vector3(size.x + 3.0, 0.1, 2.6), Vector3(center.x, -0.05, -t * 0.5 - 1.3), Kit.material("stone_deck"), 0.01)
	walk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sky_mat := StandardMaterial3D.new()
	sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var sky_tex := GradientTexture2D.new()
	var grad := Gradient.new()
	var cfg := GameData.section("lighting")
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([
		GameData.color(cfg.get("sky_top"), Color("#2a3a5c")),
		GameData.color(cfg.get("sky_mid"), Color("#6b7fa6")),
		GameData.color(cfg.get("sky_horizon"), Color("#e8b08a"))])
	sky_tex.gradient = grad
	sky_tex.fill_to = Vector2(0, 1)
	sky_mat.albedo_texture = sky_tex
	var sky := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x + 5.0, size.y + 2.5)
	sky.mesh = quad
	sky.material_override = sky_mat
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky.position = center + Vector3(0, 0.8, -t * 0.5 - 2.6)
	# 거리 풍경이 있으면 납작한 하늘 판 대신 거리(street.gd)가 보인다
	if not _street_on(wall):
		wall.add_child(sky)
	else:
		sky.free()


## 벽의 로컬 X (벽을 따라가는 거리). 앞벽은 180도, 옆벽은 90도 돌아 있다.
## world_center: 앞·뒷벽은 월드 X, 옆벽은 월드 Z. room_center 를 빼서 방 기준으로 맞춘다.
func _wall_local_x(wall_name: String, world_center: float, room_center: Vector3) -> float:
	match wall_name:
		"front": return -(world_center - room_center.x)
		"back": return world_center - room_center.x
		"left": return -(world_center - room_center.z)
		"right": return world_center - room_center.z
	return world_center


## 사각형 벽 영역에서 구멍(창문)을 뺀 조각들을 돌려준다. (x0,y0)-(x1,y1)
func _carve(x0: float, x1: float, y0: float, y1: float, holes: Array[Rect2]) -> Array[Rect2]:
	var xs: Array[float] = [x0, x1]
	for hole in holes:
		if hole.position.y < y1 and hole.end.y > y0:
			xs.append(clampf(hole.position.x, x0, x1))
			xs.append(clampf(hole.end.x, x0, x1))
	xs.sort()
	var pieces: Array[Rect2] = []
	for i in xs.size() - 1:
		var a := xs[i]
		var b := xs[i + 1]
		if b - a < 0.001:
			continue
		var covering: Array[Rect2] = []
		for hole in holes:
			if hole.position.x <= a + 0.0001 and hole.end.x >= b - 0.0001 and hole.position.y < y1 and hole.end.y > y0:
				covering.append(hole)
		covering.sort_custom(func(p: Rect2, q: Rect2) -> bool: return p.position.y < q.position.y)
		var cur := y0
		for hole in covering:
			if hole.position.y > cur:
				pieces.append(Rect2(a, cur, b - a, minf(hole.position.y, y1) - cur))
			cur = maxf(cur, hole.end.y)
		if cur < y1:
			pieces.append(Rect2(a, cur, b - a, y1 - cur))
	return pieces


func _wall_piece(wall: Node3D, r: Rect2, t: float, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5, 0)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(r.size.x, r.size.y, t)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	wall.add_child(body)


func _trim_strips(wall: Node3D, x0: float, x1: float, wainscot: float, holes: Array[Rect2], t: float) -> void:
	var inner := t * 0.5  # 벽 노드는 로컬 +Z 가 방 쪽을 향하도록 돌려 놓았다
	for piece in _carve(x0, x1, wainscot - 0.02, wainscot + 0.02, holes):
		Props.box(wall, Vector3(piece.size.x, 0.035, 0.025), Vector3(piece.get_center().x, wainscot, inner + 0.012), Kit.material("tile_trim"), 0.006)
	for piece in _carve(x0, x1, 0.0, 0.1, holes):
		Props.box(wall, Vector3(piece.size.x, 0.1, 0.015), Vector3(piece.get_center().x, 0.05, inner + 0.0075), Kit.material("tile_base"), 0.004)


func _build_window(wall: Node3D, center: Vector3, size: Vector2, t: float) -> void:
	var frame_mat := Kit.material("window_frame")
	var fw := 0.05
	var room_face := t * 0.5
	# 창틀 (벽 두께를 따라 안쪽 면)
	Props.box(wall, Vector3(size.x, fw * 0.4, t), center + Vector3(0, -size.y * 0.5 + fw * 0.2, 0), frame_mat, 0.004)
	Props.box(wall, Vector3(size.x, fw * 0.4, t), center + Vector3(0, size.y * 0.5 - fw * 0.2, 0), frame_mat, 0.004)
	Props.box(wall, Vector3(fw * 0.4, size.y, t), center + Vector3(-size.x * 0.5 + fw * 0.2, 0, 0), frame_mat, 0.004)
	Props.box(wall, Vector3(fw * 0.4, size.y, t), center + Vector3(size.x * 0.5 - fw * 0.2, 0, 0), frame_mat, 0.004)
	# 창 테두리와 가운데 살
	Props.box(wall, Vector3(size.x + 0.1, 0.06, 0.03), center + Vector3(0, size.y * 0.5 + 0.03, room_face + 0.015), frame_mat, 0.005)
	Props.box(wall, Vector3(0.06, size.y + 0.12, 0.03), center + Vector3(-size.x * 0.5 - 0.03, 0, room_face + 0.015), frame_mat, 0.005)
	Props.box(wall, Vector3(0.06, size.y + 0.12, 0.03), center + Vector3(size.x * 0.5 + 0.03, 0, room_face + 0.015), frame_mat, 0.005)
	Props.box(wall, Vector3(0.04, size.y, 0.04), center + Vector3(0, 0, 0), frame_mat, 0.004)
	Props.box(wall, Vector3(size.x, 0.04, 0.04), center + Vector3(0, 0.1, 0), frame_mat, 0.004)
	# 창턱 (선반처럼 물건을 올릴 수 있음)
	var sill := Props.box(wall, Vector3(size.x + 0.16, 0.03, 0.16), center + Vector3(0, -size.y * 0.5 - 0.015, room_face + 0.06), Kit.material("wood_light"), 0.005)
	var sill_body := StaticBody3D.new()
	sill_body.position = sill.position
	var sill_shape := BoxShape3D.new()
	sill_shape.size = Vector3(size.x + 0.16, 0.03, 0.16)
	var sill_col := CollisionShape3D.new()
	sill_col.shape = sill_shape
	sill_body.add_child(sill_col)
	wall.add_child(sill_body)
	# 유리 자리에 보이지 않는 벽: 물건을 창밖으로 던지거나 내놓지 못하게
	var pane := StaticBody3D.new()
	pane.position = center
	var pane_shape := BoxShape3D.new()
	pane_shape.size = Vector3(size.x, size.y, t)
	var pane_col := CollisionShape3D.new()
	pane_col.shape = pane_shape
	pane.add_child(pane_col)
	wall.add_child(pane)
	# 유리 + 바깥 새벽 하늘
	var glass := Props.box(wall, Vector3(size.x - 0.04, size.y - 0.04, 0.006), center + Vector3(0, 0, -0.02), Kit.material("glass_clear"), 0.001)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sky_mat := StandardMaterial3D.new()
	sky_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var sky_tex := GradientTexture2D.new()
	var grad := Gradient.new()
	var cfg := GameData.section("lighting")
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([
		GameData.color(cfg.get("sky_top"), Color("#2a3a5c")),
		GameData.color(cfg.get("sky_mid"), Color("#6b7fa6")),
		GameData.color(cfg.get("sky_horizon"), Color("#e8b08a"))])
	sky_tex.gradient = grad
	sky_tex.fill_from = Vector2(0, 0)
	sky_tex.fill_to = Vector2(0, 1)
	sky_mat.albedo_texture = sky_tex
	var sky := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x + 1.5, size.y + 1.0)
	sky.mesh = quad
	sky.material_override = sky_mat
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky.position = center + Vector3(0, 0, -t * 0.5 - 0.6)
	if not _street_on(wall):
		wall.add_child(sky)
	else:
		sky.free()
	# 바깥에서 들어오는 새벽빛
	var sun := SpotLight3D.new()
	sun.light_color = GameData.color(cfg.get("window_light_color"), Color("#9fb4dd"))
	sun.light_energy = float(cfg.get("window_light_energy", 3.0))
	sun.light_volumetric_fog_energy = 2.0
	sun.spot_range = 9.0
	sun.spot_angle = 35.0
	sun.spot_attenuation = 0.6
	sun.shadow_enabled = true
	sun.light_size = 0.2
	wall.add_child(sun)
	sun.position = center + Vector3(0, 1.2, -t * 0.5 - 1.0)
	sun.look_at(wall.to_global(center + Vector3(0, -1.2, 2.0)), Vector3.UP)


# ---------------------------------------------------------------- 기구·물건

func _build_fixture(spec: Dictionary) -> void:
	var size := GameData.vec3(spec.get("size"), Vector3.ONE)
	var body := StaticBody3D.new()
	body.name = str(spec.get("id", "fixture"))
	body.position = GameData.vec3(spec.get("position"))
	body.rotation_degrees = GameData.vec3(spec.get("rotation_deg"))
	var label := str(spec.get("name", ""))
	if label != "":
		body.set_meta("fixture_name", label)
	body.add_child(Props.build_fixture(str(spec.get("model", "")), size, spec))
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	# 조작할 수 있는 기구는 "Logic" 노드가 동작을 맡는다 (player.gd 가 get_action/interact 호출)
	var logic_id := str(spec.get("logic", ""))
	if LOGIC_SCRIPTS.has(logic_id):
		var logic: Node3D = (LOGIC_SCRIPTS[logic_id] as GDScript).new()
		logic.name = "Logic"
		logic.set("size", size)
		if "solid" in logic:
			logic.set("solid", bool(spec.get("solid", false)))
		logic.set("recipe_id", str(spec.get("recipe", "")))
		body.add_child(logic)
	add_child(body)


func _build_item(spec: Dictionary) -> ItemScript:
	var item: ItemScript
	if str(spec.get("model", "")) == "bowl":
		var bowl := BowlScript.new()
		bowl.setup(spec)
		bowl.anchor_when_resting = true
		item = bowl
	elif str(spec.get("model", "")) == "sheet_pan":
		item = PanScript.new()
		item.anchor_when_resting = true
	else:
		item = ItemScript.new()
	item.name = str(spec.get("id", "item"))
	item.display_name = str(spec.get("name", ""))
	item.mass = float(spec.get("mass", 0.5))
	item.ingredient = str(spec.get("ingredient", ""))
	item.tool_kind = str(spec.get("tool", ""))
	item.pour_offset = GameData.vec3(spec.get("pour_offset"))
	item.no_roll = bool(spec.get("no_roll", false))
	item.capacity_g = float(spec.get("capacity_g", 0.0))
	item.impact_sound = str((GameData.section("sounds").get("impact_by_model", {}) as Dictionary).get(str(spec.get("model", "")), ""))
	if bool(spec.get("anchor", GameData.section("item_physics").get("anchor_by_default", false))):
		item.anchor_when_resting = true
	item.add_child(Props.build_item(spec))

	var col := CollisionShape3D.new()
	if str(spec.get("collision", "box")) == "cylinder":
		var c := CylinderShape3D.new()
		c.radius = float(spec.get("collision_radius", spec.get("radius_top", 0.05)))
		c.height = float(spec.get("height", 0.1))
		col.shape = c
		item.half_extents = Vector3(c.radius, c.height * 0.5, c.radius)
	else:
		var b := BoxShape3D.new()
		b.size = GameData.vec3(spec.get("size"), Vector3(0.1, 0.1, 0.1))
		col.shape = b
		item.half_extents = b.size * 0.5
	item.add_child(col)

	item.position = GameData.vec3(spec.get("position"))
	var rot := GameData.vec3(spec.get("rotation_deg"))
	item.rotation_degrees = rot
	# 들 때 자세: 놓인 자세에서 좌우 회전만 뺀 것 (밀대는 눕혀서, 포대·통은 세워서, 글씨는 나를 향하게)
	item.upright_basis = Basis.from_euler(Vector3(deg_to_rad(rot.x), 0.0, deg_to_rad(rot.z)))
	# 들 때 자세를 따로 정한 물건 (스크래퍼는 날이 아래로 가게 세워서)
	if spec.has("hold_rotation_deg"):
		var hr := GameData.vec3(spec.get("hold_rotation_deg"))
		item.upright_basis = Basis.from_euler(Vector3(deg_to_rad(hr.x), deg_to_rad(hr.y), deg_to_rad(hr.z)))
		item.rest_basis = Basis.from_euler(Vector3(deg_to_rad(rot.x), 0.0, deg_to_rad(rot.z)))
		item.lay_on_drop = bool(spec.get("lay_on_drop", false)) or bool(spec.get("stand_on_drop", false))
		# 밀대 걸레: 놓으면 놓인 자세(세움) 그대로 그 자리에 고정 (세운 채 쓰러지지 않게)
		if bool(spec.get("stand_on_drop", false)):
			item.set_meta("freeze_on_drop", true)
	add_child(item)
	item.home_transform = item.global_transform
	if item.capacity_g > 0.0:
		item.set_amount(float(spec.get("start_g", 0.0)))
	item.has_home = true
	return item


# ---------------------------------------------------------------- 도우미

func _static_box(label: String, size: Vector3, pos: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	if label != "":
		body.set_meta("fixture_name", label)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	return body


## 웹(호환 렌더러)은 그림자 있는 조명·반사 프로브가 아주 느려서 끈다. 물리도 초당 60번으로.
## 데스크톱(F5, Forward+)에서는 부르지 않는다.
func _lighten_for_web() -> void:
	var w: Dictionary = GameData.section("web")
	Engine.physics_ticks_per_second = int(w.get("physics_ticks", 60))
	Engine.max_physics_steps_per_frame = int(w.get("max_physics_steps", 3))


## 설정의 그래픽 품질을 지금 화면에 적용 (게임 중 바꿔도 바로)
func apply_quality() -> void:
	var levels: Dictionary = GameData.section("graphics").get("levels", {})
	var q: Dictionary = levels.get(Settings.get_quality(), levels.get("medium", {}))
	var web := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Light3D:
			var l := n as Light3D
			if not l.has_meta("orig_shadow"):
				l.set_meta("orig_shadow", l.shadow_enabled)
			var want := bool(l.get_meta("orig_shadow"))
			if l is DirectionalLight3D:
				l.shadow_enabled = want and bool(q.get("sun_shadow", true))
			else:
				l.shadow_enabled = want and bool(q.get("lamp_shadows", true)) and not web
		elif n is ReflectionProbe:
			(n as ReflectionProbe).visible = bool(q.get("probes", true)) and not web
		stack.append_array(n.get_children())
	var env: Environment = null
	for c in get_children():
		if c is WorldEnvironment:
			env = (c as WorldEnvironment).environment
	if env != null:
		if not env.has_meta("orig_fog"):
			env.set_meta("orig_fog", env.volumetric_fog_enabled)
		env.ssao_enabled = bool(q.get("ssao", true)) and not web
		env.ssil_enabled = bool(q.get("ssil", true)) and not web
		env.ssr_enabled = bool(q.get("ssr", true)) and not web
		env.volumetric_fog_enabled = bool(env.get_meta("orig_fog")) and bool(q.get("fog", true)) and not web
		env.glow_enabled = bool(q.get("glow", true))
	var msaa := int(q.get("msaa", 0))
	get_viewport().msaa_3d = Viewport.MSAA_4X if msaa >= 4 else (Viewport.MSAA_2X if msaa >= 2 and not web else Viewport.MSAA_DISABLED)
	var rs := clampf(float(q.get("render_scale", 1.0)), 0.4, 1.0)
	get_viewport().scaling_3d_scale = rs
	# 해상도를 낮출 땐 PC 는 FSR 로 선명하게 늘림 (글씨가 덜 뭉개짐). 웹(GL)은 FSR 이 없어 그냥 늘림
	get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if rs < 0.99 and not web else Viewport.SCALING_3D_MODE_BILINEAR
	get_viewport().fsr_sharpness = float(GameData.section("graphics").get("fsr_sharpness", 0.3))


## 포스터 광고를 하는 동안 홀 벽에 포스터를 붙인다
func _build_poster(shop: Node) -> void:
	if int(shop.call("ad_until", "poster")) <= 0:
		return
	var a := GameData.section("ads")
	var root := Node3D.new()
	root.name = "AdPoster"
	root.position = GameData.vec3(a.get("poster_position"), Vector3(-2.95, 1.55, 5.6))
	root.rotation_degrees = Vector3(0, 90, 0)
	add_child(root)
	Props.build_poster(root)


## 레시피를 산 뒤: 그 레시피에 딸린 재료 도구(data items 의 recipe)를 아직 없으면 바로 놓는다
func spawn_recipe_items() -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	for spec in GameData.list("items"):
		var rid := str(spec.get("recipe", ""))
		if rid == "" or has_node(str(spec.get("id", ""))):
			continue
		if shop != null and bool(shop.call("owns_recipe", rid)):
			_build_item(spec)


## 이 벽 밖에 거리 풍경을 두는지 (홀 앞벽)
func _street_on(wall: Node3D) -> bool:
	return bool(GameData.section("street").get("enabled", false)) and wall.name == "Wall_hall_front"


## 3D 글씨(이름표·말풍선·주문 카드)용: 같은 글꼴을 MSDF 로. 크기가 달라도 글자를 한 번만 그려서
## 처음 보는 크기·글자마다 멈칫하던 것이 줄어든다
func _msdf_font(font: Font) -> Font:
	var v := font as FontVariation
	if v == null or not (v.base_font is FontFile):
		return font
	var f3 := FontFile.new()
	f3.data = (v.base_font as FontFile).data
	f3.multichannel_signed_distance_field = true
	f3.msdf_pixel_range = 8
	f3.msdf_size = 48
	var v3 := FontVariation.new()
	v3.base_font = f3
	v3.variation_opentype = v.variation_opentype
	return v3


## 게임에 나오는 글자(data/glyphs.json)를 시작할 때 미리 그려 둔다 (플레이 중 처음 나오는 글자에서 멈칫하지 않게).
## 3D 글꼴 한 번 + 화면 글씨는 자주 쓰는 크기 몇 가지
## 미리 만든 재질을 계속 들고 있는다 (다 지우면 셰이더도 같이 지워져서 나중에 또 만들며 멈칫함)
var _keep_shaders: Array = []


func _prewarm_glyphs(font: Font) -> void:
	var f := FileAccess.open("res://data/glyphs.json", FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	var text := str((parsed as Dictionary).get("glyphs", "")) if parsed is Dictionary else ""
	var sizes: Array = GameData.section("graphics").get("prewarm_font_sizes", [16, 18, 22])
	# 글자는 한 번에 다 그리면 웹에서 가게에 들어갈 때 10초 넘게 멈춰서, 아래에서 프레임마다 조금씩 준비한다
	var l3 := Label3D.new()
	l3.font = Props.font
	l3.text = text.substr(0, 40)
	l3.position = Vector3(0, -50, 0)
	add_child(l3)
	var holder := Control.new()
	holder.position = Vector2(-10000, -10000)
	var cl := CanvasLayer.new()
	add_child(cl)
	cl.add_child(holder)
	for sz in sizes:
		var l := Label.new()
		l.add_theme_font_override("font", font)
		l.add_theme_font_size_override("font_size", int(sz))
		l.text = text.substr(0, 40)
		holder.add_child(l)
	# 손님 주문 카드(2D 화면을 그려 3D 에 띄움)도 한 번 미리: 처음 뜰 때 0.15초쯤 멈칫하던 것
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.size = Vector2i(200, 80)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var panel := PanelContainer.new()
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color("#fff8ec")
	ps.set_corner_radius_all(22)
	ps.set_border_width_all(5)
	ps.anti_aliasing = true
	panel.add_theme_stylebox_override("panel", ps)
	vp.add_child(panel)
	var pl := Label.new()
	pl.add_theme_font_override("font", Props.font)
	pl.text = "포장"
	panel.add_child(pl)
	var spr := Sprite3D.new()
	spr.texture = vp.get_texture()
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.no_depth_test = true
	spr.shaded = false
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	spr.render_priority = 2
	spr.pixel_size = 0.00002
	var cam := get_viewport().get_camera_3d()
	spr.position = cam.global_position - cam.global_basis.z * 1.0 if cam != null else Vector3.ZERO
	add_child(spr)
	# 손님 쟁반 빵 (처음 보는 재질이라 셰이더를 이때 미리 만들어 둠)
	var tb: MeshInstance3D = preload("res://scripts/customer.gd")._bread_mesh({})
	tb.scale = Vector3.ONE * 0.001
	tb.position = spr.position
	add_child(tb)
	_keep_shaders.append(tb.material_override)
	# 굽는 빵 재질(오븐에서 처음 구울 때)·얼룩 재질(처음 더러워질 때)도 미리 만들어 계속 들고 있는다
	var d: Node = preload("res://scripts/dough_item.gd").spawn(self, {"grams": 75.0, "contents": {"flour": 40.0}, "knead": 1.0, "proof": 1.0, "quality": {}}, spr.position)
	d.set("freeze", true)
	d.set_meta("net_local", true)  # 멀티: 준비용이라 주고받지 않음
	d.call("add_flatten", 1.0)
	d.call("add_butter", 8.0)
	d.call("add_roll", 1.0)
	d.call("bake", 1.0)
	d.scale = Vector3.ONE * 0.001
	_keep_shaders.append(d.get("_bake_mat"))
	# 새 빵 재질도: 소시지(성형할 때), 명란버터 바른 빵(알갱이), 먹물 반죽 (처음 나올 때 멈칫하지 않게)
	var d2: Node = preload("res://scripts/dough_item.gd").spawn(self, {"grams": 75.0, "contents": {"flour": 40.0}, "knead": 1.0, "proof": 1.0, "quality": {}, "recipe_id": "ink_salt_bread"}, spr.position)
	d2.set("freeze", true)
	d2.set_meta("net_local", true)
	d2.call("add_flatten", 1.0)
	d2.call("add_butter", 8.0)
	d2.call("add_sausage", 25.0)
	d2.call("add_roll", 1.0)
	d2.call("bake", 40.0)
	d2.scale = Vector3.ONE * 0.001
	var d3: Node = preload("res://scripts/dough_item.gd").spawn(self, {"grams": 75.0, "contents": {"flour": 40.0}, "knead": 1.0, "proof": 1.0, "quality": {}}, spr.position)
	d3.set("freeze", true)
	d3.set_meta("net_local", true)
	d3.call("add_flatten", 1.0)
	d3.call("add_butter", 8.0)
	d3.call("add_roll", 1.0)
	d3.call("bake", 40.0)
	d3.call("add_brush", 1.0)
	d3.scale = Vector3.ONE * 0.001
	for dd in [d2, d3]:
		for mi3 in (dd as Node).find_children("*", "MeshInstance3D", true, false):
			var mat3: Variant = (mi3 as MeshInstance3D).material_override
			if mat3 != null and not _keep_shaders.has(mat3):
				_keep_shaders.append(mat3)
	var host := Node3D.new()
	host.position = spr.position
	add_child(host)
	for kind in ["fixture", "floor", "counter", "pan", "table", "bench"]:
		var h2 := Node3D.new()
		host.add_child(h2)
		var dn: Node = preload("res://scripts/dirt.gd").attach(h2, kind, "", Vector2(0.1, 0.1), 0.0)
		if dn != null:
			dn.call("soil", 1.0)
			for mi2 in dn.find_children("*", "MeshInstance3D", true, false):
				var mat: Variant = (mi2 as MeshInstance3D).material_override
				if mat != null:
					_keep_shaders.append(mat)
	for i in 3:
		await get_tree().process_frame
	l3.queue_free()
	cl.queue_free()
	spr.queue_free()
	vp.queue_free()
	tb.queue_free()
	d.queue_free()
	d2.queue_free()
	d3.queue_free()
	host.queue_free()
	_prewarm_glyph_chunks(font, text, sizes)


## 글자 모양을 프레임마다 몇 ms 씩만 미리 만들어 둔다 (처음 나오는 글자에서 멈칫하지 않게, 그렇다고 시작할 때 멈추지도 않게)
func _prewarm_glyph_chunks(font: Font, text: String, sizes: Array) -> void:
	var budget_us := int(GameData.section("graphics").get("prewarm_ms_per_frame", 4)) * 1000
	# (글자, 크기) 하나씩 — 웹에서는 글자 하나를 한 크기로 만드는 데도 몇 ms 걸려서 잘게 나눔
	var all_sizes: Array = [-1]
	all_sizes.append_array(sizes)
	var i := 0
	var k := 0
	while i < text.length():
		var t0 := Time.get_ticks_usec()
		while i < text.length() and Time.get_ticks_usec() - t0 < budget_us:
			var ch := text.substr(i, 1)
			var sz := int(all_sizes[k])
			if sz < 0:
				if Props.font != null:
					Props.font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 32)
			else:
				font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, sz)
			k += 1
			if k >= all_sizes.size():
				k = 0
				i += 1
		if not is_inside_tree():
			return
		await get_tree().process_frame
