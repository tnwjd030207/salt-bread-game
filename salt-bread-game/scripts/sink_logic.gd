extends "res://scripts/fixture_logic.gd"
## 싱크대. 물 주전자를 들고 클릭하면 수도꼭지 아래에 놓고 물을 받는다 (가득 차면 저절로 잠김).
## 빈손으로 주전자를 클릭하면 꺼낸다 (받는 중이면 거기서 멈춤).
## 기름때 낀 철판을 들고 클릭하면 개수대 위에 걸쳐 놓는다 → 수세미로 문질러 씻고, 빈손으로 클릭해 꺼낸다.

const ItemScript := preload("res://scripts/pickable_item.gd")
const Sfx := preload("res://scripts/sfx.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const DirtScript := preload("res://scripts/dirt.gd")

var jug: ItemScript = null
var pan: PanScript = null  ## 씻으려고 개수대에 올린 철판
var _seat := Transform3D.IDENTITY
var _outlet := Vector3.ZERO
var _running := false
var _stream: MeshInstance3D
var _sound: AudioStreamPlayer3D
var _fill_sound: AudioStreamPlayer3D


func _ready() -> void:
	add_to_group("sink")
	var h := size * 0.5
	var jug_h := 0.2
	for spec in GameData.list("items"):
		if spec is Dictionary and float((spec as Dictionary).get("capacity_g", 0.0)) > 0.0:
			jug_h = float((spec as Dictionary).get("height", 0.2))
	# 수도꼭지 바로 아래 (손잡이가 앞을 보게 돌려서)
	# 오목한 개수대 바닥에 놓는다
	_seat = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, h.y - preload("res://scripts/props.gd").SINK_DEPTH + jug_h * 0.5 + 0.004, -h.z + 0.255))
	_outlet = Vector3(0, h.y + 0.262, -h.z + 0.255)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.88, 0.95, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.05
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.004
	mesh.bottom_radius = 0.005
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 1
	_stream = MeshInstance3D.new()
	_stream.mesh = mesh
	_stream.material_override = mat
	_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stream.visible = false
	add_child(_stream)

	_sound = Sfx.attach_loop(self, Sfx.noise_loop(0.16, 0.3, 0.45, 21), -60.0, 2.0, "SFX")
	_sound.position = _outlet
	# 차오를수록 높아지는 "꼬르륵" (주전자 안 울림)
	_fill_sound = Sfx.attach_loop(self, Sfx.noise_loop(0.05, 0.4, 0.6, 22), -60.0, 2.0, "SFX")
	_fill_sound.position = _seat.origin


func _is_jug(o: Object) -> bool:
	return o is ItemScript and (o as ItemScript).capacity_g > 0.0


func _pan_seat(p: PanScript) -> Transform3D:
	# 개수대 위에 수평으로 걸쳐 놓는다 (긴 쪽이 싱크대 가로 방향, 수도꼭지보다 앞쪽)
	var h := size * 0.5
	return Transform3D(Basis.IDENTITY, Vector3(0, h.y + p.half_extents.y + 0.006, 0.04))


func _pan_dirty() -> bool:
	var d := DirtScript.of(pan)
	return d != null and bool(d.call("is_dirty"))


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held is PanScript:
		var hp := held as PanScript
		var d := DirtScript.of(hp)
		if pan != null or jug != null or d == null or not bool(d.call("is_dirty")) or hp.items_on_top().size() > 0:
			return ""
		return "클릭: 개수대에 올려놓고 수세미로 씻기"
	if held == null and pan != null:
		return "수세미를 들고 철판을 문질러 씻어요 · 클릭: 철판 꺼내기" if _pan_dirty() else "깨끗해요 · 클릭: 철판 꺼내기"
	if held != null:
		if not _is_jug(held) or jug != null or pan != null:
			return ""
		var j := held as ItemScript
		if j.amount_g >= j.capacity_g - 0.5:
			return "주전자가 가득 찼어요"
		return "클릭: 수도꼭지 아래 놓고 물 받기"
	if jug == null:
		return ""
	var amount := "%d / %d g" % [roundi(jug.amount_g), roundi(jug.capacity_g)]
	return ("받는 중 %s · 클릭: 멈추고 꺼내기" if _running else "가득 %s · 클릭: 꺼내기") % amount


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held is PanScript:
		if get_action(held, _hit_pos) == "":
			return {}
		pan = held as PanScript
		hold_item(pan, _pan_seat(pan))
		Sfx.play_at(self, Sfx.knock(700.0, 0.06, 0.4, 0.6), -8.0)
		return {"take": true}
	if held == null and pan != null:
		var outp := pan
		pan = null
		release_item(outp)
		return {"give": outp}
	if held != null:
		if not _is_jug(held) or jug != null:
			return {}
		var j := held as ItemScript
		if j.amount_g >= j.capacity_g - 0.5:
			return {}
		jug = j
		hold_item(jug, _seat)
		Sfx.play_at(self, Sfx.knock(1400.0, 0.05, 0.3, 0.4), -8.0)
		_set_running(true)
		return {"take": true}
	if jug == null:
		return {}
	var out := jug
	jug = null
	_set_running(false)
	release_item(out)
	return {"give": out}


func net_state() -> Dictionary:
	return {"running": _running, "jug": jug, "pan": pan}


func apply_net(d: Dictionary) -> void:
	var j: Variant = d.get("jug")
	jug = j if j is ItemScript else null
	var pn: Variant = d.get("pan")
	pan = pn if pn is PanScript else null
	var on := bool(d.get("running", false))
	if on != _running:
		_running = on
		_stream.visible = on


func _set_running(on: bool) -> void:
	if _running == on:
		return
	_running = on
	_stream.visible = on
	# 수도꼭지 손잡이 돌리는 소리
	Sfx.play_at(self, Sfx.knock(520.0, 0.03, 0.25, 0.8), -18.0, 1.1 if on else 0.9)
	if on:
		get_tree().call_group("tutorial", "on_event", "water")


func _process(delta: float) -> void:
	var goal := -60.0
	var fill_goal := -60.0
	if _running and jug != null and is_instance_valid(jug):
		var rate := float(GameData.section("process").get("water_fill_rate", 150.0))
		if not net_view_only():
			jug.set_amount(jug.amount_g + rate * delta)
		var frac := jug.amount_g / maxf(jug.capacity_g, 1.0)
		# 물줄기: 꼭지에서 주전자 물 위까지
		var top := body().to_global(_outlet)
		var bottom_y := jug.water_surface_y() if jug.amount_g > 1.0 else jug.global_position.y - jug.half_extents.y + 0.01
		var fall := maxf(top.y - bottom_y, 0.01)
		_stream.global_position = Vector3(top.x, top.y - fall * 0.5, top.z)
		_stream.global_basis = Basis.IDENTITY.scaled(Vector3(1.0, fall, 1.0))
		var wd := GameData.section("sounds")
		goal = float(wd.get("water_db", -18.0))
		fill_goal = goal - 6.0
		_fill_sound.pitch_scale = lerpf(0.7, 1.8, frac)
		if jug.amount_g >= jug.capacity_g - 0.5 and not net_view_only():
			_set_running(false)
			hud_toast("주전자에 물이 가득 찼어요")
	elif _running and not net_view_only():
		_set_running(false)
	# 틀고 잠글 때 부드럽게 커지고 작아지게
	_sound.volume_db = move_toward(_sound.volume_db, goal, delta * 60.0)
	_fill_sound.volume_db = move_toward(_fill_sound.volume_db, fill_goal, delta * 60.0)
