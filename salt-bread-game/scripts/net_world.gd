extends Node
## 멀티 2단계: 물건·기구·얼룩을 방장 화면 기준으로 맞추고, 들어온 사람의 클릭·끌기를 방장 화면에서 대신 한다.
## - 방장: 모든 물건의 물리·굽기·반죽을 계산. 들어온 사람마다 "보이지 않는 손"(player.gd net_mode = proxy)을 두고
##   받은 자세·클릭·끌기를 그 손으로 그대로 한다 → 붓기·자르기·밀기·굽기·계산·건네기 모두 같은 코드로 됨
## - 들어온 사람: 물건은 움직이지 않는 인형(얼려 둠)으로, 받은 위치·상태를 따라감. 내가 든 물건은 내 시선에 붙여 보여 줌
## - 같은 물건을 동시에 잡으면 방장 화면에 먼저 도착한 사람이 가져감 (player._try_pick: 남이 든 건 못 잡음)
## net_sync.gd 가 만들고 메시지를 넘겨 준다.

const NetScript := preload("res://scripts/net.gd")
const PlayerScript := preload("res://scripts/player.gd")
const HudProxy := preload("res://scripts/net_hud_proxy.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const BowlScript := preload("res://scripts/bowl_item.gd")
const ItemScript := preload("res://scripts/pickable_item.gd")
const DirtScript := preload("res://scripts/dirt.gd")
const Service := preload("res://scripts/service.gd")

var sync: Node  ## net_sync.gd
var main: Node
var shop: Node
var host := false

# ---- 방장
var proxies: Dictionary = {}  ## 친구 id -> 보이지 않는 손 (Player)
var _stubs: Dictionary = {}  ## 친구 id -> 안내판 (net_hud_proxy)
var _next_item := 1
var _sent_xf: Dictionary = {}  ## 물건 id -> 마지막으로 보낸 위치 (Transform3D)
var _sent_state: Dictionary = {}  ## 물건 id -> 마지막으로 보낸 상태 해시
var _sent_fix: Dictionary = {}  ## 기구 이름 -> 마지막 상태 해시
var _sent_dirt := 0
var _sent_extra := 0
var _full_next := true
var _me_sent: Dictionary = {}  ## 친구 id -> 마지막 안내 해시

# ---- 들어온 사람
var _targets: Dictionary = {}  ## 인형 물건 -> 따라갈 위치
var _by_id: Dictionary = {}  ## 물건 id -> 물건
var _local_seen: Dictionary = {}  ## 내 화면에서 직접 자리를 정하는 든 물건
var _rel_now: Dictionary = {}  ## 든 물건 -> 지금 보여 주는 손 기준 위치 (10번/초로 오는 값 사이를 부드럽게)
var _holding: Array = []  ## [[물건, 내 카메라 기준 위치]] 내가 (방장 화면에서) 든 물건
var _dirt_nodes: Dictionary = {}  ## 얼룩 키 -> 얼룩
var _got_world := false
var _motion := Vector2.ZERO
var _sel_sent := ""  ## 마지막으로 맞춘 레시피 선택
var _other_hold: Dictionary = {}  ## 다른 사람 아바타 -> [[물건, 그 사람 눈 기준 위치]] (들고 걷는 게 부드럽게)
var _pourers: Dictionary = {}  ## 붓는 사람 id -> 줄기 그리는 노드 (pouring.gd)
const PouringScript := preload("res://scripts/pouring.gd")
## 모니터·계산대 화면에 쓰는 가게 값 (들어온 사람 화면도 같게)
const SHOP_VARS := ["prices", "price", "recipes_owned", "hired", "staff_skills", "pending_skills", "staff_people", "pending_people", "candidates", "candidates_day", "ads", "review_log", "bags", "bought_day"]


func setup(s: Node, is_host: bool) -> void:
	sync = s
	host = is_host
	main = sync.get_parent()
	shop = main.get_node_or_null("Shop")
	if not host:
		_make_all_puppets()


# ================================================================ 물건 번호

static func net_id_of(n: Object) -> String:
	if n == null or not is_instance_valid(n) or not (n as Node).has_meta("net_id"):
		return ""
	return str((n as Node).get_meta("net_id"))


func _assign_id(n: Node) -> String:
	if n.has_meta("net_id"):
		return str(n.get_meta("net_id"))
	var id := ""
	if n.get_parent() == main and not n.has_meta("svc") and not (n is DoughScript):
		id = "s:" + str(n.name)  # 장면을 만들 때 생긴 물건 (양쪽 이름이 같음)
	else:
		id = "d:%d" % _next_item
		_next_item += 1
	n.set_meta("net_id", id)
	return id


func node_of(id: String) -> Node:
	if _by_id.has(id):
		var n: Variant = _by_id[id]
		if n is Node and is_instance_valid(n):
			return n
		_by_id.erase(id)
	for it in get_tree().get_nodes_in_group("items"):
		if net_id_of(it) == id:
			_by_id[id] = it
			return it
	if id.begins_with("s:"):
		var s := main.get_node_or_null(id.substr(2))
		if s != null:
			s.set_meta("net_id", id)
			_by_id[id] = s
			return s
	return null


## 기구 상태 안의 물건(Node)을 번호로 / 번호를 물건으로
func encode(v: Variant) -> Variant:
	if v is Object:
		if v == null or not is_instance_valid(v):
			return null
		if v is Node and (v as Node).is_in_group("items"):
			return {"@": _assign_id(v)}
		return null
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = encode(v[k])
		return out
	if v is Array:
		var arr: Array = []
		for x in v:
			arr.append(encode(x))
		return arr
	return v


func decode(v: Variant) -> Variant:
	if v is Dictionary:
		if (v as Dictionary).size() == 1 and (v as Dictionary).has("@"):
			return node_of(str(v["@"]))
		var out := {}
		for k in v:
			out[k] = decode(v[k])
		return out
	if v is Array:
		var arr: Array = []
		for x in v:
			arr.append(decode(x))
		return arr
	return v


static func xf_to(t: Transform3D) -> Array:
	var b := t.basis
	var o := t.origin
	return [snappedf(b.x.x, 0.001), snappedf(b.x.y, 0.001), snappedf(b.x.z, 0.001), snappedf(b.y.x, 0.001), snappedf(b.y.y, 0.001), snappedf(b.y.z, 0.001),
		snappedf(b.z.x, 0.001), snappedf(b.z.y, 0.001), snappedf(b.z.z, 0.001), snappedf(o.x, 0.001), snappedf(o.y, 0.001), snappedf(o.z, 0.001)]


static func xf_from(a: Array) -> Transform3D:
	if a.size() != 12:
		return Transform3D.IDENTITY
	var b := Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])).orthonormalized()
	return Transform3D(b, Vector3(a[9], a[10], a[11]))


