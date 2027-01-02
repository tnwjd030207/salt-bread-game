extends CharacterBody3D
## 1인칭 플레이어: 이동, 시선, 손, 집기·놓기, 붓기, 기구 조작.

const ItemScript := preload("res://scripts/pickable_item.gd")
const BowlScript := preload("res://scripts/bowl_item.gd")
const HudScript := preload("res://scripts/hud.gd")
const PouringScript := preload("res://scripts/pouring.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const DirtScript := preload("res://scripts/dirt.gd")
const WIPE_TOOLS := ["scrubber", "cloth", "mop"]
const Sfx := preload("res://scripts/sfx.gd")
const Kit := preload("res://scripts/mesh_kit.gd")
const Props := preload("res://scripts/props.gd")
const PourAudioScript := preload("res://scripts/pour_audio.gd")

## main.gd 가 add_child 전에 넣어 준다.
var hud: HudScript

var cfg: Dictionary = {}
var camera: Camera3D
var hold_point: Marker3D

var held: ItemScript = null
var _held_rel_basis := Basis.IDENTITY
## 막 내려놓은 물건: 플레이어와 충분히 떨어질 때까지 충돌 예외를 유지해서
## 몸에 겹친 채 놓였을 때 튕겨 나가지 않게 한다.
var _released: Array[RigidBody3D] = []
var _stuck_time := 0.0
var _last_hold_dist := 0.0

# 붓기
var _pour_bowl: BowlScript = null
var _pour_amount := 0.0  ## 0~1, 누른 채 위아래로 끌어서 조절
var _pour_base := 0.0  ## 누른 순간의 기울기 (쏟아지기 바로 전)
var _pour_drag := 0.0  ## 누른 뒤 위아래로 끈 거리 (위 -, 아래 +)
var _pour_tilt := 0.0    ## 실제 기울기 (라디안, 부드럽게 따라감)
var _pouring: PouringScript
var _flowing := false
var _chop_time := 0.0  ## 스크래퍼로 내리찍는 짧은 동작
var _wipe: Node = null  ## 지금 문지르는 얼룩 (누르고 있는 동안)
var _brush_bread: Node = null  ## 지금 명란버터를 바르는 빵 (누르고 있는 동안)
var _brush_snd := 0.0
var _wipe_off := Vector2.ZERO  ## 문지를 때 도구가 손에서 움직이는 정도
## 성형 중인 반죽 (밀대로 밀기 "flatten" / 빈손으로 말기 "roll"). 누른 채 끄는 동안만.
var _shape_dough: DoughScript = null
var _shape_kind := ""
var _pin_offset := 0.0
var _pin_side := 0.0  ## 밀대가 반죽 위에서 좌우로 따라 움직인 정도 (마우스 좌우)

var _gravity := 9.8
var _hands: Node3D
var _hand_rest := Vector3(0, -0.2, -0.3)
var _hand_hold := Vector3(0, -0.15, -0.36)
var _bob_time := 0.0

# 앉기: C 로 켜고 끄기 (Ctrl 은 브라우저 단축키와 겹쳐서 안 씀)
var _shape: CapsuleShape3D
var _col: CollisionShape3D
var _crouch_toggle := false
var _crouch := 0.0  ## 0 = 서 있음, 1 = 앉음 (부드럽게 변함)
var _running := false

# 소리: 발소리, 밀대 구르는 소리
var _step_dist := 0.0
var _step_n := 0
var _roll_audio: Node
var _roll_drive := 0.0


## 멀티 2단계: "" = 보통, "guest" = 들어온 사람 (걷기·둘러보기만 여기서, 클릭·끌기는 방장에게 보냄),
## "proxy" = 방장 화면의 보이지 않는 친구 손 (친구가 보낸 자세·클릭대로 방장 세상에서 그대로 함, net_sync.gd)
var net_mode := ""
var net_sync: Node = null  ## guest: 보낼 곳
var net_drag := false  ## guest: 방장 쪽에서 붓기·밀기·닦기 중 (마우스 움직임을 시선 대신 보냄)
var net_held := false  ## guest: 방장 쪽에서 뭔가 들고 있음 (손 모양)


func _ready() -> void:
	cfg = GameData.section("player")
	add_to_group("player_body")  # 누가 든 물건은 모든 사람 몸과 안 부딪힘 (pickable_item.gd)
	_setup_input()
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

	_shape = CapsuleShape3D.new()
	_shape.radius = _f("capsule_radius", 0.32)
	_shape.height = _f("capsule_height", 1.75)
	_col = CollisionShape3D.new()
	_col.shape = _shape
	_col.position.y = _shape.height * 0.5
	add_child(_col)

	camera = Camera3D.new()
	camera.position.y = _f("eye_height", 1.62)
	camera.fov = _f("fov", 72.0)
	camera.near = 0.03
	camera.current = net_mode != "proxy"
	add_child(camera)

	hold_point = Marker3D.new()
	hold_point.position = Vector3(0, _f("hold_height", -0.18), -_f("hold_distance", 0.75))
	camera.add_child(hold_point)

	_pouring = PouringScript.new()
	add_child(_pouring)
	_roll_audio = PourAudioScript.new()
	_roll_audio.set("kind", "roll")
	add_child(_roll_audio)

	_build_hands()

	position = GameData.vec3(cfg.get("spawn"), Vector3(0, 0, 1.4))
	rotation_degrees.y = _f("spawn_yaw_deg", 0.0)
	if net_mode == "proxy":
		# 보이지 않는 손: 몸은 부딪히지 않고, 손 모형도 안 보임 (친구 모습은 아바타가 보여 줌)
		collision_layer = 0
		collision_mask = 0
		_hands.visible = false
		return
	# 튜토리얼 질문 같은 창이 먼저 뜨면 마우스를 잠그지 않는다 (웹에서 잠금이 늦게 걸려 커서가 사라지는 문제)
	_capture_at_start.call_deferred()


# ---------------------------------------------------------------- 입력

func _setup_input() -> void:
	_add_key_action("move_forward", [KEY_W, KEY_UP])
	_add_key_action("move_back", [KEY_S, KEY_DOWN])
	_add_key_action("move_left", [KEY_A, KEY_LEFT])
	_add_key_action("move_right", [KEY_D, KEY_RIGHT])
	_add_key_action("crouch_toggle", [KEY_C])
	_add_key_action("turn_held", [KEY_R])
	# Ctrl 은 쓰지 않음: 웹에서 Ctrl+W(앞으로 가기 W) 를 누르면 브라우저 탭이 닫힌다
	_add_key_action("run", [KEY_SHIFT])
	if not InputMap.has_action("interact"):
		InputMap.add_action("interact")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("interact", mb)


func _add_key_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key in keys:
		var ev := InputEventKey.new()
		# 물리 키 기준: 한글 입력 상태에서도 WASD가 동작한다.
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)


