extends RefCounted
## 기구·물건의 모양. 기본 도형(깎은 상자, 회전체)을 조립해서 만든다.
## 크기는 data/game_data.json 의 size 를 기준으로 비율을 맞춘다. 앞면은 로컬 +Z.

const Kit := preload("res://scripts/mesh_kit.gd")

static var font: Font


# ---------------------------------------------------------------- 조립 도우미

static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, bevel: float = 0.004, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Kit.bevel_box(size, bevel)
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func turned(parent: Node3D, profile: PackedVector2Array, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, segments: int = 40) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Kit.lathe(profile, segments)
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, segments: int = 24) -> MeshInstance3D:
	return turned(parent, Kit.cylinder_profile(radius, height), pos, mat, rot_deg, segments)


static func label(parent: Node3D, text: String, pos: Vector3, font_size: int, color: Color, rot_deg: Vector3 = Vector3.ZERO, unlit: bool = false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	if font != null:
		l.font = font
	l.font_size = font_size
	l.pixel_size = 0.0005
	l.modulate = color
	l.outline_size = 0
	l.double_sided = false
	l.shaded = not unlit
	l.position = pos
	l.rotation_degrees = rot_deg
	parent.add_child(l)
	return l


## 반죽 볼 높이의 절반 (data 의 items 에서 model 이 "bowl" 인 것). 반죽기·발효기 자리를 맞출 때 쓴다.
static func bowl_half_height() -> float:
	for spec in GameData.list("items"):
		if spec is Dictionary and str(spec.get("model", "")) == "bowl":
			return float(spec.get("height", 0.11)) * 0.5
	return 0.055


static func m(preset: String, color: Variant = null) -> StandardMaterial3D:
	return Kit.material(preset, color, true)


## 움직이는 물건용 재질 (결이 물건에 붙어서 같이 움직임)
static func mi_(preset: String, color: Variant = null) -> StandardMaterial3D:
	return Kit.material(preset, color, false)


# ---------------------------------------------------------------- 기구

static func build_fixture(model: String, s: Vector3, spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	match model:
		"workbench": _workbench(root, s)
		"scale": _scale(root, s)
		"mixer": _mixer(root, s)
		"divider": _divider(root, s)
		"reserve_shelf": _reserve_shelf(root, s)
		"proofer": _proofer(root, s)
		"oven": _oven(root, s)
		"pan_rack": _pan_rack(root, s)
		"cabinet": _cabinet(root, s)
		"sink": _sink(root, s)
		"door": _door(root, s)
		"wall_shelf": _wall_shelf(root, s)
		"clock": _clock(root, s)
		"trash_bin": _trash_bin(root, s)
		"sack_stack": _sack_stack(root, s)
		"mat": box(root, s, Vector3.ZERO, m("rubber"), 0.004)
		"recipe_sheet": _recipe_sheet(root, s, str(spec.get("recipe", "")))
		"display_case": _display_case(root, s, str(spec.get("product", "")))
		"counter": _counter(root, s)
		"open_sign": _open_sign(root, s)
		"hall_table": _hall_table(root, s)
		"coffee_bar": _coffee_bar(root, s)
		"freezer": _freezer(root, s)
		"monitor": _monitor(root, s)
		"timer": _kitchen_timer(root, s)
		_:
			box(root, s, Vector3.ZERO, m(str(spec.get("material", "steel")), spec.get("color")), 0.005)
	return root


static func _workbench(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("steel")
	# 상판 + 앞쪽 접힘
	box(r, Vector3(s.x, 0.04, s.z), Vector3(0, h.y - 0.02, 0), steel, 0.006)
	box(r, Vector3(s.x, 0.05, 0.015), Vector3(0, h.y - 0.05, h.z - 0.008), steel, 0.004)
	# 뒷턱
	box(r, Vector3(s.x, 0.1, 0.015), Vector3(0, h.y + 0.05, -h.z + 0.008), steel, 0.004)
	# 다리 + 발
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var p := Vector3(sx * (h.x - 0.06), 0, sz * (h.z - 0.07))
			box(r, Vector3(0.04, s.y - 0.07, 0.04), Vector3(p.x, -0.005, p.z), steel, 0.004)
			cyl(r, 0.022, 0.03, Vector3(p.x, -h.y + 0.015, p.z), m("steel_dark"))
	# 아래 선반
	box(r, Vector3(s.x - 0.08, 0.02, s.z - 0.1), Vector3(0, -h.y + 0.17, 0), steel, 0.004)
	# 서랍 2개
	for i in 2:
		var x := h.x - 0.32 - i * 0.56
		box(r, Vector3(0.52, 0.11, 0.02), Vector3(x, h.y - 0.13, h.z - 0.02), steel, 0.004)
		box(r, Vector3(0.16, 0.014, 0.02), Vector3(x, h.y - 0.13, h.z + 0.002), m("steel_dark"), 0.005)
	# 아래 선반 위 보관 통
	box(r, Vector3(0.36, 0.16, 0.28), Vector3(-h.x + 0.35, -h.y + 0.26, 0), m("plastic_white"), 0.012)
	box(r, Vector3(0.36, 0.16, 0.28), Vector3(-h.x + 0.78, -h.y + 0.26, 0), m("plastic_white"), 0.012)


static func _scale(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, s.y * 0.72, s.z), Vector3(0, -h.y + s.y * 0.36, 0), m("plastic_white"), 0.01)
	box(r, Vector3(s.x - 0.03, 0.012, s.z - 0.07), Vector3(0, h.y - 0.006 - 0.01, -0.02), m("steel"), 0.003)
	# 앞쪽 표시창: 크게, 위를 보도록 기울여서 서서 내려다봐도 잘 보이게 (face 기준으로 배치)
	var face := Node3D.new()
	face.position = Vector3(0, -h.y + s.y * 0.4, h.z - 0.01)
	face.rotation_degrees = Vector3(-38, 0, 0)
	r.add_child(face)
	box(face, Vector3(s.x - 0.02, 0.05, 0.04), Vector3.ZERO, m("plastic_dark"), 0.006)
	var screen := m("screen").duplicate() as StandardMaterial3D
	screen.emission_enabled = true
	screen.emission = Color("#0c2418")
	box(face, Vector3(0.165, 0.036, 0.004), Vector3(-0.03, 0, 0.021), screen, 0.001)
	var display := label(face, "0 g", Vector3(-0.03, 0, 0.0235), 64, Color("#7dffb0"), Vector3.ZERO, true)
	display.name = "Display"
	display.pixel_size = 0.00042
	for i in 2:
		cyl(face, 0.009, 0.006, Vector3(0.075 + i * 0.03, 0, 0.021), m("plastic_white"), Vector3(90, 0, 0), 16)


static func _mixer(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var body := m("enamel")
	var base_h := 0.48
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(r, Vector3(0.06, 0.04, 0.06), Vector3(sx * (h.x - 0.06), -h.y + 0.02, sz * (h.z - 0.06)), m("rubber"), 0.008)
	box(r, Vector3(s.x, base_h, s.z), Vector3(0, -h.y + 0.04 + base_h * 0.5, 0), body, 0.03)
	var top_of_base := -h.y + 0.04 + base_h
	# 뒤 기둥과 머리. 머리는 볼의 뒤쪽 절반만 덮어서 위에서 볼 안이 보인다.
	var col_h := s.y - 0.04 - base_h - 0.17
	box(r, Vector3(0.26, col_h + 0.02, 0.22), Vector3(0, top_of_base + col_h * 0.5, -h.z + 0.12), body, 0.025)
	var head_front := 0.05
	var head_depth := head_front + h.z - 0.01
	box(r, Vector3(0.28, 0.17, head_depth), Vector3(0, h.y - 0.085, head_front - head_depth * 0.5), body, 0.035)
	# 조작판 (머리 앞면)
	box(r, Vector3(0.18, 0.1, 0.02), Vector3(0, h.y - 0.085, head_front + 0.005), m("plastic_dark"), 0.006)
	cyl(r, 0.014, 0.012, Vector3(-0.04, h.y - 0.085, head_front + 0.018), m("button_green"), Vector3(90, 0, 0), 20)
	cyl(r, 0.014, 0.012, Vector3(0.04, h.y - 0.085, head_front + 0.018), m("button_red"), Vector3(90, 0, 0), 20)
	# 볼 받침 (볼은 따로 끼운다): 기둥에서 나온 팔 + 둥근 받침판
	var bh := bowl_half_height()
	var bowl_z := 0.08
	var head_bottom := h.y - 0.17
	var bowl_center_y := head_bottom - 0.02 - bh
	var plate_top := bowl_center_y - bh - 0.001
	box(r, Vector3(0.1, 0.035, bowl_z + h.z - 0.1), Vector3(0, plate_top - 0.03, (bowl_z - h.z + 0.1) * 0.5), body, 0.008)
	cyl(r, 0.1, 0.012, Vector3(0, plate_top - 0.006, bowl_z), m("steel_dark"), Vector3.ZERO, 40)
	var seat := Marker3D.new()
	seat.name = "Seat"
	seat.position = Vector3(0, bowl_center_y + 0.001, bowl_z)
	r.add_child(seat)
	# 나선형 훅: 볼 가운데보다 뒤쪽에서 내려와 볼 바닥 근처까지 (작동하면 이 노드가 돈다)
	var hook := Node3D.new()
	hook.name = "Hook"
	hook.position = Vector3(0, head_bottom, bowl_z - 0.06)
	r.add_child(hook)
	cyl(hook, 0.022, 0.025, Vector3(0, -0.012, 0), m("steel_dark"), Vector3.ZERO, 20)
	cyl(hook, 0.009, 0.06, Vector3(0.01, -0.05, 0), m("steel"), Vector3(0, 0, 8), 12)
	var reach := head_bottom - (plate_top + 0.03)
	var turns := 8
	for i in turns:
		var a := 0.6 + i * 1.1
		var y := -0.075 - (reach - 0.09) * float(i) / float(turns - 1)
		box(hook, Vector3(0.016, 0.014, 0.045), Vector3(cos(a) * 0.032, y, sin(a) * 0.032),
			m("steel"), 0.005, Vector3(25, -rad_to_deg(a), 0))


static func _proofer(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("steel")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			cyl(r, 0.022, 0.06, Vector3(sx * (h.x - 0.06), -h.y + 0.03, sz * (h.z - 0.06)), m("steel_dark"))
	# 속이 빈 캐비닛 (유리문 너머로 반죽이 보이게)
	var t := 0.02
	var y0 := -h.y + 0.09     # 바닥판 윗면
	var y1 := h.y - 0.22      # 윗판 아랫면
	box(r, Vector3(s.x, 0.03, s.z), Vector3(0, y0 - 0.015, 0), steel, 0.006)
	box(r, Vector3(s.x, h.y - y1, s.z), Vector3(0, (y1 + h.y) * 0.5, 0), steel, 0.008)
	box(r, Vector3(s.x, y1 - y0, t), Vector3(0, (y0 + y1) * 0.5, -h.z + t * 0.5), steel, 0.004)
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(t, y1 - y0, s.z), Vector3(sx * (h.x - t * 0.5), (y0 + y1) * 0.5, 0), steel, 0.004)
	box(r, Vector3(s.x - t * 2, 0.006, s.z - t), Vector3(0, y0 + 0.003, 0), m("steel_dark"), 0.001)
	# 선반 2단 (위 칸에 볼이 들어감)
	var shelf_y := 0.12
	for y: float in [-0.3, shelf_y]:
		box(r, Vector3(s.x - t * 2 - 0.01, 0.01, s.z - 0.08), Vector3(0, y, -0.02), m("steel_dark"), 0.002)
	var shelf := Marker3D.new()
	shelf.name = "Shelf"
	shelf.position = Vector3(0, shelf_y + 0.006 + bowl_half_height(), -0.01)
	r.add_child(shelf)
	# 안쪽 조명 (따뜻하고 은은하게)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, y1 - 0.05, 0.05)
	lamp.light_color = Color("#ffcf96")
	lamp.light_energy = 0.6
	lamp.omni_range = 0.9
	r.add_child(lamp)
	# 유리문 (왼쪽 경첩 기준으로 열림)
	var door_h := y1 - y0
	var door_w := s.x - 0.02
	var door := Node3D.new()
	door.name = "Door"
	door.position = Vector3(-h.x + 0.01, (y0 + y1) * 0.5, h.z + 0.013)
	r.add_child(door)
	box(door, Vector3(door_w, 0.07, 0.025), Vector3(door_w * 0.5, door_h * 0.5 - 0.035, 0), steel, 0.005)
	box(door, Vector3(door_w, 0.07, 0.025), Vector3(door_w * 0.5, -door_h * 0.5 + 0.035, 0), steel, 0.005)
	box(door, Vector3(0.06, door_h, 0.025), Vector3(0.03, 0, 0), steel, 0.005)
	box(door, Vector3(0.06, door_h, 0.025), Vector3(door_w - 0.03, 0, 0), steel, 0.005)
	var glass := box(door, Vector3(door_w - 0.1, door_h - 0.12, 0.006), Vector3(door_w * 0.5, 0, 0), m("glass_proofer"), 0.001)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 손잡이
	box(door, Vector3(0.022, 0.5, 0.022), Vector3(door_w - 0.065, 0, 0.058), steel, 0.004)
	for sy: float in [-1.0, 1.0]:
		box(door, Vector3(0.018, 0.02, 0.045), Vector3(door_w - 0.065, sy * 0.22, 0.033), steel, 0.003)
	# 위 조작판
	box(r, Vector3(s.x - 0.04, 0.17, 0.02), Vector3(0, h.y - 0.12, h.z + 0.01), m("plastic_dark"), 0.005)
	box(r, Vector3(0.14, 0.05, 0.004), Vector3(-0.1, h.y - 0.12, h.z + 0.021), m("screen"), 0.001)
	var temp := label(r, "32.0°C", Vector3(-0.1, h.y - 0.12, h.z + 0.024), 40, Color("#ffb070"), Vector3.ZERO, true)
	temp.pixel_size = 0.0004
	cyl(r, 0.022, 0.02, Vector3(0.13, h.y - 0.12, h.z + 0.025), steel, Vector3(90, 0, 0), 24)


## 데크 오븐: 2단. 각 단은 속이 빈 굽는 칸 + 아래로 열리는 문(Door0/Door1) + 팬 자리(Deck0/Deck1) + 안쪽 불빛(Light0/Light1).
## 칸의 높이·위치는 oven_decks() 로 오븐 동작(oven_logic.gd)과 같은 값을 쓴다.
static func oven_decks(s: Vector3) -> Array[Dictionary]:
	var h := s * 0.5
	var stand_h := 0.45
	var panel_w := s.x - 0.3
	var out: Array[Dictionary] = []
	var floors: Array = _oven_spec().get("deck_floor_y", [stand_h + 0.1, stand_h + 0.57])
	for i in 2:
		var y := -h.y + float(floors[i]) + 0.15
		out.append({
			"y": y,                       # 단 가운데 높이
			"open_bottom": y - 0.15,      # 칸 입구 아래
			"open_top": y + 0.13,         # 칸 입구 위
			"x": -0.12,                   # 칸 가운데 x
			"width": panel_w - 0.1,       # 칸 입구 폭
			"panel_w": panel_w,
		})
	return out


static func _oven_spec() -> Dictionary:
	for f in GameData.list("fixtures"):
		if str(f.get("model", "")) == "oven":
			return f
	return {}


static func _oven(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("steel")
	var coat := m("black_coat")
	var inner := m("steel_dark")
	var stand_h := 0.45
	# 받침대
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(r, Vector3(0.05, stand_h, 0.05), Vector3(sx * (h.x - 0.05), -h.y + stand_h * 0.5, sz * (h.z - 0.05)), steel, 0.004)
	box(r, Vector3(s.x - 0.06, 0.02, s.z - 0.06), Vector3(0, -h.y + 0.12, 0), steel, 0.003)
	box(r, Vector3(s.x, 0.04, s.z), Vector3(0, -h.y + stand_h - 0.02, 0), steel, 0.005)

	var decks := oven_decks(s)
	var yb := -h.y + stand_h
	var yt := h.y
	var front := h.z
	var back := -h.z + 0.04
	var d0: Dictionary = decks[0]
	var cx: float = d0["x"]
	var cw: float = d0["width"]
	var depth := front - back
	var zc := (front + back) * 0.5
	# 몸체 = 칸 둘레를 감싸는 껍데기 (칸 안은 비어 있어 문을 열면 팬이 보인다)
	var left_w := (cx - cw * 0.5) + h.x
	box(r, Vector3(left_w, yt - yb, depth), Vector3(-h.x + left_w * 0.5, (yb + yt) * 0.5, zc), coat, 0.01)
	var right_x := cx + cw * 0.5
	box(r, Vector3(h.x - right_x, yt - yb, depth), Vector3((right_x + h.x) * 0.5, (yb + yt) * 0.5, zc), coat, 0.01)
	box(r, Vector3(cw, yt - yb, 0.04), Vector3(cx, (yb + yt) * 0.5, back - 0.02), coat, 0.004)
	var d1: Dictionary = decks[1]
	var slabs: Array[Vector2] = [Vector2(yb, float(d0["open_bottom"])), Vector2(float(d0["open_top"]), float(d1["open_bottom"])), Vector2(float(d1["open_top"]), yt)]
	for sl in slabs:
		box(r, Vector3(cw, sl.y - sl.x, depth), Vector3(cx, (sl.x + sl.y) * 0.5, zc), coat, 0.004)
	box(r, Vector3(s.x + 0.01, 0.035, s.z + 0.01), Vector3(0, h.y - 0.0175, 0), steel, 0.005)

	for i in decks.size():
		var d: Dictionary = decks[i]
		var y: float = d["y"]
		var ob: float = d["open_bottom"]
		var ot: float = d["open_top"]
		var pw: float = d["panel_w"]
		# 칸 안쪽: 돌 바닥, 옆·위 안감
		box(r, Vector3(cw, 0.012, depth - 0.02), Vector3(cx, ob + 0.006, zc - 0.01), m("stone_deck"), 0.002)
		box(r, Vector3(cw - 0.004, 0.004, depth - 0.02), Vector3(cx, ot - 0.002, zc - 0.01), inner, 0.001)
		for sx: float in [-1.0, 1.0]:
			box(r, Vector3(0.004, ot - ob, depth - 0.02), Vector3(cx + sx * (cw * 0.5 - 0.002), (ob + ot) * 0.5, zc - 0.01), inner, 0.001)
		var light := OmniLight3D.new()
		light.name = "Light%d" % i
		# 칸 안 불빛: 흰빛에 가깝게 (주황빛이면 덜 구운 빵도 노릇해 보여 색을 보기 어려움)
		light.light_color = GameData.color(_oven_spec().get("light_color"), Color("#fff4e6"))
		light.light_energy = float(_oven_spec().get("light_energy", 0.9))
		light.omni_range = 0.6
		light.shadow_enabled = false
		light.position = Vector3(cx, ot - 0.04, zc)
		r.add_child(light)
		var deck := Marker3D.new()
		deck.name = "Deck%d" % i
		deck.position = Vector3(cx, ob + 0.012, zc + 0.02)
		r.add_child(deck)
		# 문: 아래쪽 경첩, rotation.x 를 + 로 돌리면 앞으로 내려가며 열린다
		var door := Node3D.new()
		door.name = "Door%d" % i
		door.position = Vector3(cx, ob - 0.04, front + 0.012)
		r.add_child(door)
		var dh := ot - ob + 0.1
		# 문틀 (가운데가 뚫린 창) — 닫아 둔 채로 빵 색을 볼 수 있다
		var ww := pw - 0.16
		var wh := dh * 0.5
		var wy := dh * 0.52
		box(door, Vector3(pw, wy - wh * 0.5, 0.025), Vector3(0, (wy - wh * 0.5) * 0.5, 0), steel, 0.006)
		box(door, Vector3(pw, dh - (wy + wh * 0.5), 0.025), Vector3(0, (dh + wy + wh * 0.5) * 0.5, 0), steel, 0.006)
		for sx: float in [-1.0, 1.0]:
			box(door, Vector3((pw - ww) * 0.5, wh, 0.025), Vector3(sx * (pw + ww) * 0.25, wy, 0), steel, 0.004)
		# 창 테두리 고무
		box(door, Vector3(ww + 0.012, 0.008, 0.028), Vector3(0, wy - wh * 0.5, 0), m("rubber"), 0.002)
		box(door, Vector3(ww + 0.012, 0.008, 0.028), Vector3(0, wy + wh * 0.5, 0), m("rubber"), 0.002)
		# 문을 직접 클릭할 수 있게 충돌 상자 (oven_logic 이 "logic" 메타를 달아 준다)
		var door_body := StaticBody3D.new()
		door_body.name = "DoorBody"
		door_body.set_meta("fixture_name", "오븐 문")
		door_body.set_meta("door_index", i)
		var door_shape := BoxShape3D.new()
		door_shape.size = Vector3(pw, dh, 0.05)
		var door_col := CollisionShape3D.new()
		door_col.shape = door_shape
		door_col.position = Vector3(0, dh * 0.5, 0.02)
		door_body.add_child(door_col)
		door.add_child(door_body)
		box(door, Vector3(ww, wh, 0.006), Vector3(0, wy, 0.004), m("glass_oven"), 0.001)
		cyl(door, 0.014, pw - 0.18, Vector3(0, dh - 0.03, 0.06), steel, Vector3(0, 0, 90), 20)
		for sx: float in [-1.0, 1.0]:
			box(door, Vector3(0.02, 0.02, 0.05), Vector3(sx * (pw * 0.5 - 0.11), dh - 0.03, 0.035), steel, 0.004)
		# 조작판 노브와 불
		for k in 2:
			cyl(r, 0.024, 0.025, Vector3(h.x - 0.14, y + 0.08 - k * 0.12, front + 0.02), m("plastic_dark"), Vector3(90, 0, 0), 24)
			box(r, Vector3(0.004, 0.018, 0.003), Vector3(h.x - 0.14, y + 0.088 - k * 0.12, front + 0.034), m("plastic_white"), 0.001)
		cyl(r, 0.006, 0.004, Vector3(h.x - 0.08, y + 0.15, front + 0.012), m("led_orange"), Vector3(90, 0, 0), 12)
	box(r, Vector3(0.24, yt - yb - 0.04, 0.012), Vector3(h.x - 0.13, (yb + yt) * 0.5, front + 0.004), m("plastic_dark"), 0.004)
	label(r, "DECK OVEN", Vector3(cx, h.y - 0.07, front + 0.006), 48, Color(0.85, 0.85, 0.85))


## 팬 랙 레일 높이 (기구 기준 y, 레일 윗면). 아래부터
static func pan_rack_rails(s: Vector3) -> Array[float]:
	var out: Array[float] = []
	for i in 7:
		out.append(-s.y * 0.5 + 0.16 + i * 0.1 + 0.004)
	return out


static func _pan_rack(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("aluminum")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(r, Vector3(0.025, s.y - 0.06, 0.025), Vector3(sx * (h.x - 0.015), 0.03, sz * (h.z - 0.015)), steel, 0.003)
			cyl(r, 0.025, 0.02, Vector3(sx * (h.x - 0.03), -h.y + 0.03, sz * (h.z - 0.03)), m("rubber"), Vector3(0, 0, 90), 16)
	for i in 7:
		var y := -h.y + 0.16 + i * 0.1
		for sx: float in [-1.0, 1.0]:
			box(r, Vector3(0.02, 0.008, s.z - 0.02), Vector3(sx * (h.x - 0.035), y, 0), steel, 0.002)
	box(r, Vector3(s.x, 0.012, s.z), Vector3(0, h.y - 0.006, 0), steel, 0.003)
	# 철판은 pan_rack_logic.gd 가 레일(pan_rack_rails)에 끼운다


static func _cabinet(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var wood := m("wood")
	box(r, Vector3(s.x - 0.04, 0.08, s.z - 0.06), Vector3(0, -h.y + 0.04, -0.03), m("rubber"), 0.004)
	var body_h := s.y - 0.08 - 0.035
	var body_y := -h.y + 0.08 + body_h * 0.5
	box(r, Vector3(s.x, body_h, s.z), Vector3(0, body_y, 0), wood, 0.004)
	box(r, Vector3(s.x + 0.02, 0.035, s.z + 0.02), Vector3(0, h.y - 0.0175, 0.005), m("wood_light"), 0.004)
	var doors := 3
	var dw := (s.x - 0.02) / doors - 0.006
	for i in doors:
		var x := -h.x + 0.01 + dw * 0.5 + i * (dw + 0.006) + 0.003
		box(r, Vector3(dw, body_h - 0.03, 0.018), Vector3(x, body_y, h.z + 0.009), wood, 0.003)
		box(r, Vector3(0.012, 0.12, 0.02), Vector3(x + dw * 0.5 - 0.05, body_y + body_h * 0.3, h.z + 0.03), m("steel_dark"), 0.004)


## 개수대 깊이 (sink_logic.gd 가 주전자를 통 바닥에 놓을 때 씀)
const SINK_DEPTH := 0.17


static func _sink(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("steel")
	# 개수대: 위판에 구멍을 내고 그 아래로 오목하게 판 통 (깊이 SINK_DEPTH)
	var bw := s.x - 0.3
	var bd := s.z - 0.2
	var bz := 0.02
	var floor_y := h.y - SINK_DEPTH
	var bottom_top := floor_y - 0.005
	box(r, Vector3(s.x, bottom_top + h.y, s.z), Vector3(0, (bottom_top - h.y) * 0.5, 0), steel, 0.006)
	box(r, Vector3(s.x - 0.04, 0.06, s.z - 0.06), Vector3(0, -h.y + 0.03, -0.03), m("rubber"), 0.004)
	var wall_h := (h.y - 0.04) - bottom_top
	var wall_y := bottom_top + wall_h * 0.5
	var side_w := (s.x - bw) * 0.5
	var front_d := h.z - (bz + bd * 0.5)
	var back_d := (bz - bd * 0.5) + h.z
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(side_w, wall_h, s.z), Vector3(sx * (bw * 0.5 + side_w * 0.5), wall_y, 0), steel, 0.002)
		box(r, Vector3(side_w + 0.005, 0.04, s.z + 0.01), Vector3(sx * (bw * 0.5 + side_w * 0.5 + 0.0025), h.y - 0.02, 0), steel, 0.004)
	box(r, Vector3(bw, wall_h, front_d), Vector3(0, wall_y, h.z - front_d * 0.5), steel, 0.002)
	box(r, Vector3(bw, wall_h, back_d), Vector3(0, wall_y, -h.z + back_d * 0.5), steel, 0.002)
	box(r, Vector3(bw, 0.04, front_d + 0.005), Vector3(0, h.y - 0.02, h.z - front_d * 0.5 + 0.0025), steel, 0.004)
	box(r, Vector3(bw, 0.04, back_d + 0.005), Vector3(0, h.y - 0.02, -h.z + back_d * 0.5 - 0.0025), steel, 0.004)
	# 통 안쪽: 조금 어두운 바닥 + 배수구
	box(r, Vector3(bw, 0.004, bd), Vector3(0, floor_y - 0.002, bz), m("steel_dark"), 0.001)
	cyl(r, 0.032, 0.004, Vector3(0, floor_y + 0.001, bz), m("steel"), Vector3.ZERO, 24)
	cyl(r, 0.022, 0.005, Vector3(0, floor_y + 0.0015, bz), m("rubber"), Vector3.ZERO, 20)
	box(r, Vector3(s.x, 0.15, 0.02), Vector3(0, h.y + 0.075, -h.z + 0.01), steel, 0.004)
	# 수도꼭지
	cyl(r, 0.022, 0.03, Vector3(0, h.y + 0.015, -h.z + 0.06), steel, Vector3.ZERO, 24)
	cyl(r, 0.012, 0.3, Vector3(0, h.y + 0.17, -h.z + 0.06), steel, Vector3.ZERO, 20)
	cyl(r, 0.011, 0.2, Vector3(0, h.y + 0.31, -h.z + 0.16), steel, Vector3(90, 0, 0), 20)
	cyl(r, 0.013, 0.05, Vector3(0, h.y + 0.29, -h.z + 0.255), steel, Vector3.ZERO, 20)
	box(r, Vector3(0.012, 0.012, 0.1), Vector3(0.03, h.y + 0.2, -h.z + 0.08), steel, 0.004, Vector3(0, 30, 0))
	# 문 2짝
	for sx: float in [-1.0, 1.0]:
		var x := sx * (s.x * 0.25)
		box(r, Vector3(s.x * 0.5 - 0.02, s.y - 0.2, 0.015), Vector3(x, -0.02, h.z + 0.007), steel, 0.003)
		box(r, Vector3(0.1, 0.012, 0.02), Vector3(x - sx * 0.08, h.y - 0.16, h.z + 0.025), m("steel_dark"), 0.004)


static func _door(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var trim := m("wood_light")
	# 문틀
	box(r, Vector3(0.07, s.y + 0.06, 0.03), Vector3(-h.x - 0.035, 0.03, h.z), trim, 0.004)
	box(r, Vector3(0.07, s.y + 0.06, 0.03), Vector3(h.x + 0.035, 0.03, h.z), trim, 0.004)
	box(r, Vector3(s.x + 0.14, 0.07, 0.03), Vector3(0, h.y + 0.035, h.z), trim, 0.004)
	# 문짝
	box(r, Vector3(s.x - 0.01, s.y - 0.01, s.z * 0.8), Vector3(0, 0, -s.z * 0.1), m("wood"), 0.004)
	box(r, Vector3(s.x - 0.28, 0.7, 0.012), Vector3(0, -0.4, h.z - 0.005), m("wood"), 0.006)
	# 둥근 창 (주방문)
	var win_y := 0.5
	turned(r, PackedVector2Array([Vector2(0.13, -0.012), Vector2(0.17, -0.012), Vector2(0.17, 0.012), Vector2(0.13, 0.012), Vector2(0.13, -0.012)]),
		Vector3(0, win_y, h.z - 0.004), m("steel"), Vector3(90, 0, 0), 48)
	cyl(r, 0.135, 0.008, Vector3(0, win_y, h.z - 0.01), m("glass_dawn"), Vector3(90, 0, 0), 48)
	# 미는 판, 발판
	box(r, Vector3(0.1, 0.32, 0.005), Vector3(h.x - 0.12, 0.0, h.z), m("steel"), 0.002)
	box(r, Vector3(s.x - 0.08, 0.22, 0.005), Vector3(0, -h.y + 0.13, h.z), m("steel"), 0.002)


static func _wall_shelf(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, s, Vector3.ZERO, m("wood_light"), 0.004)
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(0.025, 0.18, 0.025), Vector3(sx * (h.x - 0.15), -0.1, -h.z + 0.0125), m("black_coat"), 0.003)
		box(r, Vector3(0.025, 0.025, s.z - 0.04), Vector3(sx * (h.x - 0.15), -h.y - 0.0125, -0.02), m("black_coat"), 0.003)
		box(r, Vector3(0.025, 0.2, 0.025), Vector3(sx * (h.x - 0.15), -0.09, -0.01), m("black_coat"), 0.003, Vector3(-45, 0, 0))
	# 유리병 (내용물 색이 비침)
	var jar_colors := ["#efe9da", "#d9b77a", "#5b3a26", "#f4f1ea"]
	for i in jar_colors.size():
		var x := -h.x + 0.18 + i * 0.16
		var jh := 0.17 if i % 2 == 0 else 0.13
		cyl(r, 0.05, jh * 0.7, Vector3(x, h.y + jh * 0.35, 0.02), m("powder", jar_colors[i]), Vector3.ZERO, 24)
		cyl(r, 0.056, jh, Vector3(x, h.y + jh * 0.5, 0.02), m("glass_clear"), Vector3.ZERO, 32)
		cyl(r, 0.058, 0.025, Vector3(x, h.y + jh + 0.012, 0.02), m("wood_light"), Vector3.ZERO, 32)
	# 상자들
	box(r, Vector3(0.22, 0.14, 0.18), Vector3(h.x - 0.45, h.y + 0.07, 0.0), m("kraft"), 0.004)
	box(r, Vector3(0.18, 0.1, 0.16), Vector3(h.x - 0.2, h.y + 0.05, 0.01), m("kraft", "#b58c5c"), 0.004)
	label(r, "SALT", Vector3(h.x - 0.45, h.y + 0.08, 0.091), 36, Color("#3a2a1a"))


static func _clock(r: Node3D, s: Vector3) -> void:
	var rad := minf(s.x, s.y) * 0.5
	turned(r, PackedVector2Array([Vector2(0, -0.02), Vector2(rad, -0.02), Vector2(rad, 0.02), Vector2(rad - 0.015, 0.02), Vector2(rad - 0.015, 0.012), Vector2(0, 0.012)]),
		Vector3.ZERO, m("black_coat"), Vector3(90, 0, 0), 48)
	cyl(r, rad - 0.015, 0.004, Vector3(0, 0, 0.012), m("plastic_white"), Vector3(90, 0, 0), 48)
	for i in 12:
		var a := TAU * i / 12.0
		var tick_len := 0.025 if i % 3 == 0 else 0.012
		box(r, Vector3(0.006, tick_len, 0.002), Vector3(sin(a) * (rad - 0.04), cos(a) * (rad - 0.04), 0.016), m("plastic_dark"), 0.0, Vector3(0, 0, -rad_to_deg(a)))
	# 바늘: clock_logic.gd 가 가게 시각에 맞춰 돌린다 (rotation.z, 시계 방향은 -)
	var hour := Node3D.new()
	hour.name = "HourHand"
	hour.position = Vector3(0, 0, 0.019)
	hour.rotation.z = -TAU * 5.0 / 12.0
	r.add_child(hour)
	box(hour, Vector3(0.008, 0.07, 0.003), Vector3(0, 0.03, 0), m("plastic_dark"), 0.0)
	var minute := Node3D.new()
	minute.name = "MinuteHand"
	minute.position = Vector3(0, 0, 0.021)
	r.add_child(minute)
	box(minute, Vector3(0.005, 0.1, 0.003), Vector3(0, 0.045, 0), m("plastic_dark"), 0.0)
	cyl(r, 0.008, 0.008, Vector3(0, 0, 0.022), m("button_red"), Vector3(90, 0, 0), 16)


static func _trash_bin(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var rad := minf(s.x, s.z) * 0.5
	turned(r, PackedVector2Array([Vector2(0, -h.y), Vector2(rad * 0.85, -h.y), Vector2(rad, h.y - 0.06), Vector2(0, h.y - 0.06)]),
		Vector3.ZERO, m("steel"), Vector3.ZERO, 40)
	turned(r, PackedVector2Array([Vector2(0, -0.03), Vector2(rad + 0.008, -0.03), Vector2(rad + 0.008, 0.0), Vector2(rad * 0.7, 0.03), Vector2(0, 0.035)]),
		Vector3(0, h.y - 0.03, 0), m("steel"), Vector3.ZERO, 40)
	box(r, Vector3(0.08, 0.015, 0.06), Vector3(0, -h.y + 0.03, rad + 0.01), m("black_coat"), 0.003)


static func _sack_stack(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var sh := s.y * 0.5
	for i in 2:
		var y := -h.y + sh * 0.5 + i * sh
		box(r, Vector3(s.x - 0.02, sh - 0.005, s.z - 0.04), Vector3(0.01 * i, y, 0), m("paper"), 0.03, Vector3(0, -4.0 + i * 9.0, 0))
		label(r, "강력분 20kg", Vector3(0.01 * i, y, h.z - 0.019), 64, Color("#6b2a1a"), Vector3(0, -4.0 + i * 9.0, 0))


## 레시피에서 반죽 말고 따로 쓰는 재료: [{id, per(한 개 g), when(언제)}]. data recipes.*.<재료>_per_piece
const EXTRA_KEYS := [["cheese", "성형할 때"], ["sausage", "성형할 때"], ["mentaiko", "구운 뒤 붓으로"]]


static func recipe_extras(recipe: Dictionary) -> Array:
	var out: Array = []
	for e in EXTRA_KEYS:
		var key := str(e[0]) + "_per_piece"
		if recipe.has(key):
			out.append({"id": str(e[0]), "per": float(recipe.get(key, 0.0)), "when": str(e[1])})
	return out


## 250.0 → "250", 4.5 → "4.5"
static func num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return "%.1f" % v


## 벽에 붙인 레시피 종이. 내용은 data 의 recipes 에서 읽는다.
## 레시피 종이 내용 (벽에 붙인 종이와 크게 보기 화면이 같은 글을 쓴다)
static func recipe_lines(recipe_id: String) -> PackedStringArray:
	var recipe: Dictionary = GameData.current_recipe() if recipe_id == "" else GameData.recipe(recipe_id)
	var names := GameData.section("ingredients")
	var lines := PackedStringArray()
	var targets := GameData.recipe_targets(recipe)
	var tol := float(recipe.get("tolerance_percent", 5)) / 100.0
	for id in targets:
		var info: Dictionary = names.get(id, {})
		var adj := float((recipe.get("adjust", {}) as Dictionary).get(id, 1.0))
		var note := ""
		if adj < 1.0:
			note = " (예약 요청: %d%% 덜)" % roundi((1.0 - adj) * 100.0)
		elif adj > 1.0:
			note = " (예약 요청: %d%% 더)" % roundi((adj - 1.0) * 100.0)
		# 허용 오차를 g 으로 (재료마다 목표의 ±%, 1g 단위)
		var tg := maxf(roundf(float(targets[id]) * tol), 1.0)
		lines.append("%s   %s g (±%s g)%s" % [str(info.get("name", id)), num(float(targets[id])), num(tg), note])
	# 반죽 재료가 아닌 것: 성형할 때 올리는 치즈·소시지, 구운 뒤 바르는 명란버터 (계량 재료와 따로)
	for ex in recipe_extras(recipe):
		lines.append("")
		lines.append("%s (볼에 넣지 않아요)" % str(ex["when"]))
		lines.append("%s   한 개에 %s g · 모두 %s g" % [str((names.get(str(ex["id"]), {}) as Dictionary).get("name", ex["id"])), num(float(ex["per"])), num(float(ex["per"]) * GameData.pieces(recipe))])
	var steps: Array = recipe.get("steps", [])
	if not steps.is_empty():
		lines.append("")
		for step in steps:
			lines.append(str(step).replace("{pieces}", str(GameData.pieces(recipe))))
	return lines


static func recipe_title(recipe_id: String) -> String:
	var recipe: Dictionary = GameData.current_recipe() if recipe_id == "" else GameData.recipe(recipe_id)
	if str(recipe.get("res_label", "")) != "":
		return "예약 · %s · %d개" % [str(recipe.get("res_label", "")), GameData.pieces(recipe)]
	return "%s · %d개" % [str(recipe.get("name", "레시피")), GameData.pieces(recipe)]


static func recipe_note(recipe_id: String) -> String:
	var recipe: Dictionary = GameData.current_recipe() if recipe_id == "" else GameData.recipe(recipe_id)
	return "괄호 안 ±g 만큼은 틀려도 괜찮아요"


static func _recipe_sheet(r: Node3D, s: Vector3, recipe_id: String) -> void:
	# 벽 타일 띠(2.5cm 튀어나옴)에 걸쳐 붙인 나무 게시판 + 그 위에 핀으로 꽂은 종이
	var margin := 0.02
	box(r, s, Vector3.ZERO, m("wood_light"), 0.004)
	var ps := Vector3(s.x - margin * 2.0, s.y - margin * 2.0, 0.0015)
	var h := Vector3(ps.x * 0.5, ps.y * 0.5, s.z * 0.5 + 0.00075)
	var tilt := Vector3(0, 0, 1.2)
	# 글씨 배치는 종이 높이 0.5m 기준, 크기에 맞춰 비례로
	var k := minf(ps.y / 0.5, 0.96)  # 종이가 길어져도 글씨는 그대로 (아래로 자리만 넓어짐)
	# 종이는 아주 살짝 스스로 밝게 (새벽 어두운 조명에서도 글씨가 읽히도록)
	var paper := m("paper", "#f4efe2").duplicate() as StandardMaterial3D
	paper.emission_enabled = true
	paper.emission = Color("#f4efe2")
	paper.emission_energy_multiplier = 0.12
	box(r, ps, Vector3(0, 0, s.z * 0.5 + 0.00075), paper, 0.0005, tilt)
	# 위 두 귀퉁이 압정
	for sx: float in [-1.0, 1.0]:
		cyl(r, 0.007, 0.006, Vector3(sx * (h.x - 0.02), h.y - 0.02, h.z + 0.003), m("plastic", "#c0392b"), Vector3(90, 0, 0), 12)
	var z := h.z + 0.0012
	var title := label(r, "", Vector3(0, h.y - 0.04 * k, z), roundi(56 * k), Color("#1e1915"), tilt, true)
	title.name = "SheetTitle"
	var ing := label(r, "", Vector3(-h.x + 0.03, h.y - 0.08 * k, z), roundi(54 * k), Color("#1e1915"), tilt, true)
	ing.name = "SheetIngredients"
	ing.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ing.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	ing.line_spacing = 6.0
	var steps := label(r, "", Vector3(-h.x + 0.03, h.y - 0.3 * k, z), roundi(44 * k), Color("#2a241f"), tilt, true)
	steps.name = "SheetSteps"
	steps.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	steps.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	steps.width = (s.x - 0.09) / steps.pixel_size
	steps.line_spacing = 1.0
	steps.set_meta("ing_top", h.y - 0.08 * k)
	steps.set_meta("bottom", -h.y + 0.06 * k)  # 설명 글은 여기(아래 허용 오차 글씨 위)를 넘지 않게
	var note := label(r, recipe_note(recipe_id), Vector3(0, -h.y + 0.025 * k, z), roundi(32 * k), Color("#8a3a2a"), tilt, true)
	note.name = "SheetNote"
	# 글자가 깨져 보이지 않게: 같은 크기로 보이되 글자를 2배 해상도로 그린다
	for l: Label3D in [title, ing, steps, note]:
		l.font_size *= 2
		l.pixel_size *= 0.5
		l.line_spacing *= 2.0
		# 굵게: 글씨와 같은 색 테두리 (해상도를 낮춰도 획이 안 끊기게)
		l.outline_size = 3 if l == steps else 5
		l.outline_modulate = l.modulate
		l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	steps.width = (s.x - 0.09) / steps.pixel_size
	steps.set_meta("base_size", steps.font_size)
	fill_recipe_sheet(r, recipe_id)


## 벽 종이 글씨를 지금 개수에 맞게 다시 쓴다 (recipe_logic.gd 가 개수를 바꾸면 부름)
static func fill_recipe_sheet(r: Node, recipe_id: String) -> void:
	var lines := recipe_lines(recipe_id)
	var split := lines.find("")
	var ing_lines := lines.slice(0, split if split >= 0 else lines.size())
	var step_lines := lines.slice(split + 1) if split >= 0 else PackedStringArray()
	var title := r.find_child("SheetTitle", true, false) as Label3D
	var ing := r.find_child("SheetIngredients", true, false) as Label3D
	var steps := r.find_child("SheetSteps", true, false) as Label3D
	if title != null:
		title.text = recipe_title(recipe_id)
	if ing != null:
		ing.text = "\n".join(ing_lines)
	if steps != null:
		steps.text = "\n".join(step_lines)
	# 설명 글은 재료 목록 바로 아래부터 (재료 줄 수가 바뀌어도 겹치지 않게)
	if steps != null and ing != null and steps.has_meta("ing_top"):
		var line_h := float(ing.font_size + ing.line_spacing) * ing.pixel_size * 1.2
		steps.position.y = float(steps.get_meta("ing_top")) - line_h * float(ing_lines.size()) - 0.012
		# 레시피마다 줄 수가 달라서: 종이 아래로 넘치면 설명 글씨를 줄여 맞춘다
		if steps.has_meta("bottom") and steps.font != null:
			var room := steps.position.y - float(steps.get_meta("bottom"))
			var fs := int(steps.get_meta("base_size", steps.font_size))
			while fs > 24:
				var sz := steps.font.get_multiline_string_size(steps.text, HORIZONTAL_ALIGNMENT_LEFT, steps.width, fs)
				var nl := sz.y / maxf(steps.font.get_height(fs), 1.0)
				var hgt := (sz.y + steps.line_spacing * maxf(nl - 1.0, 0.0)) * steps.pixel_size
				if hgt <= room:
					break
				fs -= 2
			steps.font_size = fs


# ---------------------------------------------------------------- 홀 (6단계)

## 진열대 높이 중 아래 나무장 높이. 빵 자리(display_logic.gd)도 이 값을 쓴다.
const DISPLAY_BASE_H := 0.75


## 진열대: 나무장 위에 유리장. +Z 쪽이 손님, -Z 쪽(뒤)은 열려 있어 빵을 넣고 뺀다.
## 진열대 빵 자리: 줄마다 쟁반 위에 같은 간격으로 나란히 (앞줄=손님 쪽 먼저)
const DISPLAY_TRAY_TOP := 0.015

static func display_rows() -> Array[float]:
	var p := GameData.section("process")
	var n := int(p.get("display_rows", 3))
	var gap := float(p.get("display_row_gap", 0.18))
	var out: Array[float] = []
	for i in n:
		out.append(gap * (float(n - 1) * 0.5 - float(i)))
	return out


static func display_row_width(s: Vector3) -> float:
	var p := GameData.section("process")
	return minf(int(p.get("display_columns", 7)) * float(p.get("display_spacing", 0.17)) + 0.04, s.x - 0.08)


static func display_slots(s: Vector3) -> Array[Vector3]:
	var p := GameData.section("process")
	var cols := int(p.get("display_columns", 7))
	var spacing := float(p.get("display_spacing", 0.17))
	var floor_y := -s.y * 0.5 + DISPLAY_BASE_H + DISPLAY_TRAY_TOP
	var out: Array[Vector3] = []
	for z in display_rows():
		for c in cols:
			out.append(Vector3((float(c) - float(cols - 1) * 0.5) * spacing, floor_y, z))
	return out


static func _display_case(r: Node3D, s: Vector3, product: String) -> void:
	var h := s * 0.5
	var top := -h.y + DISPLAY_BASE_H
	box(r, Vector3(s.x, DISPLAY_BASE_H - 0.03, s.z), Vector3(0, -h.y + (DISPLAY_BASE_H - 0.03) * 0.5, 0), m("wood"), 0.01)
	box(r, Vector3(s.x - 0.02, 0.06, 0.01), Vector3(0, -h.y + 0.04, h.z + 0.004), m("black_coat"), 0.003)  # 발판
	box(r, Vector3(s.x + 0.02, 0.03, s.z + 0.02), Vector3(0, top - 0.015, 0), m("steel"), 0.004)
	# 줄마다 나무 쟁반 + 종이 (빵은 display_slots 자리에 나란히)
	var rows := display_rows()
	for row in rows.size():
		var z: float = rows[row]
		var tw := display_row_width(s)
		# 줄마다 묶어 둔다 (안 산 줄은 display_logic 이 숨김)
		var row_node := Node3D.new()
		row_node.name = "Row%d" % row
		r.add_child(row_node)
		box(row_node, Vector3(tw, 0.012, 0.15), Vector3(0, top + 0.006, z), m("wood"), 0.003)
		for sz: float in [-1.0, 1.0]:
			box(row_node, Vector3(tw, 0.018, 0.01), Vector3(0, top + 0.012, z + sz * 0.07), m("wood"), 0.003)
		box(row_node, Vector3(tw - 0.03, 0.002, 0.125), Vector3(0, top + 0.013, z), m("parchment"), 0.0005)
	var gh := h.y - top
	var glass := m("glass_clear")
	box(r, Vector3(s.x, gh, 0.008), Vector3(0, top + gh * 0.5, h.z - 0.004), glass, 0.002)
	box(r, Vector3(s.x, 0.008, s.z), Vector3(0, h.y - 0.004, 0), glass, 0.002)
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(0.008, gh, s.z), Vector3(sx * (h.x - 0.004), top + gh * 0.5, 0), glass, 0.002)
		box(r, Vector3(0.02, gh, 0.02), Vector3(sx * (h.x - 0.01), top + gh * 0.5, h.z - 0.01), m("steel"), 0.003)
	# 안쪽 불빛 (빵이 잘 보이게)
	var light := OmniLight3D.new()
	light.light_color = Color("#ffe6c2")
	light.light_energy = 0.6
	light.add_to_group("hall_lights")
	light.set_meta("base_energy", light.light_energy)
	light.omni_range = 1.1
	light.position = Vector3(0, h.y - 0.04, 0)
	r.add_child(light)
	# 가격표 (손님 쪽)
	var price := 0
	var prices: Dictionary = GameData.section("economy").get("default_prices", {})
	price = int(prices.get(product, 0))
	var pname := str((GameData.section("recipes").get(product, {}) as Dictionary).get("name", "빵"))
	box(r, Vector3(0.26, 0.07, 0.004), Vector3(0.0, -h.y + DISPLAY_BASE_H - 0.12, h.z + 0.003), m("paper", "#f6f1e4"), 0.001)
	var tag := label(r, "%s  %s원" % [pname, money_text(price)], Vector3(0.0, -h.y + DISPLAY_BASE_H - 0.12, h.z + 0.006), 34, Color("#3a2a20"))
	tag.pixel_size = 0.0004
	# 정산 화면에서 값을 바꾸면 shop.gd 가 고쳐 씀
	tag.add_to_group("price_tag")
	# 파는 종류가 여럿이면 shop.refresh_price_tags 가 종류마다 한 줄에 둘씩 적는다 ("*")
	tag.set_meta("product", "*")
	tag.set_meta("format", pname + "  %s원")


## 계산대: 나무장 + 위에 계산기(화면 "Screen" 에 금액 표시)와 종이봉투
static func _counter(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, s.y - 0.04, s.z), Vector3(0, -0.02, 0), m("wood"), 0.01)
	box(r, Vector3(s.x + 0.06, 0.04, s.z + 0.06), Vector3(0, h.y - 0.02, 0), m("wood_light"), 0.006)
	# 계산기
	var reg := Node3D.new()
	reg.position = Vector3(0.25, h.y, -0.05)
	r.add_child(reg)
	box(reg, Vector3(0.34, 0.08, 0.3), Vector3(0, 0.04, 0), m("plastic_dark"), 0.01)
	box(reg, Vector3(0.3, 0.012, 0.12), Vector3(0, 0.086, -0.06), m("plastic"), 0.003)  # 키패드
	box(reg, Vector3(0.06, 0.16, 0.04), Vector3(0, 0.16, 0.08), m("plastic_dark"), 0.006)
	var screen_pivot := Node3D.new()
	screen_pivot.position = Vector3(0, 0.25, 0.08)
	screen_pivot.rotation_degrees = Vector3(-20, 180, 0)
	reg.add_child(screen_pivot)
	box(screen_pivot, Vector3(0.24, 0.15, 0.02), Vector3.ZERO, m("plastic_dark"), 0.006)
	box(screen_pivot, Vector3(0.21, 0.12, 0.004), Vector3(0, 0, 0.011), m("screen"), 0.001)
	var screen := label(screen_pivot, "0", Vector3(0, 0, 0.014), 52, Color("#7dffb0"), Vector3.ZERO, true)
	screen.name = "Screen"
	screen.pixel_size = 0.0006
	# 종이봉투 더미
	for i in 4:
		var layer := Node3D.new()
		layer.name = "BagStack%d" % i
		r.add_child(layer)
		box(layer, Vector3(0.22, 0.004, 0.3), Vector3(-0.38, h.y + 0.002 + i * 0.0045, -0.05), m("kraft"), 0.001, Vector3(0, i * 4.0, 0))
	# 접시 더미 (매장 손님용)
	for i in 5:
		cyl(r, 0.1, 0.008, Vector3(-0.08, h.y + 0.004 + i * 0.009, -0.05), m("plastic_white"), Vector3.ZERO, 32)
		cyl(r, 0.07, 0.009, Vector3(-0.08, h.y + 0.0045 + i * 0.009, -0.05), m("plastic_white", "#f4f3ef"), Vector3.ZERO, 32)


## 영업 팻말 (A자 입간판). 글씨 노드 "SignFront"·"SignBack" 을 sign_logic.gd 가 바꾼다.
static func _open_sign(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var chalk := m("paper", "#ece8dc")
	var chalk_mat := chalk.duplicate() as StandardMaterial3D
	chalk_mat.roughness = 1.0
	var price := int((GameData.section("economy").get("default_prices", {}) as Dictionary).get("plain_salt_bread", 3000))
	for side: float in [1.0, -1.0]:
		# A자: 아래는 벌어지고 위에서 만난다
		var spread := h.z - 0.02
		var board := Node3D.new()
		board.position = Vector3(0, -h.y, side * spread)
		board.rotation_degrees = Vector3(-rad_to_deg(atan2(spread, s.y)) * side, 0, 0)
		r.add_child(board)
		var z := 0.0
		var face := Vector3(0, 0 if side > 0 else 180, 0)
		# 다리 두 개 + 위·아래 가로대 (나무 틀)
		for sx: float in [-1.0, 1.0]:
			box(board, Vector3(0.045, s.y, 0.03), Vector3(sx * (h.x - 0.0225), s.y * 0.5, z), m("wood"), 0.008)
			cyl(board, 0.014, 0.02, Vector3(sx * (h.x - 0.0225), 0.01, z), m("rubber"), Vector3.ZERO, 10)  # 고무 발
		box(board, Vector3(s.x, 0.05, 0.03), Vector3(0, s.y - 0.025, z), m("wood"), 0.008)
		box(board, Vector3(s.x - 0.09, 0.04, 0.025), Vector3(0, s.y * 0.2, z), m("wood"), 0.006)
		# 위 간판 (밝은 나무에 가게 이름)
		box(board, Vector3(s.x - 0.09, 0.09, 0.02), Vector3(0, s.y - 0.1, z + 0.004 * side), m("wood_light"), 0.006)
		var shop_name := label(board, "소금빵 가게", Vector3(0, s.y - 0.1, z + 0.0155 * side), 44, Color("#4a3020"), face, false)
		shop_name.pixel_size = 0.0007
		# 칠판
		var bh := s.y * 0.5
		var by := s.y * 0.2 + 0.02 + bh * 0.5
		box(board, Vector3(s.x - 0.09, bh, 0.012), Vector3(0, by, z), m("black_coat", "#20262a"), 0.002)
		var zf := z + 0.0075 * side
		# 지금 상태 (영업 중 / 준비 중)
		var text := label(board, "준비 중", Vector3(0, by + bh * 0.3, zf + 0.0005 * side), 90, Color("#f2efe6"), face, true)
		text.name = "SignFront" if side > 0 else "SignBack"
		text.pixel_size = 0.0009
		# 분필 밑줄
		box(board, Vector3(s.x * 0.5, 0.004, 0.001), Vector3(0, by + bh * 0.3 - 0.05, zf), chalk_mat, 0.0005)
		# 분필로 그린 소금빵 (둥근 반달) + 소금 점
		var bread := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.1
		sm.radial_segments = 16
		sm.rings = 8
		bread.mesh = sm
		bread.material_override = m("paper", "#e7c48a")
		bread.scale = Vector3(1.4, 0.7, 0.06)
		bread.position = Vector3(0, by - bh * 0.02, zf)
		board.add_child(bread)
		for i in 3:
			box(board, Vector3(0.01, 0.004, 0.001), Vector3(-0.03 + i * 0.03, by - bh * 0.02 + 0.006 + (i % 2) * 0.008, zf + 0.004 * side), chalk_mat, 0.0005, Vector3(0, 0, 25 * i))
		var menu := label(board, "소금빵 %s원\n아메리카노" % money_text(price), Vector3(0, by - bh * 0.22, zf + 0.0005 * side), 38, Color("#f6e7b0"), face, true)
		menu.pixel_size = 0.0007
		menu.add_to_group("price_tag")
		menu.set_meta("product", "plain_salt_bread")
		menu.set_meta("format", "소금빵 %s원\n아메리카노")
		var sub := label(board, "", Vector3(0, by - bh * 0.41, zf + 0.0005 * side), 30, Color("#a8d8c8"), face, true)
		sub.name = "SignSubFront" if side > 0 else "SignSubBack"
		sub.pixel_size = 0.0007
	# 위 경첩 + 두 판을 잇는 고리줄
	cyl(r, 0.012, s.x - 0.1, Vector3(0, h.y - 0.02, 0), m("steel_dark"), Vector3(0, 0, 90), 10)
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(0.006, 0.006, s.z * 0.55), Vector3(sx * (h.x - 0.05), -h.y + s.y * 0.35, 0), m("steel_dark"), 0.002)


static func _hall_table(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	cyl(r, h.x, 0.035, Vector3(0, h.y - 0.0175, 0), m("wood_light"), Vector3.ZERO, 40)
	cyl(r, 0.035, s.y - 0.06, Vector3(0, 0, 0), m("black_coat"), Vector3.ZERO, 16)
	cyl(r, 0.22, 0.025, Vector3(0, -h.y + 0.0125, 0), m("black_coat"), Vector3.ZERO, 32)
	# 의자 (벽 쪽, 보이기만 함)
	for _k in 1:
		var chair := Node3D.new()
		chair.position = Vector3(0.5, -h.y, 0)
		chair.rotation_degrees = Vector3(0, -90, 0)
		r.add_child(chair)
		box(chair, Vector3(0.38, 0.03, 0.38), Vector3(0, 0.45, 0), m("wood"), 0.006)
		box(chair, Vector3(0.38, 0.4, 0.03), Vector3(0, 0.66, -0.18), m("wood"), 0.006)
		for lx: float in [-1.0, 1.0]:
			for lz: float in [-1.0, 1.0]:
				box(chair, Vector3(0.025, 0.45, 0.025), Vector3(lx * 0.16, 0.225, lz * 0.16), m("black_coat"), 0.004)


## 12000 → "12,000"
static func money_text(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if v < 0 else "") + out


# ---------------------------------------------------------------- 물건 (움직이는 것)

static func build_item(spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	var model := str(spec.get("model", ""))
	var size := GameData.vec3(spec.get("size"), Vector3(0.1, 0.1, 0.1))
	var color: Variant = spec.get("color")
	match model:
		"bowl": _bowl(root, spec)
		"sack": _sack(root, size, str(spec.get("label", "")))
		"tub": _tub(root, spec)
		"packet": _packet(root, size, spec)
		"pitcher": _pitcher(root, spec)
		"butter": _butter(root, size)
		"rolling_pin": _rolling_pin(root, spec)
		"scraper": _scraper(root, size)
		"sheet_pan": _sheet_pan(root, size)
		"cup": _cup(root, spec)
		"takeout_bag": _takeout_bag(root, size)
		"bread_plate": _bread_plate(root, spec)
		"cheese": _cheese(root, size)
		"sausage": _sausage_pack(root, size)
		"mentaiko_pot": _mentaiko_pot(root, size)
		"reserve_box": _reserve_box(root, size)
		"scrubber": _scrubber(root, size)
		"cloth": _cloth(root, size)
		"mop": _mop(root, size)
		_:
			box(root, size, Vector3.ZERO, mi_(str(spec.get("material", "plastic_white")), color), 0.004)
	return root


static func _bowl(r: Node3D, spec: Dictionary) -> void:
	var rt := float(spec.get("radius_top", 0.15))
	var rb := float(spec.get("radius_bottom", 0.09))
	var ht := float(spec.get("height", 0.11))
	var hh := ht * 0.5
	var wall := 0.003
	var profile := PackedVector2Array([Vector2(0, -hh)])
	var steps := 8
	for i in steps + 1:
		var u := float(i) / steps
		profile.append(Vector2(rb + (rt - rb) * sqrt(u), -hh + (ht - 0.004) * u))
	# 말린 테두리: 바깥 아래 → 바깥 위 → 안쪽으로
	profile.append(Vector2(rt + 0.006, hh - 0.004))
	profile.append(Vector2(rt + 0.006, hh))
	for i in range(steps, -1, -1):
		var u := float(i) / steps
		profile.append(Vector2(rb + (rt - rb) * sqrt(u) - wall, -hh + wall + (ht - wall) * u))
	profile.append(Vector2(0, -hh + wall))
	turned(r, profile, Vector3.ZERO, mi_("steel"), Vector3.ZERO, 48)


static func _sack(r: Node3D, s: Vector3, text: String) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, s.y - 0.03, s.z), Vector3(0, -0.015, 0), mi_("paper"), 0.012)
	box(r, Vector3(s.x - 0.01, 0.03, s.z * 0.45), Vector3(0, h.y - 0.015, 0), mi_("paper"), 0.006)
	box(r, Vector3(s.x - 0.03, 0.012, s.z * 0.5), Vector3(0, h.y - 0.034, 0), mi_("kraft", "#c94f3a"), 0.003)
	label(r, text, Vector3(0, 0.0, h.z + 0.001), 72, Color("#7a2c1c"))
	label(r, "BREAD FLOUR", Vector3(0, -0.05, h.z + 0.001), 36, Color("#3a3a3a"))


static func _tub(r: Node3D, spec: Dictionary) -> void:
	var rad := float(spec.get("radius_top", 0.05))
	var ht := float(spec.get("height", 0.12))
	var hh := ht * 0.5
	turned(r, PackedVector2Array([Vector2(0, -hh), Vector2(rad - 0.004, -hh), Vector2(rad - 0.002, hh - 0.025), Vector2(0, hh - 0.025)]),
		Vector3.ZERO, mi_("plastic_clear_white"), Vector3.ZERO, 32)
	turned(r, PackedVector2Array([Vector2(0, -hh + 0.003), Vector2(rad - 0.008, -hh + 0.003), Vector2(rad - 0.006, hh - 0.04), Vector2(0, hh - 0.04)]),
		Vector3.ZERO, mi_("powder", spec.get("content_color", "#f4f4f2")), Vector3.ZERO, 32)
	turned(r, PackedVector2Array([Vector2(0, -0.013), Vector2(rad + 0.002, -0.013), Vector2(rad + 0.002, 0.01), Vector2(rad - 0.003, 0.013), Vector2(0, 0.013)]),
		Vector3(0, hh - 0.013, 0), mi_("plastic", spec.get("lid_color", "#3a6ea5")), Vector3.ZERO, 32)
	label(r, str(spec.get("label", "")), Vector3(0, -0.005, rad + 0.001), 56, Color("#222222"))


static func _packet(r: Node3D, s: Vector3, spec: Dictionary) -> void:
	box(r, s, Vector3.ZERO, mi_("foil", spec.get("color")), 0.006)
	box(r, Vector3(s.x, s.y * 0.6, 0.012), Vector3(0, 0, -s.z * 0.5 + 0.006), mi_("foil", spec.get("color")), 0.002)
	label(r, str(spec.get("label", "")), Vector3(0, s.y * 0.5 + 0.001, 0.01), 56, Color("#3a2a10"), Vector3(-90, 0, 0))


static func _pitcher(r: Node3D, spec: Dictionary) -> void:
	var rt := float(spec.get("radius_top", 0.07))
	var rb := float(spec.get("radius_bottom", 0.08))
	var ht := float(spec.get("height", 0.2))
	var hh := ht * 0.5
	# 속이 빈 주전자 (안쪽 벽이 바닥 가까이까지 내려감) → 물 높이가 위에서 보인다
	turned(r, PackedVector2Array([Vector2(0, -hh), Vector2(rb - 0.004, -hh), Vector2(rb, -hh + 0.006), Vector2(rt, hh - 0.004),
		Vector2(rt + 0.004, hh), Vector2(rt - 0.003, hh), Vector2(rb - 0.008, -hh + 0.012), Vector2(0, -hh + 0.008)]),
		Vector3.ZERO, mi_("steel"), Vector3.ZERO, 40)
	# 물: 높이 1 짜리 원기둥을 pickable_item.gd 가 남은 양만큼 늘이고 줄인다
	var water := cyl(r, (rt + rb) * 0.5 - 0.009, 1.0, Vector3(0, -hh + 0.008, 0), mi_("water"), Vector3.ZERO, 32)
	water.name = "Water"
	water.set_meta("floor_y", -hh + 0.008)
	water.set_meta("max_h", ht - 0.03)
	# 손잡이 (C자)
	var hx := -rb - 0.025
	box(r, Vector3(0.012, ht * 0.55, 0.018), Vector3(hx, 0.0, 0), mi_("steel"), 0.004)
	box(r, Vector3(0.03, 0.012, 0.018), Vector3(hx + 0.015, ht * 0.27, 0), mi_("steel"), 0.004)
	box(r, Vector3(0.03, 0.012, 0.018), Vector3(hx + 0.015, -ht * 0.27, 0), mi_("steel"), 0.004)
	# 주둥이
	box(r, Vector3(0.03, 0.012, 0.03), Vector3(rt + 0.008, hh - 0.006, 0), mi_("steel"), 0.003, Vector3(0, 45, -20))


static func _butter(r: Node3D, s: Vector3) -> void:
	box(r, s, Vector3.ZERO, mi_("butter"), 0.004)
	box(r, Vector3(s.x * 0.55, s.y + 0.002, s.z + 0.002), Vector3(s.x * 0.225 + 0.001, 0, 0), mi_("foil", "#e9e4d6"), 0.004)
	label(r, "버터", Vector3(s.x * 0.225, s.y * 0.5 + 0.0025, 0), 40, Color("#2b4a8a"), Vector3(-90, 0, 0))


static func _rolling_pin(r: Node3D, spec: Dictionary) -> void:
	var rad := float(spec.get("radius_top", 0.025))
	var ht := float(spec.get("height", 0.45))
	var hh := ht * 0.5
	var body := hh - 0.07
	turned(r, PackedVector2Array([
		Vector2(0, -hh), Vector2(rad * 0.55, -hh), Vector2(rad * 0.65, -hh + 0.01), Vector2(rad * 0.6, -body - 0.01),
		Vector2(rad * 0.9, -body), Vector2(rad, -body + 0.01), Vector2(rad, body - 0.01), Vector2(rad * 0.9, body),
		Vector2(rad * 0.6, body + 0.01), Vector2(rad * 0.65, hh - 0.01), Vector2(rad * 0.55, hh), Vector2(0, hh)]),
		Vector3.ZERO, mi_("wood_light"), Vector3.ZERO, 32)


static func _scraper(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, 0.0025, s.z * 0.8), Vector3(0, -h.y + 0.00125, h.z - s.z * 0.4), mi_("steel"), 0.0008)
	cyl(r, h.y, s.x, Vector3(0, 0, -h.z + h.y), mi_("plastic", "#2f2f33"), Vector3(0, 0, 90), 20)


static func _sheet_pan(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var mat := mi_("pan_dark")
	box(r, Vector3(s.x, 0.003, s.z), Vector3(0, -h.y + 0.0015, 0), mat, 0.001)
	for sz: float in [-1.0, 1.0]:
		box(r, Vector3(s.x, s.y, 0.004), Vector3(0, 0, sz * (h.z - 0.002)), mat, 0.0015)
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(0.004, s.y, s.z), Vector3(sx * (h.x - 0.002), 0, 0), mat, 0.0015)


# ---------------------------------------------------------------- 산 기구 (커피머신·냉동실·모니터)

## 카운터 뒤 음료 바: 수납장 위에 에스프레소 머신(왼쪽), 종이컵 더미(오른쪽).
## 글씨 노드 "BrewText" 를 coffee_logic.gd 가 바꾼다.
static func _coffee_bar(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, s.y - 0.04, s.z), Vector3(0, -0.02, 0), m("wood"), 0.01)
	box(r, Vector3(s.x + 0.04, 0.04, s.z + 0.04), Vector3(0, h.y - 0.02, 0), m("steel"), 0.006)
	for side: float in [-1.0, 1.0]:
		box(r, Vector3(s.x * 0.5 - 0.03, s.y - 0.16, 0.012), Vector3(side * s.x * 0.25, -0.04, h.z + 0.004), m("wood_light"), 0.005)
		box(r, Vector3(0.012, 0.12, 0.02), Vector3(side * 0.05, 0.12, h.z + 0.02), m("steel"), 0.004)
	# 머신
	var mc := Node3D.new()
	mc.name = "Machine"
	mc.position = Vector3(-0.14, h.y, -0.02)
	r.add_child(mc)
	box(mc, Vector3(0.36, 0.38, 0.32), Vector3(0, 0.19, -0.02), m("black_coat"), 0.02)
	box(mc, Vector3(0.37, 0.04, 0.33), Vector3(0, 0.4, -0.02), m("steel"), 0.008)  # 윗면 (컵 데우는 곳)
	box(mc, Vector3(0.3, 0.012, 0.16), Vector3(0, 0.012, 0.16), m("steel"), 0.003)  # 물받이
	for i in 6:
		box(mc, Vector3(0.28, 0.003, 0.006), Vector3(0, 0.02, 0.1 + i * 0.022), m("steel_dark"), 0.001)
	cyl(mc, 0.045, 0.05, Vector3(0, 0.27, 0.16), m("steel"), Vector3.ZERO, 24)  # 그룹헤드
	box(mc, Vector3(0.025, 0.02, 0.16), Vector3(0.0, 0.23, 0.2), m("plastic_dark"), 0.006)  # 포터필터 손잡이
	cyl(mc, 0.008, 0.03, Vector3(0, 0.215, 0.16), m("steel"), Vector3.ZERO, 12)  # 추출구
	box(mc, Vector3(0.2, 0.06, 0.006), Vector3(0, 0.34, 0.141), m("screen"), 0.002)
	var t := label(mc, "아메리카노", Vector3(0, 0.34, 0.146), 36, Color("#7dffb0"), Vector3.ZERO, true)
	t.name = "BrewText"
	t.pixel_size = 0.00042
	cyl(mc, 0.014, 0.01, Vector3(0.12, 0.34, 0.142), m("button_green"), Vector3(90, 0, 0), 16)
	cyl(mc, 0.006, 0.12, Vector3(-0.13, 0.27, 0.17), m("steel"), Vector3(30, 0, 0), 10)  # 스팀 노즐
	# 원두 통
	cyl(mc, 0.05, 0.12, Vector3(0.1, 0.48, -0.08), m("plastic_clear_white"), Vector3.ZERO, 20)
	cyl(mc, 0.046, 0.06, Vector3(0.1, 0.45, -0.08), m("wood", "#3b2416"), Vector3.ZERO, 20)
	# 종이컵 더미
	for i in 7:
		cyl(r, 0.04, 0.012, Vector3(0.24, h.y + 0.006 + i * 0.012, 0.05), m("paper", "#f4efe4"), Vector3.ZERO, 20)
	cyl(r, 0.04, 0.03, Vector3(0.24, h.y + 0.1, 0.05), m("kraft"), Vector3.ZERO, 20)
	var menu := label(r, "아메리카노  %s원" % money_text(int((GameData.section("coffee").get("menu", {}).get("americano", {}) as Dictionary).get("price", 0))), Vector3(0.24, h.y + 0.16, 0.05), 30, Color("#33302c"))
	menu.pixel_size = 0.0004
	menu.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y


## 뚜껑을 위로 여는 냉동고. 글씨 노드 "FreezerCount".
static func _freezer(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(s.x, s.y - 0.06, s.z), Vector3(0, -0.03, 0), m("enamel"), 0.02)
	# 안쪽 (뚜껑을 열면 보이는 어두운 냉동칸 + 성에)
	# 몸통 윗면 바로 위 (뚜껑을 닫으면 뚜껑 안에 가려짐): 테두리 안쪽 어두운 칸 + 바닥 성에
	box(r, Vector3(s.x - 0.07, 0.006, s.z - 0.07), Vector3(0, h.y - 0.056, 0), m("plastic_dark", "#1d2a33"), 0.002)
	box(r, Vector3(s.x - 0.16, 0.003, s.z - 0.16), Vector3(0, h.y - 0.052, 0), m("plastic_white", "#cfe9f7"), 0.002)
	# 뚜껑: 뒤쪽 경첩(FreezerLid 노드)을 축으로 열린다. 손잡이는 뚜껑 앞에
	var lid := Node3D.new()
	lid.name = "FreezerLid"
	lid.position = Vector3(0, h.y - 0.06, -h.z - 0.005)
	r.add_child(lid)
	box(lid, Vector3(s.x + 0.01, 0.06, s.z + 0.01), Vector3(0, 0.03, h.z + 0.005), m("plastic_white"), 0.015)
	box(lid, Vector3(s.x * 0.6, 0.03, 0.03), Vector3(0, -0.02, s.z + 0.017), m("plastic_dark"), 0.01)  # 손잡이
	box(r, Vector3(s.x - 0.02, 0.05, 0.01), Vector3(0, -h.y + 0.04, h.z), m("rubber"), 0.003)
	box(r, Vector3(0.24, 0.1, 0.004), Vector3(-0.2, 0.1, h.z + 0.002), m("screen"), 0.002)
	var lab := label(r, "냉동실", Vector3(-0.2, 0.12, h.z + 0.005), 40, Color("#bfe3ff"), Vector3.ZERO, true)
	lab.pixel_size = 0.0009
	var cnt := label(r, "비어 있음", Vector3(-0.2, 0.08, h.z + 0.005), 30, Color("#bfe3ff"), Vector3.ZERO, true)
	cnt.name = "FreezerCount"
	cnt.pixel_size = 0.0008
	cyl(r, 0.012, 0.006, Vector3(0.25, 0.1, h.z + 0.003), m("led_orange", "#3cff7a"), Vector3(90, 0, 0), 12)


## 주방 타이머: 작은 흰 몸통 + 빨간 테두리 + 숫자 창. 글씨 노드 "TimerText".
static func _kitchen_timer(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, s, Vector3.ZERO, m("plastic_white"), 0.012)
	box(r, Vector3(s.x + 0.004, 0.012, s.z + 0.004), Vector3(0, -h.y + 0.006, 0), m("plastic_dark", "#c8312a"), 0.004)
	box(r, Vector3(s.x - 0.02, s.y * 0.45, 0.004), Vector3(0, 0.008, h.z + 0.001), m("screen"), 0.002)
	var t := label(r, "0:00", Vector3(0, 0.008, h.z + 0.004), 48, Color("#ff9a5a"), Vector3.ZERO, true)
	t.name = "TimerText"
	t.pixel_size = 0.0008
	for sx: float in [-1.0, 1.0]:
		cyl(r, 0.009, 0.008, Vector3(sx * s.x * 0.25, h.y + 0.004, 0), m("plastic_dark", "#c8312a"), Vector3.ZERO, 12)


## 계산대 위 모니터. 글씨 노드 "MonitorText".
static func _monitor(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	box(r, Vector3(0.14, 0.012, 0.1), Vector3(0, -h.y + 0.006, 0), m("plastic_dark"), 0.004)
	box(r, Vector3(0.03, 0.08, 0.02), Vector3(0, -h.y + 0.05, -0.02), m("plastic_dark"), 0.006)
	box(r, Vector3(s.x, s.y - 0.07, 0.025), Vector3(0, 0.035, 0), m("plastic_dark"), 0.006)
	box(r, Vector3(s.x - 0.02, s.y - 0.09, 0.004), Vector3(0, 0.035, 0.013), m("screen"), 0.001)
	var t := label(r, "모니터", Vector3(0, 0.035, 0.016), 30, Color("#9fd4ff"), Vector3.ZERO, true)
	t.name = "MonitorText"
	t.pixel_size = 0.0008
	# 키보드
	box(r, Vector3(0.26, 0.012, 0.09), Vector3(0, -h.y + 0.006, 0.09), m("plastic_dark"), 0.004)


# ---------------------------------------------------------------- 건네는 물건

## 종이컵. spec.filled 면 커피가 담기고 뚜껑이 덮임. 커피 노드 "Coffee", 뚜껑 "Lid".
static func _cup(r: Node3D, spec: Dictionary) -> void:
	var rt := float(spec.get("radius_top", 0.042))
	var ht := float(spec.get("height", 0.11))
	turned(r, PackedVector2Array([Vector2(rt * 0.75, -ht * 0.5), Vector2(rt, ht * 0.5)]), Vector3.ZERO, mi_("paper", "#f4efe4"), Vector3.ZERO, 24)
	cyl(r, rt * 0.74, 0.003, Vector3(0, -ht * 0.5 + 0.0015, 0), mi_("paper", "#f4efe4"), Vector3.ZERO, 24)
	turned(r, PackedVector2Array([Vector2(rt * 0.88, -ht * 0.05), Vector2(rt * 0.97, ht * 0.3)]), Vector3.ZERO, mi_("kraft"), Vector3.ZERO, 24)  # 슬리브
	var coffee := cyl(r, rt * 0.93, 0.004, Vector3(0, ht * 0.4, 0), mi_("plastic_dark", "#2a160c"), Vector3.ZERO, 24)
	coffee.name = "Coffee"
	coffee.visible = bool(spec.get("filled", false))
	var lid := Node3D.new()
	lid.name = "Lid"
	lid.position = Vector3(0, ht * 0.5, 0)
	r.add_child(lid)
	cyl(lid, rt * 1.03, 0.012, Vector3(0, 0.004, 0), mi_("plastic_dark"), Vector3.ZERO, 24)
	cyl(lid, rt * 0.7, 0.008, Vector3(0, 0.013, 0), mi_("plastic_dark"), Vector3.ZERO, 24)
	lid.visible = bool(spec.get("filled", false))


## 빵을 종이로 싸서 담은 봉투 (윗부분을 접음, 가게 스티커)
static func _takeout_bag(r: Node3D, s: Vector3) -> void:
	box(r, Vector3(s.x, s.y * 0.82, s.z), Vector3(0, -s.y * 0.09, 0), mi_("kraft"), 0.004)
	box(r, Vector3(s.x * 0.98, s.y * 0.12, s.z * 0.35), Vector3(0, s.y * 0.38, 0), mi_("kraft", "#b8915f"), 0.003)
	box(r, Vector3(s.x * 0.98, s.y * 0.06, s.z * 0.3), Vector3(0, s.y * 0.47, 0), mi_("parchment"), 0.002)  # 위로 보이는 포장지
	var sticker := cyl(r, 0.028, 0.002, Vector3(0, 0.02, s.z * 0.5 + 0.001), mi_("plastic_white", "#d9822b"), Vector3(90, 0, 0), 20)
	sticker.name = "Sticker"
	var t := label(r, "소금빵", Vector3(0, 0.02, s.z * 0.5 + 0.003), 26, Color("#ffffff"))
	t.pixel_size = 0.0004


## 매장 손님에게 주는 접시 (빵 모형은 counter_logic.gd 가 올림)
static func _bread_plate(r: Node3D, spec: Dictionary) -> void:
	var rt := float(spec.get("radius_top", 0.11))
	cyl(r, rt, 0.008, Vector3(0, -0.004, 0), mi_("plastic_white"), Vector3.ZERO, 32)
	cyl(r, rt * 0.7, 0.009, Vector3(0, -0.0035, 0), mi_("plastic_white", "#f4f3ef"), Vector3.ZERO, 32)
	box(r, Vector3(rt * 1.1, 0.0015, rt * 0.8), Vector3(0, 0.002, 0), mi_("parchment"), 0.0005, Vector3(0, 12, 0))


## 홀 벽 포스터 광고
static func build_poster(r: Node3D) -> void:
	box(r, Vector3(0.5, 0.7, 0.01), Vector3.ZERO, m("paper", "#fff6e2"), 0.002)
	box(r, Vector3(0.46, 0.2, 0.003), Vector3(0, 0.2, 0.006), m("plastic", "#d9822b"), 0.001)
	var t := label(r, "갓 구운\n소금빵", Vector3(0, 0.2, 0.009), 60, Color("#ffffff"))
	t.pixel_size = 0.0016
	var b := label(r, "매일 아침 8시 오픈\n겉바속촉 버터 향 가득", Vector3(0, -0.1, 0.009), 34, Color("#5a4330"))
	b.pixel_size = 0.00105
	for x: float in [-0.22, 0.22]:
		cyl(r, 0.01, 0.008, Vector3(x, 0.32, 0.008), m("plastic", "#c0392b"), Vector3(90, 0, 0), 12)


## 분할기: 스테인리스 받침장 + 위 작업판, 뒤 기둥에 달린 둥근 누름판("Head", divider_logic.gd 가 내림), 앞 조작판
static func _divider(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var steel := m("steel")
	box(r, Vector3(s.x, s.y - 0.04, s.z), Vector3(0, -0.02, 0), steel, 0.01)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			box(r, Vector3(0.05, 0.04, 0.05), Vector3(sx * (h.x - 0.05), -h.y + 0.02, sz * (h.z - 0.05)), m("rubber"), 0.008)
	# 문 + 손잡이
	box(r, Vector3(s.x - 0.06, s.y - 0.3, 0.012), Vector3(0, -0.06, h.z + 0.004), steel, 0.004)
	box(r, Vector3(0.14, 0.014, 0.02), Vector3(0, h.y - 0.24, h.z + 0.016), m("steel_dark"), 0.004)
	# 위 작업판 (분할한 조각이 놓이는 곳)
	box(r, Vector3(s.x - 0.04, 0.012, s.z - 0.12), Vector3(0, h.y + 0.006, 0.03), m("steel_dark"), 0.003)
	# 뒤 기둥 + 누름판
	box(r, Vector3(0.1, 0.5, 0.08), Vector3(0, h.y + 0.25, -h.z + 0.05), steel, 0.01)
	box(r, Vector3(0.06, 0.04, 0.24), Vector3(0, h.y + 0.46, -h.z + 0.17), steel, 0.008)
	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, h.y + 0.36, 0.03)
	r.add_child(head)
	cyl(head, 0.03, 0.12, Vector3(0, 0.06, 0), steel, Vector3.ZERO, 16)
	cyl(head, 0.17, 0.03, Vector3(0, -0.015, 0), steel, Vector3.ZERO, 40)
	# 칸 나누는 날 (누름판 아래 별 모양)
	for i in 6:
		box(head, Vector3(0.33, 0.02, 0.004), Vector3(0, -0.04, 0), m("steel_dark"), 0.001, Vector3(0, i * 30.0, 0))
	# 조작판
	box(r, Vector3(0.22, 0.08, 0.02), Vector3(0, h.y - 0.08, h.z + 0.01), m("plastic_dark"), 0.006)
	cyl(r, 0.014, 0.012, Vector3(-0.05, h.y - 0.08, h.z + 0.024), m("button_green"), Vector3(90, 0, 0), 20)
	cyl(r, 0.014, 0.012, Vector3(0.0, h.y - 0.08, h.z + 0.024), m("button_red"), Vector3(90, 0, 0), 20)
	var lamp := cyl(r, 0.008, 0.01, Vector3(0.06, h.y - 0.08, h.z + 0.024), m("plastic_dark"), Vector3(90, 0, 0), 12)
	lamp.name = "Lamp"
	var tag := label(r, "분할기", Vector3(0, h.y - 0.17, h.z + 0.012), 40, Color("#33302c"))
	tag.pixel_size = 0.0007


## 수세미: 노란 스펀지 + 위에 초록 거친 면
static func _scrubber(r: Node3D, s: Vector3) -> void:
	box(r, Vector3(s.x, s.y * 0.7, s.z), Vector3(0, -s.y * 0.15, 0), mi_("plastic_white", Color("#f2c94c")), 0.008)
	box(r, Vector3(s.x, s.y * 0.3, s.z), Vector3(0, s.y * 0.35, 0), mi_("rubber", Color("#3c7a3a")), 0.004)


## 행주: 접힌 흰 천 + 파란 줄
static func _cloth(r: Node3D, s: Vector3) -> void:
	box(r, s, Vector3.ZERO, mi_("plastic_white", Color("#f4f1ea")), 0.005)
	for i in 2:
		box(r, Vector3(s.x + 0.002, s.y + 0.001, 0.012), Vector3(0, 0, -s.z * 0.3 + i * 0.022), mi_("plastic_white", Color("#4a78b0")), 0.001)


## 밀대 걸레: 긴 자루 + 아래 납작한 머리 + 회색 걸레
static func _mop(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	cyl(r, 0.012, s.y - 0.04, Vector3(0, 0.02, 0), mi_("plastic_white", Color("#3a6fa8")), Vector3.ZERO, 12)
	cyl(r, 0.016, 0.06, Vector3(0, h.y - 0.03, 0), mi_("rubber"), Vector3.ZERO, 12)
	box(r, Vector3(s.x, 0.025, s.z * 0.7), Vector3(0, -h.y + 0.04, 0), mi_("plastic_white", Color("#3a6fa8")), 0.006)
	box(r, Vector3(s.x + 0.01, 0.03, s.z), Vector3(0, -h.y + 0.015, 0), mi_("plastic_white", Color("#b9b5ad")), 0.008)


## 치즈 블록: 노란 덩어리 + 비닐 띠 + 이름
static func _cheese(r: Node3D, s: Vector3) -> void:
	box(r, s, Vector3.ZERO, mi_("butter", Color("#f2b84b")), 0.004)
	box(r, Vector3(s.x * 0.5, s.y + 0.002, s.z + 0.002), Vector3(-s.x * 0.2, 0, 0), mi_("foil", "#e8e2f0"), 0.004)
	label(r, "치즈", Vector3(-s.x * 0.2, s.y * 0.5 + 0.0025, 0), 40, Color("#b0402a"), Vector3(-90, 0, 0))


## 소시지 한 묶음: 투명 비닐 포장 위로 소시지 세 줄이 보임
static func _sausage_pack(r: Node3D, s: Vector3) -> void:
	box(r, Vector3(s.x, 0.006, s.z), Vector3(0, -s.y * 0.5 + 0.003, 0), mi_("plastic_white"), 0.002)
	var sm := mi_("butter", "#b5563c")
	sm.roughness = 0.35
	for i in 3:
		var c := cyl(r, 0.011, s.x - 0.012, Vector3(0, -s.y * 0.5 + 0.017, -s.z * 0.3 + i * s.z * 0.3), sm, Vector3(0, 0, 90), 14)
		c.scale = Vector3(1, 1, 1)
	var film := mi_("plastic_clear_white")
	box(r, Vector3(s.x, s.y, s.z), Vector3.ZERO, film, 0.006)
	label(r, "소시지", Vector3(0, s.y * 0.5 + 0.0015, s.z * 0.3), 36, Color("#8a2a1a"), Vector3(-90, 0, 0))


## 명란버터 종지 + 붓 (붓을 들고 구운 빵을 문질러 바름)
static func _mentaiko_pot(r: Node3D, s: Vector3) -> void:
	var rad := s.x * 0.5
	var hh := s.y * 0.5
	turned(r, PackedVector2Array([Vector2(0, -hh), Vector2(rad * 0.8, -hh), Vector2(rad, hh), Vector2(rad - 0.004, hh), Vector2(rad * 0.75, -hh + 0.005), Vector2(0, -hh + 0.005)]),
		Vector3.ZERO, mi_("enamel", "#f4efe6"), Vector3.ZERO, 28)
	var roe := mi_("butter", "#d8563e")
	roe.roughness = 0.3
	cyl(r, rad - 0.005, 0.004, Vector3(0, hh - 0.01, 0), roe, Vector3.ZERO, 24)
	# 붓: 나무 손잡이를 종지에 걸쳐 두고, 털 끝이 버터에 잠김
	var brush := Node3D.new()
	brush.position = Vector3(0, hh, 0)
	brush.rotation_degrees = Vector3(0, 0, -35)
	r.add_child(brush)
	cyl(brush, 0.0045, 0.11, Vector3(0, 0.05, 0), mi_("wood_light"), Vector3.ZERO, 10)
	cyl(brush, 0.006, 0.012, Vector3(0, -0.004, 0), mi_("steel"), Vector3.ZERO, 12)
	turned(brush, PackedVector2Array([Vector2(0, -0.034), Vector2(0.004, -0.03), Vector2(0.0065, -0.012), Vector2(0.0055, -0.009), Vector2(0, -0.009)]),
		Vector3.ZERO, mi_("butter", "#e8a070"), Vector3.ZERO, 12)
	label(r, "명란", Vector3(0, -hh * 0.2, rad + 0.001), 40, Color("#b0402a"))


## 예약 선반: 나무 틀 두 단 + 칸마다 카드, 위에 "예약" 판
static func _reserve_shelf(r: Node3D, s: Vector3) -> void:
	var h := s * 0.5
	var wood := m("wood_light")
	for sx: float in [-1.0, 1.0]:
		box(r, Vector3(0.025, s.y, s.z), Vector3(sx * (h.x - 0.0125), 0, 0), wood, 0.004)
	box(r, Vector3(s.x, s.y, 0.015), Vector3(0, 0, -h.z + 0.0075), m("wood"), 0.003)
	for i in 3:
		var y := -h.y + 0.03 + float(i) * 0.56
		box(r, Vector3(s.x - 0.05, 0.025, s.z - 0.02), Vector3(0, y + 0.0125 - 0.025, 0.005), wood, 0.004)
	for i in 4:
		var row := i / 2
		var col := i % 2
		var card := label(r, "예약 칸", Vector3((float(col) - 0.5) * s.x * 0.48, -h.y + 0.018 + float(row) * 0.56, h.z + 0.004), 30, Color("#4a3020"))
		card.name = "SlotCard%d" % i
		card.pixel_size = 0.0006
	box(r, Vector3(0.36, 0.09, 0.015), Vector3(0, h.y - 0.05, h.z + 0.01), m("wood"), 0.004)
	var t := label(r, "예약", Vector3(0, h.y - 0.05, h.z + 0.019), 64, Color("#f6e8cc"))
	t.pixel_size = 0.0008


## 예약 상자: 크라프트 종이 상자 + 뚜껑 띠 + 끈
static func _reserve_box(r: Node3D, s: Vector3) -> void:
	box(r, s, Vector3.ZERO, mi_("kraft"), 0.006)
	box(r, Vector3(s.x + 0.004, 0.02, s.z + 0.004), Vector3(0, s.y * 0.5 - 0.01, 0), mi_("kraft", Color("#b98a55")), 0.004)
	box(r, Vector3(0.016, s.y + 0.003, s.z + 0.003), Vector3(s.x * 0.38, 0, 0), mi_("plastic_white", Color("#b03030")), 0.002)