# ================================================================ 방장

func add_peer(id: int) -> void:
	if proxies.has(id):
		return
	var stub := HudProxy.new()
	stub.sync = self
	stub.peer_id = id
	stub.name = "NetHud%d" % id
	add_child(stub)
	var p := PlayerScript.new()
	p.net_mode = "proxy"
	p.name = "NetHand%d" % id
	p.hud = stub
	main.add_child(p)
	proxies[id] = p
	_stubs[id] = stub
	_full_next = true


func remove_peer(id: int) -> void:
	var p: Variant = proxies.get(id)
	if p is Node and is_instance_valid(p):
		var held: Variant = (p as Node).get("held")
		if held != null and is_instance_valid(held):
			(p as Node).call("_drop")  # 들고 있던 건 그 자리에 놓음
		(p as Node).queue_free()
	proxies.erase(id)
	var st: Variant = _stubs.get(id)
	if st is Node and is_instance_valid(st):
		(st as Node).queue_free()
	_stubs.erase(id)


func resend_all() -> void:
	_full_next = true
	_sent_fix.clear()
	_sent_dirt = 0
	_sent_extra = 0
	_me_sent.clear()


func send_to_guest(id: int, d: Dictionary) -> void:
	sync.get("net").call("send", d, id)


## 친구 자세 (초당 몇 번)
func host_pose(id: int, pose: Dictionary) -> void:
	var p: Variant = proxies.get(id)
	if p is Node and is_instance_valid(p) and not pose.is_empty():
		(p as Node).call("net_set_pose", pose)


