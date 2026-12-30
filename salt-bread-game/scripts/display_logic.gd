extends "res://scripts/fixture_logic.gd"
## 진열대. 구운 빵을 들고 클릭하면 빈 자리에 놓이고, 철판째 들고 클릭하면 철판 위 빵을 모두 옮긴다.
## 빈손으로 빵을 클릭하면 다시 꺼낸다. 손님은 take_for_customer() 로 빵을 가져간다.

const DoughScript := preload("res://scripts/dough_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")




## 자리마다 놓인 빵 (없으면 null)
var slots: Array = []
var _slot_pos: Array[Vector3] = []
## 쓸 수 있는 자리 수 (산 줄 수 × 한 줄 칸 수)
var _usable := 0


func _ready() -> void:
	for pos in Props.display_slots(size):
		_slot_pos.append(pos)
		slots.append(null)
	_refresh_rows.call_deferred()


## 산 줄만 쟁반이 보이고 빵을 놓을 수 있다
func _refresh_rows() -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	var rows := Props.display_rows().size()
	var owned := int(shop.call("display_rows_owned")) if shop != null else rows
	var cols := int(GameData.section("process").get("display_columns", 7))
	_usable = mini(owned, rows) * cols
	for i in rows:
		var n := get_parent().find_child("Row%d" % i, true, false) as Node3D
		if n != null:
			n.visible = i < owned


func get_action(held: Object, hit_pos: Vector3) -> String:
	if held is DoughScript:
		if not (held as DoughScript).is_bread():
			return "구운 빵만 진열할 수 있어요"
		return "클릭: 진열하기" if _free_slot() >= 0 else "진열대가 꽉 찼어요"
	if held is PanScript:
		var n := _pan_breads(held as PanScript).size()
		if n == 0:
			return ""
		return "클릭: 철판의 빵 진열하기 (%d개)" % n if _free_slot() >= 0 else _full_text()
	if held == null and _nearest_filled(hit_pos) >= 0:
		return "클릭: 빵 꺼내기"
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	if held is DoughScript:
		var bread := held as DoughScript
		if bread.is_bread() and _place(bread):
			Sfx.play_at(self, Sfx.noise_burst(0.06, 0.02, 0.5), -10.0)
			return {"take": true}
		return {}
	if held is PanScript:
		var moved := 0
		for b in _pan_breads(held as PanScript):
			if _free_slot() < 0:
				break
			(held as PanScript).release_carried(b)
			_place(b)
			moved += 1
		if moved > 0:
			Sfx.play_at(self, Sfx.noise_burst(0.1, 0.02, 0.5), -8.0)
		return {}
	if held == null:
		var i := _nearest_filled(hit_pos)
		if i >= 0:
			var b: RigidBody3D = slots[i]
			slots[i] = null
			release_item(b)
			return {"give": b}
	return {}


## 아침에 어제 남은 빵을 그 칸에 되돌려 놓는다
func place_at(bread: RigidBody3D, i: int) -> void:
	if i < 0 or i >= slots.size() or (slots[i] != null and is_instance_valid(slots[i])):
		_place(bread)
		return
	_put(bread, i)


func _place(bread: RigidBody3D) -> bool:
	var i := _free_slot()
	if i < 0:
		return false
	_put(bread, i)
	return true


func _put(bread: RigidBody3D, i: int) -> void:
	slots[i] = bread
	var pos := _slot_pos[i] + Vector3.UP * float(bread.get("half_extents").y)
	# 사선으로 나란히 (줄마다 같은 방향이라 가지런해 보임)
	var yaw := deg_to_rad(float(GameData.section("process").get("display_yaw_deg", 0.0)))
	hold_item(bread, Transform3D(Basis(Vector3.UP, yaw), pos))


func _free_slot() -> int:
	for i in mini(_usable, slots.size()):
		if slots[i] == null or not is_instance_valid(slots[i]):
			slots[i] = null
			return i
	return -1


func _nearest_filled(hit_pos: Vector3) -> int:
	var local := body().to_local(hit_pos)
	var best := -1
	var best_d := INF
	for i in slots.size():
		if slots[i] == null or not is_instance_valid(slots[i]):
			continue
		var d := Vector2(local.x - _slot_pos[i].x, local.z - _slot_pos[i].z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


func _pan_breads(pan: PanScript) -> Array:
	var out: Array = []
	for item in pan.carried_items():
		if item is DoughScript and (item as DoughScript).is_bread():
			out.append(item)
	return out


## 손님이 살 수 있는 빵 수 (탄 빵은 안 산다)
func available_count() -> int:
	var n := 0
	for b in slots:
		if b != null and is_instance_valid(b) and _sellable(b):
			n += 1
	return n


## 손님이 빵을 최대 count 개 가져간다 (앞줄부터). 가져간 빵 정보를 돌려준다.
func take_for_customer(count: int, prefer_cheese: bool = false) -> Array:
	var taken: Array = []
	# 치즈 소금빵을 좋아하는 손님은 치즈 소금빵부터, 아니면 플레인부터 (없으면 아무거나)
	var order: Array = []
	# 갓 구운 빵부터 (딱딱한 빵은 나중에)
	for stale_pass in 2:
		for pass_i in 2:
			for i in slots.size():
				var sb: Variant = slots[i]
				var want_kind := prefer_cheese if pass_i == 0 else not prefer_cheese
				if sb != null and is_instance_valid(sb) and bool((sb as DoughScript).cheese_g > 0.0) == want_kind and (sb as DoughScript).is_stale() == (stale_pass == 1):
					order.append(i)
	for i in order:
		if taken.size() >= count:
			break
		var b: Variant = slots[i]
		if b == null or not is_instance_valid(b) or not _sellable(b):
			continue
		taken.append((b as DoughScript).bread_info())
		slots[i] = null
		release_item(b)
		(b as Node).queue_free()
	return taken


func _sellable(b: DoughScript) -> bool:
	return not b.is_moldy() and str(DoughScript.bake_result(b.baked_sec).get("result", "")) != "burnt"


func _full_text() -> String:
	if _usable < slots.size():
		return "진열대가 꽉 찼어요 (정산 화면에서 진열대 단을 늘릴 수 있어요)"
	return "진열대가 꽉 찼어요"
