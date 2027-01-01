extends "res://scripts/fixture_logic.gd"
## 저울. 판 위에 놓인 물건의 무게를 표시한다. 클릭하면 영점(TARE).
## 저울을 보거나 저울 위 물건을 보면 화면에도 숫자를 크게 띄운다 (player.gd → reading_text).

const ItemScript := preload("res://scripts/pickable_item.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _display: Label3D
var _tare := 0.0
var _gross := 0.0
var _beep: AudioStream
var _on: Array = []
var _last_shown := 0
var _net_shown := 0  ## 들어온 사람: 방장 저울이 보여 주는 숫자 (방장 기준으로 같게)


func _ready() -> void:
	add_to_group("scale")
	_display = get_parent().find_child("Display", true, false) as Label3D
	_beep = Sfx.tone(2400.0, 0.09, 0.25)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var b := body()
	var top := size.y * 0.5
	var half := Vector2(size.x * 0.5 - 0.01, size.z * 0.5 - 0.01)
	var total := 0.0
	_on.clear()
	for node in get_tree().get_nodes_in_group("items"):
		var item := node as ItemScript
		if item == null or item.is_held:
			continue
		var local := b.to_local(item.global_position)
		if absf(local.x) > half.x or absf(local.z) > half.y:
			continue
		var bottom := local.y - item.vertical_half_extent()
		if absf(bottom - top) < 0.025:
			total += item.weight_grams()
			_on.append(item)
	_gross = total
	var shown := roundi(_gross - _tare)
	if net_view_only():
		shown = _net_shown  # 영점·무게는 방장 저울 기준 (누가 영점을 눌러도 두 화면이 같게)
	if _display != null:
		_display.text = "%d g" % shown
	_last_shown = shown


func has_item(item: Object) -> bool:
	return _on.has(item)


func reading_text() -> String:
	return "%d g" % _last_shown


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 영점 (TARE)" if held == null else ""


## 멀티: 방장 저울의 표시 숫자를 친구 화면에
func net_state() -> Dictionary:
	return {"w": _last_shown}


func apply_net(d: Dictionary) -> void:
	var w := int(d.get("w", _net_shown))
	if w != _net_shown and absi(w) <= 1 and absi(_net_shown) > 1:
		Sfx.play_at(self, _beep, -6.0)  # 상대가 영점을 누름
	_net_shown = w


func interact(_held: Object, _hit_pos: Vector3) -> Dictionary:
	_tare = _gross
	Sfx.play_at(self, _beep, -6.0)
	get_tree().call_group("tutorial", "on_event", "tare" if not _on.is_empty() else "tare_empty")
	return {}
