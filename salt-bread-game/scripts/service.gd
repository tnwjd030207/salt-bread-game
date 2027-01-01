extends RefCounted
## 손님에게 건네는 물건 (포장 봉투·빵 접시·종이컵)을 만든다. 모양은 data "service.items".
## 만든 물건에는 meta "service_kind" (bag / plate / drink 또는 빈 컵이면 cup) 가 붙는다.

const DoughScript := preload("res://scripts/dough_item.gd")


## kind: "bag" / "plate" / "cup". at: 놓을 위치. 손님 customer 몫이면 그 손님에게 표시.
static func spawn(tree: SceneTree, kind: String, at: Vector3, customer: Node = null, net_breads: Array = []) -> RigidBody3D:
	var items: Dictionary = GameData.section("service").get("items", {})
	var spec: Dictionary = (items.get(kind, {}) as Dictionary).duplicate(true)
	spec["id"] = "%s_%d" % [kind, Time.get_ticks_usec()]
	spec["position"] = [at.x, at.y, at.z]
	spec["anchor"] = false
	var main := tree.current_scene
	var item: RigidBody3D = main.call("_build_item", spec)
	item.set("has_home", false)
	item.set_meta("svc", kind)  # 멀티: 친구 화면에서 같은 걸 만들 때
	if kind != "cup":
		item.set_meta("service_kind", kind)
	if customer != null or not net_breads.is_empty():
		var breads: Array = net_breads
		if customer != null:
			item.set_meta("for_customer", customer)
			customer.call("assign", kind, item)
			breads = customer.get("breads")
		item.set_meta("svc_breads", breads.duplicate(true))
		var n := breads.size()
		item.set("display_name", "%s (%s)" % [str(spec.get("name", "")), kinds_text(breads)])
		var model := item.get_node_or_null("Model") as Node3D
		if kind == "plate":
			fill_plate(model, breads, 0.012)
		elif kind == "bag" and model != null:
			# 봉투 앞 스티커에 산 종류와 개수
			var tag := Label3D.new()
			tag.text = kinds_text(breads, "\n")
			tag.font_size = 30
			tag.pixel_size = 0.00045
			tag.outline_size = 0
			tag.modulate = Color("#5a3a1c")
			tag.double_sided = false
			tag.position = Vector3(0, -0.03, float((spec.get("size", [0.2, 0.24, 0.11]) as Array)[2]) * 0.5 + 0.003)
			model.add_child(tag)
	return item


## 빈 컵에 커피를 채운다 (커피머신)
static func fill_cup(item: Node) -> void:
	item.set_meta("service_kind", "drink")
	item.set("display_name", "아메리카노")
	var model := item.get_node_or_null("Model")
	if model == null:
		return
	for n in ["Coffee", "Lid"]:
		var node := model.find_child(n, true, false) as Node3D
		if node != null:
			node.visible = true


## 빵 종류 id (치즈를 넣었으면 치즈 소금빵, 아니면 만든 레시피). 종류가 늘면 레시피 id 로 자동 구분
static func kind_of(info: Dictionary) -> String:
	if float(info.get("cheese_g", 0.0)) > 0.0:
		return "cheese_salt_bread"
	var rid := str(info.get("recipe_id", ""))
	return rid if rid != "" else "plain_salt_bread"


## 산 빵 종류별 개수 ("플레인 2개 · 치즈 1개"). 레시피 이름에서 " 소금빵" 을 뺀 짧은 이름
static func kinds_text(breads: Array, sep: String = " · ") -> String:
	var order: Array = []
	var counts := {}
	for b in breads:
		var rid := kind_of(b if b is Dictionary else {})
		if not counts.has(rid):
			order.append(rid)
			counts[rid] = 0
		counts[rid] = int(counts[rid]) + 1
	var parts := PackedStringArray()
	for rid in order:
		parts.append("%s %d개" % [short_name(str(rid)), int(counts[rid])])
	return sep.join(parts)


static func short_name(recipe_id: String) -> String:
	var nm := str(GameData.recipe(recipe_id).get("name", "소금빵"))
	var short := nm.replace(" 소금빵", "")
	return short if short != "" and short != nm else nm


## 접시 위 빵 자리: 한 줄에 3개씩 앞뒤 2줄, 넘치면 위에 한 층 더 (산 개수만큼 전부)
static func plate_slots(n: int) -> Array:
	var out: Array = []
	var per_layer := 6
	for i in n:
		var layer := i / per_layer
		var k := i % per_layer
		var in_layer := mini(n - layer * per_layer, per_layer)
		var rows := ceili(float(in_layer) / 3.0)
		var row := k / 3
		var col := k % 3
		var row_cols := mini(in_layer - row * 3, 3)
		var x := (float(col) - float(row_cols - 1) * 0.5) * 0.036
		var z := (float(row) - float(rows - 1) * 0.5) * 0.068
		out.append(Vector3(x, float(layer) * 0.02, z + (0.01 if layer % 2 == 1 else 0.0)))
	return out


## 접시(모형 노드)에 산 빵 모형을 전부 올린다. 올린 빵 노드들을 돌려줌
static func fill_plate(model: Node3D, breads: Array, y0: float) -> Array:
	var out: Array = []
	if model == null:
		return out
	var slots := plate_slots(breads.size())
	for i in breads.size():
		var mi := _bread_mesh(breads[i])
		mi.position = (slots[i] as Vector3) + Vector3(0, y0, 0)
		mi.rotation.y = PI * 0.5 + randf_range(-0.12, 0.12)
		mi.set_meta("bread", true)
		model.add_child(mi)
		out.append(mi)
	return out


static func _bread_mesh(info_v: Variant) -> MeshInstance3D:
	var info: Dictionary = info_v if info_v is Dictionary else {}
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DoughScript.bake_color(float(info.get("baked_sec", 30.0)))
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	var mi := MeshInstance3D.new()
	mi.mesh = DoughScript._log_mesh(0.022, 0.1, 3.0)
	mi.material_override = mat
	mi.scale = Vector3.ONE * 0.6
	# 치즈 소금빵은 위에 노릇한 치즈가 보이게 (종류 구분)
	if float(info.get("cheese_g", 0.0)) > 0.0 or str(info.get("recipe_id", "")) == "cheese_salt_bread":
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color("#f2c14e")
		cm.roughness = 0.5
		var cheese := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.02
		sm.height = 0.016
		cheese.mesh = sm
		cheese.material_override = cm
		cheese.position = Vector3(0, 0.02, 0)
		cheese.scale = Vector3(0.7, 0.6, 1.6)
		mi.add_child(cheese)
	return mi