func _unhandled_input(event: InputEvent) -> void:
	if net_mode == "proxy":
		return
	if net_mode == "guest":
		_guest_input(event)
		return
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if _pour_bowl != null:
			# 붓는 중에는 시선 대신 기울기를 조절한다: 아래로 끌수록 많이 기울여 빨리 붓고, 위로 올리면 덜 기울여 천천히 → 멈춤
			var sens := maxf(_f("pour_drag_sensitivity", 0.004), 0.0001)
			_pour_drag = clampf(_pour_drag + motion.relative.y, -_pour_base / sens, (1.0 - _pour_base) / sens)
			_pour_amount = clampf(_pour_base + _pour_drag * sens, 0.0, 1.0)
			return
		if _shape_dough != null:
			_shape_drag(motion.relative.y, motion.relative.x)
			return
		if _wipe != null:
			_wipe_drag(motion.relative)
			return
		if _brush_bread != null:
			_brush_drag(motion.relative)
			return
		var sens := _f("mouse_sensitivity", 0.0022) * Settings.sensitivity
		rotate_y(-motion.relative.x * sens)
		camera.rotate_x(-motion.relative.y * sens)
		camera.rotation.x = clampf(camera.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
		return

	if event.is_action_pressed("crouch_toggle"):
		_crouch_toggle = not _crouch_toggle
	elif event.is_action_pressed("turn_held"):
		_turn_held()
	elif event.is_action_pressed("interact"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		_on_click()
		get_viewport().set_input_as_handled()
	elif event.is_action_released("interact"):
		_stop_pour()
		_stop_shape()
		_wipe = null
		_brush_bread = null


## 설정 창 등이 열릴 때: 붓기·밀기를 멈춘다 (버튼을 뗀 것을 못 받을 수 있어서)
func cancel_actions() -> void:
	_stop_pour()
	_stop_shape()
	_wipe = null
	_brush_bread = null


func _on_click() -> void:
	# 크게 본 종이가 떠 있으면 클릭은 닫기만 한다
	if hud != null and hud.is_paper_open():
		hud.hide_paper()
		return
	var hit := _ray_hit()
	var collider: Variant = _route(hit.get("collider"))
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	if held != null:
		match _held_action(collider, hit_pos):
			"wipe":
				var d := DirtScript.find(get_tree(), collider, hit_pos, held.tool_kind)
				var why := _wipe_block(d)
				if why != "":
					hud.toast(why, 3.0)
				else:
					_wipe = d
		match _held_action(collider, hit_pos):
			"cut":
				_cut_dough(collider, hit_pos)
			"flatten":
				_start_shape(collider, "flatten")
			"salt_top":
				# 철판 위 빵이면 철판의 구운 빵 전부에 한 번에 뿌린다
				var shop_s := get_tree().get_first_node_in_group("shop")
				var done := 0
				for bread in _salt_targets(collider):
					if shop_s != null and float(shop_s.call("consume", "salt", 1.0)) <= 0.0:
						break
					if (bread as DoughScript).add_salt_topping():
						done += 1
				if done > 0:
					Sfx.play_at(collider, Sfx.noise_burst(0.25 + 0.04 * done, 0.01, 0.9), -10.0)
					get_tree().call_group("tutorial", "on_event", "salt")
			"butter":
				var g := float(_recipe().get("butter_per_piece", 8.0))
				var shop_b := get_tree().get_first_node_in_group("shop")
				if shop_b != null and float(shop_b.call("consume", "butter", g)) <= 0.0:
					return
				if (collider as DoughScript).add_butter(g):
					Sfx.play_at(collider, Sfx.noise_burst(0.08, 0.03, 0.6), -8.0)
					get_tree().call_group("tutorial", "on_event", "butter")
			"sausage":
				var sg := float(GameData.recipe("sausage_salt_bread").get("sausage_per_piece", 25.0))
				var shop_ss := get_tree().get_first_node_in_group("shop")
				if shop_ss != null and float(shop_ss.call("consume", "sausage", sg)) <= 0.0:
					hud.toast("소시지가 다 떨어졌어요. 계산대 컴퓨터에서 주문해요", 3.0)
					return
				if (collider as DoughScript).add_sausage(sg):
					Sfx.play_at(collider, Sfx.knock(330.0, 0.06, 0.3, 0.2), -8.0)
					get_tree().call_group("tutorial", "on_event", "sausage")
			"brush":
				# 명란버터: 처음 붓을 댈 때 한 개 분량을 씀, 누른 채 문질러 바름
				var bd := collider as DoughScript
				if bd.brush <= 0.0:
					var mg := float(GameData.recipe("mentaiko_salt_bread").get("mentaiko_per_piece", 5.0))
					var shop_m := get_tree().get_first_node_in_group("shop")
					if shop_m != null and float(shop_m.call("consume", "mentaiko", mg)) <= 0.0:
						hud.toast("명란버터가 다 떨어졌어요. 계산대 컴퓨터에서 주문해요", 3.0)
						return
					bd.add_brush(0.02)
				_brush_bread = bd
			"cheese":
				var cg := float(GameData.recipe("cheese_salt_bread").get("cheese_per_piece", 10.0))
				var shop_c := get_tree().get_first_node_in_group("shop")
				if shop_c != null and float(shop_c.call("consume", "cheese", cg)) <= 0.0:
					hud.toast("치즈가 다 떨어졌어요. 계산대 컴퓨터에서 주문해요", 3.0)
					return
				if (collider as DoughScript).add_cheese(cg):
					Sfx.play_at(collider, Sfx.noise_burst(0.07, 0.03, 0.5), -9.0)
					get_tree().call_group("tutorial", "on_event", "cheese")
			"put":
				# 반죽을 볼에 다시 담기 (치댄 정도·발효 정도 그대로)
				var dough := held
				if float((collider as BowlScript).dough_room_g()) < float(dough.get("grams")) - 1.0:
					hud.call("toast", "볼에 다 안 들어가요 (볼 하나에 최대 %d개 분량)" % int(GameData.section("process").get("bowl_max_pieces", 24)), 3.0)
					return
				(collider as BowlScript).put_dough(dough.call("portion", 1.0))
				held = null
				remove_collision_exception_with(dough)
				dough.queue_free()
				Sfx.play_at(self, Sfx.noise_burst(0.15, 0.04, 0.8), -6.0)
			"pour":
				_pour_bowl = collider
				# 쏟아지기 바로 전까지 기울인 상태에서 시작 → 조금만 끌어도 나온다
				var lip := float(_ingredient_info(held.ingredient).get("flow_start", 0.35))
				_pour_amount = lip * 0.85
				_pour_base = _pour_amount
				_pour_drag = 0.0
				_pouring.spilled_g = 0.0
				# 붓는 동안 든 재료가 볼에 부딪혀 밀지 않게
				held.add_collision_exception_with(_pour_bowl)
				_pour_bowl.add_collision_exception_with(held)
			"logic":
				_apply_logic_result(_logic_of(collider).call("interact", held, hit_pos))
			"stack":
				_stack_add(collider)
			"pan_place":
				_place_on_pan(_pan_target(collider))
			"wipe":
				pass  # 위에서 문지르기를 시작했음 (여기서 내려놓지 않음)
			_:
				if not _stack.is_empty():
					# 여러 개 든 채로는 평평한 곳(작업대·선반 등)을 겨눠야만 내려놓음 (허공·바닥·벽을 눌러 다 떨어뜨리지 않게)
					var flat := hit.has("collider") and (hit["normal"] as Vector3).y > 0.6 and hit_pos.y > 0.3
					if flat:
						_lay_out(hit_pos)
					else:
						hud.toast("%d개를 들고 있어요 · 철판이나 작업대 위를 겨눠 클릭하면 내려놓아요" % (_stack.size() + 1), 2.5)
				else:
					_drop()
		return
	if collider is DoughScript and not (collider as DoughScript).can_pick():
		# 펼친 반죽은 들 수 없고, 다 밀었으면 빈손으로 만다
		if (collider as DoughScript).is_sheet():
			_start_shape(collider, "roll")
		return
	if collider is ItemScript:
		_try_pick(collider)
	else:
		var logic := _logic_of(collider)
		if logic != null and str(logic.call("get_action", null, hit_pos)) != "":
			_apply_logic_result(logic.call("interact", null, hit_pos))


## 기구가 손의 물건을 가져가거나(take) 물건을 건네줄 때(give)
func _apply_logic_result(result: Variant) -> void:
	if not (result is Dictionary):
		return
	var r: Dictionary = result
	if bool(r.get("take", false)) and held != null:
		var item := held
		held = null
		_pour_tilt = 0.0
		if is_instance_valid(item):
			remove_collision_exception_with(item)
			item.remove_collision_exception_with(self)
	var given: Variant = r.get("give")
	if given is ItemScript and held == null:
		_try_pick(given)


## 물건을 든 채 collider 를 보고 클릭하면 무엇을 하는지: "pour" / "cut" / "logic" / "drop"
func _held_action(collider: Variant, hit_pos: Vector3) -> String:
	if held.ingredient != "" and collider is BowlScript and collider != held:
		return "pour"
	if held.tool_kind == "rolling_pin" and collider is DoughScript and not (collider as DoughScript).rolled \
			and (collider as DoughScript).roll <= 0.001 and (collider as DoughScript).flatten < 1.0:
		return "flatten"
	if held.ingredient == "salt" and _salt_targets(collider).size() > 0:
		return "salt_top"
	if held.ingredient == "butter" and collider is DoughScript and (collider as DoughScript).is_sheet() \
			and (collider as DoughScript).butter_g <= 0.0 and (collider as DoughScript).roll <= 0.001:
		return "butter"
	if WIPE_TOOLS.has(held.tool_kind) and DirtScript.find(get_tree(), collider, hit_pos, held.tool_kind) != null:
		return "wipe"
	if held.ingredient == "cheese" and collider is DoughScript and (collider as DoughScript).is_sheet() \
			and not (collider as DoughScript).has_filling() and (collider as DoughScript).roll <= 0.001:
		return "cheese"
	if held.ingredient == "sausage" and collider is DoughScript and (collider as DoughScript).is_sheet() \
			and not (collider as DoughScript).has_filling() and (collider as DoughScript).roll <= 0.001:
		return "sausage"
	if held.ingredient == "mentaiko" and collider is DoughScript and (collider as DoughScript).can_brush():
		return "brush"
	if held.tool_kind == "scraper" and collider is DoughScript and (collider as DoughScript).is_piece():
		return "cut"
	if held is DoughScript and (held as DoughScript).is_piece() and collider is BowlScript:
		return "put"
	if _is_shaped(held) and _pan_target(collider) != null:
		return "pan_place"
	if _is_shaped(held) and _is_shaped(collider) and _same_stage(held, collider) and collider != held and (collider as DoughScript).can_pick() \
			and not _stack.has(collider) and _stack.size() + 1 < _stack_max():
		return "stack"
	var logic := _logic_of(collider)
	if logic != null and str(logic.call("get_action", held, hit_pos)) != "":
		return "logic"
	return "drop"


## 겨눈 철판 (철판 또는 철판 위 반죽). 오븐 안이나 들고 있는 철판은 제외
func _pan_target(collider: Variant) -> PanScript:
	var pan: Variant = null
	if collider is PanScript:
		pan = collider
	elif collider is DoughScript:
		pan = PanScript.pan_of(collider)
	if pan == null or bool((pan as PanScript).is_held) or bool((pan as PanScript).call("_in_oven")):
		return null
	return pan


## 소금을 들고 collider 를 겨눴을 때 소금이 뿌려질 빵들.
## 철판(또는 철판 위 빵)을 겨누면 그 철판의 아직 안 뿌린 구운 빵 전부, 아니면 겨눈 빵 하나.
func _salt_targets(collider: Variant) -> Array:
	var out: Array = []
	var pan: Variant = null
	if collider is PanScript:
		pan = collider
	elif collider is DoughScript:
		pan = PanScript.pan_of(collider)
	var pool: Array = (pan as PanScript).items_on_top() if pan != null else ([collider] if collider is DoughScript else [])
	for item in pool:
		if item is DoughScript and (item as DoughScript).baked_sec > 0.0 and not (item as DoughScript).salted:
			out.append(item)
	return out


func _recipe() -> Dictionary:
	return GameData.current_recipe()


# ---------------------------------------------------------------- 성형 (밀기·말기)

func _start_shape(dough: DoughScript, kind: String) -> void:
	_shape_dough = dough
	_shape_kind = kind
	_pin_offset = 0.0
	_pin_side = 0.0
	if held != null and held.tool_kind == "rolling_pin":
		_held_rel_basis = held.upright_basis  # 밀 때는 늘 가로로 눕혀 든다
	dough.face_toward(global_position)
	dough.rolling_now = kind == "roll"
	add_collision_exception_with(dough)
	if held != null:
		held.add_collision_exception_with(dough)
		dough.add_collision_exception_with(held)
	if kind == "roll" and dough.butter_g <= 0.0:
		var h := get_tree().get_first_node_in_group("hud")
		if h != null:
			h.call("toast", "버터를 안 올렸어요 (버터를 들고 반죽을 클릭)", 2.5)


## 누른 채 끄는 마우스 움직임 → 밀기(앞뒤 아무 쪽이나) / 말기(위로 = 앞으로 밀기)
func _shape_drag(dy: float, dx: float = 0.0) -> void:
	if not is_instance_valid(_shape_dough):
		_stop_shape()
		return
	var p := GameData.section("process")
	if _shape_kind == "flatten":
		_shape_dough.add_flatten(absf(dy) * float(p.get("flatten_per_px", 0.0012)))
		_keep_on_surface(_shape_dough)
		_push_neighbors(_shape_dough)
		_roll_drive = minf(1.0, _roll_drive + absf(dy) * 0.03)
		var reach_z := float(_shape_dough.get("radius")) + 0.03
		# 마우스를 움직이는 만큼 밀대가 반죽 위를 앞뒤·좌우로 따라간다
		var follow := _f("pin_follow", 0.0012)
		_pin_offset = clampf(_pin_offset + dy * follow, -reach_z, reach_z)
		var reach_x := maxf(float(_shape_dough.get("radius")) * 0.5, 0.02)
		_pin_side = clampf(_pin_side + dx * follow * 0.6, -reach_x, reach_x)
	else:
		_shape_dough.add_roll(-dy * float(p.get("roll_per_px", 0.0025)))
		_keep_on_surface(_shape_dough)
		_push_neighbors(_shape_dough)
		_roll_drive = minf(0.6, _roll_drive + absf(dy) * 0.015)
		if _shape_dough.rolled:
			Sfx.play_at(_shape_dough, Sfx.noise_burst(0.12, 0.05, 0.7), -6.0)
			get_tree().call_group("tutorial", "on_event", "rolled")
			_stop_shape()


func _stop_shape() -> void:
	if _shape_dough == null:
		return
	var dough := _shape_dough
	_shape_dough = null
	_shape_kind = ""
	if not is_instance_valid(dough):
		return
	dough.rolling_now = false
	remove_collision_exception_with(dough)
	if dough.global_position.y > 0.8:
		DirtScript.soil_fixture(get_tree(), "workbench", "bench", "작업대 밀가루", float(GameData.section("cleaning").get("bench_per_shape", 0.1)))
	if held != null and is_instance_valid(held):
		held.remove_collision_exception_with(dough)
		dough.remove_collision_exception_with(held)


## 스크래퍼로 반죽 자르기. 겨눈 곳(내 몸 기준 좌우 위치)에서 둘로 나눈다.
func _cut_dough(dough: Node3D, hit_pos: Vector3) -> void:
	var grams := float(dough.get("grams"))
	var r := float(dough.get("radius"))
	var right := _yaw_basis().x
	var offset := clampf((hit_pos - dough.global_position).dot(right), -r, r)
	var frac := clampf(0.5 + offset / (2.0 * r), 0.0, 1.0)
	var left_g := grams * frac
	var right_g := grams - left_g
	var min_g := float(GameData.section("process").get("min_piece_g", 20.0))
	if left_g < min_g or right_g < min_g:
		if hud != null:
			hud.toast("가장자리라서 자를 수 없어요")
		return
	var proof_value := float(dough.get("proof"))
	var left_data: Dictionary = dough.call("portion", frac)
	var right_data: Dictionary = dough.call("portion", 1.0 - frac)
	var bottom := dough.global_position - Vector3.UP * float(dough.get("dome_height")) * 0.5
	var cut_point := bottom + right * offset
	var r_left := DoughScript.radius_for(left_g, proof_value)
	var r_right := DoughScript.radius_for(right_g, proof_value)
	dough.queue_free()
	var parent := get_tree().current_scene
	var a := DoughScript.spawn(parent, left_data, cut_point - right * (r_left + 0.012))
	var b := DoughScript.spawn(parent, right_data, cut_point + right * (r_right + 0.012))
	# 자른 조각이 옆 반죽과 겹치지 않게 가까운 빈자리로 (작업대 안쪽)
	place_free(a, -right)
	place_free(b, right)
	_chop_time = 0.18
	Sfx.play_at(self, Sfx.dough_cut(randi() % 3), -6.0, randf_range(0.92, 1.08))
	get_tree().call_group("tutorial", "on_event", "cut")
	DirtScript.soil_fixture(get_tree(), "workbench", "bench", "작업대 밀가루", float(GameData.section("cleaning").get("bench_per_cut", 0.05)))


## 기구에 붙은 동작 노드 (저울·쓰레기통 등). 없으면 null.
func _logic_of(collider: Variant) -> Node:
	if collider is Node and (collider as Node).has_meta("logic"):
		return (collider as Node).get_meta("logic") as Node
	if collider is Node:
		return (collider as Node).get_node_or_null("Logic")
	return null


func _stop_pour() -> void:
	if _pour_bowl == null:
		return
	# 저울 위 볼에 부었으면 저울에 조금씩 묻는다 (쓸 때만 더러워짐)
	if is_instance_valid(_pour_bowl):
		for s in get_tree().get_nodes_in_group("scale"):
			if bool(s.call("has_item", _pour_bowl)):
				var shop := get_tree().get_first_node_in_group("shop")
				if shop != null:
					shop.call("soil_by_use", "scale", float(GameData.section("cleaning").get("scale_per_pour", 0.05)))
				break
	if is_instance_valid(_pour_bowl) and is_instance_valid(held):
		held.remove_collision_exception_with(_pour_bowl)
		_pour_bowl.remove_collision_exception_with(held)
	_pour_bowl = null
	_pour_amount = 0.0
	_flowing = false
	_pouring.stop()


# ---------------------------------------------------------------- 매 프레임

func _physics_process(delta: float) -> void:
	if net_mode == "proxy":
		_proxy_physics(delta)
		return
	# 어디로든 떨어지면 주방으로 돌아온다 (갇혀서 못 움직이는 일 없게)
	if global_position.y < -1.5:
		global_position = GameData.vec3(GameData.section("player").get("spawn"), Vector3(0, 0, 1.4))
		velocity = Vector3.ZERO
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	# 멀티에선 창이 떠도 게임이 멈추지 않으니, 창이 떠 있는 동안은 걷지 않음
	if hud != null and (hud.modal_open() or hud.blocks_input()):
		input_dir = Vector2.ZERO
	var dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	_update_crouch(delta)
	var speed := _f("walk_speed", 2.4) * lerpf(1.0, _f("crouch_speed_scale", 0.5), _crouch)
	# Shift 를 누르는 동안 뛴다 (앉아 있거나 붓기·밀기 중이면 안 뜀)
	_running = Input.is_action_pressed("run") and _crouch < 0.1 and input_dir.y < 0.1 and _pour_bowl == null
	if _running:
		speed *= _f("run_speed_scale", 1.7)
	var step := _f("acceleration", 14.0) * delta
	velocity.x = move_toward(velocity.x, dir.x * speed, step)
	velocity.z = move_toward(velocity.z, dir.z * speed, step)
	move_and_slide()
	_footsteps(delta)
	if net_mode == "guest":
		_update_hands(delta)
		return  # 든 물건·붓기·안내 글은 방장 쪽 (net_sync 가 보여 줌)

	if _pour_bowl != null:
		var too_far := global_position.distance_to(_pour_bowl.global_position) > _f("reach", 2.0) + 0.5
		if held == null or not is_instance_valid(_pour_bowl) or _pour_bowl.is_held or too_far:
			_stop_pour()
	if held != null:
		_update_held(delta)
		_update_stack()
		if _pour_bowl != null and held != null:
			var ratio := _pour_tilt_ratio()
			_flowing = _pouring.update_pour(held, _pour_bowl, held.ingredient, held.pour_offset, ratio, delta) > 0.0
	elif not _stack.is_empty():
		_promote_stack()
	else:
		_pour_tilt = 0.0
	if _shape_dough != null:
		var lost := not is_instance_valid(_shape_dough) or (_shape_kind == "flatten" and held == null)
		if lost or global_position.distance_to(_shape_dough.global_position) > _f("reach", 2.0) + 0.5:
			_stop_shape()
	_update_released()
	_update_aim()
	_update_hands(delta)


# ---------------------------------------------------------------- 앉기

func _update_crouch(delta: float) -> void:
	var want := 1.0 if _crouch_toggle else 0.0
	if want < _crouch and not _can_stand():
		want = _crouch  # 머리 위가 막혀 있으면 일어나지 않음
	_crouch = move_toward(_crouch, want, delta * 5.0)
	_shape.height = lerpf(_f("capsule_height", 1.75), _f("crouch_capsule_height", 1.1), _crouch)
	_col.position.y = _shape.height * 0.5
	camera.position.y = lerpf(_f("eye_height", 1.62), _f("crouch_eye_height", 1.0), _crouch)


func _can_stand() -> bool:
	var stand := CapsuleShape3D.new()
	stand.radius = _shape.radius * 0.95
	stand.height = _f("capsule_height", 1.75) - 0.1
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = stand
	query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * (stand.height * 0.5 + 0.08))
	var exclude: Array[RID] = [get_rid()]
	if held != null:
		exclude.append(held.get_rid())
	query.exclude = exclude
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


# ---------------------------------------------------------------- 집기·놓기

func _ray_hit() -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_basis.z * _f("reach", 2.0)
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var exclude: Array[RID] = [get_rid()]
	if held != null:
		exclude.append(held.get_rid())
	query.exclude = exclude
	return get_world_3d().direct_space_state.intersect_ray(query)


# ---------------------------------------------------------------- 성형한 반죽 여러 개 들기 (철판에 한 번에)

## 든 반죽 위에 함께 얹어 든 성형 반죽들 (든 것 포함 최대 process.carry_shaped_max 개)
var _stack: Array = []


## 여러 개 같이 들 수 있는 것: 말아 둔 반죽, 또는 구운 빵
func _is_shaped(o: Variant) -> bool:
	return o is DoughScript and (o as DoughScript).rolled


## 굽기 전 반죽끼리, 구운 빵끼리만 같이 든다
## 같이 들기: 굽기 전끼리, 구운 것끼리 (종류는 섞여도 됨 · 철판에 놓을 때 종류별로 나눔)
static func _same_stage(a: Variant, b: Variant) -> bool:
	return ((a as DoughScript).baked_sec > 0.0) == ((b as DoughScript).baked_sec > 0.0)


## 굽기 전 / 구운 빵 (한 철판엔 같은 단계끼리만. 종류는 섞여도 됨)
static func _stage_key(d: Variant) -> String:
	return "baked" if (d as DoughScript).baked_sec > 0.0 else "raw"


func _stack_max() -> int:
	return int(GameData.section("process").get("carry_shaped_max", 12))


## 들고 있는 성형 반죽에 하나 더 얹는다
func _stack_add(d: DoughScript) -> void:
	var pan: Variant = PanScript.pan_of(d)
	if pan != null:
		(pan as PanScript).release_carried(d)
	_stack.append(d)
	d.set_meta("stack_layers", [d.collision_layer, d.collision_mask])
	d.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	d.freeze = true
	d.collision_layer = 0
	d.collision_mask = 0
	Sfx.play_at(d, Sfx.noise_burst(0.07, 0.15, 0.35), -14.0, 1.1)
	var what := "빵" if (held as DoughScript).baked_sec > 0.0 else "성형 반죽"
	hud.call("toast", "%s %d개 들고 있어요 · 철판을 클릭하면 한 번에 줄 맞춰 놓아요 (최대 %d개)" % [what, _stack.size() + 1, _stack_max()], 2.5)


## 얹어 든 반죽들이 손의 반죽 위·옆에 작게 쌓여 따라온다
func _update_stack() -> void:
	if _stack.is_empty():
		return
	_stack = _stack.filter(func(o: Variant) -> bool: return is_instance_valid(o))
	if not is_instance_valid(held):
		_promote_stack()
		return
	var base := held.global_transform
	var he: Vector3 = held.half_extents
	for i in _stack.size():
		var d := _stack[i] as DoughScript
		var col := i % 3
		var row := i / 3
		var off := Vector3((float(col) - 1.0) * he.x * 0.9, he.y * 2.0 * float(row + 1) * 0.85, 0.0)
		d.global_transform = Transform3D(base.basis, base.origin + base.basis * off)


func _unstack_layers(d: DoughScript) -> void:
	var saved: Array = d.get_meta("stack_layers", [1, 1])
	d.collision_layer = int(saved[0])
	d.collision_mask = int(saved[1])
	d.remove_meta("stack_layers")


## 손의 빵을 어딘가에 건넸을 때(진열·봉투·냉동실 등): 얹어 든 나머지는 떨어뜨리지 않고 다음 것을 손에 듦
func _promote_stack() -> void:
	_stack = _stack.filter(func(o: Variant) -> bool: return is_instance_valid(o) and not (o as Node).is_queued_for_deletion())
	if _stack.is_empty():
		return
	var nxt := _stack.pop_front() as DoughScript
	_unstack_layers(nxt)
	_try_pick(nxt)
	if held != nxt:
		nxt.freeze = false  # 못 들었으면 (다른 사람이 듦) 내려놓음
		_stack_release()


## 얹어 든 반죽을 그 자리에 내려놓는다 (떨어뜨림)
func _stack_release() -> void:
	for o in _stack:
		if not is_instance_valid(o):
			continue
		var d := o as DoughScript
		_unstack_layers(d)
		d.freeze = false
		d.linear_velocity = Vector3.ZERO
		if not _released.has(d):
			_released.append(d)
		add_collision_exception_with(d)
	_stack.clear()


## 여러 개 든 성형 반죽을 철판이 아닌 곳(작업대 등)에 내려놓을 때: 겨눈 곳에 4개씩 줄 맞춰
func _lay_out(at: Vector3) -> void:
	var all: Array = [held] + _stack
	var right := _yaw_basis().x
	var fwd := -_yaw_basis().z
	var dh: Vector3 = (held as DoughScript).half_extents
	var step_r := maxf(dh.x, dh.z) * 2.0 + 0.012  # place_free 가 원(긴 쪽 반지름)으로 겹침을 봐서 그만큼 띄움
	var step_f := maxf(dh.x, dh.z) * 2.0 + 0.012
	var per_row := 4
	var rows := ceili(float(all.size()) / float(per_row))
	for i in all.size():
		var d := all[i] as DoughScript
		var col := i % per_row
		var row := i / per_row
		var pos := at + right * (float(col) - float(per_row - 1) * 0.5) * step_r + fwd * (float(row) - float(rows - 1) * 0.5) * step_f
		pos.y = at.y + d.half_extents.y + 0.01
		# 긴 쪽이 앞뒤로 오게
		var b := _yaw_basis() * (Basis(Vector3.UP, PI * 0.5) if d.half_extents.x > d.half_extents.z else Basis.IDENTITY) * d.upright_basis
		if d == held:
			held = null
			d.set_held(false)
		else:
			_unstack_layers(d)
		d.freeze = false
		d.global_transform = Transform3D(b, pos)
		d.linear_velocity = Vector3.ZERO
		d.angular_velocity = Vector3.ZERO
		if not _released.has(d):
			_released.append(d)
	_stack.clear()
	for d in all:
		place_free.call_deferred(d)


## 든 성형 반죽(얹은 것까지)을 철판 위 빈 칸에 줄 맞춰 놓는다. 놓은 개수
func _place_on_pan(pan: PanScript) -> int:
	if pan == null or not is_instance_valid(held):
		return 0
	var ph: Vector3 = pan.half_extents
	var yaw := Basis(Vector3.UP, pan.global_rotation.y)
	var inv := pan.global_transform.affine_inverse()
	var key := _stage_key(held)
	# 이미 올라 있는 빵: 철판에 붙은 것 + 그냥 놓여 있는 것 모두
	var on_pan: Array = pan.carried_items()
	for node in get_tree().get_nodes_in_group("items"):
		if node is DoughScript and not on_pan.has(node) and not bool(node.get("is_held")) and not _stack.has(node):
			var lp: Vector3 = inv * (node as Node3D).global_position
			if absf(lp.x) <= ph.x + 0.01 and absf(lp.z) <= ph.z + 0.01 and lp.y >= -ph.y and lp.y <= ph.y + 0.09:
				on_pan.append(node)
	on_pan = on_pan.filter(func(o: Variant) -> bool: return o is DoughScript)
	# 종류(플레인·치즈)는 섞여도 같이 굽는다. 굽기 전 반죽과 구운 빵만 섞지 않음
	for o in on_pan:
		if _stage_key(o) != key:
			hud.call("toast", "이 철판엔 %s이 있어요 · 굽기 전 반죽과 구운 빵은 다른 철판에" % ("구운 빵" if key == "raw" else "굽기 전 반죽"), 3.0)
			return 0
	var new_ones: Array = []
	for d0 in [held] + _stack:
		if _stage_key(d0) == key:
			new_ones.append(d0)
	var room := maxi(_stack_max() - on_pan.size(), 0)
	if room <= 0:
		hud.call("toast", "철판이 꽉 찼어요 (최대 %d개) · 남은 반죽은 다른 철판에" % _stack_max(), 3.0)
		return 0
	new_ones = new_ones.slice(0, room)
	# 올라 있던 빵까지 모두 다시 줄 맞춤: 개수에 맞춘 자리를 새로 잡고, 올라 있던 빵은 가까운 자리로
	var group: Array = on_pan + new_ones
	var dh: Vector3 = (held as DoughScript).half_extents
	var long := maxf(dh.x, dh.z) * 2.0
	var short := minf(dh.x, dh.z) * 2.0
	var ang := deg_to_rad(float(GameData.section("process").get("pan_angle_deg", 35.0)))
	var cells := _pan_cells(group.size(), maxf(ph.x, ph.z) * 2.0, minf(ph.x, ph.z) * 2.0, long, short, ang)
	var long_x := ph.x >= ph.z
	if not long_x:
		for i in cells.size():
			var c0: Vector3 = cells[i]
			cells[i] = Vector3(c0.z, 0.0, c0.x)
	var assign := {}
	for o in on_pan:
		var lp: Vector3 = inv * (o as Node3D).global_position
		var best := -1
		var best_d := 1e9
		for i in cells.size():
			if assign.values().has(i):
				continue
			var dist := Vector2(lp.x - (cells[i] as Vector3).x, lp.z - (cells[i] as Vector3).z).length()
			if dist < best_d:
				best_d = dist
				best = i
		assign[o] = best
	var free_i: Array = []
	for i in cells.size():
		if not assign.values().has(i):
			free_i.append(i)
	for o in new_ones:
		assign[o] = free_i.pop_front()
	var placed := 0
	for d0 in group:
		var d := d0 as DoughScript
		var c: Vector3 = cells[int(assign[d])]
		# 반죽의 긴 쪽을 철판 긴 쪽에 맞춘 뒤 비스듬히 (ang)
		var b := yaw * d.upright_basis
		if (long_x and d.half_extents.x < d.half_extents.z) or (not long_x and d.half_extents.x > d.half_extents.z):
			b = yaw * Basis(Vector3.UP, PI * 0.5) * d.upright_basis
		b = yaw * Basis(Vector3.UP, ang) * yaw.inverse() * b
		var top := pan.global_position.y + ph.y
		var pos := pan.global_transform * Vector3(c.x, 0.0, c.z)
		pos.y = top + d.half_extents.y + 0.004
		if d == held:
			held = null
			d.set_held(false)
			remove_collision_exception_with(d)
		elif _stack.has(d):
			_stack.erase(d)
			_unstack_layers(d)
		else:
			pan.release_carried(d)  # 올라 있던 빵: 떼었다가 새 자리로 다시 붙임
		d.global_transform = Transform3D(b, pos)
		d.linear_velocity = Vector3.ZERO
		d.angular_velocity = Vector3.ZERO
		# 놓은 자리 그대로 철판에 붙여 둔다 (물리에 맡기면 비스듬히 놓인 빵끼리·테두리에 밀려 줄이 흐트러짐).
		# 철판을 들면 같이 따라오고, 빵을 직접 집으면 떨어진다.
		pan.carry(d)
		if new_ones.has(d):
			placed += 1
	# 남은 것(다른 종류, 자리 없음)이 손에 있으면: 맨 앞 것을 손에
	if held == null and not _stack.is_empty():
		var first: Variant = _stack.pop_front()
		_unstack_layers(first)
		_try_pick(first)
	if placed > 0:
		Sfx.play_at(pan, Sfx.noise_burst(0.12, 0.04, 0.6), -8.0)
		get_tree().call_group("tutorial", "on_event", "on_pan")
	if held != null:
		hud.call("toast", "철판이 꽉 찼어요 · 남은 반죽은 다른 철판에 (최대 %d개)" % _stack_max(), 3.0)
	return placed


## 철판 위 빵 자리 (철판 기준 x = 긴 쪽). n 개를 w×h 안에 엇갈린 줄로 고르게.
## 빵은 길이 long·폭 short 을 ang 만큼 비스듬히 놓는다고 보고 겹치지 않는 줄·칸 수를 고른다.
static func _pan_cells(n: int, w: float, h: float, long: float, short: float, ang: float) -> Array:
	var margin := 0.025
	var fx := long * cos(ang) + short * sin(ang)  # 비스듬히 놓은 빵이 차지하는 가로
	var fz := long * sin(ang) + short * cos(ang)  # 세로
	var uw := maxf(w - margin * 2.0 - fx, 0.0)    # 빵 가운데가 움직일 수 있는 넓이
	var uh := maxf(h - margin * 2.0 - fz, 0.0)
	var min_cw := short / maxf(sin(ang), 0.2) + 0.012  # 같은 줄에서 옆 빵과 안 겹치는 간격
	var best_rows := 1
	var best_score := 1e9
	for rows in range(1, 6):
		var cols := ceili(float(n) / float(rows))
		var stagger := rows > 1 and cols > 1
		var cw := uw / maxf(float(cols) - (0.5 if stagger else 1.0), 0.5) if cols > 1 else 1.0
		var rh := uh / float(rows - 1) if rows > 1 else 1.0
		if cols > 1 and cw < min_cw:
			continue
		if rows > 1 and rh < fz * 0.92:
			continue
		var score := absf(minf(cw, 0.2) - minf(rh, 0.2)) + float(rows * cols - n) * 0.02
		if score < best_score:
			best_score = score
			best_rows = rows
	var rows := best_rows
	var cols := ceili(float(n) / float(rows))
	var stagger := rows > 1 and cols > 1
	# 너무 벌어지지 않게 (몇 개 안 되면 가운데로 모음)
	var cw := minf(uw / maxf(float(cols) - (0.5 if stagger else 1.0), 0.5), 0.19) if cols > 1 else 0.0
	var rh := minf(uh / float(rows - 1), 0.15) if rows > 1 else 0.0
	var out: Array = []
	var left := n
	for r in rows:
		var in_row := mini(cols, left)
		left -= in_row
		var shift := (0.25 if r % 2 == 0 else -0.25) * cw if stagger else 0.0
		var z := (float(r) - float(rows - 1) * 0.5) * rh
		for i in in_row:
			var x := (float(i) - float(in_row - 1) * 0.5) * cw + shift
			out.append(Vector3(x, 0.0, z))
	return out


func _try_pick(item: ItemScript) -> void:
	if item.is_held:
		# 멀티: 다른 사람이 먼저 잡았으면 못 가져감
		if hud != null:
			hud.toast("다른 사람이 들고 있어요", 2.0)
		return
	held = item
	_released.erase(item)
	add_collision_exception_with(item)
	item.add_collision_exception_with(self)
	item.set_held(true)
	_stuck_time = 0.0
	_last_hold_dist = 0.0
	Sfx.play_at(item, Sfx.noise_burst(0.07, 0.15, 0.35), -14.0, randf_range(0.9, 1.15))
	# 항상 바른 자세로 든다 (떨어져서 뒤집혀 있어도 세워서). 고개를 숙여도 물건은 기울지 않음.
	_held_rel_basis = item.upright_basis


## R: 든 밀대를 가로 ↔ 세로로 돌린다 (놓을 때 그 방향 그대로 놓임)
func _turn_held() -> void:
	if held == null or not is_instance_valid(held) or held.tool_kind != "rolling_pin" or _shape_dough != null:
		return
	_held_rel_basis = Basis(Vector3.UP, PI * 0.5) * _held_rel_basis
	Sfx.play_at(held, Sfx.noise_burst(0.05, 0.1, 0.3), -16.0)


func _drop() -> void:
	_stop_pour()
	var item := held
	held = null
	if not is_instance_valid(item):
		return
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	if item.lay_on_drop:
		# 세워서 들던 물건(스크래퍼)은 놓을 때 바닥 면 높이를 지키며 눕힌다
		var bottom := item.global_position.y - item.vertical_half_extent()
		item.global_basis = _yaw_basis() * item.rest_basis
		item.global_position.y = bottom + item.vertical_half_extent() + 0.004
	item.set_held(false)
	if item.has_meta("freeze_on_drop"):
		# 아래쪽 바닥(받칠 면)을 찾아 그 위에 세운다
		var from := item.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0)
		q.exclude = [item.get_rid(), get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			item.global_position.y = (hit["position"] as Vector3).y + item.vertical_half_extent() + 0.004
		item.linear_velocity = Vector3.ZERO
		item.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		item.freeze = true
	if not _released.has(item):
		_released.append(item)


func _update_held(delta: float) -> void:
	if not is_instance_valid(held):
		held = null
		return

	var target_basis: Basis
	var target_pos: Vector3
	if _pour_bowl != null:
		var info := _ingredient_info(held.ingredient)
		var tilt_goal := _pour_amount * deg_to_rad(float(info.get("tilt_deg", 0.0)))
		_pour_tilt = move_toward(_pour_tilt, tilt_goal, delta * 6.0)
		# 입구가 앞(볼 쪽)을 보도록 돌리고, 몸의 오른쪽 축을 중심으로 앞으로 기울인다
		var off := held.pour_offset
		var phi := 0.0
		if Vector2(off.x, off.z).length() > 0.01:
			phi = PI - atan2(off.x, off.z)
		var right := _yaw_basis().x
		target_basis = Basis(right, -_pour_tilt) * _yaw_basis() * Basis(Vector3.UP, phi)
		# 입구가 볼 한가운데 위에 오도록 몸통 위치를 거꾸로 계산 (입구를 축으로 기울어짐).
		# 이 자세에서 물건의 가장 낮은 곳이 볼 테두리보다 위에 있도록 높이를 정한다.
		var center_rel := -(target_basis * off)
		var hx := held.half_extents
		var half_v := absf(target_basis.x.y) * hx.x + absf(target_basis.y.y) * hx.y + absf(target_basis.z.y) * hx.z
		var lift := maxf(0.06, half_v - center_rel.y + 0.03)
		var spout_goal := _pour_bowl.rim_global() + Vector3.UP * lift
		target_pos = spout_goal - target_basis * off
	elif _shape_kind == "flatten" and is_instance_valid(_shape_dough):
		# 밀대를 반죽 위에 눕혀 놓고, 끄는 만큼 앞뒤로 굴린다
		# 앞뒤로 움직인 만큼 밀대가 제 축으로 굴러간다
		var spin := _pin_offset / maxf(float(held.get("radius_top")) if held.get("radius_top") != null else 0.025, 0.01)
		target_basis = Basis(_yaw_basis().x, -spin) * _yaw_basis() * _held_rel_basis
		var d := _shape_dough
		target_pos = d.global_position + d.global_basis.z * _pin_offset + _yaw_basis().x * _pin_side \
			+ Vector3.UP * (float(d.get("dome_height")) * 0.5 + held.vertical_half_extent() + 0.004)
	else:
		_pour_tilt = move_toward(_pour_tilt, 0.0, delta * 2.5)
		target_basis = _yaw_basis() * _held_rel_basis
		target_pos = _place_target()
		if _wipe != null:
			# 문지르는 중: 도구를 얼룩 위에 대고 마우스 움직임만큼 이리저리
			var right := _yaw_basis().x
			var fwd := -_yaw_basis().z
			target_pos += right * _wipe_off.x + fwd * _wipe_off.y + Vector3.DOWN * 0.02
			# 움직이는 방향으로 살짝 비틀어 닦는 느낌
			target_basis = Basis(Vector3.UP, -_wipe_off.x * 2.5) * target_basis
		elif _brush_bread != null and is_instance_valid(_brush_bread):
			# 붓질: 빵 위에 붓을 대고 마우스 움직임만큼 좌우로 쓱쓱
			var right_b := _yaw_basis().x
			target_pos = (_brush_bread as Node3D).global_position + Vector3.UP * (float(_brush_bread.get("dome_height")) * 0.5 + held.vertical_half_extent() + 0.01) + right_b * _wipe_off.x
			target_basis = Basis(Vector3.FORWARD, _wipe_off.x * 6.0) * target_basis
		else:
			_wipe_off = _wipe_off.move_toward(Vector2.ZERO, delta * 0.6)
		if _chop_time > 0.0:
			# 스크래퍼를 툭 내리찍었다 올리는 동작
			_chop_time -= delta
			target_pos += Vector3.DOWN * 0.04 * sin(clampf(_chop_time / 0.18, 0.0, 1.0) * PI)

	var to_target := target_pos - held.global_position
	var dist := to_target.length()
	# 벽 너머에 걸리는 등 계속 못 따라오면 놓는다 (억지로 끌어당기지 않음)
	if dist > _f("hold_break_distance", 0.9) and dist >= _last_hold_dist - 0.002:
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	_last_hold_dist = dist
	if _stuck_time > 0.6:
		_drop()
		return
	var v := to_target * _f("hold_follow_strength", 16.0)
	held.linear_velocity = v.limit_length(_f("hold_max_speed", 4.0))

	var diff := (target_basis * held.global_basis.orthonormalized().inverse()).orthonormalized()
	var q := diff.get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	var angle := q.get_angle()
	if angle > 0.001:
		held.angular_velocity = q.get_axis().normalized() * angle * _f("hold_turn_strength", 12.0)
	else:
		held.angular_velocity = Vector3.ZERO


## 들고 있는 물건이 갈 곳: 바라보는 곳이 윗면(작업대·저울·바닥)이면 그 위에 살짝 띄우고,
## 아니면 손앞. 그래서 원하는 곳을 보고 클릭하면 거기 내려놓인다.
func _place_target() -> Vector3:
	var hit := _ray_hit()
	if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.6:
		return (hit["position"] as Vector3) + Vector3.UP * (held.vertical_half_extent() + 0.025)
	return hold_point.global_position


func _pour_tilt_ratio() -> float:
	var info := _ingredient_info(held.ingredient)
	var tilt_max := deg_to_rad(float(info.get("tilt_deg", 0.0)))
	if tilt_max <= 0.001:
		return _pour_amount  # 버터처럼 기울이지 않는 재료는 끈 정도 그대로
	return clampf(_pour_tilt / tilt_max, 0.0, 1.0)


func _ingredient_info(id: String) -> Dictionary:
	var info: Variant = GameData.section("ingredients").get(id, {})
	return info if info is Dictionary else {}


func _update_released() -> void:
	var keep_radius := _f("capsule_radius", 0.32) + 0.5
	for i in range(_released.size() - 1, -1, -1):
		var item := _released[i]
		if not is_instance_valid(item):
			_released.remove_at(i)
			continue
		var offset := item.global_position - global_position
		offset.y = 0.0
		if offset.length() > keep_radius or item.global_position.y > global_position.y + _f("capsule_height", 1.75):
			remove_collision_exception_with(item)
			item.remove_collision_exception_with(self)
			_released.remove_at(i)


func _yaw_basis() -> Basis:
	return Basis(Vector3.UP, global_rotation.y)


# ---------------------------------------------------------------- 조준 안내

func _update_aim() -> void:
	if hud == null:
		return
	hud.show_readout("")
	if _pour_bowl != null:
		var verb := str(_ingredient_info(held.ingredient).get("verb", "붓기"))
		var hint := "%s 중 · 위로 끌면 줄어듦 · 떼면 멈춤" % verb if _flowing else "아래로 더 끌어서 %s · 떼면 멈춤" % verb
		hud.show_target(_item_name(held) + " → " + _pour_bowl.display_name, hint)
		hud.show_readout(_scale_reading(_pour_bowl))
		return
	if _brush_bread != null:
		if not is_instance_valid(_brush_bread) or not (_brush_bread as DoughScript).can_brush():
			_brush_bread = null
		else:
			hud.show_target((_brush_bread as DoughScript).display_name, "붓으로 명란버터 바르는 중 · %d%% · 좌우로 문지르기 · 떼면 멈춤" % roundi((_brush_bread as DoughScript).brush * 100.0))
			return
	if _wipe != null:
		if not is_instance_valid(_wipe) or not bool(_wipe.call("is_dirty")):
			_wipe = null
		else:
			hud.show_target(str(_wipe.get("label")), "문지르는 중 · %d%% 깨끗 · 떼면 멈춤" % roundi((1.0 - float(_wipe.get("level"))) * 100.0))
			return
	if _shape_dough != null and is_instance_valid(_shape_dough):
		if _shape_kind == "flatten":
			var done := _shape_dough.flatten >= 1.0
			hud.show_target(_shape_dough.display_name, "다 밀었어요 · 떼고 버터 올리기" if done else "앞뒤로 계속 끌어서 밀기 · 떼면 멈춤")
		else:
			hud.show_target(_shape_dough.display_name, "위로 계속 밀어서 말기 · 중간에 떼면 풀림")
		return
	var hit := _ray_hit()
	var collider: Variant = _route(hit.get("collider"))
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	hud.show_readout(_scale_reading(collider))
	if held != null:
		match _held_action(collider, hit_pos):
			"flatten":
				hud.show_target(_item_name(collider), "누른 채 앞뒤로 끌기: 밀대로 밀기")
			"butter":
				hud.show_target(_item_name(collider), "클릭: 버터 올리기")
			"cheese":
				hud.show_target(_item_name(collider), "클릭: 치즈 올리기 (치즈 소금빵)")
			"sausage":
				hud.show_target(_item_name(collider), "클릭: 소시지 올리기 (소시지 소금빵)")
			"brush":
				hud.show_target(_item_name(collider), "누른 채 좌우로 문지르기: 명란버터 바르기 (명란 소금빵)")
			"salt_top":
				var n_salt := _salt_targets(collider).size()
				hud.show_target(_item_name(collider), "클릭: 소금 뿌리기" if n_salt <= 1 else "클릭: 철판의 빵 %d개에 소금 뿌리기" % n_salt)
			"pour":
				var verb := str(_ingredient_info(held.ingredient).get("verb", "붓기"))
				if bool(_ingredient_info(held.ingredient).get("shaping_only", false)):
					hud.show_target(_item_name(collider), str(_ingredient_info(held.ingredient).get("bowl_hint", "%s는 볼에 넣지 않아요 · 성형할 때 밀어 편 반죽 위에 클릭" % held.display_name)))
				elif collider is Node and "knead" in collider and float((collider as Node).get("knead")) > 0.02:
					hud.show_target(_item_name(collider), "반죽을 시작해서 재료를 더 넣을 수 없어요")
				else:
					hud.show_target(_item_name(collider), "누른 채 끌기: %s (%s)" % [verb, held.display_name])
			"wipe":
				var dw := DirtScript.find(get_tree(), collider, hit_pos, held.tool_kind)
				var why := _wipe_block(dw)
				hud.show_target(str(dw.get("label")), why if why != "" else "누른 채 마우스를 움직여 문지르기 · %d%% 깨끗" % roundi((1.0 - float(dw.get("level"))) * 100.0))
			"cut":
				hud.show_target(_item_name(collider), "클릭: 자르기 (겨눈 자리에서 나뉨)")
			"put":
				hud.show_target(_item_name(collider), "클릭: 볼에 담기")
			"stack":
				hud.show_target(_item_name(collider), "클릭: 같이 들기 (%d/%d개)" % [_stack.size() + 2, _stack_max()])
			"pan_place":
				hud.show_target("철판", "클릭: 철판에 줄 맞춰 놓기 (%d개)" % (_stack.size() + 1))
			"logic":
				hud.show_target(_name_of(collider), str(_logic_of(collider).call("get_action", held, hit_pos)))
			_:
				var note := _dirt_note(collider, hit_pos)
				if held.tool_kind == "rolling_pin":
					note = " · R: 가로/세로 돌리기" + note
				hud.show_target(_item_name(held), "클릭: 내려놓기" + note)
		return
	if collider is DoughScript and not (collider as DoughScript).can_pick():
		var dough := collider as DoughScript
		if dough.is_sheet():
			var tip := "" if dough.butter_g > 0.0 else " (버터 아직 없음)"
			if GameData.recipe(dough.recipe_id).has("cheese_per_piece") and not dough.has_filling():
				tip += " (치즈 소금빵 반죽 · 치즈 아직 없음)"
			elif GameData.recipe(dough.recipe_id).has("sausage_per_piece") and not dough.has_filling():
				tip += " (소시지 소금빵 반죽 · 소시지 아직 없음)"
			hud.show_target(dough.display_name, "누른 채 위로 밀기: 말기" + tip)
		else:
			hud.show_target(dough.display_name, "밀대를 들고 끝까지 밀기")
		return
	if collider is ItemScript:
		hud.show_target(_item_name(collider), "클릭: 집기" + _dirt_note(collider, hit_pos))
	elif collider is Node and (collider as Node).has_meta("fixture_name"):
		var logic := _logic_of(collider)
		var action := str(logic.call("get_action", null, hit_pos)) if logic != null else ""
		var note := _dirt_note(collider, hit_pos)
		hud.show_target(_name_of(collider), action + note if action != "" else note.trim_prefix(" · "))
	else:
		var fnote := _dirt_note(collider, hit_pos)
		hud.show_target("바닥 얼룩" if fnote != "" else "", fnote.trim_prefix(" · "))


func _item_name(item: Object) -> String:
	var n := str(item.get("display_name"))
	var amount := _amount_text(item)
	return n if amount == "" else "%s  ·  %s" % [n, amount]


## 재료에 마우스를 올렸을 때 보이는 남은 양 (재고 재료는 가게 재고, 물 주전자는 들어 있는 물)
func _amount_text(item: Object) -> String:
	if not (item is ItemScript):
		return ""
	var it := item as ItemScript
	if it.capacity_g > 0.0:
		return "물 %s / %s g" % [Props.num(roundf(it.amount_g)), Props.num(it.capacity_g)]
	if it.ingredient == "":
		return ""
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null or not (shop.call("supplies") as Dictionary).has(it.ingredient):
		return ""
	return "남은 양 %s g" % Props.num(roundf(float(shop.call("stock_g", it.ingredient))))


## 저울 숫자: 저울을 보거나, 저울 위 물건을 보거나, 저울 위 볼에 붓는 중이면 크게 보여 준다
func _scale_reading(target: Variant) -> String:
	if not (target is Node):
		return ""
	for s in get_tree().get_nodes_in_group("scale"):
		if target == s.get_parent() or (target is ItemScript and bool(s.call("has_item", target))):
			return str(s.call("reading_text"))
	return ""


func _name_of(collider: Variant) -> String:
	if collider is ItemScript:
		return _item_name(collider)
	if collider is Node and (collider as Node).has_meta("fixture_name"):
		return str((collider as Node).get_meta("fixture_name"))
	return ""


# ---------------------------------------------------------------- 손

func _build_hands() -> void:
	_hands = Node3D.new()
	_hands.position = _hand_rest
	camera.add_child(_hands)

	var skin := Kit.material("skin", null, false)
	# 같이 하기: 내 손도 꾸미기에서 고른 피부색으로 (혼자 하기는 그대로)
	var net_node := get_tree().root.get_node_or_null("Net")
	if net_node != null and str(net_node.get("role")) != "":
		skin = Kit.material("skin", preload("res://scripts/avatar.gd").skin_color(preload("res://scripts/avatar.gd").mine()).to_html(false), false)
	var sleeve := Kit.material("sleeve", null, false)

	# 손가락 길이 (검지→새끼), 마디 2개, 살짝 구부림
	var finger_len := [0.042, 0.046, 0.043, 0.035]
	for side: float in [-1.0, 1.0]:
		var hand := Node3D.new()
		hand.position = Vector3(0.16 * side, 0.0, 0.0)
		hand.rotation_degrees = Vector3(8.0, -12.0 * side, -10.0 * side)
		_hands.add_child(hand)
		_hand_box(hand, Vector3(0.08, 0.026, 0.09), Vector3.ZERO, Vector3.ZERO, skin, 0.009)  # 손바닥
		for k in 4:
			var base := Node3D.new()
			base.position = Vector3((-0.03 + k * 0.02) * side, -0.001, -0.043)
			base.rotation_degrees = Vector3(-18.0 - k * 3.0, 0, 0)
			hand.add_child(base)
			var l1: float = finger_len[k]
			var l2: float = l1 * 0.75
			_hand_box(base, Vector3(0.0175, 0.017, l1), Vector3(0, 0, -l1 * 0.5), Vector3.ZERO, skin, 0.006)
			var joint := Node3D.new()
			joint.position = Vector3(0, 0, -l1 + 0.002)
			joint.rotation_degrees = Vector3(-28.0, 0, 0)
			base.add_child(joint)
			_hand_box(joint, Vector3(0.016, 0.015, l2), Vector3(0, 0, -l2 * 0.5), Vector3.ZERO, skin, 0.006)
		var thumb := Node3D.new()
		thumb.position = Vector3(-0.042 * side, -0.006, -0.005)
		thumb.rotation_degrees = Vector3(-12.0, 38.0 * side, 20.0 * side)
		hand.add_child(thumb)
		_hand_box(thumb, Vector3(0.021, 0.019, 0.036), Vector3(0, 0, -0.018), Vector3.ZERO, skin, 0.007)
		_hand_box(thumb, Vector3(0.019, 0.017, 0.03), Vector3(0, -0.004, -0.048), Vector3(-15, 0, 0), skin, 0.006)
		_hand_box(hand, Vector3(0.066, 0.042, 0.06), Vector3(0, 0.003, 0.068), Vector3.ZERO, skin, 0.016)  # 손목
		var cuff := Props.cyl(hand, 0.05, 0.035, Vector3(0, 0.004, 0.11), sleeve, Vector3(90, 0, 0), 28)
		cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var arm := Props.turned(hand, PackedVector2Array([Vector2(0, -0.14), Vector2(0.05, -0.14), Vector2(0.058, 0.14), Vector2(0, 0.14)]),
			Vector3(0, 0.006, 0.26), sleeve, Vector3(90, 0, 0), 28)
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _hand_box(parent: Node3D, size: Vector3, pos: Vector3, rot: Vector3, mat: Material, bevel: float) -> void:
	var mi := Props.box(parent, size, pos, mat, bevel, rot)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _update_hands(delta: float) -> void:
	var horizontal := Vector2(velocity.x, velocity.z).length()
	if horizontal > 0.1 and is_on_floor():
		_bob_time += delta * horizontal * 4.0
	var bob := _f("head_bob_amount", 0.012)
	var bob_offset := Vector3(sin(_bob_time) * bob, -absf(cos(_bob_time)) * bob, 0)
	var target := (_hand_hold if (held != null or net_held) else _hand_rest) + bob_offset
	if _pour_bowl != null:
		# 붓는 동안 손을 앞으로 내밀고 기울기만큼 손목을 돌린다
		target += Vector3(0, 0.04, -0.08)
		_hands.rotation.x = lerpf(_hands.rotation.x, -_pour_tilt * 0.35, clampf(delta * 10.0, 0.0, 1.0))
	elif _shape_dough != null:
		# 반죽 쪽으로 손을 뻗어 누르는 자세. 말 때는 앞으로 밀어 나간다.
		target += Vector3(0, -0.07, -0.12)
		if _shape_kind == "roll" and is_instance_valid(_shape_dough):
			target += Vector3(0, 0, -0.08 * _shape_dough.roll)
		else:
			target += Vector3(0, 0, _pin_offset * 0.5)
		_hands.rotation.x = lerpf(_hands.rotation.x, -0.35, clampf(delta * 10.0, 0.0, 1.0))
	else:
		_hands.rotation.x = lerpf(_hands.rotation.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
	_hands.position = _hands.position.lerp(target, clampf(delta * 12.0, 0.0, 1.0))


func _f(key: String, fallback: float) -> float:
	return float(cfg.get(key, fallback))


## 빈손으로 기구에 끼워진 볼을 보면 기구를 본 것으로 친다 (볼 꺼내기·작동은 기구가 처리)
func _route(collider: Variant) -> Variant:
	if held == null and collider is ItemScript:
		var h: Variant = (collider as ItemScript).holder
		if h is Node and is_instance_valid(h):
			return (h as Node).get_parent()
	return collider


# ---------------------------------------------------------------- 소리

## 걸은 거리만큼 발소리. 앉으면 작고 촘촘하게.
func _footsteps(delta: float) -> void:
	if _roll_audio != null:
		_roll_drive = move_toward(_roll_drive, 0.0, delta * 3.0)
		_roll_audio.set("intensity", _roll_drive)
	if not is_on_floor():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.2:
		_step_dist = minf(_step_dist, 0.3)
		return
	_step_dist += speed * delta
	var stride := float(GameData.section("sounds").get("step_length", 0.62)) * lerpf(1.0, 0.75, _crouch) * (1.35 if _running else 1.0)
	if _step_dist >= stride:
		_step_dist = 0.0
		_step_n += 1
		var step_db := float(GameData.section("sounds").get("step_db", -21.0))
		Sfx.play_at(self, Sfx.step(_step_n % 4), lerpf(step_db + (3.0 if _running else 0.0), step_db - 7.0, _crouch), randf_range(0.9, 1.1) * (1.08 if _running else 1.0))


func _capture_at_start() -> void:
	if hud != null and (hud.modal_open() or hud.blocks_input()):
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------- 청소

## 이 얼룩을 지금 닦을 수 없는 이유 (되면 "")
func _wipe_block(d: Node) -> String:
	if d == null:
		return ""
	if str(d.get("kind")) == "pan":
		var sink := get_tree().current_scene.get_node_or_null("sink") as Node3D
		var dist := float(GameData.section("cleaning").get("sink_dist", 1.1))
		if sink == null or (d.get_parent() as Node3D).global_position.distance_to(sink.global_position) > dist:
			return "철판은 싱크대에서 씻어요 (철판을 들고 싱크대를 클릭해 올려놓기)"
	return ""


## 붓질: 마우스를 움직인 만큼 명란버터가 발린다 (process.brush_per_px). 다 바르면 멈춤
func _brush_drag(rel: Vector2) -> void:
	if not is_instance_valid(_brush_bread):
		_brush_bread = null
		return
	var bd := _brush_bread as DoughScript
	_wipe_off = (_wipe_off + Vector2(rel.x, 0.0) * _f("wipe_follow", 0.0012)).limit_length(0.04)
	_brush_snd -= rel.length()
	if _brush_snd <= 0.0:
		_brush_snd = 140.0
		Sfx.play_at(bd, Sfx.brush(randi() % 3), -10.0, randf_range(0.9, 1.1))
	if bd.add_brush(rel.length() * float(GameData.section("process").get("brush_per_px", 0.0022))):
		_brush_bread = null
		hud.toast("명란버터를 다 발랐어요%s" % ("" if bd.salted else " · 소금도 뿌려요"), 2.2)
		get_tree().call_group("tutorial", "on_event", "brush")


func _wipe_drag(rel: Vector2) -> void:
	if not is_instance_valid(_wipe):
		_wipe = null
		return
	# 마우스를 움직인 만큼 도구가 얼룩 위를 따라 움직인다 (얼룩 넓이 안에서)
	var area: Vector2 = _wipe.get("area") if _wipe.get("area") is Vector2 else Vector2(0.3, 0.3)
	var reach := clampf(maxf(area.x, area.y) * 0.5, 0.1, 0.3)
	_wipe_off = (_wipe_off + Vector2(rel.x, -rel.y) * _f("wipe_follow", 0.0012)).limit_length(reach)
	var rate := float(GameData.section("cleaning").get("scrub_per_px", 0.0016))
	if bool(_wipe.call("scrub", rel.length() * rate)):
		var what := str(_wipe.get("label"))
		_wipe = null
		hud.toast("%s 깨끗해졌어요" % what, 1.8)
		get_tree().call_group("tutorial", "on_event", "cleaned")


## 빈손이나 다른 걸 들고 얼룩을 볼 때 붙이는 안내 (" · 얼룩: 행주로 닦아요")
func _dirt_note(collider: Variant, hit_pos: Vector3) -> String:
	var d := DirtScript.find(get_tree(), collider, hit_pos)
	if d == null:
		return ""
	return " · %s: %s 들고 문질러요" % ["기름때" if str(d.get("kind")) == "pan" else "얼룩", str(d.call("tool_name"))]


# ---------------------------------------------------------------- 성형 중 반죽 자리 지키기

## 반죽의 바닥 면(xz)에서 차지하는 영역 반지름 (세계 좌표 x, z 방향)
static func _xz_extent(d: Node3D) -> Vector2:
	var he: Vector3 = d.get("half_extents")
	var b := d.global_basis
	var ax := Vector2(b.x.x, b.x.z).normalized()
	var az := Vector2(b.z.x, b.z.z).normalized()
	return Vector2(absf(ax.x) * he.x + absf(az.x) * he.z, absf(ax.y) * he.x + absf(az.y) * he.z)


## 반죽 밑에 있는 기구 윗면 사각형 (세계 xz) — 없으면 크기 0
func _surface_rect(d: Node3D) -> Rect2:
	var p := d.global_position
	var bottom := p.y - float(d.get("half_extents").y)
	for f in GameData.list("fixtures"):
		var fs: Dictionary = f
		var pos := GameData.vec3(fs.get("position"))
		var size := GameData.vec3(fs.get("size"))
		var rot := GameData.vec3(fs.get("rotation_deg"))
		if absf(fmod(absf(rot.y), 180.0) - 90.0) < 1.0:
			size = Vector3(size.z, size.y, size.x)
		var top := pos.y + size.y * 0.5
		if absf(bottom - top) > 0.06:
			continue
		var r := Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z)
		if r.has_point(Vector2(p.x, p.z)):
			return r
	return Rect2()


## 밀거나 마는 동안 반죽이 작업대 밖으로 삐져나가 떨어지지 않게 안쪽으로 당긴다
func _keep_on_surface(d: Node3D) -> void:
	var r := _surface_rect(d)
	if r.size == Vector2.ZERO:
		return
	var ext := _xz_extent(d) + Vector2(0.01, 0.01)
	var p := d.global_position
	var lo := r.position + ext
	var hi := r.end - ext
	var nx := clampf(p.x, lo.x, maxf(lo.x, hi.x)) if lo.x <= hi.x else r.get_center().x
	var nz := clampf(p.z, lo.y, maxf(lo.y, hi.y)) if lo.y <= hi.y else r.get_center().y
	# 작업대 위에 붙박인 기구(저울 등)와 겹치면 바깥으로 밀어낸다 (겹치면 물리가 반죽을 아래로 밀어 사라짐)
	var bottom := p.y - float(d.get("half_extents").y)
	for fr in _fixtures_on(bottom):
		var br := (fr as Rect2).grow(0.008)
		var ox := minf(nx + ext.x, br.end.x) - maxf(nx - ext.x, br.position.x)
		var oz := minf(nz + ext.y, br.end.y) - maxf(nz - ext.y, br.position.y)
		if ox <= 0.0 or oz <= 0.0:
			continue
		# 덜 겹친 쪽으로, 작업대 안에 남는 방향을 먼저
		var cands: Array = [
			[ox, Vector2(br.position.x - ext.x, nz)], [ox, Vector2(br.end.x + ext.x, nz)],
			[oz, Vector2(nx, br.position.y - ext.y)], [oz, Vector2(nx, br.end.y + ext.y)]]
		var best := Vector2(nx, nz)
		var best_d := 1e9
		for c in cands:
			var q: Vector2 = c[1]
			var inside := q.x >= lo.x - 0.001 and q.x <= hi.x + 0.001 and q.y >= lo.y - 0.001 and q.y <= hi.y + 0.001
			var dist := q.distance_to(Vector2(nx, nz)) + (0.0 if inside else 10.0)
			if dist < best_d:
				best_d = dist
				best = q
		nx = best.x
		nz = best.y
	if absf(nx - p.x) > 0.0005 or absf(nz - p.z) > 0.0005:
		d.global_position = Vector3(nx, p.y, nz)


## 바닥 높이 bottom 인 윗면 위에 서 있는 기구들의 xz 사각형 (저울·반죽기 등)
func _fixtures_on(bottom: float) -> Array:
	var out: Array = []
	for f in GameData.list("fixtures"):
		var fs: Dictionary = f
		var pos := GameData.vec3(fs.get("position"))
		var size := GameData.vec3(fs.get("size"))
		if absf(pos.y - size.y * 0.5 - bottom) > 0.05:
			continue
		var rot := GameData.vec3(fs.get("rotation_deg"))
		if absf(fmod(absf(rot.y), 180.0) - 90.0) < 1.0:
			size = Vector3(size.z, size.y, size.x)
		out.append(Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z))
	return out


