extends "res://scripts/fixture_logic.gd"
## 팬 랙. 철판을 들고 클릭하면 겨눈 높이에서 가까운 빈 레일에 끼우고, 빈손으로 클릭하면 겨눈 높이의 철판을 꺼낸다.
## 철판 위에 빵·반죽이 있으면 같이 들어가고 같이 나온다 (식힘 선반으로도 씀).
## 처음에 랙 근처에 놓인 철판(기본 2개, 산 철판)은 알아서 레일에 꽂힌다.

const PanScript := preload("res://scripts/pan_item.gd")
const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")

## 레일마다 꽂힌 철판 (없으면 null)
var slots: Array = []
var _rails: Array[float] = []


func _ready() -> void:
	_rails = Props.pan_rack_rails(size)
	for i in _rails.size():
		slots.append(null)
	_rack_nearby_pans.call_deferred()


## 랙 위·근처에 있는 철판을 가운데 높이 레일부터 꽂는다
func _rack_nearby_pans() -> void:
	var order := [3, 2, 4, 1, 5, 0, 6]
	for n in get_tree().get_nodes_in_group("items"):
		if not (n is PanScript) or bool(n.get("is_held")) or n.get("holder") != null:
			continue
		if (n as Node3D).global_position.distance_to(body().global_position) > 0.9:
			continue
		for i in order:
			if i < slots.size() and slots[i] == null:
				_put(n as PanScript, i)
				break


func _seat(i: int, pan: PanScript) -> Transform3D:
	var y := _rails[i] + float(pan.half_extents.y)
	# 랙 앞쪽(+Z)으로 조금 빼서 꺼내기 쉽게
	return Transform3D(Basis.IDENTITY, Vector3(0, y, 0.18))


func _put(pan: PanScript, i: int) -> void:
	pan.call("_gather")  # 위에 놓인 빵·반죽도 같이 실어 들어감
	slots[i] = pan
	hold_item(pan, _seat(i, pan))


## 겨눈 높이(기구 기준 y)에서 가장 가까운 빈 레일 / 찬 레일
func _nearest(hit_pos: Vector3, want_filled: bool) -> int:
	var y := body().to_local(hit_pos).y
	var best := -1
	var best_d := INF
	for i in slots.size():
		if slots[i] != null and not is_instance_valid(slots[i]):
			slots[i] = null
		if (slots[i] != null) != want_filled:
			continue
		var d := absf(_rails[i] - y)
		if d < best_d:
			best_d = d
			best = i
	return best


## 랙 맨 위 판을 겨눴는지 (맨 위 레일보다 확실히 위): 그땐 꽂지 않고 위에 올려놓음
func _on_top(hit_pos: Vector3) -> bool:
	return body().to_local(hit_pos).y > _rails[_rails.size() - 1] + 0.08


func get_action(held: Object, hit_pos: Vector3) -> String:
	if held is PanScript:
		if _on_top(hit_pos):
			return ""  # 보통 내려놓기 (랙 위에 올려놓음)
		var n := (held as PanScript).carried_items().size()
		if _nearest(hit_pos, false) < 0:
			return "팬 랙이 꽉 찼어요 · 맨 위를 겨누면 위에 올려놓아요"
		return "클릭: 철판 꽂기" + (" (빵 %d개 같이)" % n if n > 0 else "") + " · 맨 위를 겨누면 위에 올려놓기"
	if held == null:
		var i := _nearest(hit_pos, true)
		if i < 0:
			return "팬 랙 · 철판이 없어요"
		var on := (slots[i] as PanScript).items_on_top().size()
		return "클릭: 철판 꺼내기" + (" (위에 %d개)" % on if on > 0 else "") + " · 철판 %d개" % _count()
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	if held is PanScript:
		var i := _nearest(hit_pos, false)
		if i < 0 or _on_top(hit_pos):
			return {}
		_put(held as PanScript, i)
		Sfx.play_at(self, Sfx.knock(1900.0, 0.04, 0.35, 0.5), -10.0)
		return {"take": true}
	if held == null:
		var i := _nearest(hit_pos, true)
		if i < 0:
			return {}
		var pan: PanScript = slots[i]
		slots[i] = null
		release_item(pan)
		Sfx.play_at(self, Sfx.knock(1700.0, 0.04, 0.3, 0.5), -12.0)
		return {"give": pan}
	return {}


func _count() -> int:
	var c := 0
	for s in slots:
		if s != null and is_instance_valid(s):
			c += 1
	return c
