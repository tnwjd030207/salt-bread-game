extends "res://scripts/customer.gd"
## 멀티: 같이 하는 사람 (방장 화면에선 들어온 친구, 들어온 사람 화면에선 방장).
## 손님 몸을 그대로 쓰고 제빵사 앞치마·모자, 머리 위 닉네임, 들고 있는 물건 이름을 단다. 움직임은 받은 값을 부드럽게 따라감

const AvatarScript := preload("res://scripts/avatar.gd")

var nick := ""
## 그 사람이 꾸미기에서 고른 모습 (avatar.gd). 비어 있으면 기본 모습
var avatar: Dictionary = {}
## 꾸미기 화면 미리보기: 가게 없이 몸·옷만 만들고 움직이지 않음
var preview := false
var _name_tag: Label3D
var _held_tag: Label3D
var _held_box: MeshInstance3D
var _pitch := 0.0


func _ready() -> void:
	add_to_group("remote_player")
	net_puppet = true
	net_ctype = "normal"
	net_age = "adult"
	ctype = "normal"
	age = "adult"
	unique_look = false
	uniform = true
	# 같이 하는 사람은 늘 흰 제빵사 옷(긴팔 상의·바지)·제빵 모자·앞치마. 얼굴·머리·악세서리는 그 사람이 꾸미기에서 고른 것
	var av := AvatarScript.normalize(avatar)
	seed_value = AvatarScript.seed_of(av)  # 모습이 같으면 두 화면에서 같게
	var mp0 := GameData.section("multiplayer")
	var uni := GameData.color(mp0.get("uniform_color"), Color("#f3f0e8"))
	var uni_p := GameData.color(mp0.get("uniform_pants_color"), Color("#e9e5dc"))
	look_override = AvatarScript.to_look(av)
	look_override.merge({"shirt_c": uni, "pants_c": uni_p, "jacket": false, "coat": false, "short_sleeve": false, "scarf": false, "bag": ""}, true)
	if preview:
		sync_to_physics = false
		collision_layer = 0
		collision_mask = 0
		_rng.seed = seed_value
		_build_body(GameData.section("customers"))
		_add_uniform()
		set_physics_process(false)
		return
	super._ready()
	# 보이기만 하는 모습: 부딪히지 않음 (위치가 조금 늦게 와서 서로 밀어내지 않게, 방장 화면의 보이지 않는 손 시선도 안 가림)
	collision_layer = 0
	collision_mask = 0
	_state = "player"
	visible = false  # 첫 위치를 받기 전엔 안 보임
	set_meta("fixture_name", "%s (같이 하는 사람)" % nick)
	_add_uniform()
	_name_tag = Label3D.new()
	_name_tag.text = nick
	_name_tag.position = Vector3(0, 2.2 * _height, 0)
	_name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_tag.font_size = 52
	_name_tag.pixel_size = 0.0019
	_name_tag.outline_size = 10
	_name_tag.modulate = Color("#ffe9a8")
	_name_tag.outline_modulate = Color(0.15, 0.1, 0.06, 0.95)
	_name_tag.no_depth_test = true
	if Props.font != null:
		_name_tag.font = Props.font
	add_child(_name_tag)
	_held_tag = Label3D.new()
	_held_tag.position = Vector3(0, 1.98 * _height, 0)
	_held_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_held_tag.font_size = 34
	_held_tag.pixel_size = 0.0019
	_held_tag.outline_size = 8
	_held_tag.modulate = Color("#fff6dc")
	_held_tag.outline_modulate = Color(0.15, 0.12, 0.1, 0.9)
	_held_tag.visible = false
	if Props.font != null:
		_held_tag.font = Props.font
	add_child(_held_tag)
	# 들고 있는 물건 (모양은 아직 상자 하나로)
	_held_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.1, 0.12)
	_held_box.mesh = bm
	_held_box.material_override = Props.mi_("plastic_white")
	_held_box.visible = false
	if _arms.size() > 1:
		_arms[1].add_child(_held_box)
		_held_box.position = Vector3(0.12, -0.6, 0.12)


