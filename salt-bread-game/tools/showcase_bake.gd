extends SceneTree
## 굽기 색 비교 화면: 같은 조명에서 하양·연노랑·황금색·진갈색·탐 5가지를 나란히.
## 윗줄은 비스듬히 위에서(돌돌 말린 결·윤기), 아랫줄은 뒤집어 바닥(버터에 튀겨진 자국).
## 실행: Godot --path . --resolution 1600x900 -s tools/showcase_bake.gd [-- --out=경로.png]
var DS: GDScript
var f := 0
var out := ""
var stage: Node3D


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DS = load("res://scripts/dough_item.gd")
	stage = Node3D.new()
	root.add_child(stage)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("#3a2e26")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#ffe6c8")
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	stage.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff1dc")
	key.light_energy = 1.6
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-50, -35, 0)
	stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#c9d8ff")
	fill.light_energy = 0.45
	fill.rotation_degrees = Vector3(-20, 140, 0)
	stage.add_child(fill)
	var under := DirectionalLight3D.new()  # 뒤집은 빵 바닥도 보이게
	under.light_energy = 0.5
	under.rotation_degrees = Vector3(50, 20, 0)
	stage.add_child(under)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.4, 0.01, 0.6)
	board.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#6b4a32")
	board.material_override = mat
	board.position = Vector3(0, -0.006, 0.0)
	stage.add_child(board)
	var cam := Camera3D.new()
	cam.fov = 30
	stage.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.0, 0.95), Vector3(0, 0.0, 0.08))
	cam.current = true


func _bread(pos: Vector3, sec: float, flip: bool) -> Node3D:
	var d: RigidBody3D = DS.call("spawn", stage, {"grams": 75.0, "contents": {"flour": 40.0}, "knead": 1.0, "proof": 1.0, "quality": {}}, pos)
	d.freeze = true
	d.call("add_flatten", 1.0)
	d.call("add_butter", 8.0)
	d.call("add_roll", 1.0)
	d.call("bake", sec)
	d.call("finish_bake")
	d.call("add_salt_topping")
	if flip:
		d.rotation_degrees = Vector3(0, 0, 180)
		d.position.y += 0.05
	return d


func _process(_d: float) -> bool:
	f += 1
	if f == 2:
		var entries: Array = root.get_node("GameData").call("list", "bake_colors")
		var start := 0.0
		for i in entries.size():
			var en: Dictionary = entries[i]
			var until := float(en.get("until_sec", 0.0)) if i < entries.size() - 1 else start + 15.0
			var mid := (start + until) * 0.5
			start = float(en.get("until_sec", 0.0))
			var x := -0.44 + i * 0.22
			_bread(Vector3(x, 0.03, -0.06), mid, false)
			_bread(Vector3(x, 0.03, 0.15), mid, true)
			var l := Label3D.new()
			l.text = "%s\n%d초" % [en.get("label", ""), int(mid)]
			if load("res://scripts/props.gd").get("font") != null:
				l.font = load("res://scripts/props.gd").get("font")
			l.font_size = 48
			l.pixel_size = 0.0005
			l.outline_size = 10
			l.modulate = Color("#fff4e0")
			l.position = Vector3(x, 0.03, 0.27)
			l.rotation_degrees = Vector3(-50, 0, 0)
			stage.add_child(l)
	if f == 40 and out != "":
		root.get_viewport().get_texture().get_image().save_png(out)
		quit()
	return false
