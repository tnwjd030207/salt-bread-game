extends SceneTree
## 게임 속 3D 소금빵 모델을 찍어 로딩 화면(splash.png)·아이콘(icon.png)·시작 화면 그림(title_bread.png)을 만든다.
## 실행 (창이 있어야 그림이 찍힘): Godot --path . --resolution 1280x720 -s res://tools/render_bread.gd
## 확인만: 끝에 -- preview 를 붙이면 assets 대신 user:// 에 저장.

var DS: GDScript

var _f := 0
var _vp: SubViewport
var _cam: Camera3D
var _stage: Node3D
var _preview := false


func _initialize() -> void:
	_preview = OS.get_cmdline_user_args().has("preview")
	DS = load("res://scripts/dough_item.gd")
	_vp = SubViewport.new()
	_vp.size = Vector2i(1280, 720)
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_8X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.own_world_3d = true
	root.add_child(_vp)
	_stage = Node3D.new()
	_vp.add_child(_stage)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#ffe6c8")
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_stage.add_child(env)
	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff1dc")
	key.light_energy = 1.6
	key.shadow_enabled = true
	key.rotation_degrees = Vector3(-50, -35, 0)
	_stage.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#c9d8ff")
	fill.light_energy = 0.35
	fill.rotation_degrees = Vector3(-20, 140, 0)
	_stage.add_child(fill)
	_cam = Camera3D.new()
	_cam.fov = 22
	_stage.add_child(_cam)


func _bread(pos: Vector3, yaw: float, sec: float) -> Node3D:
	var d: RigidBody3D = DS.call("spawn", _stage, {"grams": 75.0, "contents": {"flour": 40.0}, "knead": 1.0, "proof": 1.0, "quality": {}}, pos)
	d.freeze = true
	d.call("add_flatten", 1.0)
	d.call("add_butter", 8.0)
	d.call("add_roll", 1.0)
	d.call("bake", sec)
	d.call("finish_bake")
	d.call("add_salt_topping")
	d.rotation.y = yaw
	return d


func _save(name: String, img: Image) -> void:
	var path := ("user://" if _preview else "res://assets/brand/") + name
	img.save_png(path)
	print("saved ", ProjectSettings.globalize_path(path))


func _process(_d: float) -> bool:
	_f += 1
	if _f == 2:
		_bread(Vector3.ZERO, 0.0, 40.0)
		_cam.global_position = Vector3(0.05, 0.36, 0.48)
		_cam.look_at(Vector3(0, 0.022, 0))
	if _f == 30:
		var img := _vp.get_texture().get_image()
		# 빵 둘레만 잘라 쓴다 (로딩 화면 640x360, 시작 화면 그림)
		var used := img.get_used_rect()
		var pad := 40
		var r := Rect2i(used.position - Vector2i(pad, pad), used.size + Vector2i(pad * 2, pad * 2)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var crop := img.get_region(r)
		_save("title_bread.png", crop)
		var splash := Image.create(640, 360, false, Image.FORMAT_RGBA8)
		var k := minf(520.0 / crop.get_width(), 230.0 / crop.get_height())
		var sc := crop.duplicate() as Image
		sc.resize(int(crop.get_width() * k), int(crop.get_height() * k), Image.INTERPOLATE_LANCZOS)
		# 바닥 그림자
		var sy := int(360 * 0.6) + 4
		for py in range(sy - 14, sy + 14):
			for px in range(320 - 240, 320 + 240):
				var ev := Vector2((px - 320.0) / (float(sc.get_width()) * 0.5), (py - sy) / 12.0).length()
				if ev < 1.0:
					splash.set_pixel(px, py, Color(0.3, 0.17, 0.06, 0.22 * (1.0 - ev * ev)))
		splash.blend_rect(sc, Rect2i(Vector2i.ZERO, sc.get_size()), Vector2i((640 - sc.get_width()) / 2, int(360 * 0.6) - sc.get_height() + 10))
		_save("splash.png", splash)
		# 아이콘: 둥근 크림색 바탕 위에 빵
		var icon := Image.create(256, 256, false, Image.FORMAT_RGBA8)
		for py in 256:
			for px in 256:
				var q := Vector2(absf(px + 0.5 - 128.0), absf(py + 0.5 - 128.0)) - Vector2(128.0 - 52.0, 128.0 - 52.0)
				var dd := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - 52.0
				if dd <= 0.0:
					icon.set_pixel(px, py, Color("#fbf3e3").lerp(Color("#efd4a6"), py / 256.0))
		var ic := crop.duplicate() as Image
		var ik := 230.0 / ic.get_width()
		ic.resize(int(ic.get_width() * ik), int(ic.get_height() * ik), Image.INTERPOLATE_LANCZOS)
		icon.blend_rect(ic, Rect2i(Vector2i.ZERO, ic.get_size()), Vector2i((256 - ic.get_width()) / 2, (256 - ic.get_height()) / 2 + 8))
		_save("icon.png", icon)
		quit()
	return false
