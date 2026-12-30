extends "res://scripts/fixture_logic.gd"
## 주방 벽시계. 가게 시각(shop.gd)에 맞춰 바늘이 돈다.
## 보기만 하는 장식 (하루 마감은 출입문에서).

var _hour: Node3D
var _minute: Node3D


func _ready() -> void:
	_hour = get_parent().get_node_or_null("Model/HourHand") as Node3D
	_minute = get_parent().get_node_or_null("Model/MinuteHand") as Node3D


func get_action(held: Object, _hit_pos: Vector3) -> String:
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null or held != null:
		return ""
	return str(shop.call("clock_text"))


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	return {}


func _process(_delta: float) -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null:
		return
	var m := float(shop.call("clock_minutes"))
	if _hour != null:
		_hour.rotation.z = -TAU * fmod(m / 60.0, 12.0) / 12.0
	if _minute != null:
		_minute.rotation.z = -TAU * fmod(m, 60.0) / 60.0