## 친구 동작 하나를 방장 화면에서 그대로
func host_act(id: int, ev: Dictionary) -> void:
	var p: Variant = proxies.get(id)
	if not (p is Node) or not is_instance_valid(p):
		return
	var pose: Dictionary = ev.get("pose", {})
	if not pose.is_empty():
		(p as Node).call("net_set_pose", pose, str(ev.get("e", "")) != "motion")
	var tree := get_tree()
	tree.set_meta("net_acting_player", p)
	tree.set_meta("net_acting_hud", _stubs.get(id))
	match str(ev.get("e", "")):
		"freezer_pick":
			var fz := main.get_node_or_null("freezer/Logic")
			if fz != null:
				fz.call("take_selected", ev.get("pick", {}))
		"recipe_sel":
			GameData.selected_recipe = str(ev.get("recipe", GameData.selected_recipe))
			var rp: Variant = ev.get("pieces", {})
			if rp is Dictionary:
				GameData.recipe_pieces_by = (rp as Dictionary).duplicate()
			var rs: Variant = ev.get("res", {})
			if rs is Dictionary:
				GameData.selected_res = (rs as Dictionary).duplicate(true)
			get_tree().call_group("recipe_sheet", "refresh")
		_:
			(p as Node).call("net_act", ev)
	tree.remove_meta("net_acting_player")
	tree.remove_meta("net_acting_hud")


func host_tick() -> void:
	var net: Node = sync.get("net")
	var full := _full_next
	_full_next = false
	# 물건
	var items: Array = []
	var seen := {}
	for it in get_tree().get_nodes_in_group("items"):
		if not is_instance_valid(it) or it.is_queued_for_deletion() or not it.is_inside_tree() or it.has_meta("net_local"):
			continue
		var id := _assign_id(it)
		seen[id] = true
		var xf: Transform3D = (it as Node3D).global_transform
		var e := {}
		var last: Variant = _sent_xf.get(id)
		if full or last == null or (last as Transform3D).origin.distance_to(xf.origin) > 0.0015 \
				or not (last as Transform3D).basis.is_equal_approx(xf.basis):
			e["t"] = xf_to(xf)
			_sent_xf[id] = xf
		var st: Dictionary = it.call("net_state") if it.has_method("net_state") else {}
		var h := hash(st)
		if full or int(_sent_state.get(id, 0)) != h:
			e["s"] = st
			_sent_state[id] = h
			e["c"] = _class_of(it)
			if not id.begins_with("s:"):
				e["t"] = xf_to(xf)
		if not e.is_empty():
			e["i"] = id
			items.append(e)
	var gone: Array = []
	for id in _sent_xf.keys():
		if not seen.has(id):
			gone.append(id)
			_sent_xf.erase(id)
			_sent_state.erase(id)
	var w := {"k": "w"}
	if full:
		w["full"] = true
	if not items.is_empty():
		w["it"] = items
	if not gone.is_empty():
		w["gone"] = gone
	# 기구
	var fx := {}
	for n in main.get_children():
		var lg := n.get_node_or_null("Logic")
		if lg == null or not lg.has_method("net_state"):
			continue
		var fs: Dictionary = encode(lg.call("net_state"))
		if fs.is_empty():
			continue
		var fh := hash(fs)
		if full or int(_sent_fix.get(str(n.name), 0)) != fh:
			_sent_fix[str(n.name)] = fh
			fx[str(n.name)] = fs
	if not fx.is_empty():
		w["fx"] = fx
	# 얼룩
	var dirt := _dirt_list()
	var dh := hash(dirt)
	if full or dh != _sent_dirt:
		_sent_dirt = dh
		w["dirt"] = dirt
	# 가게 나머지 (냉동실·예약·재료·레시피 선택)
	var extra := {"freezer": shop.get("freezer"), "res": shop.get("reservations"), "stock": shop.get("stock"),
		"sel": GameData.selected_recipe, "pieces": GameData.recipe_pieces_by, "sres": GameData.selected_res, "owned": shop.get("owned"),
		"perm": NetScript.get_net(get_tree()).call("monitor_perm")}
	for k in SHOP_VARS:
		extra["v_" + k] = shop.get(k)
	var eh := hash(extra)
	if full or eh != _sent_extra:
		_sent_extra = eh
		w["ex"] = extra
	if w.size() > 1:
		net.call("send", w)
	# 친구마다: 안내 글·든 물건 (친구 시선 기준)
	for id in proxies:
		var p: Node = proxies[id]
		var stub: Node = _stubs[id]
		if not is_instance_valid(p):
			continue
		var held: Variant = p.get("held")
		var hold: Array = hold_list(p)
		var me := {"k": "me", "tn": stub.get("target_name"), "ta": stub.get("target_action"), "ro": stub.get("readout"),
			"drag": p.call("net_dragging"), "held": held != null and is_instance_valid(held), "hold": hold}
		var mh := hash(me)
		if int(_me_sent.get(id, 0)) != mh:
			_me_sent[id] = mh
			net.call("send", me, int(id))


