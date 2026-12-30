extends Node
## 가게 출입문. 영업이 끝나거나 가게를 닫은 뒤, 안에 손님이 없으면 클릭해 문을 잠그고 하루를 마감(정산)한다.
## 문짝과 문틀 사이 보이지 않는 벽(플레이어가 밖으로 못 나가게)에 meta "logic" 으로 붙는다.


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held != null:
		return ""
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null:
		return ""
	var why := str(shop.call("close_door_reason"))
	if why != "":
		return why
	var n := int(get_tree().get_first_node_in_group("shop").call("dirty_count"))
	return "클릭: 문 잠그고 하루 마감 (정산)" if n == 0 else "클릭: 문 잠그고 하루 마감 · 아직 안 치운 곳 %d군데 (평판이 조금 깎여요)" % n


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var shop := get_tree().get_first_node_in_group("shop")
	if held != null or shop == null or str(shop.call("close_door_reason")) != "":
		return {}
	var door := get_tree().get_first_node_in_group("entrance_door") as Node3D
	if door != null:
		door.rotation.y = 0.0
		Sfx.play_at(door, Sfx.knock(700.0, 0.04, 0.4, 0.6), -6.0)
	shop.call("end_day")
	return {}


const Sfx := preload("res://scripts/sfx.gd")
