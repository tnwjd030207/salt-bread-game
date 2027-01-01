extends Node
## 멀티플레이 연결 (중계 서버와 WebSocket). 장면이 바뀌어도 남도록 루트에 붙는다: Net.get_net(tree)
## 방장(host)이 손님·돈·시간을 계산하고, 들어온 사람(guest)은 받아서 보여 준다 (net_sync.gd).
## 서버 주소·버전 확인은 data "multiplayer".

signal hosted(code: String)
signal joined(host_name: String)
signal peer_joined(id: int, name: String, ver: String)
signal peer_left(id: int)
signal message(from: int, d: Dictionary)
signal closed(why: String)

var role := ""  ## "" / "host" / "guest"
var my_id := 0
var code := ""
var nickname := ""
var host_name := ""
var peers: Dictionary = {}  ## id -> 닉네임 (방장만 씀)
## 들어온 사람: 방장이 보내 준 저장 내용 (이걸로 가게를 만듦, 파일에는 안 씀)
var guest_save: Dictionary = {}
## 멀티가 끝난 까닭 (시작 화면에 한 번 보여 줌)
var last_close_reason := ""

var _ws: WebSocketPeer
var _state := WebSocketPeer.STATE_CLOSED
var _pending: Dictionary = {}  ## 연결되면 보낼 첫 메시지
var _ping_t := 0.0
var _closing_why := ""


## 장면이 사라질 때: 그 노드에 이어 둔 신호를 끊는다
func forget(target: Object) -> void:
	for sig in ["hosted", "joined", "peer_joined", "peer_left", "message", "closed"]:
		for con in get_signal_connection_list(sig):
			var cb: Callable = con["callable"]
			if cb.get_object() == target:
				disconnect(sig, cb)


static func get_net(tree: SceneTree) -> Node:
	var n := tree.root.get_node_or_null("Net")
	if n == null:
		n = load("res://scripts/net.gd").new()
		n.name = "Net"
		n.process_mode = Node.PROCESS_MODE_ALWAYS
		tree.root.add_child(n)
	return n


## 지금 멀티 중인지 (아무 노드에서나)
static func active(tree: SceneTree) -> bool:
	var n := tree.root.get_node_or_null("Net")
	return n != null and str(n.get("role")) != "" and bool(n.call("is_open"))


## 지금 동작하는 사람 (친구 동작을 대신 하는 중이면 그 보이지 않는 손, 아니면 내 Player)
static func acting_player(tree: SceneTree) -> Node:
	if tree.has_meta("net_acting_player"):
		var p: Variant = tree.get_meta("net_acting_player")
		if p is Node and is_instance_valid(p):
			return p
	return tree.current_scene.get_node_or_null("Player") if tree.current_scene != null else null


## 친구 동작을 대신 하는 중이면 그 사람 화면에 창(계산대 컴퓨터 pos / 모니터 monitor)을 띄우게 하고 true
static func open_remote_panel(tree: SceneTree, mode: String) -> bool:
	if not tree.has_meta("net_acting_hud"):
		return false
	var h: Variant = tree.get_meta("net_acting_hud")
	if h is Node and is_instance_valid(h):
		(h as Node).get("sync").call("send_to_guest", int((h as Node).get("peer_id")), {"k": "open_panel", "mode": mode})
	return true


## 친구 동작을 대신 하는 중인지 (창을 방장 화면에 띄우면 안 될 때)
static func acting_remote(tree: SceneTree) -> bool:
	return tree.has_meta("net_acting_player")


static func is_guest(tree: SceneTree) -> bool:
	var n := tree.root.get_node_or_null("Net")
	return n != null and str(n.get("role")) == "guest"


func spec() -> Dictionary:
	return GameData.section("multiplayer")


func server_url() -> String:
	# 시험용: 명령줄 --relay=ws://... 또는 환경 변수 SALT_RELAY
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if str(a).begins_with("--relay="):
			return str(a).substr(8)
	if OS.get_environment("SALT_RELAY") != "":
		return OS.get_environment("SALT_RELAY")
	# 웹에서 로컬 주소로 열면 로컬 서버로
	if OS.has_feature("web"):
		var host: Variant = JavaScriptBridge.eval("location.hostname", true)
		if str(host) == "127.0.0.1" or str(host) == "localhost":
			return str(spec().get("local_url", "ws://127.0.0.1:8790/"))
	return str(spec().get("server_url", ""))


static func game_version() -> String:
	var f := FileAccess.open("res://version.json", FileAccess.READ)
	if f == null:
		return ""
	var v: Variant = JSON.parse_string(f.get_as_text())
	return str((v as Dictionary).get("version", "")) if v is Dictionary else ""


func host_room(nick: String) -> void:
	_start({"t": "host", "name": nick, "ver": game_version()}, nick)


func join_room(room_code: String, nick: String) -> void:
	_start({"t": "join", "code": room_code.strip_edges(), "name": nick, "ver": game_version()}, nick)