## 이 사람이 든 물건들 [[id, 카메라 기준 위치]]
func hold_list(p: Node) -> Array:
	var out: Array = []
	if p == null or not is_instance_valid(p):
		return out
	var cam: Camera3D = p.get("camera")
	var carried: Array = []
	var held: Variant = p.get("held")
	if held != null and is_instance_valid(held):
		carried.append(held)
	for s in p.get("_stack"):
		if is_instance_valid(s):
			carried.append(s)
	# 그냥 들고 있을 때(붓기·밀기·닦기·내리찍기 아님)는 든 사람 화면에서 직접 자리를 정하게 기준만 보냄:
	# 몸 방향 기준 돌림 + 물건 높이 절반. 같이 든 반죽은 든 것 기준 위치.
	var free: bool = p.get("_pour_bowl") == null and str(p.get("_shape_kind")) == "" and p.get("_wipe") == null and float(p.get("_chop_time")) <= 0.0
	var first: Node3D = carried[0] if not carried.is_empty() else null
	for c in carried:
		var extra := {}
		if c == first and free and held != null:
			extra = {"b": xf_to(Transform3D(p.get("_held_rel_basis"), Vector3.ZERO)), "vh": float(c.call("vertical_half_extent")) if c.has_method("vertical_half_extent") else 0.05}
		elif c != first and first != null:
			extra = {"th": xf_to(first.global_transform.affine_inverse() * (c as Node3D).global_transform)}
		out.append([_assign_id(c), xf_to(cam.global_transform.affine_inverse() * (c as Node3D).global_transform), extra])
	return out


## 지금 붓는 사람들 [[누구, 붓는 물건 id, 볼 id, 세기]] (방장 = 1, 친구 = 그 번호)
func pour_list(me: Node) -> Array:
	var out: Array = []
	var who := {1: me}
	for id in proxies:
		who[id] = proxies[id]
	for id in who:
		var p: Node = who[id]
		if p == null or not is_instance_valid(p) or p.get("_pour_bowl") == null or p.get("held") == null:
			continue
		var pr: Node = p.get("_pouring")
		var f := float(pr.get("last_flow")) if pr != null else 0.0
		out.append([id, _assign_id(p.get("held")), _assign_id(p.get("_pour_bowl")), snappedf(f, 0.01)])
	return out


func _class_of(it: Node) -> String:
	if it is DoughScript:
		return "dough"
	if it.has_meta("svc"):
		return "svc"
	return "s"


func _dirt_key(d: Node) -> String:
	var par := d.get_parent()
	if par == main:
		var p := (d as Node3D).global_position
		return "f:%.2f,%.2f" % [p.x, p.z]
	if par != null and par.is_in_group("items"):
		return "i:" + _assign_id(par)
	return "p:" + str(main.get_path_to(par))


