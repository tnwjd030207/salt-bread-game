extends RefCounted
## 기본 도형 메시·재질 도우미.
## - bevel_box: 모서리를 살짝 깎은 상자 (또렷하지만 날카롭지 않은 모서리)
## - lathe: 단면을 돌려 만든 회전체 (볼, 통, 밀대 등)
## - material: data/game_data.json 의 materials 프리셋으로 재질 생성 (결·얼룩은 노이즈 텍스처)

static var _materials: Dictionary = {}
static var _textures: Dictionary = {}
## 같은 크기·모양 메시는 한 번만 만들어 나눠 쓴다 (손님·기구를 만들 때 멈칫 줄이기). 만든 메시는 고치지 않는다.
static var _meshes: Dictionary = {}


# ---------------------------------------------------------------- 메시

static func bevel_box(size: Vector3, bevel: float) -> ArrayMesh:
	var key := "b%s_%s" % [size, bevel]
	if _meshes.has(key):
		return _meshes[key]
	var mesh := _bevel_box(size, bevel)
	_meshes[key] = mesh
	return mesh


static func _bevel_box(size: Vector3, bevel: float) -> ArrayMesh:
	var h := size * 0.5
	var b := clampf(bevel, 0.0, minf(h.x, minf(h.y, h.z)) * 0.9)
	var planes: Array[Plane] = []
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			planes.append(Plane(n, h[axis]))
	if b > 0.0002:
		for i in 3:
			for j in range(i + 1, 3):
				for si: float in [-1.0, 1.0]:
					for sj: float in [-1.0, 1.0]:
						var n := Vector3.ZERO
						n[i] = si
						n[j] = sj
						var p := Vector3.ZERO
						p[i] = si * h[i]
						p[j] = sj * (h[j] - b)
						n = n.normalized()
						planes.append(Plane(n, n.dot(p)))
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var n := Vector3(sx, sy, sz).normalized()
					var p := Vector3(sx * h.x, sy * (h.y - b), sz * (h.z - b))
					planes.append(Plane(n, n.dot(p)))
	return convex_from_planes(planes)


## 평면들로 둘러싸인 볼록 도형을 면마다 평평한 메시로 만든다.
static func convex_from_planes(planes: Array[Plane]) -> ArrayMesh:
	var points := Geometry3D.compute_convex_mesh_points(planes)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for plane in planes:
		var face: Array[Vector3] = []
		for p in points:
			if absf(plane.distance_to(p)) > 2e-5:
				continue
			var duplicate := false
			for q in face:
				if q.distance_squared_to(p) < 1e-10:
					duplicate = true
					break
			if not duplicate:
				face.append(p)
		if face.size() < 3:
			continue
		var center := Vector3.ZERO
		for p in face:
			center += p
		center /= float(face.size())
		var n := plane.normal
		var u := (face[0] - center).normalized()
		var v := n.cross(u)
		face.sort_custom(func(a: Vector3, c: Vector3) -> bool:
			return atan2((a - center).dot(v), (a - center).dot(u)) < atan2((c - center).dot(v), (c - center).dot(u)))
		for k in range(1, face.size() - 1):
			_tri(st, face[0], face[k], face[k + 1], n, n, n)
	return st.commit()


## profile: (반지름, 높이) 점들. 바닥 중심 → 바깥 → 위 → (속이 빈 경우) 안쪽 순서로 준다.
## 이웃 단면의 꺾임이 smooth_deg 보다 작으면 부드럽게, 크면 또렷한 모서리로 남긴다.
static func lathe(profile: PackedVector2Array, segments: int = 40, smooth_deg: float = 40.0) -> ArrayMesh:
	var key := "l%d_%s_%s_%s" % [hash(profile), profile.size(), segments, smooth_deg]
	if _meshes.has(key):
		return _meshes[key]
	var mesh := _lathe(profile, segments, smooth_deg)
	_meshes[key] = mesh
	return mesh


