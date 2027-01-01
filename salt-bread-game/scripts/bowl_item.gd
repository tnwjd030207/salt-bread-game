extends "res://scripts/pickable_item.gd"
## 섞는 볼. 재료가 담기고, 담긴 양과 반죽·발효 정도에 따라 모양이 눈에 띄게 변한다.
##   재료만 있을 때: 가루 더미 + 물 + 버터 조각
##   반죽기에서 치대는 중: 덩어리 여러 개 → 하나로 뭉침 → 매끈한 반죽
##   발효기: 반죽이 부풀어 오름 (너무 오래 두면 꺼짐)

const Kit := preload("res://scripts/mesh_kit.gd")
const WALL := 0.003
const LUMPS := 7

## 재료 id -> 그램
var contents: Dictionary = {}
var radius_top := 0.15
var radius_bottom := 0.09
var height := 0.11
## 치댄 정도. 1.0 = 알맞음
var knead := 0.0
## 발효 정도. 1.0 = 알맞게 부풂
var proof := 0.0
## 처음 치대기 시작할 때 매긴 계량 점수 (measure_score 결과)
var measure_result: Dictionary = {}

var _visual: Node3D
var _mound: MeshInstance3D
var _mound_mat: StandardMaterial3D
var _mound_key := ""
var _liquid: MeshInstance3D
var _liquid_mat: StandardMaterial3D
var _chunks: Node3D
var _chunk_count := 0
var _lumps: Array[MeshInstance3D] = []
var _ball: MeshInstance3D
var _ball_key := ""
var _dough_mat: StandardMaterial3D
var _top_h := 0.0  ## 내용물 맨 위 (볼 안쪽 바닥 기준 높이)
## 이 볼에 담는 레시피와 개수 (처음 재료를 넣을 때 레시피 종이에서 고른 것). 이름표로 보이고, 계량 점수도 이것 기준.
var recipe_id := ""
var recipe_pieces := 0
var _tag: Node3D
var _tag_text := ""
var res_info: Dictionary = {}  ## 예약 주문으로 채운 볼이면 그 주문 (GameData.selected_res)


func setup(spec: Dictionary) -> void:
	radius_top = float(spec.get("radius_top", radius_top))
	radius_bottom = float(spec.get("radius_bottom", radius_bottom))
	height = float(spec.get("height", height))


func _ready() -> void:
	super._ready()
	_visual = Node3D.new()
	_visual.name = "Contents"
	add_child(_visual)

	_mound_mat = StandardMaterial3D.new()
	_mound_mat.roughness = 1.0
	_mound = MeshInstance3D.new()
	_mound.material_override = _mound_mat
	_mound.visible = false
	_visual.add_child(_mound)

	_liquid_mat = StandardMaterial3D.new()
	_liquid_mat.roughness = 0.03
	_liquid_mat.metallic_specular = 0.9
	_liquid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_liquid = MeshInstance3D.new()
	_liquid.mesh = Kit.lathe(Kit.cylinder_profile(1.0, 1.0), 40)
	_liquid.material_override = _liquid_mat
	_liquid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_liquid.visible = false
	_visual.add_child(_liquid)

	_chunks = Node3D.new()
	_visual.add_child(_chunks)

	_dough_mat = dough_material()
	var lump_mesh := Kit.lathe(PackedVector2Array([
		Vector2(0, -1), Vector2(0.6, -0.85), Vector2(0.95, -0.35), Vector2(1.0, 0.1),
		Vector2(0.8, 0.6), Vector2(0.45, 0.92), Vector2(0, 1)]), 14, 70.0)
	for i in LUMPS:
		var lump := MeshInstance3D.new()
		lump.mesh = lump_mesh
		lump.material_override = _dough_mat
		lump.visible = false
		_visual.add_child(lump)
		_lumps.append(lump)

	_ball = MeshInstance3D.new()
	_ball.material_override = _dough_mat
	_ball.visible = false
	_visual.add_child(_ball)


## 반죽 재질 (거친 정도는 roughness·normal_scale 로 조절)
static func dough_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#efe4cc")
	mat.roughness = 0.9
	mat.normal_enabled = true
	mat.normal_texture = Kit._noise_normal("dough_n", 0.06, 4.0)
	mat.normal_scale = 1.0
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 6.0
	mat.subsurf_scatter_enabled = true
	mat.subsurf_scatter_strength = 0.3
	return mat


