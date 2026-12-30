extends "res://scripts/fixture_logic.gd"
## 쓰레기통. 볼을 든 채 클릭하면 볼을 비우고, 반죽을 든 채 클릭하면 반죽을 버린다.

const Sfx := preload("res://scripts/sfx.gd")
const DoughScript := preload("res://scripts/dough_item.gd")


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held is DoughScript:
		return "클릭: 반죽 버리기"
	if held != null and held.has_method("clear") and float(held.call("total")) > 0.0:
		return "클릭: 볼 비우기"
	return ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held is DoughScript:
		(held as Node).queue_free()
		Sfx.play_at(self, Sfx.noise_burst(0.3, 0.05), -6.0)
		return {"take": true}
	if held != null and held.has_method("clear"):
		held.call("clear")
		Sfx.play_at(self, Sfx.noise_burst(0.5, 0.08), -4.0)
	return {}
