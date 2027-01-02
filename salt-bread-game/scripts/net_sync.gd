extends Node
## 멀티 1단계: 게임 장면 안에서 방장 ↔ 들어온 사람 화면을 맞춘다 (main.gd 가 멀티일 때만 붙임)
## 방장: 내 모습·가게 상태(시각·돈·평판·판 개수)·손님·알바를 초당 몇 번 보냄. 들어온 사람의 모습을 받아 아바타로 보여 줌
## 들어온 사람: 내 모습을 보내고, 받은 손님·알바는 따라 움직이는 인형(net_puppet)으로 보여 줌. 저장·손님 계산은 안 함
## 2단계: 물건·기구·얼룩과 들어온 사람의 손은 net_world.gd (방장 화면이 계산, 들어온 사람은 클릭·끌기를 보냄)

const NetScript := preload("res://scripts/net.gd")
const CustomerScript := preload("res://scripts/customer.gd")
const RemoteScript := preload("res://scripts/remote_player.gd")
const AvatarScript := preload("res://scripts/avatar.gd")
const WorldScript := preload("res://scripts/net_world.gd")
const PickerScript := preload("res://scripts/freezer_picker.gd")
const PanelScript := preload("res://scripts/monitor_panel.gd")

var net: Node
var shop: Node
var player: Node
var _tick := 0.0
var _pl_sent := 0  ## 내 모습 상태를 보낸 횟수 (꾸민 모습은 처음 20번 + 그 뒤 10번에 한 번 실어 보냄)
var _avatars: Dictionary = {}  ## 상대 id -> 아바타 (방장 화면: 들어온 사람들 / 들어온 사람 화면: 방장)
var _puppets: Dictionary = {}  ## 손님 net id -> 인형 (들어온 사람)
var _staff_puppets: Dictionary = {}  ## 알바 일 -> 인형 (들어온 사람)
var _sent_looks: Dictionary = {}  ## 방장: 겉모습을 보낸 손님 id
var _next_cid := 1
var _settle_sent := false
var _line: Label
var _overlay: Control
var _overlay_text: Label
var _last_open := false
var world: Node  ## net_world.gd
## 일시정지(Esc 설정 창): 누가 열면 두 사람 다 멈춤. 방장: 연 사람 id -> 이름 / 들어온 사람: 방장이 알려 준 [[id, 이름], …]
var _pausers: Dictionary = {}
var _host_pz: Array = []
var _my_menu_sent := false
var _pause_label: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	net = NetScript.get_net(get_tree())
	shop = get_tree().get_first_node_in_group("shop")
	player = get_parent().get_node_or_null("Player")
	net.peer_joined.connect(_on_peer_joined)
	net.peer_left.connect(_on_peer_left)
	net.message.connect(_on_message)
	net.closed.connect(_on_closed)
	_build_ui()
	world = WorldScript.new()
	world.name = "NetWorld"
	add_child(world)
	world.call("setup", self, is_host())
	if not is_host() and player != null:
		player.set("net_mode", "guest")
		player.set("net_sync", self)
		# 방장과 같은 자리에 서지 않게 옆에서 시작
		(player as Node3D).global_position += GameData.vec3(spec().get("guest_spawn_offset"), Vector3(0.9, 0, 0))
	if is_host():
		# 날이 바뀌어 장면을 새로 만들었으면, 들어와 있는 사람들도 새 날로
		for id in net.get("peers"):
			net.call("send", {"k": "day", "save": shop.call("save_dict")}, int(id))
			_add_avatar(int(id), str(net.get("peers")[id]))
			world.call("add_peer", int(id))
	else:
		_last_open = bool(shop.get("is_open"))
		if str(net.get("host_name")) != "":
			_add_avatar(1, str(net.get("host_name")))
		# 알바는 방장 화면을 따라 하기만
		for n in get_parent().get_children():
			if n.get("job") != null and str(n.get("job")) != "" and n.has_method("apply_net"):
				n.set("net_puppet", true)
				_staff_puppets[str(n.get("job"))] = n
	_refresh_line()
	if not is_host():
		# 다 만들었다고 알림 → 방장이 손님 겉모습을 다시 보냄 (장면을 만드는 동안 온 건 못 받았으니)
		net.call("send", {"k": "ready"}, 1)


