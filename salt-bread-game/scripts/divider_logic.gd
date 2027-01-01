extends "res://scripts/fixture_logic.gd"
## 분할기 (사야 놓임). 큰 반죽을 들고 클릭해 작업판에 올리고, 빈손으로 클릭하면 누름판이 내려와
## data divider.player_sec 초 뒤 레시피 무게대로 정확히 나눈 조각이 작업판에 놓인다.
## 분할 알바는 반죽을 직접 옮겨 와서 돌린다 (staff.gd, 숙련도별 시간 staff.skills.*.divider_sec).

const DoughScript := preload("res://scripts/dough_item.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _dough: DoughScript
var _running := false
var _time := 0.0
var _total := 1.0
var _head: Node3D
var _head_up := 0.0
var _lamp: MeshInstance3D
var _hum: AudioStreamPlayer3D


func _ready() -> void:
	_head = get_parent().find_child("Head", true, false) as Node3D
	if _head != null:
		_head_up = _head.position.y
	_lamp = get_parent().find_child("Lamp", true, false) as MeshInstance3D
	_hum = Sfx.attach_loop(self, Sfx.hum_loop(110.0, 0.25, 0.3), -60.0, 3.0, "SFX")


func _spec() -> Dictionary:
	return GameData.section("divider")


## 작업판 위 높이 (기구 기준)
func _tray_y() -> float:
	return size.y * 0.5 + 0.013


func busy() -> bool:
	return _running


func has_dough() -> bool:
	return _dough != null and is_instance_valid(_dough)


## 이 반죽을 분할기에 넣을 수 있는지. 안 되면 이유, 되면 ""
func reject_reason(d: Object) -> String:
	if not (d is DoughScript) or not (d as DoughScript).is_piece():
		return "분할할 큰 반죽만 넣을 수 있어요"
	if float((d as DoughScript).grams) < DoughScript.piece_target_g() * 1.6:
		return "이미 한 조각 크기예요"
	if _running or has_dough():
		return "분할기에 반죽이 이미 있어요"
	if not _pieces_on_tray().is_empty():
		return "작업판의 조각을 먼저 치워요"
	return ""


func insert(d: DoughScript) -> void:
	_dough = d
	hold_item(d, Transform3D(Basis.IDENTITY, Vector3(0, _tray_y() + d.dome_height * 0.5, 0.03)))


## 분할 시작 (sec 초 걸림)
func start(sec: float) -> void:
	if not has_dough() or _running:
		return
	_running = true
	_total = maxf(sec, 0.5)
	_time = 0.0
	Sfx.play_at(self, Sfx.knock(900.0, 0.04, 0.35, 0.6), -8.0)


func pieces_for(d: DoughScript) -> int:
	return clampi(roundi(d.grams / maxf(DoughScript.piece_target_g(), 1.0)), 2, 24)


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if _running:
		return "분할 중… %d초" % ceili(_total - _time)
	if held is DoughScript:
		var why := reject_reason(held)
		return why if why != "" else "클릭: 분할기에 올리기"
	if held == null and has_dough():
		return "클릭: 분할하기 (%d개, 약 %d초)" % [pieces_for(_dough), roundi(float(_spec().get("player_sec", 5.0)))]
	return ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if _running:
		return {}
	if held is DoughScript and reject_reason(held) == "":
		insert(held as DoughScript)
		Sfx.play_at(self, Sfx.noise_burst(0.15, 0.04, 0.8), -8.0)
		return {"take": true}
	if held == null and has_dough():
		start(float(_spec().get("player_sec", 5.0)))
	return {}


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var down := 0.0
	if _running:
		_time += delta
		var t := _time / _total
		# 내려와서 누르고 있다가 끝날 때 올라감
		down = clampf(t / 0.15, 0.0, 1.0) * clampf((1.0 - t) / 0.1, 0.0, 1.0)
		if _time >= _total:
			_finish()
	if _head != null:
		_head.position.y = lerpf(_head.position.y, _head_up - down * 0.26, clampf(delta * 10.0, 0.0, 1.0))
	if _hum != null:
		_hum.volume_db = move_toward(_hum.volume_db, -14.0 if _running else -60.0, delta * 120.0)
	if _lamp != null:
		_lamp.material_override = Props.m("button_green") if _running else Props.m("plastic_dark")


func net_state() -> Dictionary:
	return {"running": _running, "time": snappedf(_time, 0.05), "total": _total, "dough": _dough}


func apply_net(d: Dictionary) -> void:
	_running = bool(d.get("running", false))
	_time = float(d.get("time", 0.0))
	_total = float(d.get("total", 1.0))
	var dd: Variant = d.get("dough")
	_dough = dd if dd is DoughScript else null


func _finish() -> void:
	if net_view_only():
		return  # 나누기는 방장 화면에서 (조각이 두 번 생기지 않게)
	_running = false
	if not has_dough():
		return
	var d := _dough
	_dough = null
	var n := pieces_for(d)
	var data: Dictionary = d.portion(1.0 / float(n))
	release_item(d)
	d.queue_free()
	var cols := ceili(sqrt(float(n) * 1.3))
	var rows := ceili(float(n) / float(cols))
	var gap := minf(0.48 / float(cols), 0.44 / float(rows))
	for i in n:
		var cx := float(i % cols) - float(cols - 1) * 0.5
		var cz := float(i / cols) - float(rows - 1) * 0.5
		var at := body().to_global(Vector3(cx * gap, _tray_y(), 0.03 + cz * gap))
		DoughScript.spawn(get_tree().current_scene, data, at)
	Sfx.play_at(self, Sfx.knock(700.0, 0.05, 0.4, 0.6), -8.0)
	Sfx.play_at(self, Sfx.dough_cut(1), -6.0)
	hud_toast("분할 끝 · %d개로 똑같이 나눴어요" % n)
	get_tree().call_group("tutorial", "on_event", "cut")


func _pieces_on_tray() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("items"):
		if n is DoughScript and n != _dough:
			var local := body().to_local((n as Node3D).global_position)
			if absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5 and local.y > size.y * 0.5 - 0.01 and local.y < size.y * 0.5 + 0.15:
				out.append(n)
	return out


const Props := preload("res://scripts/props.gd")