# ---------------------------------------------------------------- 상태

func inner_bottom_y() -> float:
	return -height * 0.5 + WALL


## 볼 안쪽 반지름 (로컬 높이 y 에서). 벽에 묻히지 않도록 살짝 안쪽.
func inner_radius_at(y: float) -> float:
	var u := clampf((y + height * 0.5) / height, 0.0, 1.0)
	return radius_bottom + (radius_top - radius_bottom) * sqrt(u) - WALL - 0.004


func rim_global() -> Vector3:
	return to_global(Vector3(0, height * 0.5, 0))


## 내용물 표면 (줄기가 떨어지는 곳)
func surface_global() -> Vector3:
	return to_global(Vector3(0, inner_bottom_y() + _top_h, 0))


func total() -> float:
	var sum := 0.0
	for id in contents:
		sum += float(contents[id])
	return sum


func weight_grams() -> float:
	return super.weight_grams() + total()


## 밀가루와 물 비율이 반죽이 될 만한지
func is_doughable() -> bool:
	var flour := float(contents.get("flour", 0.0))
	var water := float(contents.get("water", 0.0))
	if flour < 50.0 or water < 20.0:
		return false
	var ratio := water / flour
	return ratio > 0.45 and ratio < 0.95


func has_dough() -> bool:
	return knead > 0.05 and is_doughable()


## 볼에 담을 수 있는 최대 무게 (g): 최대 개수 × 한 조각 무게, 조금 넉넉히
func dough_capacity_g() -> float:
	return float(GameData.section("process").get("bowl_max_pieces", 24)) * GameData.piece_grams() * 1.05


func dough_room_g() -> float:
	return maxf(dough_capacity_g() - total(), 0.0)


## 보이는 반죽 부피 배율: 최대 개수만큼 반죽이 알맞게 발효하면 볼 테두리(가득)까지 차게.
## 그보다 적으면 그 비율만큼만 차서, 양에 따라 반죽 크기가 달라 보인다.
var _vis_k := 0.0

func _visual_k() -> float:
	if _vis_k <= 0.0:
		var rim_ml := 0.0
		var y := inner_bottom_y()
		var top := height * 0.5 - WALL - 0.006
		while y < top:
			var r := inner_radius_at(y)
			rim_ml += PI * r * r * 0.001 * 1e6
			y += 0.001
		var rise_max := float(GameData.section("process").get("proof_rise", 2.0))
		_vis_k = rim_ml / maxf(dough_capacity_g() / 1.05 / 1.05 * rise_max, 1.0)
	return _vis_k


func add(id: String, grams: float) -> void:
	if grams <= 0.0:
		return
	if recipe_id == "" and total() <= 0.0:
		_set_recipe(GameData.selected_id() if GameData.selected_res.is_empty() else str(GameData.selected_res.get("recipe", "")), GameData.pieces(GameData.current_recipe()), GameData.selected_res)
	contents[id] = float(contents.get(id, 0.0)) + grams
	_update_tag()
	_refresh()


func add_knead(amount: float) -> void:
	if measure_result.is_empty():
		measure_result = measure_score(_recipe())
	knead += amount
	_refresh()


func add_proof(amount: float) -> void:
	proof += amount
	_refresh()


func clear() -> void:
	contents.clear()
	_set_recipe("", 0, {})
	knead = 0.0
	proof = 0.0
	measure_result = {}
	_refresh()


## 반죽을 꺼낸다 (작업대에 쏟기). 볼은 빈다.
## 상태를 통째로 넘겨서, 다시 볼에 담으면 이어서 반죽·발효할 수 있다.
func take_dough() -> Dictionary:
	var result := {
		"grams": total(),
		"contents": contents.duplicate(),
		"knead": knead,
		"proof": proof,
		"recipe_id": recipe_id,
		"res_info": res_info.duplicate(true),
		"measure_result": measure_result.duplicate(true),
		"quality": {
			"measure": float(measure_result.get("score", 0.0)),
			"knead": knead_score(),
			"proof": proof_score(proof),
		},
	}
	clear()
	return result


