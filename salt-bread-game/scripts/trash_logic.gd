extends "res://scripts/fixture_logic.gd"
## 쓰레기통. 볼을 든 채 클릭하면 볼을 비우고, 반죽·빵을 든 채 클릭하면 버린다.
## 빵이 실린 철판이면 빵만 버리고, 남은 예약 상자는 상자째 버린다.

const Sfx := preload("res://scripts/sfx.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")


func _what(item: DoughScript) -> String:
	if item.is_moldy():
		return "곰팡이 핀 빵"
	if item.is_bread():
		return "빵"
	return "반죽"


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held is DoughScript:
		return "클릭: %s 버리기" % _what(held as DoughScript)
	if held is PanScript:
		var n := (held as PanScript).carried_items().size()
		return "클릭: 철판 위 %d개 버리기" % n if n > 0 else ""
	if held != null and (held as Node).get_meta("service_kind", "") == "box":
		return "클릭: 예약 상자 버리기"
	if held != null and held.has_method("clear") and float(held.call("total")) > 0.0:
		return "클릭: 볼 비우기"
	return ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held is DoughScript:
		(held as Node).queue_free()
		Sfx.play_at(self, Sfx.noise_burst(0.3, 0.05), -6.0)
		return {"take": true}
	if held is PanScript:
		for b in (held as PanScript).carried_items():
			(held as PanScript).release_carried(b)
			(b as Node).queue_free()
		Sfx.play_at(self, Sfx.noise_burst(0.4, 0.06), -5.0)
		return {}
	if held != null and (held as Node).get_meta("service_kind", "") == "box":
		var shop := get_tree().get_first_node_in_group("shop")
		if shop != null:
			shop.call("discard_reservation", int((held as Node).get_meta("res_id", -1)))
		(held as Node).queue_free()
		Sfx.play_at(self, Sfx.noise_burst(0.4, 0.06), -5.0)
		return {"take": true}
	if held != null and held.has_method("clear"):
		held.call("clear")
		Sfx.play_at(self, Sfx.noise_burst(0.5, 0.08), -4.0)
	return {}
