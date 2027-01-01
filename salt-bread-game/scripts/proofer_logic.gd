extends "res://scripts/fixture_logic.gd"
## 발효기. 반죽이 든 볼을 넣으면 시간이 지나며 부푼다. 유리문 너머로 보인다.
## 남은 시간은 표시하지 않는다 — 플레이어가 보고 판단한다 (2배로 부풀면 알맞음).

const BowlScript := preload("res://scripts/bowl_item.gd")
const Sfx := preload("res://scripts/sfx.gd")

var bowl: BowlScript = null
var _shelf: Transform3D = Transform3D.IDENTITY
var _door: Node3D
var _tween: Tween


func _ready() -> void:
	var shelf := get_parent().get_node_or_null("Model/Shelf") as Node3D
	if shelf != null:
		_shelf = shelf.transform
	_door = get_parent().get_node_or_null("Model/Door") as Node3D
	var hum := Sfx.attach_loop(self, Sfx.hum_loop(60.0, 0.08, 0.12), -16.0, 2.0)
	hum.position = Vector3(0, -size.y * 0.3, 0)


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held != null:
		return "클릭: 발효기에 넣기" if bowl == null and held is BowlScript else ""
	return "클릭: 꺼내기" if bowl != null else ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		if bowl == null and held is BowlScript:
			bowl = held
			hold_item(bowl, _shelf)
			_swing_door()
			get_tree().call_group("tutorial", "on_event", "proofer_in")
			return {"take": true}
		return {}
	if bowl == null:
		return {}
	var b := bowl
	bowl = null
	release_item(b)
	_swing_door()
	return {"give": b}


func net_state() -> Dictionary:
	return {"bowl": bowl}


func apply_net(d: Dictionary) -> void:
	var b: Variant = d.get("bowl")
	var nb: BowlScript = b if b is BowlScript else null
	if nb != bowl:
		bowl = nb
		_swing_door()


## 문을 열었다 닫는 연출
func _swing_door() -> void:
	Sfx.play_at(self, Sfx.noise_burst(0.15, 0.25), -10.0)
	get_tree().create_timer(0.85).timeout.connect(func() -> void: Sfx.play_at(self, Sfx.knock(1100.0, 0.05, 0.35, 0.6), -10.0))
	if _door == null:
		return
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_door, "rotation:y", deg_to_rad(-100.0), 0.25).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(0.35)
	_tween.tween_property(_door, "rotation:y", 0.0, 0.3).set_ease(Tween.EASE_IN)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if bowl != null and bowl.has_dough() and not net_view_only():
		var seconds := float(GameData.section("process").get("proof_seconds", 45.0))
		bowl.add_proof(delta / maxf(seconds, 1.0))
