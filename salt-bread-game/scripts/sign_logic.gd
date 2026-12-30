extends "res://scripts/fixture_logic.gd"
## 영업 팻말. 클릭하면 가게를 열고 닫는다 (열려 있을 때만 손님이 온다).

const Sfx := preload("res://scripts/sfx.gd")


func _ready() -> void:
	_refresh.call_deferred()


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held != null:
		return ""
	return "클릭: 가게 닫기" if _is_open() else "클릭: 가게 열기 (손님이 와요)"


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	var shop := get_tree().get_first_node_in_group("shop")
	if shop != null:
		shop.call("set_open", not _is_open())
	Sfx.play_at(self, Sfx.noise_burst(0.08, 0.02, 0.4), -8.0)
	_refresh()
	return {}


func _is_open() -> bool:
	var shop := get_tree().get_first_node_in_group("shop")
	return shop != null and bool(shop.get("is_open"))


func _refresh() -> void:
	var neon: Dictionary = GameData.section("hall").get("neon", {})
	var text := str(neon.get("text", "영업 중")) if _is_open() else str(neon.get("closed_text", "준비 중"))
	var color := Color("#ffd27a") if _is_open() else Color("#f2efe6")
	for path in ["Model/SignFront", "Model/SignBack"]:
		var l := get_parent().get_node_or_null(path) as Label3D
		if l != null:
			l.text = text
			l.modulate = color
