extends Node
## 멀티 1단계: 게임 장면 안에서 방장 ↔ 들어온 사람 화면을 맞춘다 (main.gd 가 멀티일 때만 붙임)
## 방장: 내 모습·가게 상태(시각·돈·평판·판 개수)·손님·알바를 초당 몇 번 보냄. 들어온 사람의 모습을 받아 아바타로 보여 줌
## 들어온 사람: 내 모습을 보내고, 받은 손님·알바는 따라 움직이는 인형(net_puppet)으로 보여 줌. 저장·손님 계산은 안 함
## 반죽·철판 같은 물건은 아직 각자 화면에만 있다 (2단계)

const NetScript := preload("res://scripts/net.gd")
const CustomerScript := preload("res://scripts/customer.gd")
const RemoteScript := preload("res://scripts/remote_player.gd")

var net: Node
var shop: Node
var player: Node
var _tick := 0.0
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
	if is_host():
		# 날이 바뀌어 장면을 새로 만들었으면, 들어와 있는 사람들도 새 날로
		for id in net.get("peers"):
			net.call("send", {"k": "day", "save": shop.call("save_dict")}, int(id))
			_add_avatar(int(id), str(net.get("peers")[id]))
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
		_line.text = "멀티 · %s 님의 가게 (방 %s) · 손님·돈·시간은 방장 화면 기준, 반죽 같은 물건은 아직 각자 화면에만 있어요" % [str(net.get("host_name")), str(net.get("code"))]


func _toast(text: String, sec: float = 4.0) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("toast", text, sec)


# ---------------------------------------------------------------- 주고받기

func _process(delta: float) -> void:
	if not bool(net.call("is_open")):
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0 / maxf(float(spec().get("tick_hz", 10)), 1.0)
	if is_host():
		_send_host_state()
	else:
		net.call("send", {"k": "pl", "pl": _player_state()}, 1)


func _player_state() -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	var p: Vector3 = player.global_position
	var cam: Camera3D = player.get("camera")
	var held: Variant = player.get("held")
	var held_name := ""
	if held != null and is_instance_valid(held):
		held_name = str(held.get("display_name")) if str(held.get("display_name")) != "" else str(held.get_meta("fixture_name", ""))
	return {"p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)], "y": snappedf(player.rotation.y, 0.01),
		"pitch": snappedf(cam.rotation.x, 0.01) if cam != null else 0.0, "held": held_name, "name": str(net.get("nickname"))}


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
	net.call("send", {"k": "st", "pl": _player_state(), "sh": sh, "cu": cust, "lk": looks, "sf": staff})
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
	_toast("%s 님이 들어왔어요" % nick)
	_refresh_line()


func _on_peer_left(id: int) -> void:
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
		"pl":
			if is_host() and _avatars.has(from):
				_avatars[from].call("apply_player", d.get("pl", {}))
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
	if _avatars.has(1):
		_avatars[1].call("apply_player", d.get("pl", {}))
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
	get_parent().add_child(a)
	_avatars[id] = a