## 반죽을 다른 반죽과 겹치지 않는 가까운 빈자리로 옮긴다 (작업대 등 윗면 안에서).
## prefer: 먼저 찾아볼 방향 (자른 조각이면 바깥쪽). 빈자리가 없으면 그 자리에 둔다.
func place_free(d: Node3D, prefer: Vector3 = Vector3.ZERO) -> void:
	if d == null or not is_instance_valid(d):
		return
	_keep_on_surface(d)
	var surf := _surface_rect(d)
	var me := _xz_extent(d)
	var my_r := maxf(me.x, me.y)
	var start := d.global_position
	var others: Array = []
	# 피할 것: 같은 윗면에 붙박인 기구 (저울 등) — 겹치면 물리가 반죽을 그 밑으로 밀어 넣는다
	for fr in _fixtures_on(start.y - float(d.get("half_extents").y)):
		others.append([(fr as Rect2).get_center(), 0.0, (fr as Rect2).grow(0.01)])
	# 피할 것: 같은 윗면의 다른 반죽과 물건 (볼·버터·밀대 …)
	for n in get_tree().get_nodes_in_group("items"):
		var o := n as RigidBody3D
		if o == null or o == d or bool(o.get("is_held")) or (o.freeze and o.collision_layer == 2):
			continue
		if absf(o.global_position.y - start.y) > 0.25:
			continue
		if o is DoughScript:
			var oe := _xz_extent(o)
			others.append([Vector2(o.global_position.x, o.global_position.z), maxf(oe.x, oe.y), Rect2()])
		else:
			var rect := _body_xz_rect(o)
			if rect.size != Vector2.ZERO:
				others.append([rect.get_center(), 0.0, rect])
	var base_a := atan2(prefer.z, prefer.x) if prefer.length() > 0.01 else 0.0
	var step := maxf(my_r * 0.5, 0.02)
	for ring in 16:
		var dist := ring * step
		var n_ang := 1 if ring == 0 else 8 + ring * 2
		for k in n_ang:
			# 선호 방향부터 좌우로 번갈아
			var off := (float((k + 1) / 2) * (1.0 if k % 2 == 1 else -1.0)) * TAU / float(n_ang)
			var ang := base_a + off
			var c := Vector2(start.x, start.z) + Vector2(cos(ang), sin(ang)) * dist
			if surf.size != Vector2.ZERO:
				if c.x - me.x < surf.position.x + 0.01 or c.x + me.x > surf.end.x - 0.01 \
						or c.y - me.y < surf.position.y + 0.01 or c.y + me.y > surf.end.y - 0.01:
					continue
			var ok := true
			for o in others:
				var rect: Rect2 = o[2]
				if rect.size != Vector2.ZERO:
					# 물건: 사각형과 원 사이 거리
					var q := Vector2(clampf(c.x, rect.position.x, rect.end.x), clampf(c.y, rect.position.y, rect.end.y))
					if c.distance_to(q) < my_r + 0.008:
						ok = false
						break
				elif c.distance_to(o[0]) < my_r + float(o[1]) + 0.008:
					ok = false
					break
			if ok:
				d.global_position = Vector3(c.x, start.y, c.y)
				var rb := d as RigidBody3D
				if rb != null:
					rb.linear_velocity = Vector3.ZERO
					rb.angular_velocity = Vector3.ZERO
				return