## 반죽(덩어리·조각)을 다시 볼에 담는다. 치댄 정도·발효 정도는 무게 비율로 섞인다.
func put_dough(d: Dictionary) -> void:
	var old_g := total()
	var add_g := float(d.get("grams", 0.0))
	if add_g <= 0.0:
		return
	if recipe_id == "" and str(d.get("recipe_id", "")) != "":
		_set_recipe(str(d.get("recipe_id", "")), GameData.pieces(GameData.recipe(str(d.get("recipe_id", "")))), d.get("res_info", {}))
	var add_contents: Dictionary = d.get("contents", {})
	for id in add_contents:
		contents[id] = float(contents.get(id, 0.0)) + float(add_contents[id])
	_update_tag()
	var sum := old_g + add_g
	var old_knead := knead if old_g > 0.0 else 0.0
	var old_proof := proof if old_g > 0.0 else 0.0
	knead = (old_knead * old_g + float(d.get("knead", 0.0)) * add_g) / sum
	proof = (old_proof * old_g + float(d.get("proof", 0.0)) * add_g) / sum
	if measure_result.is_empty():
		var m: Variant = d.get("measure_result", {})
		if m is Dictionary:
			measure_result = (m as Dictionary).duplicate(true)
	_refresh()


func _recipe() -> Dictionary:
	var r := GameData.recipe(recipe_id if recipe_id != "" else GameData.selected_id())
	if not res_info.is_empty():
		r = GameData.with_res(r, res_info)
	if recipe_pieces > 0:
		r["fixed_pieces"] = recipe_pieces  # 담을 때 정한 개수로 채점
	return r


## 이 볼의 레시피를 정해 둔다 (처음 재료를 넣을 때). 이름은 재료가 다 들어가야 볼에 적힌다.
func _set_recipe(id: String, n: int, res: Dictionary = {}) -> void:
	recipe_id = id
	recipe_pieces = n
	res_info = res.duplicate(true)
	_update_tag()


## 재료가 다 들어갔는지: 레시피의 모든 재료가 정해진 양의 tag_min_ratio 이상
func _ingredients_complete(rec: Dictionary) -> bool:
	var targets: Dictionary = GameData.recipe_targets(rec)
	if targets.is_empty():
		return false
	var k := float(GameData.section("process").get("tag_min_ratio", 0.9))
	for ing in targets:
		if float(contents.get(ing, 0.0)) < float(targets[ing]) * k:
			return false
	return true


## 담긴 재료로 본 빵 이름: 재료가 다 들어간 레시피 중 재료 가짓수가 가장 많은 것
## (예: 플레인 재료 + 먹물이면 먹물 소금빵). 반죽이 같은 레시피끼리는 이 볼에 정한 레시피.
func tag_recipe_id() -> String:
	if recipe_id == "" or total() <= 0.0:
		return ""
	var best := ""
	var best_n := -1
	for rid in GameData.recipe_ids():
		var rec := GameData.recipe(str(rid))
		if not res_info.is_empty() and str(rid) == recipe_id:
			rec = GameData.with_res(rec, res_info)
		if recipe_pieces > 0:
			rec["fixed_pieces"] = recipe_pieces
		var n := (rec.get("ingredients", {}) as Dictionary).size()
		if n == 0 or not _ingredients_complete(rec):
			continue
		if n > best_n or (n == best_n and str(rid) == recipe_id):
			best = str(rid)
			best_n = n
	return best