func _dirt_list() -> Array:
	var out: Array = []
	for d in get_tree().get_nodes_in_group("dirt"):
		if not is_instance_valid(d) or d.is_queued_for_deletion():
			continue
		var lp: Vector3 = (d as Node3D).position
		out.append({"key": _dirt_key(d), "kind": d.get("kind"), "tool": d.get("tool"), "label": d.get("label"),
			"area": [d.get("area").x, d.get("area").y], "top": d.get("top_y"), "lp": [snappedf(lp.x, 0.01), snappedf(lp.z, 0.01)],
			"lv": snappedf(float(d.get("level")), 0.02)})
	return out


# ================================================================ 들어온 사람

## 장면에 있는 물건을 모두 인형으로 (방장 화면이 움직임)
func _make_all_puppets() -> void:
	for it in get_tree().get_nodes_in_group("items"):
		if not it.has_meta("net_local"):
			_puppetize(it)
	# 기구가 붙잡고 있던 물건도 방장이 보낸 위치를 따름
	for n in main.get_children():
		var lg := n.get_node_or_null("Logic")
		if lg != null and lg.get("_seated") is Dictionary:
			(lg.get("_seated") as Dictionary).clear()


func _puppetize(it: Node) -> void:
	if not (it is RigidBody3D):
		return
	var rb := it as RigidBody3D
	# 친구 화면의 물건은 방장이 보낸 자리를 따라 옮기기만 한다. kinematic 으로 멈추면 물리 엔진이 매 단계
	# 자리를 다시 써서(옮긴 값과 어긋남) 든 물건·철판이 떨려 보였음 → static 으로 멈춤
	rb.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	rb.freeze = true
	rb.linear_velocity = Vector3.ZERO
	rb.angular_velocity = Vector3.ZERO
	rb.set_physics_process(false)
	rb.set_meta("net_puppet", true)


func guest_world(w: Dictionary) -> void:
	if bool(w.get("full", false)):
		_got_world = true
		# 방장 화면에 없는 물건(내 화면에서 따로 생긴 것)은 지움
		var listed := {}
		for e in w.get("it", []):
			listed[str((e as Dictionary).get("i", ""))] = true
		for it in get_tree().get_nodes_in_group("items"):
			var id := net_id_of(it)
			if id == "" and it.get_parent() == main and not it.has_meta("svc") and not (it is DoughScript):
				id = "s:" + str(it.name)
				it.set_meta("net_id", id)
			if it.has_meta("net_local"):
				continue
			if id == "" or not listed.has(id):
				it.queue_free()
		_by_id.clear()
	for e in w.get("it", []):
		_apply_item(e)
	for id in w.get("gone", []):
		var n := node_of(str(id))
		if n != null:
			_targets.erase(n)
			n.queue_free()
		_by_id.erase(str(id))
	var fx: Dictionary = w.get("fx", {})
	for name in fx:
		var lg := main.get_node_or_null(str(name) + "/Logic")
		if lg != null and lg.has_method("apply_net"):
			lg.call("apply_net", decode(fx[name]))
	if w.has("dirt"):
		_apply_dirt(w["dirt"])
	if w.has("ex"):
		_apply_extra(w["ex"])


func _apply_item(e: Dictionary) -> void:
	var id := str(e.get("i", ""))
	var n := node_of(id)
	var st: Dictionary = e.get("s", {})
	if n == null:
		if not e.has("t") or not e.has("c"):
			return  # 아직 만들 정보가 없음 (다음 전체 보내기 때)
		n = _create(str(e.get("c")), id, st, xf_from(e["t"]))
		if n == null:
			return
	if e.has("t"):
		var xf := xf_from(e["t"])
		if not _targets.has(n):
			(n as Node3D).global_transform = xf
		_targets[n] = xf
	if not st.is_empty() and n.has_method("apply_net_state"):
		n.call("apply_net_state", st)