## 물건이 차지하는 바닥 사각형 (세계 xz, 충돌 모양 기준)
static func _body_xz_rect(o: Node3D) -> Rect2:
	var out := Rect2()
	var first := true
	for c in o.get_children():
		var cs := c as CollisionShape3D
		if cs == null or cs.shape == null or cs.disabled:
			continue
		var mesh := cs.shape.get_debug_mesh()
		if mesh == null:
			continue
		var box := cs.global_transform * mesh.get_aabb()
		var r := Rect2(Vector2(box.position.x, box.position.z), Vector2(box.size.x, box.size.z))
		out = r if first else out.merge(r)
		first = false
	return out


## 커지는 반죽에 겹친 다른 반죽은 옆으로 밀어 둔다 (겹친 채 물리가 튕겨 내 사라지지 않게)
func _push_neighbors(d: Node3D) -> void:
	var me := _xz_extent(d)
	var p := d.global_position
	for n in get_tree().get_nodes_in_group("items"):
		if n == d or not (n is DoughScript):
			continue
		var o := n as DoughScript
		if o.is_held or o.get("holder") != null or (o.freeze and o.collision_layer == 2):
			continue
		var op := o.global_position
		if absf(op.y - p.y) > 0.08:
			continue
		var oe := _xz_extent(o)
		var dx := op.x - p.x
		var dz := op.z - p.z
		var ox := me.x + oe.x + 0.005 - absf(dx)
		var oz := me.y + oe.y + 0.005 - absf(dz)
		if ox <= 0.0 or oz <= 0.0:
			continue
		var move := Vector3.ZERO
		if ox < oz:
			move.x = ox * (1.0 if dx >= 0.0 else -1.0)
		else:
			move.z = oz * (1.0 if dz >= 0.0 else -1.0)
		o.linear_velocity = Vector3.ZERO
		o.angular_velocity = Vector3.ZERO
		o.global_position = op + move
		_keep_on_surface(o)


