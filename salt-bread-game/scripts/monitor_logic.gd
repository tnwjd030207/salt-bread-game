extends "res://scripts/fixture_logic.gd"
## 계산대 위 모니터 (사야 놓임). 클릭하면 모니터 화면(예약 주문·광고·알바·리뷰)을 연다.

const PanelScript := preload("res://scripts/monitor_panel.gd")

var _text: Label3D


func _ready() -> void:
	_text = get_parent().find_child("MonitorText", true, false) as Label3D


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 모니터 보기 (예약·광고·알바·리뷰)" if held == null else ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	if preload("res://scripts/net.gd").open_remote_panel(get_tree(), "monitor"):
		return {}  # 같이 하는 사람 화면에 모니터 창 (바꾸는 일은 방장 규칙대로)
	var p := PanelScript.new()
	get_tree().current_scene.add_child(p)
	return {}


func _process(_delta: float) -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	if _text == null or shop == null:
		return
	var fresh := 0
	for r in shop.get("reservations"):
		if str(r.get("status", "")) == "new":
			fresh += 1
	_text.text = "새 예약 %d건!" % fresh if fresh > 0 else "모니터"
	_text.modulate = Color("#ffd27a") if fresh > 0 else Color("#9fd4ff")
