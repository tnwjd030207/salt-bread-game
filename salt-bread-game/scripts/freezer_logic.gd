extends "res://scripts/fixture_logic.gd"
## 냉동실 (사야 놓임). 성형을 마친(끝까지 만) 굽기 전 반죽을 든 채 클릭하면 넣어 두고,
## 빈손으로 클릭하면 하나씩 꺼낸다. 넣어 둔 반죽은 저장돼서 다음 날에도 꺼낼 수 있다.

const DoughScript := preload("res://scripts/dough_item.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _count_label: Label3D


func _ready() -> void:
	_count_label = get_parent().find_child("FreezerCount", true, false) as Label3D


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")


func _can_store(held: Object) -> bool:
	return held is DoughScript and (held as DoughScript).rolled and (held as DoughScript).baked_sec <= 0.0


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if _can_store(held):
		var player := get_tree().current_scene.get_node_or_null("Player")
		var n := 1 + ((player.get("_stack") as Array).size() if player != null and player.get("_stack") is Array else 0)
		return "클릭: 냉동실에 넣기" if n <= 1 else "클릭: 냉동실에 %d개 넣기 (내일 구워서 팔아요)" % n
	if held == null and _shop() != null and not (_shop().get("freezer") as Array).is_empty():
		return "클릭: 냉동 반죽 꺼내기 (%d개 남음)" % (_shop().get("freezer") as Array).size()
	return ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var shop := _shop()
	if shop == null:
		return {}
	if _can_store(held):
		shop.call("freeze_dough", (held as DoughScript).freeze_data())
		(held as Node).queue_free()
		# 같이 든 성형 반죽(최대 12개)도 한 번에
		var player := get_tree().current_scene.get_node_or_null("Player")
		if player != null and player.get("_stack") is Array:
			for d in (player.get("_stack") as Array):
				if is_instance_valid(d) and _can_store(d):
					shop.call("freeze_dough", (d as DoughScript).freeze_data())
					(d as Node).queue_free()
			(player.get("_stack") as Array).clear()
		_door_sound()
		return {"take": true}
	if held == null:
		var data: Dictionary = shop.call("take_frozen")
		if data.is_empty():
			return {}
		var at := body().to_global(Vector3(0, size.y * 0.5 + 0.08, 0))
		var d: RigidBody3D = DoughScript.spawn(get_tree().current_scene, data, at)
		d.call("thaw", data)
		_door_sound()
		return {"give": d}
	return {}


func _door_sound() -> void:
	Sfx.play_at(self, Sfx.noise_burst(0.3, 0.05, 0.6), -10.0, 0.7)
	Sfx.play_at(self, Sfx.knock(300.0, 0.06, 0.4, 0.5), -12.0)


func _process(_delta: float) -> void:
	if _count_label == null or _shop() == null:
		return
	var n := (_shop().get("freezer") as Array).size()
	_count_label.text = "반죽 %d개" % n if n > 0 else "비어 있음"