# ---------------------------------------------------------------- 멀티 2단계

## guest: 시선·앉기는 여기서, 클릭·떼기·끌기·R 은 방장에게
func _guest_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if net_drag:
			if net_sync != null:
				net_sync.call("queue_motion", motion.relative)
			return
		var sens := _f("mouse_sensitivity", 0.0022) * Settings.sensitivity
		rotate_y(-motion.relative.x * sens)
		camera.rotate_x(-motion.relative.y * sens)
		camera.rotation.x = clampf(camera.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
		return
	if event.is_action_pressed("crouch_toggle"):
		_crouch_toggle = not _crouch_toggle
	elif event.is_action_pressed("turn_held"):
		_send_act({"e": "turn"})
	elif event.is_action_pressed("interact"):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if hud != null and hud.is_paper_open():
			hud.hide_paper()
			return
		_send_act({"e": "click"})
		get_viewport().set_input_as_handled()
	elif event.is_action_released("interact"):
		_send_act({"e": "release"})


func _send_act(ev: Dictionary) -> void:
	if net_sync != null:
		net_sync.call("send_action", ev)


## guest → 방장: 지금 자세
func net_pose() -> Dictionary:
	var p := global_position
	return {"p": [snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)], "y": snappedf(rotation.y, 0.0001),
		"pitch": snappedf(camera.rotation.x, 0.0001), "eye": snappedf(camera.position.y, 0.001)}