func _exit_tree() -> void:
	if is_instance_valid(net):
		net.call("forget", self)


func is_host() -> bool:
	return str(net.get("role")) == "host"


func spec() -> Dictionary:
	return GameData.section("multiplayer")


# ---------------------------------------------------------------- 화면 글씨

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_line = Label.new()
	_line.position = Vector2(16, 0)
	_line.anchor_top = 1.0
	_line.anchor_bottom = 1.0
	_line.offset_top = -40
	_line.offset_left = 16
	_line.add_theme_font_size_override("font_size", 18)
	_line.add_theme_color_override("font_color", Color("#fff6dc"))
	_line.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.06, 0.9))
	_line.add_theme_constant_override("outline_size", 6)
	layer.add_child(_line)
	# 방장이 정산하는 동안 (들어온 사람 화면)
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0.08, 0.06, 0.05, 0.6)
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	layer.add_child(_overlay)
	# 다른 사람이 일시정지 창을 열었을 때
	_pause_label = Label.new()
	_pause_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_pause_label.offset_top = 90
	_pause_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_label.add_theme_font_size_override("font_size", 26)
	_pause_label.add_theme_color_override("font_color", Color("#fff6dc"))
	_pause_label.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.06, 0.95))
	_pause_label.add_theme_constant_override("outline_size", 8)
	_pause_label.visible = false
	layer.add_child(_pause_label)
	_overlay_text = Label.new()
	_overlay_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_text.add_theme_font_size_override("font_size", 30)
	_overlay_text.add_theme_color_override("font_color", Color("#fff6dc"))
	_overlay.add_child(_overlay_text)


func _refresh_line() -> void:
	if _line == null:
		return
	if is_host():
		var names := PackedStringArray()
		for id in net.get("peers"):
			names.append(str(net.get("peers")[id]))
		_line.text = "멀티 · 방 코드 %s · %s" % [str(net.get("code")), ("같이 하는 사람: " + ", ".join(names)) if names.size() > 0 else "친구를 기다리는 중 (시작 화면 '같이 하기'에서 이 코드를 넣어요)"]
	else:
		_line.text = "멀티 · %s 님의 가게 (방 %s) · 같은 물건을 동시에 잡으면 먼저 잡은 사람이 가져가요" % [str(net.get("host_name")), str(net.get("code"))]


func _toast(text: String, sec: float = 4.0) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("toast", text, sec)


# ---------------------------------------------------------------- 주고받기

func _process(delta: float) -> void:
	_pause_tick()
	_approval_tick(delta)
	if not bool(net.call("is_open")):
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0 / maxf(float(spec().get("tick_hz", 10)), 1.0)
	if is_host():
		_send_host_state()
		world.call("host_tick")
	else:
		var st := _player_state()
		if player != null and is_instance_valid(player):
			st["pose"] = player.call("net_pose")
		net.call("send", {"k": "pl", "pl": st}, 1)


## 들어온 사람: 클릭·떼기·끌기·R 을 방장에게 (방장 화면의 보이지 않는 손이 그대로 함)
func send_action(ev: Dictionary) -> void:
	if is_host() or not bool(net.call("is_open")):
		return
	if player != null and is_instance_valid(player):
		ev["pose"] = player.call("net_pose")
	net.call("send", {"k": "act", "ev": ev}, 1)


func queue_motion(rel: Vector2) -> void:
	world.call("queue_motion", rel)


