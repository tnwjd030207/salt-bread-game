extends RefCounted
## 손님에게 건네는 물건 (포장 봉투·빵 접시·종이컵)을 만든다. 모양은 data "service.items".
## 만든 물건에는 meta "service_kind" (bag / plate / drink 또는 빈 컵이면 cup) 가 붙는다.

const DoughScript := preload("res://scripts/dough_item.gd")


## kind: "bag" / "plate" / "cup". at: 놓을 위치. 손님 customer 몫이면 그 손님에게 표시.
static func spawn(tree: SceneTree, kind: String, at: Vector3, customer: Node = null) -> RigidBody3D:
	var items: Dictionary = GameData.section("service").get("items", {})
	var spec: Dictionary = (items.get(kind, {}) as Dictionary).duplicate(true)
	spec["id"] = "%s_%d" % [kind, Time.get_ticks_usec()]
	spec["position"] = [at.x, at.y, at.z]
	spec["anchor"] = false
	var main := tree.current_scene
	var item: RigidBody3D = main.call("_build_item", spec)
	item.set("has_home", false)
	if kind != "cup":
		item.set_meta("service_kind", kind)
	if customer != null:
		item.set_meta("for_customer", customer)
		customer.call("assign", kind, item)
		var breads: Array = customer.get("breads")
		var n := breads.size()
		item.set("display_name", "%s (빵 %d개)" % [str(spec.get("name", "")), n])
		if kind == "plate":
			var model := item.get_node_or_null("Model") as Node3D
			for i in mini(n, 3):
				var mi := _bread_mesh(breads[i])
				mi.position = Vector3((float(i) - float(mini(n, 3) - 1) * 0.5) * 0.065, 0.012, 0)
				mi.rotation.y = PI * 0.5
				model.add_child(mi)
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
	return mi