var _net_goal := Vector3.INF  ## proxy: 따라갈 친구 위치
var _net_goal_yaw := 0.0
var _net_goal_pitch := 0.0

## proxy: 친구 자세. now = 클릭할 때처럼 바로 그 자세로 (아니면 부드럽게 따라감: 든 물건이 튀지 않게)
func net_set_pose(d: Dictionary, now: bool = false) -> void:
	var pa: Array = d.get("p", [])
	if pa.size() == 3:
		_net_goal = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	_net_goal_yaw = float(d.get("y", rotation.y))
	_net_goal_pitch = float(d.get("pitch", camera.rotation.x))
	camera.position.y = float(d.get("eye", camera.position.y))
	if now or global_position.distance_to(_net_goal) > 2.5:
		if _net_goal != Vector3.INF:
			global_position = _net_goal
		rotation.y = _net_goal_yaw
		camera.rotation.x = _net_goal_pitch


## proxy: 친구가 보낸 동작
func net_act(ev: Dictionary) -> void:
	match str(ev.get("e", "")):
		"click":
			_on_click()
		"release":
			_stop_pour()
			_stop_shape()
			_wipe = null
		"turn":
			_turn_held()
		"motion":
			var rel := Vector2(float(ev.get("dx", 0.0)), float(ev.get("dy", 0.0)))
			if _pour_bowl != null:
				var sens := maxf(_f("pour_drag_sensitivity", 0.004), 0.0001)
				_pour_drag = clampf(_pour_drag + rel.y, -_pour_base / sens, (1.0 - _pour_base) / sens)
				_pour_amount = clampf(_pour_base + _pour_drag * sens, 0.0, 1.0)
			elif _shape_dough != null:
				_shape_drag(rel.y, rel.x)
			elif _wipe != null:
				_wipe_drag(rel)