func _create(cls: String, id: String, st: Dictionary, xf: Transform3D) -> Node:
	var n: Node = null
	match cls:
		"dough":
			n = DoughScript.spawn(main, st, xf.origin)
		"svc":
			n = Service.spawn(get_tree(), str(st.get("svc", "bag")), xf.origin, null, st.get("breads", []))
		_:
			return null
	n.set_meta("net_id", id)
	_by_id[id] = n
	_puppetize(n)
	(n as Node3D).global_transform = xf
	return n


func _apply_dirt(list: Array) -> void:
	var seen := {}
	for dd in list:
		var d: Dictionary = dd
		var key := str(d.get("key", ""))
		seen[key] = true
		var node: Node = _dirt_nodes.get(key)
		if node == null or not is_instance_valid(node):
			node = _find_or_make_dirt(d)
			if node == null:
				continue
			_dirt_nodes[key] = node
		node.set("level", float(d.get("lv", 0.0)))
		node.call("_refresh")
	for key in _dirt_nodes.keys():
		if not seen.has(key):
			var n: Variant = _dirt_nodes[key]
			if n is Node and is_instance_valid(n):
				n.set("level", 0.0)
				n.call("_refresh")


func _find_or_make_dirt(d: Dictionary) -> Node:
	var key := str(d.get("key", ""))
	var kind := str(d.get("kind", "fixture"))
	if key.begins_with("f:"):
		var xz := key.substr(2).split(",")
		var node := DirtScript.floor_spot(get_tree(), Vector3(float(xz[0]), 0.0, float(xz[1])), 0.0)
		return node
	var par: Node = null
	if key.begins_with("i:"):
		par = node_of(key.substr(2))
	elif key.begins_with("p:"):
		par = main.get_node_or_null(NodePath(key.substr(2)))
	if par == null:
		return null
	for ch in par.get_children():
		if ch.is_in_group("dirt") and str(ch.get("kind")) == kind:
			return ch
	var area: Array = d.get("area", [0.3, 0.3])
	var lp: Array = d.get("lp", [0, 0])
	return DirtScript.attach(par as Node3D, kind, str(d.get("label", "")), Vector2(float(area[0]), float(area[1])), float(d.get("top", 0.0)), Vector2(float(lp[0]), float(lp[1])))


func _apply_extra(ex: Dictionary) -> void:
	shop.set("freezer", ex.get("freezer", []))
	shop.set("reservations", ex.get("res", []))
	shop.set("stock", ex.get("stock", {}))
	shop.set("owned", ex.get("owned", shop.get("owned")))
	NetScript.get_net(get_tree()).set("guest_perm", str(ex.get("perm", "ask")))
	for k in SHOP_VARS:
		if ex.has("v_" + k):
			var v: Variant = ex["v_" + k]
			if k == "prices" and v is Dictionary:
				var pr := {}
				for kk in v:
					pr[str(kk)] = int(v[kk])
				v = pr
			elif k == "price" or k == "bags":
				v = int(v)
			shop.set(k, v)
	# 가격표 (파는 종류·판매가가 바뀌었을 수 있음)
	shop.call_deferred("refresh_price_tags")
	# 열린 모니터·계산대 화면을 새 값으로
	get_tree().call_group("monitor_panel", "net_refresh")
	GameData.selected_recipe = str(ex.get("sel", ""))
	var rp: Variant = ex.get("pieces", {})
	if rp is Dictionary:
		GameData.recipe_pieces_by = (rp as Dictionary).duplicate()
	var rs: Variant = ex.get("sres", {})
	if rs is Dictionary:
		GameData.selected_res = (rs as Dictionary).duplicate(true)
	_sel_sent = _sel_sig()
	get_tree().call_group("recipe_sheet", "refresh")


func _sel_sig() -> String:
	return "%s|%s|%s" % [GameData.selected_recipe, JSON.stringify(GameData.recipe_pieces_by), JSON.stringify(GameData.selected_res)]


