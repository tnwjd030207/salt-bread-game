extends "res://scripts/fixture_logic.gd"
## 주방 벽시계. 가게 시각(shop.gd)에 맞춰 바늘이 돈다.
## 마감 시간(20:00 이후)에 클릭하면 하루를 마감하고 정산 화면을 연다.

var _hour: Node3D
var _minute: Node3D


func _ready() -> void:
	_hour = get_parent().get_node_or_null("Model/HourHand") as Node3D
	_minute = get_parent().get_node_or_null("Model/MinuteHand") as Node3D


func get_action(held: Object, _hit_pos: Vector3) -> String:
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null or held != null:
		return ""
	var time := str(shop.call("clock_text"))
	if str(shop.get("phase")) == "cleanup":
		return "%s · 클릭: 하루 마감하고 정산" % time
	return time


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var shop := get_tree().get_first_node_in_group("shop")
	if held == null and shop != null and str(shop.get("phase")) == "cleanup":
		shop.call("end_day")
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
