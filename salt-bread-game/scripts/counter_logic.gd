extends "res://scripts/fixture_logic.gd"
## 계산대. 왼쪽부터 종이봉투 더미 · 접시 더미 · 계산기.
##   - 계산기: 맨 앞 손님이 기다리고 있으면 클릭해서 계산 (화면에 금액)
##   - 봉투 더미: 계산을 마친 포장 손님의 빵을 종이로 싸서 봉투에 담아 손에 든다 → 손님을 클릭해 건넴
##   - 접시 더미: 매장 손님의 빵을 접시에 담아 든다
## 다른 데를 눌러도 할 일이 하나뿐이면 그걸 한다.

const Props := preload("res://scripts/props.gd")
const Service := preload("res://scripts/service.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _screen: Label3D


func _ready() -> void:
	_screen = get_parent().find_child("Screen", true, false) as Label3D


func _zone(hit_pos: Vector3) -> String:
	var x := body().to_local(hit_pos).x
	if x < -0.23:
		return "bag"
	if x < 0.08:
		return "plate"
	return "register"


## 이 자리를 눌렀을 때 할 일 (bag / plate / register / "")
func _task(held: Object, hit_pos: Vector3) -> String:
	if held != null:
		return ""
	var shop := _shop()
	if shop == null:
		return ""
	var zone := _zone(hit_pos)
	var can := {
		"bag": not shop.call("waiting_for", "bag").is_empty(),
		"plate": not shop.call("waiting_for", "plate").is_empty(),
		"register": _front() != null,
	}
	if bool(can[zone]):
		return zone
	for k in ["register", "bag", "plate"]:
		if bool(can[k]):
			return k
	return ""


func get_action(held: Object, hit_pos: Vector3) -> String:
	match _task(held, hit_pos):
		"register":
			var c := _front()
			return "클릭: 계산하기 (%s · %s원)" % [str(c.call("receipt_text")), Props.money_text(int(c.call("total_price")))]
		"bag":
			var cb: Node = _shop().call("waiting_for", "bag")[0]
			return "클릭: 빵 %d개 종이로 포장하기" % (cb.get("breads") as Array).size()
		"plate":
			var cp: Node = _shop().call("waiting_for", "plate")[0]
			return "클릭: 빵 %d개 접시에 담기" % (cp.get("breads") as Array).size()
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	var shop := _shop()
	match _task(held, hit_pos):
		"register":
			shop.call("checkout")
		"bag", "plate":
			var kind := _task(held, hit_pos)
			var c: Node = shop.call("waiting_for", kind)[0]
			var x := -0.38 if kind == "bag" else -0.08
			var at := body().to_global(Vector3(x, size.y * 0.5 + 0.15, -0.05))
			var item := Service.spawn(get_tree(), kind, at, c)
			Sfx.play_at(self, Sfx.paper(), -6.0, 1.0 if kind == "bag" else 1.3)
			if kind == "plate":
				Sfx.play_at(self, Sfx.knock(2600.0, 0.05, 0.25, 0.3), -14.0)
			return {"give": item}
	return {}


func _process(_delta: float) -> void:
	if _screen == null:
		return
	var c := _front()
	_screen.text = Props.money_text(int(c.call("total_price"))) if c != null else "0"


func _front() -> Node:
	var shop := _shop()
	if shop == null:
		return null
	var c: Variant = shop.call("front_customer_ready")
	return c as Node


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")