## 볼 옆면에 적힌 이름 (앞뒤 두 군데). 글자마다 볼 곡면을 따라 붙여 시야를 가리지 않는다.
func _update_tag() -> void:
	var rid := tag_recipe_id()
	var text := ""
	if rid != "":
		text = "%s %d개" % [str(GameData.recipe(rid).get("name", rid)), recipe_pieces]
		if not res_info.is_empty():
			text = "예약 " + text
	if text == _tag_text:
		return
	_tag_text = text
	if _tag != null:
		_tag.queue_free()
		_tag = null
	if text == "":
		return
	_tag = Node3D.new()
	_tag.name = "NameTag"
	add_child(_tag)
	var hh := height * 0.5
	var u := 0.6
	var y := -hh + (height - 0.004) * u
	var rr := radius_bottom + (radius_top - radius_bottom) * sqrt(u) + 0.0012
	# 벽 기울기 (위로 갈수록 바깥으로 벌어짐)
	var slope := atan((radius_top - radius_bottom) * 0.5 / sqrt(u) / (height - 0.004))
	var fs := 30
	var px := 0.00062
	var color := Color("#ffd98a") if not res_info.is_empty() else Color("#f3ece0")
	var widths: Array[float] = []
	var total_w := 0.0
	for ch in text:
		var w := fs * px * (0.98 if ch.unicode_at(0) > 0x3000 else (0.32 if ch == " " else 0.56))
		widths.append(w)
		total_w += w
	for side in 2:
		var a := -total_w * 0.5 / rr + PI * side
		for i in text.length():
			var ch := text[i]
			var mid := a + widths[i] * 0.5 / rr
			a += widths[i] / rr
			if ch == " ":
				continue
			var l := Label3D.new()
			l.text = ch
			l.font_size = fs
			l.pixel_size = px
			l.modulate = color
			l.outline_size = 0
			l.double_sided = false
			l.shaded = true
			l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# 글자 앞(+Z)이 볼 바깥을 보게
			l.basis = Basis(Vector3.UP, mid) * Basis(Vector3.RIGHT, -slope)
			l.position = Vector3(sin(mid) * rr, y, cos(mid) * rr)
			_tag.add_child(l)


## 레시피 대비 계량 점수 (0~100). 허용 오차(%) 안이면 감점 없음.
func measure_score(recipe: Dictionary) -> Dictionary:
	var targets: Dictionary = GameData.recipe_targets(recipe)
	var tolerance := float(recipe.get("tolerance_percent", 5.0))
	var penalty := 0.0
	var details := {}
	for id in targets:
		var target := float(targets[id])
		var actual := float(contents.get(id, 0.0))
		var err := absf(actual - target) / maxf(target, 0.001) * 100.0
		details[id] = {"target": target, "actual": actual, "error_percent": err}
		penalty += maxf(err - tolerance, 0.0)
	for id in contents:
		if not targets.has(id):
			details[id] = {"target": 0.0, "actual": float(contents[id]), "error_percent": 100.0}
			penalty += 20.0
	return {"score": clampf(100.0 - penalty, 0.0, 100.0), "details": details}


## 치댄 정도 점수: 덜 치대면 거칠고, 아주 오래 치대도 조금 떨어짐
func knead_score() -> float:
	if knead < 1.0:
		return clampf(lerpf(10.0, 100.0, (knead - 0.3) / 0.7), 10.0, 100.0)
	if knead < 1.5:
		return 100.0
	return clampf(lerpf(100.0, 70.0, (knead - 1.5) / 1.0), 70.0, 100.0)


## 발효 점수: 1.0 근처가 최고, 모자라거나 넘치면 감점
static func proof_score(p: float) -> float:
	if p < 0.85:
		return clampf(lerpf(30.0, 100.0, p / 0.85), 30.0, 100.0)
	if p <= 1.2:
		return 100.0
	return clampf(lerpf(100.0, 25.0, (p - 1.2) / 0.8), 25.0, 100.0)


## 발효 정도 → 부피 배율. 과발효되면 다시 꺼진다.
static func rise_factor(p: float) -> float:
	var r := float(GameData.section("process").get("proof_rise", 2.0))
	if p <= 1.0:
		return 1.0 + (r - 1.0) * p
	if p <= 1.3:
		return r + (r - 1.0) * 0.12 * (p - 1.0) / 0.3
	return maxf(r + (r - 1.0) * 0.12 - (p - 1.3) * 0.7 * (r - 1.0), 1.15)


# ---------------------------------------------------------------- 보이는 모양

func _refresh() -> void:
	if has_dough():
		_show_raw(1.0 - clampf(knead * 2.0, 0.0, 1.0))
		_show_dough()
	else:
		for lump in _lumps:
			lump.visible = false
		_ball.visible = false
		_show_raw(1.0)