func _player_state() -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	var p: Vector3 = player.global_position
	var cam: Camera3D = player.get("camera")
	var held: Variant = player.get("held")
	var held_name := ""
	if held != null and is_instance_valid(held):
		held_name = str(held.get("display_name")) if str(held.get("display_name")) != "" else str(held.get_meta("fixture_name", ""))
	var d := {"p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)], "y": snappedf(player.rotation.y, 0.01),
		"pitch": snappedf(cam.rotation.x, 0.01) if cam != null else 0.0, "held": held_name, "name": str(net.get("nickname")),
		"eye": snappedf(cam.position.y, 0.01) if cam != null else 1.62}
	_pl_sent += 1
	if _pl_sent <= 20 or _pl_sent % 10 == 0:
		d["av"] = AvatarScript.mine()
	if is_host():
		d["act"] = act_of(player)
		d["hold"] = world.call("hold_list", player)
	return d


## 지금 하는 일 (아바타 팔 움직임): pour / shape / wipe / ""
static func act_of(p: Node) -> String:
	if p == null or not is_instance_valid(p):
		return ""
	if p.get("_pour_bowl") != null:
		return "pour"
	if p.get("_shape_dough") != null:
		return "shape"
	if p.get("_wipe") != null:
		return "wipe"
	return ""


func _send_host_state() -> void:
	var cust: Array = []
	var looks: Dictionary = {}
	for c in shop.get("customers"):
		if not is_instance_valid(c) or c.get("net_puppet"):
			continue
		if int(c.get("net_id")) == 0:
			c.set("net_id", _next_cid)
			_next_cid += 1
		var id := int(c.get("net_id"))
		cust.append(c.call("net_state"))
		if not _sent_looks.has(id):
			_sent_looks[id] = true
			looks[str(id)] = c.call("net_spawn_info")
	var staff: Array = []
	for n in get_parent().get_children():
		if n.get("job") != null and str(n.get("job")) != "" and n.has_method("net_state"):
			staff.append(n.call("net_state"))
	var sh := {"day": shop.get("day"), "phase": shop.get("phase"), "pt": snappedf(float(shop.get("phase_time")), 0.1),
		"open": shop.get("is_open"), "money": shop.get("money"), "rep": snappedf(float(shop.get("reputation")), 0.01),
		"sold": shop.get("sold_today"), "rev": shop.get("revenue_today"), "bags": shop.get("bags"), "sk": shop.get("sold_kinds")}
	net.call("send", {"k": "st", "pz": _pause_list(), "pl": _player_state(), "sh": sh, "cu": cust, "lk": looks, "sf": staff, "po": world.call("pour_list", player)})
	if str(shop.get("phase")) == "settle" and not _settle_sent:
		_settle_sent = true
		net.call("send", {"k": "settle"})


func _on_peer_joined(id: int, nick: String, ver: String) -> void:
	if not is_host():
		return
	var mine := NetScript.game_version()
	if ver != mine:
		net.call("kick", id, "게임 버전이 달라요 (방장 %s · 나 %s). 새로고침하거나 업데이트한 뒤 다시 들어오세요" % [mine, ver])
		_toast("%s 님은 게임 버전이 달라서 못 들어왔어요 (%s)" % [nick, ver])
		return
	net.call("send", {"k": "welcome", "save": shop.call("save_dict")}, id)
	_sent_looks.clear()  # 새로 온 사람에게 손님 겉모습을 다시 보냄
	_add_avatar(id, nick)
	world.call("add_peer", id)
	world.call("resend_all")
	_toast("%s 님이 들어왔어요" % nick)
	_refresh_line()


func _on_peer_left(id: int) -> void:
	if is_host():
		world.call("remove_peer", id)
	if _avatars.has(id):
		var a: Node = _avatars[id]
		if is_instance_valid(a):
			_toast("%s 님이 나갔어요" % str(a.get("nick")))
			a.queue_free()
		_avatars.erase(id)
	_refresh_line()