static func _lathe(profile: PackedVector2Array, segments: int = 40, smooth_deg: float = 40.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := profile.size() - 1
	var seg_normals: Array[Vector2] = []
	for i in count:
		var d := profile[i + 1] - profile[i]
		seg_normals.append(Vector2(d.y, -d.x).normalized())
	var limit := deg_to_rad(smooth_deg)
	for i in count:
		var a := profile[i]
		var b := profile[i + 1]
		var na := seg_normals[i]
		var nb := seg_normals[i]
		if i > 0 and absf(seg_normals[i - 1].angle_to(seg_normals[i])) < limit:
			na = (seg_normals[i - 1] + seg_normals[i]).normalized()
		if i < count - 1 and absf(seg_normals[i].angle_to(seg_normals[i + 1])) < limit:
			nb = (seg_normals[i] + seg_normals[i + 1]).normalized()
		for s in segments:
			var t0 := TAU * float(s) / float(segments)
			var t1 := TAU * float(s + 1) / float(segments)
			var p00 := _spin(a, t0)
			var p01 := _spin(a, t1)
			var p10 := _spin(b, t0)
			var p11 := _spin(b, t1)
			var n00 := _spin_normal(na, t0)
			var n01 := _spin_normal(na, t1)
			var n10 := _spin_normal(nb, t0)
			var n11 := _spin_normal(nb, t1)
			_tri(st, p00, p10, p11, n00, n10, n11)
			_tri(st, p00, p11, p01, n00, n11, n01)
	return st.commit()


static func cylinder_profile(radius: float, height: float) -> PackedVector2Array:
	var hh := height * 0.5
	return PackedVector2Array([Vector2(0, -hh), Vector2(radius, -hh), Vector2(radius, hh), Vector2(0, hh)])


static func _spin(p: Vector2, t: float) -> Vector3:
	return Vector3(p.x * cos(t), p.y, p.x * sin(t))


static func _spin_normal(n: Vector2, t: float) -> Vector3:
	return Vector3(n.x * cos(t), n.y, n.x * sin(t)).normalized()


## 삼각형 하나. 바깥에서 볼 때 시계 방향(Godot 앞면)이 되도록 필요하면 순서를 뒤집는다.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3) -> void:
	var face_n := (b - a).cross(c - a)
	if face_n.length_squared() < 1e-14:
		return
	if face_n.dot(na + nb + nc) > 0.0:
		var tp := b
		b = c
		c = tp
		var tn := nb
		nb = nc
		nc = tn
	st.set_normal(na)
	st.add_vertex(a)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.add_vertex(c)


# ---------------------------------------------------------------- 재질

## preset: materials 프리셋 이름. color: "#rrggbb" 로 색만 바꿀 때.
## world: true 면 월드 좌표로 결을 입힌다(고정 기구용). 움직이는 물건은 false.
static func material(preset: String, color: Variant = null, world: bool = true) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [preset, str(color), str(world)]
	if _materials.has(key):
		return _materials[key]

	var presets := GameData.section("materials")
	var spec: Dictionary = {}
	var found: Variant = presets.get(preset, {})
	if found is Dictionary:
		spec = found

	var mat := StandardMaterial3D.new()
	var albedo := GameData.color(spec.get("color"), Color(0.8, 0.8, 0.8))
	if color is String:
		albedo = Color.html(color)
	elif color is Color:
		albedo = color
	albedo.a = float(spec.get("alpha", 1.0))
	mat.albedo_color = albedo
	mat.metallic = float(spec.get("metallic", 0.0))
	mat.roughness = float(spec.get("roughness", 0.7))
	mat.metallic_specular = float(spec.get("specular", 0.5))
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = world
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var strength := float(spec.get("noise_strength", 0.0))
	var scale := float(spec.get("texture_scale", 1.0))
	match str(spec.get("noise", "")):
		"grain":
			# 길게 늘인 노이즈 → 나뭇결 (X 방향으로 결이 흐름)
			mat.albedo_texture = _noise_texture("grain", 1.0 - strength, 1.0, 0.012, 3)
			mat.roughness_texture = _noise_texture("grain_r", 0.8, 1.0, 0.012, 3)
			mat.uv1_scale = Vector3(0.6, 9.0, 9.0) * scale
		"brushed":
			# 스테인리스 헤어라인
			mat.albedo_texture = _noise_texture("brushed", 1.0 - strength * 0.4, 1.0, 0.03, 2)
			mat.roughness_texture = _noise_texture("brushed_r", 1.0 - strength, 1.0, 0.03, 2)
			mat.uv1_scale = Vector3(0.4, 25.0, 25.0) * scale
		"fine":
			mat.albedo_texture = _noise_texture("fine", 1.0 - strength * 0.5, 1.0, 0.05, 4)
			mat.roughness_texture = _noise_texture("fine_r", 1.0 - strength, 1.0, 0.05, 4)
			mat.uv1_scale = Vector3.ONE * 3.0 * scale
		"plaster":
			mat.albedo_texture = _noise_texture("plaster", 1.0 - strength, 1.0, 0.02, 5)
			mat.normal_enabled = true
			mat.normal_texture = _noise_normal("plaster_n", 0.02, 1.5)
			mat.normal_scale = 0.35
			mat.uv1_scale = Vector3.ONE * 0.8 * scale

	if albedo.a < 0.999:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if spec.has("emission"):
		mat.emission_enabled = true
		mat.emission = GameData.color(spec.get("emission"), Color.BLACK)
		mat.emission_energy_multiplier = float(spec.get("emission_energy", 1.0))
	if bool(spec.get("subsurface", false)):
		mat.subsurf_scatter_enabled = true
		mat.subsurf_scatter_strength = 0.35
	if bool(spec.get("unshaded", false)):
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_materials[key] = mat
	return mat


static func _noise_texture(key: String, lo: float, hi: float, frequency: float, octaves: int) -> NoiseTexture2D:
	if _textures.has(key):
		return _textures[key]
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	noise.seed = key.hash()
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = noise
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 1.0])
	ramp.colors = PackedColorArray([Color(lo, lo, lo), Color(hi, hi, hi)])
	tex.color_ramp = ramp
	_textures[key] = tex
	return tex