## 앞치마(고른 색) + 흰 제빵사 옷 장식 + 모자. 모자 띠는 머리 모양마다 머리카락을 다 덮는 굵기 (game_data avatar.hair_fit)
func _add_uniform() -> void:
	var mp := GameData.section("multiplayer")
	var apron_col := Color(str(_look.get("apron_c", mp.get("apron_color", "#8a5a2b"))))
	var apron := Props.mi_("sleeve", apron_col)
	var hem := Props.mi_("sleeve", apron_col.darkened(0.18) if apron_col.get_luminance() > 0.2 else apron_col.lightened(0.18))
	# 앞치마: 가슴받이·허리끈·주머니·목끈·뒤 리본
	Props.box(_body, Vector3(0.3, 0.6, 0.012), Vector3(0, 1.02, 0.118), apron, 0.004)
	Props.box(_body, Vector3(0.3, 0.018, 0.006), Vector3(0, 1.311, 0.126), hem, 0.002)  # 윗단
	Props.box(_body, Vector3(0.3, 0.018, 0.006), Vector3(0, 0.729, 0.126), hem, 0.002)  # 아랫단
	Props.box(_body, Vector3(0.365, 0.03, 0.218), Vector3(0, 1.0, 0), apron, 0.008)  # 허리끈
	Props.box(_body, Vector3(0.17, 0.1, 0.008), Vector3(0, 0.86, 0.127), hem, 0.003)  # 주머니
	Props.box(_body, Vector3(0.004, 0.09, 0.004), Vector3(0, 0.858, 0.132), apron, 0.001)  # 주머니 가운데 박음질
	for side: float in [-1.0, 1.0]:
		# 목끈: 가슴 앞으로 올라가다 둥근 어깨를 따라 뒤로 (몸에서 안 뜨게)
		Props.box(_body, Vector3(0.024, 0.075, 0.01), Vector3(side * 0.1, 1.355, 0.116), apron, 0.003, Vector3(0, 0, side * 14.0))
		Props.box(_body, Vector3(0.024, 0.07, 0.01), Vector3(side * 0.088, 1.41, 0.092), apron, 0.003, Vector3(-48.0, 0, side * 14.0))
		Props.box(_body, Vector3(0.06, 0.034, 0.012), Vector3(side * 0.032, 1.0, -0.116), apron, 0.006, Vector3(0, 0, side * 22.0))  # 뒤 리본
		Props.box(_body, Vector3(0.022, 0.12, 0.008), Vector3(side * 0.022, 0.93, -0.114), apron, 0.003, Vector3(0, 0, side * 8.0))  # 리본 끝
	Props.box(_body, Vector3(0.026, 0.03, 0.016), Vector3(0, 1.0, -0.118), hem, 0.006)  # 리본 매듭
	# 가슴받이 가운데 작은 소금빵 자수
	var bread := Props.mi_("sleeve", Color("#d9a45a"))
	Props.box(_body, Vector3(0.07, 0.034, 0.006), Vector3(0, 1.2, 0.126), bread, 0.012)
	for k in 3:
		Props.box(_body, Vector3(0.004, 0.024, 0.003), Vector3(-0.018 + k * 0.018, 1.2, 0.13), Props.mi_("sleeve", Color("#a8743a")), 0.001, Vector3(0, 0, 25.0))
	# 제빵사 옷: 세운 깃 + 두 줄 단추 (가슴받이 위로 보이는 것)
	var coat := Props.mi_("sleeve", GameData.color(mp.get("uniform_color"), Color("#f3f0e8")))
	Props.cyl(_body, 0.058, 0.04, Vector3(0, 1.462, 0), coat, Vector3.ZERO, 16)
	var btn := Props.mi_("plastic_white", Color("#d6cfc2"))
	for side: float in [-1.0, 1.0]:
		Props.box(_body, Vector3(0.018, 0.018, 0.008), Vector3(side * 0.055, 1.38, 0.112), btn, 0.006)
	if _head != null:
		var white := Props.mi_("plastic_white")
		var fold := Props.mi_("plastic_white", Color("#e2ddd3"))
		var r := AvatarScript.hat_radius(int(_look.get("hair", 0)))
		Props.cyl(_head, r, 0.085, Vector3(0, 0.2625, -0.005), white, Vector3.ZERO, 24)  # 띠 (y 0.22~0.305)
		Props.cyl(_head, r + 0.0015, 0.008, Vector3(0, 0.3, -0.005), fold, Vector3.ZERO, 24)  # 띠 윗선
		Props.cyl(_head, r + 0.018, 0.12, Vector3(0, 0.36, -0.005), white, Vector3.ZERO, 24)  # 위 부푼 곳
		Props.cyl(_head, r + 0.008, 0.014, Vector3(0, 0.425, -0.005), white, Vector3.ZERO, 24)  # 둥근 윗면
		for i in 16:  # 부푼 곳 주름
			var a := float(i) / 16.0 * TAU
			var rr := r + 0.0195
			Props.box(_head, Vector3(0.008, 0.108, 0.006), Vector3(sin(a) * rr, 0.362, cos(a) * rr - 0.005), fold, 0.002, Vector3(0, rad_to_deg(a), 0))


