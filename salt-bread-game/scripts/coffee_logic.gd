extends "res://scripts/fixture_logic.gd"
## 카운터 뒤 음료 바 (커피머신을 사야 놓임).
## 빈손으로 컵 더미 클릭 → 종이컵 → 컵을 든 채 머신 클릭 → 컵이 추출구 아래에 놓임
## → 빈손으로 머신 클릭(버튼) → 추출 (data coffee.brew_sec) → 다 되면 클릭해 꺼냄 → 손님 클릭해 건넴

const Service := preload("res://scripts/service.gd")
const Sfx := preload("res://scripts/sfx.gd")
const Props := preload("res://scripts/props.gd")

var cup: RigidBody3D
var brew_left := 0.0
var done := false
var _text: Label3D
var _hum: AudioStreamPlayer3D


func _ready() -> void:
	_text = get_parent().find_child("BrewText", true, false) as Label3D


func _zone(hit_pos: Vector3) -> String:
	return "cups" if body().to_local(hit_pos).x > 0.1 else "machine"


func _spot() -> Transform3D:
	return Transform3D(Basis(), Vector3(-0.14, size.y * 0.5 + 0.075, 0.14))


func _is_cup(o: Object) -> bool:
	return o != null and o is Node and str((o as Node).get("display_name")) == "종이컵"


func get_action(held: Object, hit_pos: Vector3) -> String:
	var zone := _zone(hit_pos)
	if held == null:
		if zone == "cups":
			return "클릭: 종이컵 꺼내기"
		if cup != null and done:
			return "클릭: 아메리카노 꺼내기"
		if cup != null and brew_left <= 0.0:
			return "클릭: 추출 버튼 누르기"
		return ""
	if _is_cup(held) and zone == "machine" and cup == null:
		return "클릭: 컵을 추출구 아래에 놓기"
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	var zone := _zone(hit_pos)
	if held == null and zone == "cups":
		Sfx.play_at(self, Sfx.paper(), -14.0, 1.6)
		return {"give": Service.spawn(get_tree(), "cup", body().to_global(Vector3(0.24, size.y * 0.5 + 0.2, 0.05)))}
	if held == null and cup != null and done:
		return {"give": take_cup()}
	if held == null and cup != null and brew_left <= 0.0:
		start_brew()
		return {}
	if _is_cup(held) and zone == "machine" and cup == null:
		place_cup(held as RigidBody3D)
		return {"take": true}
	return {}


func place_cup(c: RigidBody3D) -> void:
	cup = c
	done = false
	hold_item(c, _spot())
	Sfx.play_at(self, Sfx.knock(1800.0, 0.03, 0.3, 0.5), -12.0)


func start_brew() -> void:
	brew_left = float(GameData.section("coffee").get("brew_sec", 5.0))
	var shop := get_tree().get_first_node_in_group("shop")
	if shop != null:
		shop.set("money", int(shop.get("money")) - int(GameData.section("coffee").get("cup_cost", 0)))
	Sfx.play_at(self, Sfx.knock(900.0, 0.02, 0.3, 0.4), -10.0)
	if _hum == null:
		_hum = Sfx.attach_loop(self, Sfx.noise_loop(0.15, 0.6), -18.0, 1.0, "SFX")
	_hum.play()


func net_state() -> Dictionary:
	return {"cup": cup, "brew": snappedf(brew_left, 0.1), "done": done}


func apply_net(d: Dictionary) -> void:
	var c: Variant = d.get("cup")
	cup = c if c is RigidBody3D else null
	brew_left = float(d.get("brew", 0.0))
	done = bool(d.get("done", false))


func take_cup() -> RigidBody3D:
	var c := cup
	cup = null
	done = false
	release_item(c)
	c.freeze = false
	Service.fill_cup(c)
	return c


func _process(delta: float) -> void:
	if cup != null and not is_instance_valid(cup):
		cup = null
		brew_left = 0.0
		done = false
	if brew_left > 0.0:
		brew_left -= delta
		if brew_left <= 0.0:
			done = true
			if _hum != null:
				_hum.stop()
			Sfx.play_at(self, Sfx.tone(1560.0, 0.15, 0.25), -10.0)
	if _text == null:
		return
	if brew_left > 0.0:
		_text.text = "추출 중 %d초" % ceili(brew_left)
	elif done:
		_text.text = "완성!"
	elif cup != null:
		_text.text = "버튼을 누르세요"
	else:
		_text.text = "아메리카노"