## 재료 상태. dry_scale: 남은 가루 비율 (치대는 동안 줄어듦)
func _show_raw(dry_scale: float) -> void:
	var ingredients := GameData.section("ingredients")
	var dry_ml := 0.0
	var dry_g := 0.0
	var liquid_ml := 0.0
	var color_sum := Color(0, 0, 0, 0)
	var butter_g := 0.0
	var liquid_color := Color(0.75, 0.85, 0.9)
	for id in contents:
		var g := float(contents[id])
		var info: Dictionary = ingredients.get(id, {})
		var kind := str(info.get("kind", "powder"))
		var density := maxf(float(info.get("density", 1.0)), 0.01)
		var c := GameData.color(info.get("color"), Color.WHITE)
		match kind:
			"liquid":
				liquid_ml += g / density
				liquid_color = c
			"chunk":
				butter_g += g
			_:
				dry_ml += g / density
				dry_g += g
				color_sum += c * g
	dry_ml *= dry_scale
	if has_dough():
		liquid_ml *= dry_scale
		butter_g *= dry_scale

	var bottom := inner_bottom_y()
	var top := 0.0
	# 가루: 볼 안쪽 벽을 따라 차오르는 층 + 위에 봉긋한 더미 (볼 밖으로 삐져나오지 않음)
	if dry_ml > 0.05:
		var layer := _level_for_volume(dry_ml * 0.55)
		var peak := clampf(0.004 + dry_ml / 900.0 * 0.03, 0.004, 0.035)
		var key := "%d_%d" % [roundi(layer * 2000.0), roundi(peak * 2000.0)]
		if key != _mound_key:
			_mound_key = key
			_mound.mesh = _mound_mesh(layer, peak)
		_mound.position = Vector3.ZERO
		var base := color_sum / dry_g
		base.a = 1.0
		var wet := clampf(liquid_ml / maxf(dry_g, 1.0) * 1.2, 0.0, 1.0)
		_mound_mat.albedo_color = base.lerp(Color(0.86, 0.8, 0.68), wet * 0.6)
		_mound_mat.roughness = lerpf(1.0, 0.45, wet)
		_mound.visible = true
		top = layer + peak
	else:
		_mound.visible = false

	# 물: 볼 모양대로 부피 → 높이
	if liquid_ml > 0.5:
		var level := clampf(_level_for_volume(liquid_ml), 0.002, height - 0.01)
		var lr := inner_radius_at(bottom + level)
		_liquid.scale = Vector3(lr, 0.002, lr)
		_liquid.position = Vector3(0, bottom + level - 0.001, 0)
		var lc := liquid_color
		if dry_g > 0.0:
			lc = lc.lerp(Color(0.9, 0.86, 0.76), clampf(dry_g / (liquid_ml + dry_g), 0.0, 0.8))
		lc.a = 0.75
		_liquid_mat.albedo_color = lc
		_liquid.visible = true
		top = maxf(top, level)
	else:
		_liquid.visible = false

	# 버터 조각 (2.5g 마다 하나)
	var want := mini(int(butter_g / 2.5), 16)
	if want < _chunk_count:
		for child in _chunks.get_children():
			child.queue_free()
		_chunk_count = 0
	var rng := RandomNumberGenerator.new()
	while _chunk_count < want:
		rng.seed = 1000 + _chunk_count
		var a := rng.randf() * TAU
		var rr := rng.randf() * 0.045
		var cube := MeshInstance3D.new()
		cube.mesh = Kit.bevel_box(Vector3(0.016, 0.012, 0.014), 0.003)
		cube.material_override = Kit.material("butter", null, false)
		cube.position = Vector3(cos(a) * rr, bottom + 0.006 + top * (1.0 - rr / 0.06) * 0.8, sin(a) * rr)
		cube.rotation = Vector3(rng.randf() * 0.6, rng.randf() * TAU, rng.randf() * 0.6)
		_chunks.add_child(cube)
		_chunk_count += 1
	_top_h = top


