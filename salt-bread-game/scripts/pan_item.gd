extends "res://scripts/pickable_item.gd"
## 철판. 집을 때 위에 올려 둔 반죽을 함께 들고 다닌다 (오븐에 넣을 때도 같이 들어감).
## 실려 있는 반죽은 철판에 붙어 따라다니고, 플레이어가 직접 집으면 철판에서 떨어진다.

## 실린 물건 -> 철판 기준 Transform3D
var _carried: Dictionary = {}
## 실린 물건의 원래 충돌 층 {물건: [layer, mask]}
var _saved_layers: Dictionary = {}
## 구워서 기름이 묻었지만 아직 빵이 올라 있음: 빵을 다 내리면 그때 기름때가 보인다 (그 전엔 오븐에 다시 넣을 수 있음)
var greasy_pending := false
var _grease_t := 0.0


func carried_items() -> Array:
	var out: Array = []
	for item in _carried.keys():
		if is_instance_valid(item):
			out.append(item)
	return out


func set_held(held: bool) -> void:
	super.set_held(held)
	if held:
		_gather()


## 철판 윗면에 놓인 반죽들을 싣는다
func _gather() -> void:
	var inv := global_transform.affine_inverse()
	for node in get_tree().get_nodes_in_group("items"):
		var item := node as RigidBody3D
		if item == null or item == self or _carried.has(item) or not item.has_method("bake"):
			continue
		if bool(item.get("is_held")):
			continue
		if item.freeze and item.collision_layer == 2:
			continue  # 다른 철판에 이미 실린 것 (팬 랙 위 칸)
		var local: Vector3 = inv * item.global_position
		if absf(local.x) > half_extents.x + 0.01 or absf(local.z) > half_extents.z + 0.01:
			continue
		if local.y < -half_extents.y or local.y > half_extents.y + 0.09:
			continue
		_carried[item] = inv * item.global_transform
		_saved_layers[item] = [item.collision_layer, item.collision_mask]
		item.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		item.freeze = true
		# 실린 동안은 다른 것과 부딪히지 않는다 (조준선에는 걸려서 집을 수 있음)
		item.collision_layer = 2
		item.collision_mask = 0


## 물건을 지금 자리 그대로 철판에 싣는다 (아침에 어제 남은 빵을 되돌릴 때)
func carry(item: RigidBody3D) -> void:
	if _carried.has(item):
		return
	_carried[item] = global_transform.affine_inverse() * item.global_transform
	_saved_layers[item] = [item.collision_layer, item.collision_mask]
	item.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	item.freeze = true
	item.collision_layer = 2
	item.collision_mask = 0


## 실린 물건을 철판에서 떼어 낸다 (진열대로 옮길 때)
func release_carried(item: Object) -> void:
	_drop_item(item)


func _drop_item(item: Object) -> void:
	_carried.erase(item)
	if is_instance_valid(item) and _saved_layers.has(item):
		var saved: Array = _saved_layers[item]
		(item as RigidBody3D).collision_layer = int(saved[0])
		(item as RigidBody3D).collision_mask = int(saved[1])
	_saved_layers.erase(item)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if greasy_pending:
		_grease_t -= delta
		if _grease_t <= 0.0:
			_grease_t = 0.25
			if items_on_top().is_empty() and not _in_oven():
				greasy_pending = false
				var d := preload("res://scripts/dirt.gd").attach(self, "pan", "철판 기름때", Vector2(half_extents.x * 2.0 - 0.04, half_extents.z * 2.0 - 0.04), half_extents.y)
				d.call("soil", 1.0)
	if preload("res://scripts/net.gd").is_guest(get_tree()):
		return  # 들어온 사람 화면: 철판 위 빵 위치도 방장 기준 (여기서 또 옮기면 떨림)
	for item: Variant in _carried.keys():
		if not is_instance_valid(item):
			_carried.erase(item)
			_saved_layers.erase(item)
			continue
		var rb := item as RigidBody3D
		if bool(rb.get("is_held")):
			_drop_item(rb)
			continue
		rb.global_transform = global_transform * (_carried[item] as Transform3D)


## 오븐 안에 있는지 (오븐이 잡고 있으면)
func _in_oven() -> bool:
	for o in get_tree().get_nodes_in_group("oven"):
		if o.has_method("holds_pan") and bool(o.call("holds_pan", self)):
			return true
	return false


## 철판 위에 있는 반죽·빵 (들고 있으면 실린 것, 내려놓았으면 윗면에 놓인 것)
func items_on_top() -> Array:
	if not _carried.is_empty():
		return carried_items()
	var out: Array = []
	var inv := global_transform.affine_inverse()
	for node in get_tree().get_nodes_in_group("items"):
		var item := node as RigidBody3D
		if item == null or item == self or not item.has_method("bake") or bool(item.get("is_held")):
			continue
		var local: Vector3 = inv * item.global_position
		if absf(local.x) <= half_extents.x + 0.01 and absf(local.z) <= half_extents.z + 0.01 \
				and local.y >= -half_extents.y and local.y <= half_extents.y + 0.09:
			out.append(item)
	return out


## 이 빵(반죽)이 놓인 철판 (없으면 null)
static func pan_of(item: Node) -> Node:
	for node in item.get_tree().get_nodes_in_group("items"):
		if node.has_method("items_on_top") and (node.call("items_on_top") as Array).has(item):
			return node
	return null