func _on_closed(why: String) -> void:
	for id in _avatars:
		if is_instance_valid(_avatars[id]):
			_avatars[id].queue_free()
	_avatars.clear()
	if is_host():
		_toast("%s · 혼자 계속해요" % why, 6.0)
		_line.text = ""
		return
	# 들어온 사람: 방장이 없으면 가게도 없다 → 시작 화면으로
	net.set("last_close_reason", why)
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/title.tscn")


func _on_message(from: int, d: Dictionary) -> void:
	match str(d.get("k", "")):
		"ready":
			if is_host():
				_sent_looks.clear()
				world.call("resend_all")
		"pl":
			if is_host() and _avatars.has(from):
				var pl: Dictionary = d.get("pl", {})
				world.call("host_pose", from, pl.get("pose", {}))
				# 든 물건 이름은 방장 화면의 보이지 않는 손 기준
				var hand: Variant = (world.get("proxies") as Dictionary).get(from)
				if hand is Node and is_instance_valid(hand):
					var h: Variant = (hand as Node).get("held")
					pl["held"] = str(h.get("display_name")) if h != null and is_instance_valid(h) else ""
					pl["act"] = act_of(hand)
				if _take_look(from, pl):
					_avatars[from].call("apply_player", pl)
		"pz":
			if is_host():
				if bool(d.get("on", false)):
					_pausers[from] = str((net.get("peers") as Dictionary).get(from, "친구"))
				else:
					_pausers.erase(from)
		"shop_req":
			if is_host():
				_on_shop_req(from, d)
		"shop_res":
			if not is_host():
				var cb: Variant = _req_cbs.get(int(d.get("id", 0)))
				_req_cbs.erase(int(d.get("id", 0)))
				if cb is Callable and (cb as Callable).is_valid():
					(cb as Callable).call(bool(d.get("ok", false)), d.get("res", []), str(d.get("why", "")))
		"act":
			if is_host():
				world.call("host_act", from, d.get("ev", {}))
		"w":
			if not is_host():
				world.call("guest_world", d)
		"me":
			if not is_host():
				world.call("guest_me", d)
		"toast":
			if not is_host():
				var hud := get_tree().get_first_node_in_group("hud")
				if hud != null:
					hud.call("alert" if bool(d.get("alert", false)) else "toast", str(d.get("t", "")), float(d.get("s", 4.0)))
		"recipe":
			if not is_host():
				var hud2 := get_tree().get_first_node_in_group("hud")
				if hud2 != null:
					hud2.call("show_recipe", str(d.get("id", "")))
		"open_panel":
			if not is_host() and get_tree().get_first_node_in_group("monitor_panel") == null:
				var pn := PanelScript.new()
				pn.set("mode", str(d.get("mode", "monitor")))
				get_parent().add_child(pn)
		"freezer_picker":
			if not is_host():
				var fz := get_parent().get_node_or_null("freezer/Logic")
				if fz != null:
					var picker := PickerScript.new()
					picker.set("freezer_logic", fz)
					get_parent().add_child(picker)
		"st":
			if not is_host():
				_apply_host_state(d)
		"settle":
			if not is_host():
				_overlay.visible = true
				_overlay_text.text = "%s 님이 하루를 정산하고 있어요\n다음 날이 시작되면 같이 넘어가요" % str(net.get("host_name"))
		"day":
			if not is_host():
				net.set("guest_save", d.get("save", {}))
				get_tree().paused = false
				get_tree().reload_current_scene()


# ---------------------------------------------------------------- 들어온 사람: 받은 걸 보여 주기