func _start(first: Dictionary, nick: String) -> void:
	leave("")
	nickname = nick
	_pending = first
	_ws = WebSocketPeer.new()
	_ws.outbound_buffer_size = 1 << 20
	_ws.inbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	var err := _ws.connect_to_url(server_url())
	if err != OK:
		_ws = null
		closed.emit("서버에 연결할 수 없어요")
		return
	_state = WebSocketPeer.STATE_CONNECTING


func is_open() -> bool:
	return _ws != null and _state == WebSocketPeer.STATE_OPEN and my_id != 0


# ---------------------------------------------------------------- 모니터 같이 쓰기 규칙 (방장이 정함)

const CFG_PATH := "user://multi.cfg"
var guest_perm := "ask"  ## 들어온 사람: 방장이 보낸 지금 규칙


## "ask" = 방장 허락 받기 / "allow" = 바로 쓰기 / "view" = 보기만
func monitor_perm() -> String:
	if role == "guest":
		return guest_perm
	var cf := ConfigFile.new()
	if cf.load(CFG_PATH) == OK:
		return str(cf.get_value("multi", "monitor_perm", "ask"))
	return "ask"


func set_monitor_perm(v: String) -> void:
	var cf := ConfigFile.new()
	cf.load(CFG_PATH)
	cf.set_value("multi", "monitor_perm", v)
	cf.save(CFG_PATH)


## 게임 메시지 보내기. to: 0 = 나 빼고 모두, 아니면 그 사람만
func send(d: Dictionary, to: int = 0) -> void:
	if _ws == null or _state != WebSocketPeer.STATE_OPEN:
		return
	_ws.send_text(JSON.stringify({"t": "send", "to": to, "d": d}))


func kick(id: int, why: String) -> void:
	if _ws != null and role == "host":
		_ws.send_text(JSON.stringify({"t": "kick", "id": id, "why": why}))


## 멀티 그만 (방장이 나가면 방이 닫힘)
func leave(why: String = "") -> void:
	var was := role != "" or _ws != null
	if _ws != null:
		_ws.close()
	_ws = null
	_state = WebSocketPeer.STATE_CLOSED
	role = ""
	my_id = 0
	code = ""
	peers.clear()
	guest_save = {}
	if was and why != "":
		closed.emit(why)


func _process(delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st != _state:
		_state = st
		if st == WebSocketPeer.STATE_OPEN and not _pending.is_empty():
			_ws.send_text(JSON.stringify(_pending))
			_pending = {}
	if st == WebSocketPeer.STATE_CLOSED:
		var why := _closing_why if _closing_why != "" else ("방장과 연결이 끊겼어요" if role == "guest" else "멀티 서버와 연결이 끊겼어요")
		if my_id == 0:
			why = "멀티 서버에 연결할 수 없어요"
		_closing_why = ""
		_ws = null
		var had := role
		role = ""
		my_id = 0
		code = ""
		peers.clear()
		guest_save = {}
		if had != "" or why != "":
			closed.emit(why)
		return
	while _ws != null and _ws.get_available_packet_count() > 0:
		var text := _ws.get_packet().get_string_from_utf8()
		var v: Variant = JSON.parse_string(text)
		if v is Dictionary:
			_on_server(v)
	_ping_t -= delta
	if _ping_t <= 0.0 and _state == WebSocketPeer.STATE_OPEN:
		_ping_t = 15.0
		_ws.send_text("{\"t\":\"ping\"}")


func _on_server(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"hosted":
			role = "host"
			my_id = int(m.get("id", 1))
			code = str(m.get("code", ""))
			hosted.emit(code)
		"joined":
			role = "guest"
			my_id = int(m.get("id", 0))
			code = str(m.get("code", ""))
			var h: Dictionary = m.get("host", {})
			host_name = str(h.get("name", "방장"))
			joined.emit(host_name)
		"peer":
			var id := int(m.get("id", 0))
			peers[id] = str(m.get("name", "친구"))
			peer_joined.emit(id, str(m.get("name", "친구")), str(m.get("ver", "")))
		"left":
			var id2 := int(m.get("id", 0))
			peers.erase(id2)
			peer_left.emit(id2)
		"msg":
			var d: Variant = m.get("d", {})
			if d is Dictionary:
				message.emit(int(m.get("from", 0)), d)
		"error":
			var why := str(m.get("why", ""))
			_closing_why = {"no_room": "그런 방 코드가 없어요", "room_full": "방이 꽉 찼어요", "full_server": "지금 서버에 방이 너무 많아요"}.get(why, "들어갈 수 없어요 (%s)" % why)
			_ws.close()
		"kicked":
			_closing_why = str(m.get("why", "")) if str(m.get("why", "")) != "" else "방장이 내보냈어요"
		"closed":
			_closing_why = "방장이 게임을 나가서 방이 닫혔어요"
