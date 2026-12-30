extends "res://scripts/fixture_logic.gd"
## 저울. 판 위에 놓인 물건의 무게를 표시한다. 클릭하면 영점(TARE).

const ItemScript := preload("res://scripts/pickable_item.gd")
const Sfx := preload("res://scripts/sfx.gd")

var _display: Label3D
var _tare := 0.0
var _gross := 0.0
var _beep: AudioStream


func _ready() -> void:
	_display = get_parent().get_node_or_null("Model/Display") as Label3D
	_beep = Sfx.tone(2400.0, 0.09, 0.25)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var b := body()
	var top := size.y * 0.5
	var half := Vector2(size.x * 0.5 - 0.01, size.z * 0.5 - 0.01)
	var total := 0.0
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
	_gross = total
	if _display != null:
		_display.text = "%d g" % roundi(_gross - _tare)


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 영점 (TARE)" if held == null else ""


func interact(_held: Object, _hit_pos: Vector3) -> Dictionary:
	_tare = _gross
	Sfx.play_at(self, _beep, -6.0)
	return {}