func _apply_host_state(d: Dictionary) -> void:
	_host_pz = d.get("pz", [])
	if _avatars.has(1) and _take_look(1, d.get("pl", {})):
		_avatars[1].call("apply_player", d.get("pl", {}))
		world.call("set_other_hold", _avatars[1], (d.get("pl", {}) as Dictionary).get("hold", []))
	world.call("apply_pours", d.get("po", []))
	var sh: Dictionary = d.get("sh", {})
	if not sh.is_empty():
		shop.call("apply_net_state", sh)
	# 손님
	var looks: Dictionary = d.get("lk", {})
	var seen := {}
	for cs in d.get("cu", []):
		var cd: Dictionary = cs
		var id := int(cd.get("id", 0))
		seen[id] = true
		var c: Node = _puppets.get(id)
		if c == null or not is_instance_valid(c):
			var info: Dictionary = looks.get(str(id), {})
			if info.is_empty():
				continue  # 겉모습을 아직 못 받음 (다음에 옴)
			c = _make_puppet(id, info, cd)
			_puppets[id] = c
		c.call("apply_net", cd)
	for id in _puppets.keys():
		if not seen.has(id):
			var gone: Node = _puppets[id]
			if is_instance_valid(gone):
				gone.queue_free()
			_puppets.erase(id)
	# 알바
	for sd in d.get("sf", []):
		var job := str((sd as Dictionary).get("job", ""))
		var s: Node = _staff_puppets.get(job)
		if s != null and is_instance_valid(s):
			s.call("apply_net", sd)


func _make_puppet(id: int, info: Dictionary, cd: Dictionary) -> Node:
	var c := CustomerScript.new()
	c.shop = shop
	c.net_puppet = true
	c.net_id = id
	c.seed_value = int(info.get("seed", 0))
	c.net_ctype = str(info.get("ctype", "normal"))
	c.net_age = str(info.get("age", "adult"))
	c.look_override = CustomerScript.look_from_net(info.get("look", {}))
	c.unique_look = false
	if bool(cd.get("res", false)):
		c.reservation = {"net": true}
	get_parent().add_child(c)
	return c


func _add_avatar(id: int, nick: String) -> void:
	if _avatars.has(id) and is_instance_valid(_avatars[id]):
		return
	var a := RemoteScript.new()
	a.shop = shop
	a.nick = nick
	a.avatar = _known_looks().get(id, {})
	get_parent().add_child(a)
	_avatars[id] = a


## 사람마다 받은 꾸민 모습 (Net 노드에 붙여 두어 다음 날로 장면이 바뀌어도 남음)
func _known_looks() -> Dictionary:
	if not net.has_meta("peer_looks"):
		net.set_meta("peer_looks", {})
	return net.get_meta("peer_looks")


## 받은 모습 상태에 꾸민 모습이 있으면 기억하고, 바뀌었으면 아바타를 새로 만든다.
## 꾸민 모습을 한 번도 못 받았으면 false (기본 모습이 잠깐 보였다 바뀌지 않게 아직 안 보여 줌)
func _take_look(id: int, pl: Dictionary) -> bool:
	var looks := _known_looks()
	if pl.has("av") and pl["av"] is Dictionary:
		var av := AvatarScript.normalize(pl["av"])
		var changed := not looks.has(id) or AvatarScript.key_of(looks[id]) != AvatarScript.key_of(av)
		looks[id] = av
		if changed and _avatars.has(id) and is_instance_valid(_avatars[id]):
			var old: Node = _avatars[id]
			if AvatarScript.key_of(old.get("avatar")) != AvatarScript.key_of(av):
				var nick := str(old.get("nick"))
				_avatars.erase(id)
				old.queue_free()
				_add_avatar(id, nick)
	return looks.has(id)


# ---------------------------------------------------------------- 계산대 컴퓨터·모니터 같이 쓰기

const POS_CALLS := ["set_price_for", "buy", "buy_bags", "buy_recipe"]
const MONITOR_CALLS := ["answer_reservation", "buy_ad", "set_hired", "hire", "hire_candidate", "keep_person"]
var _req_seq := 0
var _req_cbs: Dictionary = {}  ## 들어온 사람: 요청 번호 -> 답을 받으면 부를 것
var _approvals: Array = []  ## 방장: 허락을 기다리는 요청 [{from, d, t}]
var _appr_box: PanelContainer
var _appr_label: Label