## proxy: 붓기·밀기·닦기 중인지 (친구 화면에서 마우스를 시선 대신 보내게)
func net_dragging() -> bool:
	return _pour_bowl != null or _shape_dough != null or _wipe != null or _brush_bread != null


func _proxy_physics(delta: float) -> void:
	velocity = Vector3.ZERO
	if _net_goal != Vector3.INF:
		var k := clampf(delta * 12.0, 0.0, 1.0)
		global_position = global_position.lerp(_net_goal, k)
		rotation.y = lerp_angle(rotation.y, _net_goal_yaw, k)
		camera.rotation.x = lerpf(camera.rotation.x, _net_goal_pitch, k)
	if _pour_bowl != null:
		var too_far := global_position.distance_to(_pour_bowl.global_position) > _f("reach", 2.0) + 0.5
		if held == null or not is_instance_valid(_pour_bowl) or _pour_bowl.is_held or too_far:
			_stop_pour()
	if held != null:
		_update_held(delta)
		_update_stack()
		if _pour_bowl != null and held != null:
			var ratio := _pour_tilt_ratio()
			_flowing = _pouring.update_pour(held, _pour_bowl, held.ingredient, held.pour_offset, ratio, delta) > 0.0
	elif not _stack.is_empty():
		_promote_stack()
	else:
		_pour_tilt = 0.0
	if _shape_dough != null:
		var lost := not is_instance_valid(_shape_dough) or (_shape_kind == "flatten" and held == null)
		if lost or global_position.distance_to(_shape_dough.global_position) > _f("reach", 2.0) + 0.5:
			_stop_shape()
	_update_released()
	_update_aim()
