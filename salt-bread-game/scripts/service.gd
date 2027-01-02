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
## 속재료(치즈·소시지)가 먼저, 명란버터를 다 바르면 명란, 안 바른 명란 반죽은 플레인
static func kind_of(info: Dictionary) -> String:
	if float(info.get("cheese_g", 0.0)) > 0.0:
		return "cheese_salt_bread"
	if float(info.get("sausage_g", 0.0)) > 0.0:
		return "sausage_salt_bread"
	if float(info.get("brush", 0.0)) >= 1.0:
		return "mentaiko_salt_bread"
	var rid := str(info.get("recipe_id", ""))
	if rid == "" or rid == "mentaiko_salt_bread" or rid == "cheese_salt_bread" or rid == "sausage_salt_bread":
		return "plain_salt_bread"
	return rid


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
	mat.albedo_color = DoughScript.info_color(info)
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.45
	var mi := MeshInstance3D.new()
	mi.mesh = DoughScript._log_mesh(0.022, 0.1, 3.0)
	mi.material_override = mat
	mi.scale = Vector3.ONE * 0.6
	decorate(mi, info)
	return mi


## 작은 빵 모형에 종류 표시: 치즈는 위에 치즈, 소시지는 양 끝, 명란은 알갱이 (봉투·접시·쟁반이 같이 씀)
static func decorate(mi: MeshInstance3D, info: Dictionary) -> void:
	var kind := kind_of(info)
	if kind == "sausage_salt_bread":
		var sm := StandardMaterial3D.new()
		sm.albedo_color = GameData.color(GameData.section("ingredients").get("sausage", {}).get("color"), Color("#b5563c"))
		sm.roughness = 0.35
		var cy := CylinderMesh.new()
		cy.top_radius = 0.009
		cy.bottom_radius = 0.009
		cy.height = 0.125
		cy.radial_segments = 10
		var s := MeshInstance3D.new()
		s.mesh = cy
		s.material_override = sm
		s.rotation_degrees = Vector3(0, 0, 90)
		s.position = Vector3(0, 0.015, 0)
		mi.add_child(s)
		return
	if kind == "mentaiko_salt_bread":
		var rm := StandardMaterial3D.new()
		rm.albedo_color = GameData.color(GameData.section("ingredients").get("mentaiko", {}).get("color"), Color("#d8563e"))
		var dot := BoxMesh.new()
		dot.size = Vector3(0.004, 0.003, 0.004)
		for i in 6:
			var d := MeshInstance3D.new()
			d.mesh = dot
			d.material_override = rm
			d.position = Vector3(-0.03 + i * 0.012, 0.036, 0.004 * float(i % 2 * 2 - 1))
			mi.add_child(d)
		return
	if kind != "cheese_salt_bread":
		return
	if true:  # 치즈 소금빵: 위에 노릇한 치즈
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
