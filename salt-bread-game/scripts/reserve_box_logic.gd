extends Node
## 예약 상자 하나 (= 예약 주문 하나). 물건(상자)의 meta "logic" 으로 붙는다.
## 빵(또는 빵이 놓인 철판)을 들고 클릭하면 담기고, 다 차면 주문이 준비됨(ready).
## 손님이 오면 상자를 들고 가서 건넨다 (meta service_kind "box", res_id).

const DoughScript := preload("res://scripts/dough_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")

var res_id := 0
var box: RigidBody3D
var _tag: Label3D


static func make_box(tree: SceneTree, r: Dictionary) -> RigidBody3D:
	var big := str(r.get("kind", "")) == "group"
	var size := Vector3(0.42, 0.2, 0.28) if big else Vector3(0.3, 0.14, 0.22)
	var spec := {"id": "res_box_%d" % int(r.get("id", 0)), "name": "예약 상자", "model": "reserve_box", "size": [size.x, size.y, size.z],
		"position": [0, -5, 0], "mass": 0.4, "anchor": false}
	var item: RigidBody3D = tree.current_scene.call("_build_item", spec)
	item.set("has_home", false)
	item.set_meta("service_kind", "box")
	item.set_meta("res_id", int(r.get("id", 0)))
	var logic: Node = (load("res://scripts/reserve_box_logic.gd") as GDScript).new()
	logic.set("res_id", int(r.get("id", 0)))
	logic.set("box", item)
	item.add_child(logic)
	item.set_meta("logic", logic)
	return item


func _ready() -> void:
	_tag = Label3D.new()
	_tag.font_size = 40
	_tag.pixel_size = 0.0006
	_tag.outline_size = 0
	_tag.modulate = Color("#2a2018")
	var he: Vector3 = box.get("half_extents")
	_tag.position = Vector3(0, 0, he.z + 0.002)
	_tag.width = float(he.x * 2.0 - 0.02) / 0.0006
	_tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_tag)
	_refresh()


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")


func _res() -> Dictionary:
	var shop := _shop()
	return shop.call("reservation", res_id) if shop != null else {}


func _refresh() -> void:
	var r := _res()
	if r.is_empty() or _tag == null:
		return
	if str(r.get("status", "")) == "leftover":
		var worst := _worst_age(r)
		var state := "상한 빵" if worst >= int(GameData.section("spoilage").get("mold_days", 2)) else "딱딱해진 빵"
		_tag.text = "%s (못 건넨 상자)\n%s %d개\n쓰레기통에 버려요" % [str(r.get("name", "")), state, (r.get("breads", []) as Array).size()]
		_tag.modulate = Color("#7a2a1a")
		box.set("display_name", "남은 예약 상자 (%s)" % state)
		if worst >= int(GameData.section("spoilage").get("mold_days", 2)) and _flies.is_empty():
			_add_flies()
		return
	var have := (r.get("breads", []) as Array).size()
	var shop := _shop()
	_tag.text = "%s\n%s %d개\n%s · %s\n%d / %d 담음" % [str(r.get("name", "")), str(GameData.recipe(str(r.get("recipe", ""))).get("name", "")),
		int(r.get("count", 0)), str(shop.call("res_request_text", r)), str(shop.call("time_text", float(r.get("pickup_min", 0)))), have, int(r.get("count", 0))]
	box.set("display_name", "예약 상자 (%s · %d/%d)" % [str(r.get("name", "")), have, int(r.get("count", 0))])


## 이 빵을 담을 수 있는지. 안 되면 이유
func _why_not(bread: Object, r: Dictionary) -> String:
	if not (bread is DoughScript) or not (bread as DoughScript).is_bread():
		return "구운 빵만 담아요"
	if (r.get("breads", []) as Array).size() >= int(r.get("count", 0)):
		return "상자가 다 찼어요"
	# 종류가 맞아야 (치즈·소시지는 속재료, 명란은 다 바른 빵, 먹물·초코는 반죽)
	var want := str(r.get("recipe", ""))
	if want == "":
		want = "plain_salt_bread"
	var got := preload("res://scripts/service.gd").kind_of((bread as DoughScript).bread_info())
	if got != want:
		if want == "mentaiko_salt_bread" and (bread as DoughScript).can_brush():
			return "명란버터를 붓으로 다 발라야 해요"
		return "이 예약은 %s이에요" % str(GameData.recipe(want).get("name", ""))
	if not (bread as DoughScript).salted:
		return "소금을 아직 안 뿌렸어요"
	return ""


func _breads_of(held: Object) -> Array:
	if held is PanScript:
		return (held as PanScript).carried_items().filter(func(b: Variant) -> bool: return b is DoughScript and (b as DoughScript).is_bread())
	if held is DoughScript:
		return [held]
	return []


func get_action(held: Object, _hit_pos: Vector3) -> String:
	var r := _res()
	if r.is_empty() or held == null:
		return ""
	if str(r.get("status", "")) == "leftover":
		return "어제 못 건넨 상자예요 · 들고 쓰레기통에 버려요"
	var list := _breads_of(held)
	if list.is_empty():
		return ""
	var why := _why_not(list[0], r)
	if why != "":
		return why
	return "클릭: 예약 상자에 담기 (%d/%d)" % [(r.get("breads", []) as Array).size(), int(r.get("count", 0))]


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	var r := _res()
	if r.is_empty():
		return {}
	if str(r.get("status", "")) == "leftover":
		return {}
	var shop := _shop()
	var put := 0
	var took_held := false
	for b in _breads_of(held):
		if _why_not(b, r) != "":
			continue
		shop.call("res_add_bread", res_id, (b as DoughScript).bread_info())
		if held is PanScript:
			(held as PanScript).release_carried(b)
		if b == held:
			took_held = true
		(b as Node).queue_free()
		put += 1
	if put > 0:
		Sfx.play_at(box, Sfx.paper(), -10.0, 1.1)
		_refresh()
		if str(r.get("status", "")) == "ready":
			var hud := get_tree().get_first_node_in_group("hud")
			if hud != null:
				hud.call("toast", "%s 예약 상자가 다 찼어요 · 손님이 오면 상자를 들고 가서 건네요" % str(r.get("name", "")), 4.0)
	return {"take": true} if took_held else {}


## 담긴 빵 중 가장 오래된 것의 나이 (일)
func _worst_age(r: Dictionary) -> int:
	var shop := _shop()
	var today := int(shop.get("day")) if shop != null else 0
	var worst := 0
	for b in r.get("breads", []):
		worst = maxi(worst, today - int((b as Dictionary).get("bake_day", today)))
	return worst


var _flies: Array[Node3D] = []
var _fly_t := 0.0


func _add_flies() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#151515")
	var mesh := SphereMesh.new()
	mesh.radius = 0.003
	mesh.height = 0.004
	for i in int(GameData.section("spoilage").get("flies", 3)):
		var f := MeshInstance3D.new()
		f.mesh = mesh
		f.material_override = mat
		box.add_child(f)
		_flies.append(f)


func _process(delta: float) -> void:
	if _flies.is_empty():
		return
	_fly_t += delta
	var he: Vector3 = box.get("half_extents")
	for i in _flies.size():
		var ph := _fly_t * (3.0 + float(i) * 0.7) + float(i) * 2.1
		_flies[i].position = Vector3(cos(ph) * he.x * 0.8, he.y + 0.05 + 0.03 * sin(ph * 1.7), sin(ph) * he.z * 0.8)