## 반죽: 덩어리 여러 개 → 하나로 뭉쳐 매끈해짐. 발효하면 부풀어 볼을 채운다.
func _show_dough() -> void:
	var bottom := inner_bottom_y()
	var volume_ml := total() / 1.05 * rise_factor(proof) * _visual_k()
	# 뭉친 뒤(0.75)부터 다 치댈 때(1.0)까지 눈에 띄게: 울퉁불퉁·푸석한 무광 → 동그랗고 매끈한 윤기
	var smooth := clampf((knead - 0.75) / 0.25, 0.0, 1.0)
	smooth = smooth * smooth * (3.0 - 2.0 * smooth)
	var over := clampf((proof - 1.3) / 0.7, 0.0, 1.0)
	# 거칠다 → 매끈하다 (과발효되면 다시 주름지고 칙칙해짐)
	_dough_mat.roughness = lerpf(1.0, 0.32, smooth) + over * 0.3
	_dough_mat.normal_scale = lerpf(1.8, 0.04, smooth) + over * 0.8
	# 발효되면 부풀어 표면이 팽팽하고 밝아진다
	var risen := clampf(proof, 0.0, 1.0) * (1.0 - over)
	_dough_mat.normal_scale *= lerpf(1.0, 0.5, risen)
	_dough_mat.albedo_color = Color("#d8c9a8").lerp(Color("#f6eedd"), smooth).lerp(Color("#f8f0de"), risen * 0.6).lerp(Color("#d9cfba"), over)

	# 덩어리들: 치댈수록 가운데로 모이고, 0.75 쯤엔 하나로 합쳐짐
	var gather := clampf(knead / 0.75, 0.0, 1.0)
	var lump_share := 1.0 - clampf((knead - 0.45) / 0.3, 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	for i in LUMPS:
		var lump := _lumps[i]
		if lump_share <= 0.01:
			lump.visible = false
			continue
		rng.seed = 77 + i
		var size := rng.randf_range(0.6, 1.3)
		var lump_ml := volume_ml * lump_share / LUMPS * size
		var r := pow(lump_ml / (4.0 / 3.0 * PI), 1.0 / 3.0) / 100.0
		var a := rng.randf() * TAU
		var spread := lerpf(inner_radius_at(bottom + r * 0.3) - r * 1.05, 0.01, gather)
		var dist := rng.randf_range(0.3, 1.0) * maxf(spread, 0.0)
		lump.scale = Vector3(r, r * 0.8, r * rng.randf_range(0.8, 1.2))
		lump.position = Vector3(cos(a) * dist, bottom + r * 0.8, sin(a) * dist)
		lump.visible = true

	# 하나로 뭉친 반죽
	var ball_share := clampf((knead - 0.45) / 0.3, 0.0, 1.0)
	if ball_share > 0.01:
		var rise_max := float(GameData.section("process").get("proof_rise", 2.0))
		var vis := (rise_factor(proof) - 1.0) / maxf(rise_max - 1.0, 0.01)
		var flat := lerpf(0.7, 0.45, over)
		var base_ml := total() / 1.05 * ball_share * _visual_k()
		# 덜 치댄 반죽은 표면이 울퉁불퉁 (다 치대면 0)
		var bumps := (1.0 - smooth) * (1.0 - clampf(vis, 0.0, 1.0) * 0.7)
		var key := "%d_%d_%d_%d" % [roundi(vis * 200.0), roundi(base_ml), roundi(flat * 100.0), roundi(bumps * 12.0)]
		if key != _ball_key:
			_ball_key = key
			_ball.mesh = _roughen(_dough_mesh(base_ml, flat, vis), roundi(bumps * 12.0) / 12.0 * 0.005)
		_ball.position = Vector3(0, bottom, 0)
		_ball.visible = true
	else:
		_ball.visible = false


## 부피(ml)만큼 채우면 바닥에서 몇 m 높이까지 차는지
func _level_for_volume(ml: float) -> float:
	var step := 0.001
	var y := inner_bottom_y()
	var vol := 0.0
	var top := height * 0.5 - 0.005
	while y < top:
		var r := inner_radius_at(y)
		var dv := PI * r * r * step * 1e6
		if vol + dv >= ml:
			return y - inner_bottom_y() + step * (ml - vol) / dv
		vol += dv
		y += step
	return top - inner_bottom_y()


## 볼 벽을 따라 layer 높이까지 차고, 위로 peak 만큼 봉긋한 가루 더미
func _mound_mesh(layer: float, peak: float) -> ArrayMesh:
	var bottom := inner_bottom_y()
	var pts := PackedVector2Array([Vector2(0, bottom)])
	var steps := 6
	for i in steps + 1:
		var y := bottom + layer * float(i) / steps
		pts.append(Vector2(inner_radius_at(y), y))
	var rl := inner_radius_at(bottom + layer)
	var yl := bottom + layer
	pts.append(Vector2(rl * 0.75, yl + peak * 0.45))
	pts.append(Vector2(rl * 0.45, yl + peak * 0.85))
	pts.append(Vector2(rl * 0.18, yl + peak * 0.98))
	pts.append(Vector2(0, yl + peak))
	return Kit.lathe(pts, 32, 50.0)


## 볼 안에 앉은 반죽. vis: 발효로 부푼 정도 (0 = 막 치댄 상태, 1 = 알맞게 발효, 1보다 크면 더 봉긋).
## 알맞게 부푼 높이는 반죽 양에 따라: 최대 개수(process.bowl_max_pieces)면 볼 테두리까지, 적으면 그만큼 낮게.
func _dough_mesh(base_ml: float, flat: float, vis: float) -> ArrayMesh:
	var bottom := inner_bottom_y()
	var r0 := minf(pow(base_ml / (2.0 / 3.0 * PI * flat), 1.0 / 3.0) / 100.0, inner_radius_at(bottom + 0.02))
	var h0 := base_ml / (2.0 / 3.0 * PI * pow(r0 * 100.0, 2.0)) / 100.0
	# 볼 바닥이 좁아 둥근 덩어리로 못 놓이면 (반죽이 많으면) 위로 솟지 않고 볼 아래쪽을 채운 낮은 돔으로.
	# 치대기만 한 반죽이 발효한 것처럼 볼 가득 부풀어 보이던 것 고침
	h0 = minf(h0, _level_for_volume(base_ml) * 1.25)
	var rim := height - WALL - 0.006
	var rise_max := float(GameData.section("process").get("proof_rise", 2.0))
	var full := clampf(_level_for_volume(base_ml * rise_max) * 1.1, h0, rim)
	var h := maxf(lerpf(h0, full, vis), h0 * 0.8)
	if h > rim + 0.03:
		h = rim + 0.03
	# 부풀수록 볼 벽에 붙어 넓어진다
	var r := lerpf(r0, inner_radius_at(bottom + minf(h, rim) * 0.6), clampf(vis, 0.0, 1.0) * 0.85)
	var pts := PackedVector2Array([Vector2(0, 0)])
	var fracs := [0.0, 0.15, 0.35, 0.55, 0.72, 0.85, 0.94, 1.0]
	var widths := [0.75, 0.97, 1.0, 0.97, 0.86, 0.66, 0.4, 0.0]
	for i in fracs.size():
		var y: float = h * float(fracs[i])
		var w: float = r * float(widths[i])
		if i < 5:
			w = minf(w, inner_radius_at(bottom + y))
		pts.append(Vector2(w, y))
	_top_h = h
	return Kit.lathe(pts, 36, 60.0)


## 반죽 표면을 울퉁불퉁하게 (덜 치댄 상태). 위치로 정한 물결이라 이음매도 같이 움직인다.
func _roughen(mesh: ArrayMesh, amp: float) -> ArrayMesh:
	if amp <= 0.0001 or mesh == null:
		return mesh
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in verts.size():
		var v := verts[i]
		if v.y < 0.004:
			continue  # 바닥은 볼에 붙어 있게
		var n := sin(v.x * 160.0 + v.z * 70.0) * cos(v.z * 150.0 - v.y * 110.0) + 0.6 * sin(v.y * 240.0 + v.x * 130.0 - v.z * 90.0)
		verts[i] = v + norms[i] * n * amp
	arrays[Mesh.ARRAY_VERTEX] = verts
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out



# ---------------------------------------------------------------- 멀티 2단계

func net_state() -> Dictionary:
	var c := {}
	for k in contents:
		c[k] = snappedf(float(contents[k]), 0.1)
	return {"n": display_name, "h": is_held, "contents": c, "knead": snappedf(knead, 0.01), "proof": snappedf(proof, 0.01),
		"mr": measure_result, "recipe_id": recipe_id, "pieces": recipe_pieces, "res": res_info}


func apply_net_state(d: Dictionary) -> void:
	contents = (d.get("contents", {}) as Dictionary).duplicate()
	knead = float(d.get("knead", 0.0))
	proof = float(d.get("proof", 0.0))
	measure_result = (d.get("mr", {}) as Dictionary).duplicate(true)
	recipe_id = str(d.get("recipe_id", ""))
	recipe_pieces = int(d.get("pieces", 0))
	res_info = (d.get("res", {}) as Dictionary).duplicate(true)
	is_held = bool(d.get("h", false))
	if is_held:
		_pass_players()
	display_name = str(d.get("n", display_name))
	_update_tag()
	_refresh()
