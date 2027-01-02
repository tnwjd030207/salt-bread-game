extends Node3D
## 기구 동작의 공통 부분. 기구 노드 아래 "Logic" 이름으로 붙는다.
## player.gd 는 get_action(held, hit_pos) 로 안내 문구를 받고, interact(held, hit_pos) 로 실행한다.
## interact 결과 (Dictionary):
##   "take": true  → 기구가 손에 든 물건을 가져감 (플레이어는 손을 비움)
##   "give": 물건   → 기구가 물건을 플레이어 손에 줌

## 기구 크기 (main.gd 가 넣어 줌)
var size := Vector3.ONE
var solid := false  ## 속이 꽉 찬 기구(계산대): 안 어디에든 물건이 끼면 빼 줌 (아니면 밑바닥에 깔린 것만)

## 기구 안에 끼워 둔 물건 -> 자리 (기구 기준 Transform3D). 매 프레임 그 자리로 맞춘다.
var _seated: Dictionary = {}
## 기구에서 막 꺼낸 물건: 기구 몸통과 겹친 동안은 서로 충돌하지 않게 둔다
var _leaving: Array[RigidBody3D] = []
var _trap_t := 0.0  ## 몸통 안에 끼인 물건 살피기 (0.5초마다)


func get_action(_held: Object, _hit_pos: Vector3) -> String:
	return ""


func interact(_held: Object, _hit_pos: Vector3) -> Dictionary:
	return {}


func body() -> StaticBody3D:
	return get_parent() as StaticBody3D


## 물건을 기구 안 local_xform 자리에 끼운다 (부드럽게 미끄러져 들어가고, 그 뒤로 고정)
func hold_item(item: RigidBody3D, local_xform: Transform3D) -> void:
	_leaving.erase(item)
	item.call("set_held", false)
	item.add_collision_exception_with(body())
	item.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	item.freeze = true
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	_seated[item] = local_xform
	item.set("holder", self)


## 기구에서 꺼낸다. 몸통 밖으로 나갈 때까지 충돌 예외를 유지.
func release_item(item: RigidBody3D) -> void:
	_seated.erase(item)
	item.set("holder", null)
	if not _leaving.has(item):
		_leaving.append(item)


func _physics_process(delta: float) -> void:
	# 들어온 사람 화면: 물건 위치는 방장이 보내 준 대로 (여기서 또 자리로 당기면 둘이 싸워서 철판 등이 떨림)
	if net_view_only():
		return
	for item: Variant in _seated.keys():
		if not is_instance_valid(item):
			_seated.erase(item)
			continue
		var rb := item as RigidBody3D
		var target: Transform3D = body().global_transform * (_seated[item] as Transform3D)
		if rb.global_position.distance_to(target.origin) < 0.001:
			rb.global_transform = target
		else:
			rb.global_transform = rb.global_transform.interpolate_with(target, clampf(delta * 14.0, 0.0, 1.0))

	_trap_t -= delta
	if _trap_t <= 0.0:
		_trap_t = 0.5
		_free_trapped()
	var half := size * 0.5 + Vector3.ONE * 0.2
	for i in range(_leaving.size() - 1, -1, -1):
		var leaving := _leaving[i]
		if not is_instance_valid(leaving):
			_leaving.remove_at(i)
			continue
		var local := body().to_local(leaving.global_position)
		# 꺼낸 뒤 손에서 바로 내려놓았으면 (아직 기구 가까이) 충돌을 다시 켬: 안 그러면 기구 속으로 빠짐 (싱크대 위 철판 등)
		var dropped := not bool(leaving.get("is_held")) and not leaving.freeze and leaving.get("holder") == null
		if dropped or absf(local.x) > half.x or absf(local.y) > half.y or absf(local.z) > half.z:
			leaving.remove_collision_exception_with(body())
			_leaving.remove_at(i)


## 기구 몸통(충돌 상자) 안에 끼인 물건을 앞쪽 바닥으로 빼 준다.
## (예: 오븐에서 꺼낸 철판을 오븐 앞 아래쪽에서 놓으면 오븐 받침 밑에 깔려 클릭도 안 되던 것)
func _free_trapped() -> void:
	var b := body()
	if b == null or not is_inside_tree():
		return
	var h := size * 0.5
	for n in get_tree().get_nodes_in_group("items"):
		var it := n as RigidBody3D
		if it == null or it.is_queued_for_deletion() or bool(it.get("is_held")) or it.get("holder") != null or _seated.has(it):
			continue
		if it.freeze and it.collision_layer == 2:
			continue  # 철판에 실린 빵 (철판을 따라감)
		var lp := b.to_local(it.global_position)
		# 기구 밑바닥 쪽(아래 20cm)에 가만히 깔린 것만 (알바가 들고 지나가는 볼 같은 건 건드리지 않음)
		var top := (h.y - 0.02) if solid else minf(h.y - 0.02, -h.y + 0.2)
		if absf(lp.x) > h.x - 0.02 or lp.y > top or lp.y < -h.y - 0.05 or absf(lp.z) > h.z - 0.02:
			continue
		if it.linear_velocity.length() > 0.05:
			continue
		var vh := float(it.call("vertical_half_extent")) if it.has_method("vertical_half_extent") else 0.05
		# 앞(+Z) 바닥으로. 꽉 찬 기구는 가까운 쪽(앞/뒤) 바닥으로
		var side := -1.0 if solid and lp.z < 0.0 else 1.0
		var out := Vector3(clampf(lp.x, -h.x + 0.2, h.x - 0.2), -h.y + vh + 0.02, side * (h.z + 0.35))
		it.remove_collision_exception_with(b)
		_leaving.erase(it)
		it.freeze = false
		it.linear_velocity = Vector3.ZERO
		it.angular_velocity = Vector3.ZERO
		it.global_transform = Transform3D(Basis(Vector3.UP, b.global_rotation.y) * (it.get("upright_basis") if it.get("upright_basis") is Basis else Basis.IDENTITY), b.global_transform * out)


## 멀티 2단계: 친구 화면에 보여 줄 상태 (문·스위치 등). 물건은 Node 그대로 두면 net_sync 가 번호로 바꿈
func net_state() -> Dictionary:
	return {}


func apply_net(_d: Dictionary) -> void:
	pass


## 멀티로 들어온 사람 화면인지 (여기선 굽기·반죽·물 채우기 같은 일을 직접 하지 않고 보여 주기만)
func net_view_only() -> bool:
	return is_inside_tree() and preload("res://scripts/net.gd").is_guest(get_tree())


func hud_toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("toast", text)