## 방장이 보낸 "나" 정보: 안내 글·끌기 중인지·든 물건
func guest_me(d: Dictionary) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("show_target", str(d.get("tn", "")), str(d.get("ta", "")))
		hud.call("show_readout", str(d.get("ro", "")))
	var pl := main.get_node_or_null("Player")
	if pl != null:
		pl.set("net_drag", bool(d.get("drag", false)))
		pl.set("net_held", bool(d.get("held", false)))
	var before: Array = []
	for h in _holding:
		before.append(h[0])
	_holding.clear()
	for h in d.get("hold", []):
		var n := node_of(str(h[0]))
		if n != null:
			_holding.append([n, xf_from(h[1]), h[2] if (h as Array).size() > 2 and h[2] is Dictionary else {}])
	# 손에 든 물건이 내 몸을 밀지 않게 (들고 있는 동안만)
	if pl is PhysicsBody3D:
		var now: Array = []
		for h in _holding:
			now.append(h[0])
			if not before.has(h[0]):
				(pl as PhysicsBody3D).add_collision_exception_with(h[0])
		for o in before:
			if is_instance_valid(o) and not now.has(o):
				(pl as PhysicsBody3D).remove_collision_exception_with(o)


## 들어온 사람: 다른 사람이 든 물건은 그 사람 아바타의 눈에 붙여서 (10번/초 위치보다 부드럽게)
func set_other_hold(avatar: Node, list: Array) -> void:
	var arr: Array = []
	for h in list:
		var n := node_of(str(h[0]))
		if n != null:
			arr.append([n, xf_from(h[1])])
	_other_hold[avatar] = arr


## 들어온 사람: 붓는 줄기·가루·소리 (나와 다른 사람 모두)
func apply_pours(list: Array) -> void:
	var seen := {}
	for e in list:
		var who := int(e[0])
		seen[who] = true
		if not _pourers.has(who):
			var pn := PouringScript.new()
			add_child(pn)
			_pourers[who] = pn
		var src := node_of(str(e[1]))
		var bowl := node_of(str(e[2]))
		if src != null:
			_pourers[who].call("show_remote", src, bowl, str(src.get("ingredient")), src.get("pour_offset"), float(e[3]))
	for who in _pourers:
		if not seen.has(who):
			_pourers[who].call("stop")


## 손 기준 위치를 받은 값 쪽으로 부드럽게 (밀대처럼 긴 물건이 10번/초마다 툭툭 튀며 버벅이지 않게)
func _smooth_rel(n: Object, goal: Transform3D, delta: float) -> Transform3D:
	if not _rel_now.has(n):
		_rel_now[n] = goal
		return goal
	var cur: Transform3D = _rel_now[n]
	if cur.origin.distance_to(goal.origin) > 0.6:
		cur = goal  # 새로 들었거나 크게 바뀜
	else:
		cur = cur.interpolate_with(goal, clampf(delta * 12.0, 0.0, 1.0))
	_rel_now[n] = cur
	return cur