func apply_player(d: Dictionary) -> void:
	if d.is_empty():
		return
	var pa: Array = d.get("p", [0, 0, 0])
	_net_pos = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	# 플레이어 시선은 -Z, 몸은 +Z 가 앞 → 반 바퀴
	_net_yaw = float(d.get("y", 0.0)) + PI
	_pitch = float(d.get("pitch", 0.0))
	_eye = float(d.get("eye", _eye))
	act = str(d.get("act", ""))
	if not _net_has:
		_net_has = true
		visible = true
		global_position = _net_pos
		rotation.y = _net_yaw
	var held := str(d.get("held", ""))
	_held_tag.visible = held != ""
	_held_tag.text = held
	_held_box.visible = false  # 2단계: 든 물건은 진짜 물건이 손을 따라 보임
	var nm := str(d.get("name", ""))
	if nm != "" and nm != nick:
		nick = nm
		_name_tag.text = nm


var act := ""  ## 지금 하는 일: pour(붓기) / shape(밀기·말기) / wipe(닦기) / "" (팔 움직임)
var _eye := 1.62
var _pitch_s := 0.0
var _act_t := 0.0


## 이 사람 눈(카메라) 자리·방향 (부드럽게 따라간 몸 기준). 든 물건을 여기에 붙여 보여 줌
func eye_transform() -> Transform3D:
	var yaw := rotation.y - PI
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, _pitch_s)
	return Transform3D(b, global_position + Vector3.UP * _eye)


func _puppet_process(delta: float) -> void:
	super._puppet_process(delta)
	_pitch_s = lerpf(_pitch_s, _pitch, clampf(delta * 8.0, 0.0, 1.0))
	_act_t += delta
	# 든 물건이 있으면 두 팔을 앞으로, 일하는 중이면 팔을 움직임, 고개는 보는 쪽으로
	var holding := _held_tag != null and _held_tag.visible
	var k := clampf(delta * 10.0, 0.0, 1.0)
	if holding or act != "":  # 빈손이면 걷는 팔 흔들기 그대로
		for i in _arms.size():
			var goal := -1.2 + _pitch_s * 0.5
			match act:
				"pour": goal += 0.25 if i == 1 else 0.0
				"shape": goal += sin(_act_t * 7.0 + float(i) * PI) * 0.25
				"wipe": goal += sin(_act_t * 9.0 + float(i) * PI) * 0.2
			_arms[i].rotation.x = lerpf(_arms[i].rotation.x, goal, k)
	if _head != null:
		_head.rotation.x = lerpf(_head.rotation.x, -_pitch * 0.6, clampf(delta * 8.0, 0.0, 1.0))