## 들어온 사람: 가게를 바꾸는 일을 방장에게 부탁 (monitor_panel.gd _do)
func request_shop(calls: Array, desc: String, mode: String, cb: Callable) -> void:
	_req_seq += 1
	_req_cbs[_req_seq] = cb
	net.call("send", {"k": "shop_req", "id": _req_seq, "calls": calls, "desc": desc, "mode": mode}, 1)


func _on_shop_req(from: int, d: Dictionary) -> void:
	var calls: Array = d.get("calls", [])
	var needs_ok := false
	for c in calls:
		var m := str((c as Array)[0]) if c is Array and (c as Array).size() == 2 else ""
		if m in MONITOR_CALLS:
			needs_ok = true
		elif not (m in POS_CALLS):
			_reply(from, d, false, [], "할 수 없는 일이에요")
			return
	if not needs_ok:
		_run_shop(from, d)
		return
	match str(net.call("monitor_perm")):
		"allow":
			_run_shop(from, d)
		"view":
			_reply(from, d, false, [], "방장이 모니터를 '보기만'으로 해 두었어요")
		_:
			_approvals.append({"from": from, "d": d, "t": 30.0})
			_refresh_approval()


func _run_shop(from: int, d: Dictionary) -> void:
	var out: Array = []
	var tree := get_tree()
	var stub: Variant = (world.get("_stubs") as Dictionary).get(from)
	if stub is Node:
		tree.set_meta("net_acting_hud", stub)  # 가게 알림은 부탁한 사람 화면에
	for c in d.get("calls", []):
		var args: Array = ((c as Array)[1] as Array).duplicate()
		# 숫자는 JSON 을 거치며 실수가 되므로 정수로 (개수·가격·예약 번호)
		for i in args.size():
			if args[i] is float and is_equal_approx(args[i], roundf(args[i])):
				args[i] = int(args[i])
		out.append(shop.callv(str((c as Array)[0]), args))
	if tree.has_meta("net_acting_hud"):
		tree.remove_meta("net_acting_hud")
	# 바뀐 가게 상태를 먼저 보내고 답을 보냄 (답을 받은 화면이 새 값으로 다시 그려지게)
	_send_host_state()
	world.set("_sent_extra", 0)
	world.call("host_tick")
	_reply(from, d, true, out, "")
	get_tree().call_group("monitor_panel", "net_refresh")  # 방장이 같은 화면을 보고 있으면 새 값으로
	var nick := str((net.get("peers") as Dictionary).get(from, "친구"))
	var desc := str(d.get("desc", ""))
	if desc != "" and str(d.get("mode", "")) == "monitor":
		_toast("%s 님이 모니터에서 했어요: %s" % [nick, desc], 4.0)


func _reply(to: int, d: Dictionary, ok: bool, res: Array, why: String) -> void:
	var clean: Array = []
	for r in res:
		clean.append(r if (r is String or r is bool or r is int or r is float or r == null) else str(r))
	net.call("send", {"k": "shop_res", "id": int(d.get("id", 0)), "ok": ok, "res": clean, "why": why}, to)