## 내가 그냥 들고 있는 물건: 혼자 할 때처럼 내 시선으로 자리를 정함 (방장 쪽 내 모습은 조금 늦게 따라와서,
## 그 기준으로 보이면 고개를 돌릴 때마다 밀대 같은 게 혼자 흔들렸음)
func _local_hold(pl: Node, cam: Camera3D, item: Node3D, ex: Dictionary, delta: float) -> Transform3D:
	var from := cam.global_position
	var to := from - cam.global_basis.z * float(GameData.section("player").get("reach", 2.0))
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var exc: Array[RID] = [(pl as CollisionObject3D).get_rid()]
	for h in _holding:
		if is_instance_valid(h[0]) and h[0] is CollisionObject3D:
			exc.append((h[0] as CollisionObject3D).get_rid())
	q.exclude = exc
	var hit := (pl as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
	var goal: Vector3
	if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.6:
		goal = (hit["position"] as Vector3) + Vector3.UP * (float(ex.get("vh", 0.05)) + 0.025)
	else:
		goal = ((pl.get("hold_point") as Node3D).global_position)
	var basis := Basis(Vector3.UP, (pl as Node3D).global_rotation.y) * xf_from(ex["b"]).basis
	# 지난번에 내가 둔 자리에서 이어서 (물건 자리를 다시 읽으면 물리 엔진이 살짝 옮긴 값이 섞여 떨림)
	if not _local_seen.has(item) or (_local_seen[item] as Transform3D).origin.distance_to(goal) > 1.0:
		_local_seen[item] = Transform3D(basis, goal)
		return _local_seen[item]
	var cur: Transform3D = _local_seen[item]
	# 혼자 할 때(player.gd _update_held)와 같은 따라오기: 거리 × hold_follow_strength, 최고 hold_max_speed
	var ps := GameData.section("player")
	var step := (goal - cur.origin) * float(ps.get("hold_follow_strength", 16.0)) * delta
	step = step.limit_length(float(ps.get("hold_max_speed", 4.0)) * delta)
	if step.length() > (goal - cur.origin).length():
		step = goal - cur.origin
	var kr := minf(float(ps.get("hold_turn_strength", 12.0)) * delta, 1.0)
	_local_seen[item] = Transform3D(cur.basis.orthonormalized().slerp(basis.orthonormalized(), kr), cur.origin + step)
	return _local_seen[item]


func _is_holding(o: Object) -> bool:
	for h in _holding:
		if h[0] == o:
			return true
	for av in _other_hold:
		for h in _other_hold[av]:
			if h[0] == o:
				return true
	return false


func queue_motion(rel: Vector2) -> void:
	_motion += rel


## 들어온 사람: 매 프레임 인형 물건을 받은 위치로 부드럽게, 내가 든 건 내 시선에 붙여서
func _process(delta: float) -> void:
	if host:
		return
	var k := clampf(delta * 14.0, 0.0, 1.0)
	var mine := {}
	for h in _holding:
		mine[h[0]] = true
	for n in _targets.keys():
		if not is_instance_valid(n):
			_targets.erase(n)
			continue
		if mine.has(n):
			continue  # 내가 든 건 아래에서 내 시선으로
		var cur: Transform3D = (n as Node3D).global_transform
		var goal: Transform3D = _targets[n]
		if cur.origin.distance_to(goal.origin) > 1.5:
			(n as Node3D).global_transform = goal
		else:
			(n as Node3D).global_transform = cur.interpolate_with(goal, k)
	for av in _other_hold.keys():
		if not is_instance_valid(av):
			_other_hold.erase(av)
			continue
		var eye: Transform3D = av.call("eye_transform")
		for h in _other_hold[av]:
			if is_instance_valid(h[0]):
				(h[0] as Node3D).global_transform = eye * _smooth_rel(h[0], h[1], delta)
	var pl := main.get_node_or_null("Player")
	if pl != null and not _holding.is_empty():
		var cam: Camera3D = pl.get("camera")
		var first_xf = null
		for h in _holding:
			if not is_instance_valid(h[0]):
				continue
			var ex: Dictionary = h[2] if (h as Array).size() > 2 else {}
			var xf: Transform3D
			if ex.has("b"):
				xf = _local_hold(pl, cam, h[0], ex, delta)
			elif ex.has("th") and first_xf != null:
				xf = (first_xf as Transform3D) * xf_from(ex["th"])
			else:
				xf = cam.global_transform * _smooth_rel(h[0], h[1], delta)
			(h[0] as Node3D).global_transform = xf
			if first_xf == null:
				first_xf = xf
	# 손에서 놓은 물건은 잊음
	for o in _rel_now.keys():
		if not is_instance_valid(o) or not _is_holding(o):
			_rel_now.erase(o)
	for o in _local_seen.keys():
		if not is_instance_valid(o) or not _is_holding(o):
			_local_seen.erase(o)
	# 끌기 움직임은 모아서 보냄
	if _motion != Vector2.ZERO and sync != null:
		sync.call("send_action", {"e": "motion", "dx": _motion.x, "dy": _motion.y})
		_motion = Vector2.ZERO
	# 레시피 종이에서 고른 게 바뀌면 방장에게
	if _got_world and _sel_sig() != _sel_sent:
		_sel_sent = _sel_sig()
		sync.call("send_action", {"e": "recipe_sel", "recipe": GameData.selected_recipe, "pieces": GameData.recipe_pieces_by, "res": GameData.selected_res})
