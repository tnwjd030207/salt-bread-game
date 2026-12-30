extends RigidBody3D
## 집을 수 있는 물건.
## 들고 있을 때 player.gd 가 위치를 순간이동시키지 않고 속도로 끌고 다닌다.
## 그래서 물리 엔진이 충돌을 계속 처리하고, 벽·기구를 뚫지 않는다.

var display_name := ""
var is_held := false
## 붓거나 넣을 수 있는 재료 id (data 의 ingredients). 빈 문자열이면 재료가 아님.
var ingredient := ""
## 도구 종류 ("scraper" 등). 빈 문자열이면 도구 아님.
var tool_kind := ""
## 붓는 입구 위치 (물건 기준 로컬 좌표)
var pour_offset := Vector3.ZERO
## 충돌 모양의 반 크기 (로컬). 놓을 높이·저울 판정에 쓴다.
var half_extents := Vector3(0.05, 0.05, 0.05)
## 들었을 때의 자세 (나를 기준으로). 떨어뜨려 뒤집혀도 집으면 이 자세로 돌아온다.
var upright_basis := Basis.IDENTITY
## true 면 내려놓고 멈춘 뒤 그 자리에 고정된다 (다른 물건에 부딪혀도 안 움직임). 다시 집으면 풀림.
var anchor_when_resting := false
## true 면 내려놓았을 때 굴러가지 않는다 (밀대처럼 둥근 물건). 미끄러지기만 하고 멈춘다.
var no_roll := false
## 처음 놓여 있던 자리. 바닥 밑으로 빠지는 등 사라지면 여기로 돌아온다.
var home_transform := Transform3D.IDENTITY
var has_home := false
## 반죽기·발효기 등에 끼워져 있으면 그 기구의 Logic 노드. 빈손으로 클릭하면 기구가 처리한다.
var holder: Node = null

var _rest_time := 0.0


func _physics_process(delta: float) -> void:
	# 바닥 밑으로 빠졌으면 처음 자리로 돌려놓는다
	if has_home and not is_held and global_position.y < -0.5:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		global_transform = home_transform
		return
	if not anchor_when_resting or is_held or freeze:
		return
	if linear_velocity.length() < 0.03 and angular_velocity.length() < 0.1:
		_rest_time += delta
		if _rest_time > 0.25:
			freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			freeze = true
	else:
		_rest_time = 0.0


func _ready() -> void:
	add_to_group("items")
	continuous_cd = true
	linear_damp = 0.3
	angular_damp = 1.5
	var mat := PhysicsMaterial.new()
	mat.bounce = 0.0
	mat.friction = 0.9
	physics_material_override = mat
	axis_lock_angular_x = no_roll
	axis_lock_angular_y = no_roll
	axis_lock_angular_z = no_roll


func set_held(held: bool) -> void:
	is_held = held
	_rest_time = 0.0
	if held:
		freeze = false
	gravity_scale = 0.0 if held else 1.0
	angular_damp = 6.0 if held else 1.5
	# 둥근 물건은 놓은 동안 회전을 잠가서 굴러떨어지지 않게
	var lock := no_roll and not held
	axis_lock_angular_x = lock
	axis_lock_angular_y = lock
	axis_lock_angular_z = lock
	sleeping = false


## 저울에 올렸을 때 무게 (g)
func weight_grams() -> float:
	return mass * 1000.0


## 지금 자세에서 중심~바닥 높이
func vertical_half_extent() -> float:
	var b := global_basis
	return absf(b.x.y) * half_extents.x + absf(b.y.y) * half_extents.y + absf(b.z.y) * half_extents.z