func _build_approval() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 12  # 모니터 창보다 위
	add_child(layer)
	_appr_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#2b2420")
	sb.border_color = Color("#e8782a")
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	_appr_box.add_theme_stylebox_override("panel", sb)
	_appr_box.anchor_left = 0.5
	_appr_box.anchor_right = 0.5
	_appr_box.offset_left = -300
	_appr_box.offset_right = 300
	_appr_box.offset_top = 90
	_appr_box.visible = false
	layer.add_child(_appr_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_appr_box.add_child(v)
	_appr_label = Label.new()
	_appr_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_appr_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_appr_label.add_theme_font_size_override("font_size", 20)
	_appr_label.add_theme_color_override("font_color", Color("#fff6dc"))
	v.add_child(_appr_label)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	var yes := Button.new()
	yes.text = "  허락 (Y)  "
	yes.pressed.connect(func() -> void: _answer_approval(true))
	h.add_child(yes)
	var no := Button.new()
	no.text = "  거절 (N)  "
	no.pressed.connect(func() -> void: _answer_approval(false))
	h.add_child(no)


func _refresh_approval() -> void:
	if _appr_box == null:
		_build_approval()
	_appr_box.visible = not _approvals.is_empty()
	if _approvals.is_empty():
		return
	var a: Dictionary = _approvals[0]
	var nick := str((net.get("peers") as Dictionary).get(int(a["from"]), "친구"))
	var more := " (기다리는 부탁 %d개 더)" % (_approvals.size() - 1) if _approvals.size() > 1 else ""
	_appr_label.text = "%s 님이 모니터에서 하려고 해요\n%s%s\n\n키보드 Y 허락 · N 거절 (모니터 맨 위에서 '바로 쓰기'·'보기만'으로 바꿀 수 있어요)" % [nick, str((a["d"] as Dictionary).get("desc", "")), more]


func _answer_approval(ok: bool) -> void:
	if _approvals.is_empty():
		return
	var a: Dictionary = _approvals.pop_front()
	if ok:
		_run_shop(int(a["from"]), a["d"])
	else:
		_reply(int(a["from"]), a["d"], false, [], "방장이 거절했어요")
	_refresh_approval()


func _approval_tick(delta: float) -> void:
	if _approvals.is_empty():
		return
	var a: Dictionary = _approvals[0]
	a["t"] = float(a["t"]) - delta
	if float(a["t"]) <= 0.0:
		_approvals.pop_front()
		_reply(int(a["from"]), a["d"], false, [], "방장이 답하지 않았어요 (30초)")
		_refresh_approval()


func _input(event: InputEvent) -> void:
	if _approvals.is_empty() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_Y or key == KEY_N:
		get_viewport().set_input_as_handled()
		_answer_approval(key == KEY_Y)


# ---------------------------------------------------------------- 일시정지 (같이 멈춤)
## 같이 할 땐 모니터·계산대 같은 창은 게임을 멈추지 않지만, Esc 일시정지 창은 누가 열든 두 사람 다 멈춘다 (하루 정산도 멈춤)

func _my_menu_open() -> bool:
	var hud := get_tree().get_first_node_in_group("hud")
	return hud != null and str(hud.get("_overlay")) == "menu"


## 방장이 보내는 일시정지 중인 사람들 [[id, 이름], …]
func _pause_list() -> Array:
	var out: Array = []
	for id in _pausers:
		out.append([int(id), str(_pausers[id])])
	return out


func _pause_tick() -> void:
	if not bool(net.call("is_open")):
		if _pause_label != null:
			_pause_label.visible = false
		return
	var mine := _my_menu_open()
	var my_id := int(net.get("my_id"))
	var others := PackedStringArray()
	if is_host():
		if mine:
			_pausers[1] = str(net.get("nickname"))
		else:
			_pausers.erase(1)
		for id in _pausers.keys():
			if int(id) != 1 and not (net.get("peers") as Dictionary).has(id):
				_pausers.erase(id)  # 나간 사람
			elif int(id) != 1:
				others.append(str(_pausers[id]))
	else:
		if mine != _my_menu_sent:
			_my_menu_sent = mine
			net.call("send", {"k": "pz", "on": mine}, 1)
		for e in _host_pz:
			if int(e[0]) != my_id:
				others.append(str(e[1]))
	var settling := get_tree().get_first_node_in_group("settlement") != null
	# 같이 있으면 Esc 창을 연 사람만 창을 보고 시간은 그대로 흐름. 방에 나 혼자(방장만)면 혼자 할 때처럼 멈춤
	var alone := is_host() and (net.get("peers") as Dictionary).is_empty()
	var want := settling or (mine and alone)
	if get_tree().paused != want:
		get_tree().paused = want
	if _pause_label != null:
		_pause_label.visible = false
		if _pause_label.visible:
			_pause_label.text = "%s 님이 일시정지했어요 · 그 창을 닫으면 같이 다시 시작해요" % ", ".join(others)
