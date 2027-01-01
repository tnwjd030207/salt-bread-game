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
	if preload("res://scripts/net.gd").acting_remote(get_tree()):
		return "하루 마감은 방장이 해요"
	var n := int(get_tree().get_first_node_in_group("shop").call("dirty_count"))
	return "클릭: 문 잠그고 하루 마감 (정산)" if n == 0 else "클릭: 문 잠그고 하루 마감 · 아직 안 치운 곳 %d군데 (평판이 조금 깎여요)" % n


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var shop := get_tree().get_first_node_in_group("shop")
	if held != null or shop == null or str(shop.call("close_door_reason")) != "":
		return {}
	if preload("res://scripts/net.gd").acting_remote(get_tree()):
		return {}  # 친구가 누른 건 방장 화면에서 대신 하는 중: 하루 마감은 방장만
	if get_tree().get_first_node_in_group("modal") != null:
		return {}
	# 한 번 더 묻기 (실수로 눌러 하루가 끝나지 않게)
	var n := int(shop.call("dirty_count"))
	var dlg := preload("res://scripts/confirm_dialog.gd").new()
	dlg.title = "오늘 영업을 마칠까요?"
	dlg.text = "문을 잠그고 하루를 정산해요. 정산한 뒤에는 오늘로 돌아갈 수 없어요." + ("\n아직 안 치운 곳이 %d군데 있어요 (평판이 조금 깎여요)" % n if n > 0 else "")
	dlg.yes_text = "문 잠그고 정산하기"
	dlg.no_text = "아직이요"
	dlg.on_yes = func() -> void: _close_day(shop)
	get_tree().current_scene.add_child(dlg)
	return {}


func _close_day(shop: Node) -> void:
	if not is_instance_valid(shop) or str(shop.call("close_door_reason")) != "":
		return
	var door := get_tree().get_first_node_in_group("entrance_door") as Node3D
	if door != null:
		door.rotation.y = 0.0
		Sfx.play_at(door, Sfx.knock(700.0, 0.04, 0.4, 0.6), -6.0)
	shop.call("end_day")


const Sfx := preload("res://scripts/sfx.gd")