static func _noise_normal(key: String, frequency: float, bump: float) -> NoiseTexture2D:
	if _textures.has(key):
		return _textures[key]
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = frequency
	noise.fractal_octaves = 5
	noise.seed = key.hash()
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = bump
	tex.noise = noise
	_textures[key] = tex
	return tex


## 줄눈이 있는 타일. tile_size = [가로, 세로] 미터. bond 면 줄마다 반 장씩 어긋남.
## 타일마다 색을 살짝 다르게 하고, 줄눈을 오목하게(노멀맵) 만든다.
static func tile_material(spec: Dictionary) -> StandardMaterial3D:
	var tile_color := GameData.color(spec.get("color"), Color(0.6, 0.6, 0.6))
	var grout_color := GameData.color(spec.get("grout"), tile_color.darkened(0.3))
	var tile_size: Vector2 = Vector2(0.3, 0.3)
	var ts: Variant = spec.get("tile_size", 0.3)
	if ts is Array and ts.size() >= 2:
		tile_size = Vector2(float(ts[0]), float(ts[1]))
	elif ts is float or ts is int:
		tile_size = Vector2(float(ts), float(ts))
	var bond := bool(spec.get("bond", false))
	var variation := float(spec.get("variation", 0.06))

	const TILES := 4
	const PX := 512
	var tile_px := PX / TILES
	var grout_px := int(spec.get("grout_px", 5))
	var albedo := Image.create_empty(PX, PX, false, Image.FORMAT_RGB8)
	var height := Image.create_empty(PX, PX, false, Image.FORMAT_RGB8)
	albedo.fill(grout_color)
	height.fill(Color(0.0, 0.0, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for row in TILES:
		var offset := tile_px / 2 if (bond and row % 2 == 1) else 0
		for col in TILES:
			var tint := tile_color.lightened(rng.randf_range(0.0, variation)) if rng.randf() > 0.5 else tile_color.darkened(rng.randf_range(0.0, variation))
			var x0 := col * tile_px + offset + grout_px / 2
			var y0 := row * tile_px + grout_px / 2
			var w := tile_px - grout_px
			var h := tile_px - grout_px
			# 오른쪽으로 넘치는 타일은 왼쪽 끝으로 이어 그린다 (텍스처가 반복되므로)
			var first_w := mini(w, PX - x0)
			if first_w > 0:
				albedo.fill_rect(Rect2i(x0, y0, first_w, h), tint)
				height.fill_rect(Rect2i(x0, y0, first_w, h), Color.WHITE)
			if first_w < w:
				var rest := w - maxi(first_w, 0)
				var start := maxi(x0 - PX, 0)
				albedo.fill_rect(Rect2i(start, y0, rest, h), tint)
				height.fill_rect(Rect2i(start, y0, rest, h), Color.WHITE)
	albedo.generate_mipmaps()
	height.bump_map_to_normal_map(6.0)
	height.generate_mipmaps()

	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(albedo)
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(height)
	mat.normal_scale = 0.6
	mat.roughness = float(spec.get("roughness", 0.5))
	mat.metallic_specular = float(spec.get("specular", 0.5))
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3(1.0 / (TILES * tile_size.x), 1.0 / (TILES * tile_size.y), 1.0 / (TILES * tile_size.x))
	if bool(spec.get("floor", false)):
		mat.uv1_scale = Vector3(1.0 / (TILES * tile_size.x), 1.0, 1.0 / (TILES * tile_size.y))
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat
