extends "res://scripts/fixture_logic.gd"
## 작업대. 발효를 마친 반죽이 든 볼을 든 채 윗면을 클릭하면 반죽을 꺼내 놓는다.
## 발효 전 반죽은 꺼내지 않는다 (볼을 그냥 내려놓음) — 실수로 쏟는 것을 막기 위해.

const BowlScript := preload("res://scripts/bowl_item.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const Sfx := preload("res://scripts/sfx.gd")


func get_action(held: Object, hit_pos: Vector3) -> String:
	if _can_dump(held) and _on_top(hit_pos):
		return "클릭: 반죽 꺼내 놓기"
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	if not _can_dump(held) or not _on_top(hit_pos):
		return {}
	var d := (held as BowlScript).take_dough()
	var top := body().to_global(Vector3(0, size.y * 0.5, 0)).y
	var dough: Node3D = DoughScript.spawn(get_tree().current_scene, d, Vector3(hit_pos.x, top, hit_pos.z))
	# 저울 같은 기구나 다른 물건과 겹치지 않는 빈자리로 (겹치면 기구 밑으로 빠져 사라짐)
	var player := preload("res://scripts/net.gd").acting_player(get_tree())
	if player != null and dough != null:
		player.call_deferred("place_free", dough)
	Sfx.play_at(self, Sfx.noise_burst(0.2, 0.04, 0.8), -4.0)
	return {}


func _can_dump(held: Object) -> bool:
	if not (held is BowlScript):
		return false
	var bowl := held as BowlScript
	var min_proof := float(GameData.section("process").get("dump_min_proof", 0.3))
	return bowl.has_dough() and bowl.proof >= min_proof


func _on_top(hit_pos: Vector3) -> bool:
	return body().to_local(hit_pos).y > size.y * 0.5 - 0.01
