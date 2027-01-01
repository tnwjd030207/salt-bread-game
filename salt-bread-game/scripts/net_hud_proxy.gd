extends "res://scripts/hud.gd"
## 멀티 2단계: 방장 화면의 "보이지 않는 친구 손"(player.gd net_mode = proxy)이 쓰는 안내판.
## 화면에는 아무것도 안 그리고, 친구에게 보낼 안내 글(겨눈 것·저울 숫자)과 알림을 모아 둔다 (net_sync.gd 가 보냄).

var sync: Node
var peer_id := 0
var target_name := ""
var target_action := ""
var readout := ""


func _ready() -> void:
	pass  # 화면 없음 (hud 그룹에도 안 들어감)


func _process(_delta: float) -> void:
	pass


func _unhandled_input(_event: InputEvent) -> void:
	pass


func modal_open() -> bool:
	return false


func blocks_input() -> bool:
	return false


func is_paper_open() -> bool:
	return false


func hide_paper() -> void:
	pass


func set_status(_text: String) -> void:
	pass


func toast(text: String, seconds: float = 4.0) -> void:
	if sync != null and is_instance_valid(sync):
		sync.call("send_to_guest", peer_id, {"k": "toast", "t": text, "s": seconds})


func alert(text: String, seconds: float = 6.0) -> void:
	if sync != null and is_instance_valid(sync):
		sync.call("send_to_guest", peer_id, {"k": "toast", "t": text, "s": seconds, "alert": true})


func show_target(n: String, action: String) -> void:
	target_name = n
	target_action = action


func show_readout(text: String) -> void:
	readout = text


func show_recipe(recipe_id: String = "") -> void:
	if sync != null and is_instance_valid(sync):
		sync.call("send_to_guest", peer_id, {"k": "recipe", "id": recipe_id})
