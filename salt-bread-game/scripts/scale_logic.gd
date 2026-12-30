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
	if _display != null:
		_display.text = "%d g" % shown
	_last_shown = shown


func has_item(item: Object) -> bool:
	return _on.has(item)


func reading_text() -> String:
	return "%d g" % _last_shown


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 영점 (TARE)" if held == null else ""


func interact(_held: Object, _hit_pos: Vector3) -> Dictionary:
	_tare = _gross
	Sfx.play_at(self, _beep, -6.0)
	get_tree().call_group("tutorial", "on_event", "tare" if not _on.is_empty() else "tare_empty")
	return {}
