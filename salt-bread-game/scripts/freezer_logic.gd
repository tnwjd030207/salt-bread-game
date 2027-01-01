extends "res://scripts/fixture_logic.gd"
## 냉동실 (사야 놓임). 성형을 마친(끝까지 만) 굽기 전 반죽을 든 채 클릭하면 넣어 두고,
## 빈손으로 클릭하면 하나씩 꺼낸다. 넣어 둔 반죽은 저장돼서 다음 날에도 꺼낼 수 있다.
## 뚜껑은 비었든 찼든 클릭해서 여닫는다. 열려 있을 때 윗면(안쪽)을 클릭하면 넣기/꺼내기, 앞면을 클릭하면 닫기.

const DoughScript := preload("res://scripts/dough_item.gd")
const Sfx := preload("res://scripts/sfx.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const PickerScript := preload("res://scripts/freezer_picker.gd")
const NetScript := preload("res://scripts/net.gd")
const Service := preload("res://scripts/service.gd")

var _count_label: Label3D
var _lid: Node3D
var _open := false
var _tween: Tween


func _ready() -> void:
	_count_label = get_parent().find_child("FreezerCount", true, false) as Label3D
	_lid = get_parent().find_child("FreezerLid", true, false) as Node3D


## 윗면(안쪽)을 겨눴는지 (아니면 앞면·옆면)
func _aim_top(hit_pos: Vector3) -> bool:
	return body().to_local(hit_pos).y > size.y * 0.5 - 0.03


func _set_open(open: bool) -> void:
	_open = open
	_door_sound()
	if _lid == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_lid, "rotation:x", deg_to_rad(-100.0) if open else 0.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")


func _can_store(held: Object) -> bool:
	return held is DoughScript and (held as DoughScript).rolled and (held as DoughScript).baked_sec <= 0.0


## 든 철판 위의 성형 반죽 (굽기 전, 끝까지 만 것)
func _pan_doughs(held: Object) -> Array:
	var out: Array = []
	if not (held is PanScript):
		return out
	var pool: Array = (held as PanScript).carried_items() + (held as PanScript).items_on_top()
	for o in pool:
		if is_instance_valid(o) and _can_store(o) and not out.has(o):
			out.append(o)
	return out


func _usable(held: Object) -> bool:
	return held == null or _can_store(held) or not _pan_doughs(held).is_empty()


func get_action(held: Object, _hit_pos: Vector3) -> String:
	if not _open:
		return "클릭: 냉동실 열기" if _usable(held) else ""
	if not _aim_top(_hit_pos):
		return "클릭: 냉동실 닫기" if _usable(held) else ""
	var on_pan := _pan_doughs(held)
	if not on_pan.is_empty():
		return "클릭: 철판의 성형 반죽 %d개 냉동실에 넣기 (내일 구워서 팔아요)" % on_pan.size()
	if _can_store(held):
		var player := NetScript.acting_player(get_tree())
		var n := 1 + ((player.get("_stack") as Array).size() if player != null and player.get("_stack") is Array else 0)
		return "클릭: 냉동실에 넣기" if n <= 1 else "클릭: 냉동실에 %d개 넣기 (내일 구워서 팔아요)" % n
	if held == null and _shop() != null and not (_shop().get("freezer") as Array).is_empty():
		return "클릭: 냉동 반죽 꺼내기 (%s) · 앞면 클릭: 닫기" % Service.kinds_text(_shop().get("freezer") as Array)
	if held == null:
		return "비어 있어요 · 클릭: 냉동실 닫기"
	return ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var shop := _shop()
	if shop == null:
		return {}
	if not _usable(held):
		return {}
	if not _open:
		_set_open(true)
		return {}
	if not _aim_top(_hit_pos) or (held == null and (shop.get("freezer") as Array).is_empty()):
		_set_open(false)
		return {}
	var on_pan := _pan_doughs(held)
	if not on_pan.is_empty():
		# 철판째: 위에 올린 성형 반죽을 한 번에 넣는다 (철판은 손에 그대로)
		for d in on_pan:
			(held as PanScript).release_carried(d)
			shop.call("freeze_dough", (d as DoughScript).freeze_data())
			(d as Node).queue_free()
		Sfx.play_at(self, Sfx.noise_burst(0.2, 0.05, 0.5), -10.0)
		hud_toast("냉동실에 %d개 넣었어요" % on_pan.size())
		return {}
	if _can_store(held):
		shop.call("freeze_dough", (held as DoughScript).freeze_data())
		(held as Node).queue_free()
		# 같이 든 성형 반죽(최대 12개)도 한 번에
		var player := NetScript.acting_player(get_tree())
		if player != null and player.get("_stack") is Array:
			for d in (player.get("_stack") as Array):
				if is_instance_valid(d) and _can_store(d):
					shop.call("freeze_dough", (d as DoughScript).freeze_data())
					(d as Node).queue_free()
			(player.get("_stack") as Array).clear()
		Sfx.play_at(self, Sfx.noise_burst(0.12, 0.05, 0.5), -12.0)
		return {"take": true}
	if held == null:
		var fz: Array = shop.get("freezer")
		if fz.size() == 1:
			var data: Dictionary = shop.call("take_frozen")
			Sfx.play_at(self, Sfx.noise_burst(0.12, 0.05, 0.5), -12.0)
			return {"give": _spawn(data)}
		# 여러 개: 종류마다 몇 개 꺼낼지 고르는 창
		if NetScript.acting_remote(get_tree()):
			# 친구 동작: 고르는 창은 친구 화면에 (고른 걸 받아서 take_selected)
			var h: Variant = get_tree().get_meta("net_acting_hud")
			if h is Node and is_instance_valid(h):
				(h as Node).get("sync").call("send_to_guest", int((h as Node).get("peer_id")), {"k": "freezer_picker"})
			return {}
		var picker := PickerScript.new()
		picker.freezer_logic = self
		get_tree().current_scene.add_child(picker)
		return {}
	return {}


func _spawn(data: Dictionary) -> RigidBody3D:
	var at := body().to_global(Vector3(0, size.y * 0.5 + 0.08, 0))
	var d: RigidBody3D = DoughScript.spawn(get_tree().current_scene, data, at)
	d.call("thaw", data)
	return d


## 꺼내기 창에서 고른 대로 꺼내서 한꺼번에 손에 든다 {종류 id: 개수}
func take_selected(pick: Dictionary) -> void:
	if net_view_only():
		# 들어온 사람: 방장 화면에서 꺼내서 내 (보이지 않는) 손에
		var sync := get_tree().current_scene.get_node_or_null("NetSync")
		if sync != null:
			sync.call("send_action", {"e": "freezer_pick", "pick": pick})
		return
	var shop := _shop()
	var player := NetScript.acting_player(get_tree())
	if shop == null or player == null or player.get("held") != null:
		return
	var fz: Array = shop.get("freezer")
	var taken: Array = []
	for kind in pick:
		var want := int(pick[kind])
		var i := fz.size() - 1
		while want > 0 and i >= 0:
			if Service.kind_of(fz[i]) == str(kind):
				taken.append(fz[i])
				fz.remove_at(i)
				want -= 1
			i -= 1
	if taken.is_empty():
		return
	var first := _spawn(taken[0])
	player.call("_try_pick", first)
	for k in range(1, taken.size()):
		player.call("_stack_add", _spawn(taken[k]))
	Sfx.play_at(self, Sfx.noise_burst(0.15, 0.05, 0.5), -12.0)
	hud_toast("냉동 반죽 %d개 꺼냈어요 (%s) · 철판을 클릭해 한 번에 놓아요" % [taken.size(), Service.kinds_text(taken)])


func net_state() -> Dictionary:
	return {"open": _open}


func apply_net(d: Dictionary) -> void:
	if bool(d.get("open", false)) != _open:
		_set_open(bool(d.get("open", false)))


func _door_sound() -> void:
	Sfx.play_at(self, Sfx.noise_burst(0.3, 0.05, 0.6), -10.0, 0.7)
	Sfx.play_at(self, Sfx.knock(300.0, 0.06, 0.4, 0.5), -12.0)


func _process(_delta: float) -> void:
	if _count_label == null or _shop() == null:
		return
	var n := (_shop().get("freezer") as Array).size()
	_count_label.text = "반죽 %d개" % n if n > 0 else "비어 있음"
