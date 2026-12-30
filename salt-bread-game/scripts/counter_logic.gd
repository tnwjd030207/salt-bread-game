extends "res://scripts/fixture_logic.gd"
## 계산대. 맨 앞 손님이 기다리고 있으면 클릭해서 계산한다. 화면에 금액이 뜬다.

const Props := preload("res://scripts/props.gd")

var _screen: Label3D


func _ready() -> void:
	_screen = get_parent().find_child("Screen", true, false) as Label3D


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if held != null:
		return ""
	var c := _front()
	if c == null:
		return ""
	var count := int(c.call("bread_count"))
	return "클릭: 계산하기 (%d개 · %s원)" % [count, Props.money_text(int(c.call("total_price")))]


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	var shop := _shop()
	if shop != null and _front() != null:
		shop.call("checkout")
	return {}


func _process(_delta: float) -> void:
	if _screen == null:
		return
	var c := _front()
	_screen.text = Props.money_text(int(c.call("total_price"))) if c != null else "0"


func _front() -> Node:
	var shop := _shop()
	if shop == null:
		return null
	var c: Variant = shop.call("front_customer_ready")
	return c as Node


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")
