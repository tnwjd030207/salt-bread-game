extends "res://scripts/fixture_logic.gd"
## 예약 선반 (모니터를 사면 생김). 칸 하나에 오늘 찾으러 오는 예약 주문 상자 하나.
## 하루가 시작되면 오늘 예약마다 이름표 붙은 상자를 칸에 놓는다 (단체는 큰 상자).
## 상자에 빵을 담고(reserve_box_logic.gd), 손님이 오면 상자를 들고 가서 건넨다.

const BoxLogic := preload("res://scripts/reserve_box_logic.gd")
const Props := preload("res://scripts/props.gd")

var _boxes: Dictionary = {}  ## 칸 번호 -> 상자


func _ready() -> void:
	add_to_group("reserve_shelf")
	_spawn_boxes.call_deferred()


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")


## 칸 자리 (선반 기준): 아래·위 두 단에 두 칸씩
func slot_xform(i: int) -> Transform3D:
	var row := i / 2
	var col := i % 2
	var y := -size.y * 0.5 + 0.06 + float(row) * 0.56
	return Transform3D(Basis.IDENTITY, Vector3((float(col) - 0.5) * size.x * 0.48, y, 0.02))


func _spawn_boxes() -> void:
	var shop := _shop()
	if shop == null:
		return
	var n := int(shop.call("reserve_slots"))
	_refresh_slot_cards(n)
	var i := 0
	for r in shop.call("todays_reservations"):
		if i >= n:
			break
		var box := BoxLogic.make_box(get_tree(), r as Dictionary)
		_boxes[i] = box
		_seat(box, i)
		i += 1
	# 어제 못 건넨 남은 상자 (빵이 상해 감): 남은 칸, 모자라면 맨 윗단에
	for r in shop.call("leftover_boxes"):
		var box := BoxLogic.make_box(get_tree(), r as Dictionary)
		_boxes[i] = box
		_seat(box, i if i < n else mini(4 + (i - n), 5))
		i += 1


func _seat(box: RigidBody3D, i: int) -> void:
	var t := slot_xform(i)
	var half := float((box.get("half_extents") as Vector3).y)
	t.origin.y += half
	hold_item(box, t)


## 칸 앞 작은 카드: 쓸 수 있는 칸은 "예약 칸", 못 쓰는 칸은 "칸 사기"
func _refresh_slot_cards(n: int) -> void:
	var model := get_parent().get_node_or_null("Model")
	if model == null:
		return
	for i in 4:
		var card := model.find_child("SlotCard%d" % i, true, false) as Label3D
		if card != null:
			card.text = "예약 칸 %d" % (i + 1) if i < n else "칸 사기 (기구)"
			card.modulate = Color("#4a3020") if i < n else Color("#9a9080")


func get_action(held: Object, hit_pos: Vector3) -> String:
	if held != null and (held as Node).get_meta("service_kind", "") == "box":
		return "클릭: 상자를 선반에 두기"
	var shop := _shop()
	if held == null and shop != null and (shop.call("todays_reservations") as Array).is_empty():
		return "오늘 찾으러 오는 예약이 없어요 (예약은 전날 모니터에서 받아요)"
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	if held != null and (held as Node).get_meta("service_kind", "") == "box":
		var n := int(_shop().call("reserve_slots"))
		for i in n:
			if not _boxes.has(i) or not is_instance_valid(_boxes[i]) or _boxes[i] == held:
				_boxes[i] = held
				_seat(held as RigidBody3D, i)
				return {"take": true}
		hud_toast("선반에 빈 칸이 없어요")
	return {}


func release_item(item: RigidBody3D) -> void:
	super.release_item(item)
	for k in _boxes.keys():
		if _boxes[k] == item:
			_boxes.erase(k)
