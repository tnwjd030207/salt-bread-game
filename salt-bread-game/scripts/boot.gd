extends Node
## 첫 장면. PC 설치 버전이면 전에 받아 둔 새 게임 파일(user://update/game.pck)을 먼저 불러온 뒤 시작 화면으로 간다.
## (실행 파일에 든 게임 파일보다 새 버전일 때만. 엔진 버전이 같아야 함)
## 다른 게임 스크립트를 미리 불러오면 옛 버전이 남으므로, 여기서는 아무것도 preload 하지 않는다.

const PCK_PATH := "user://update/game.pck"
const INFO_PATH := "user://update/version.json"
const TITLE := "res://scenes/title.tscn"


func _ready() -> void:
	if not OS.has_feature("web"):
		_fit_window()
	if not OS.has_feature("web") and not OS.has_feature("editor"):
		_load_update()
	get_tree().change_scene_to_file.call_deferred(TITLE)


## 창이 화면보다 크면 (작은 노트북 화면) 16:9 로 줄여 가운데에
func _fit_window() -> void:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect()
	var size := DisplayServer.window_get_size()
	if size.x <= usable.size.x and size.y <= usable.size.y - 40:
		return
	var w := mini(int(usable.size.x * 0.92), int((usable.size.y - 60) * 0.92 * 16.0 / 9.0))
	var fit := Vector2i(w, int(w * 9.0 / 16.0))
	DisplayServer.window_set_size(fit)
	DisplayServer.window_set_position(usable.position + (usable.size - fit) / 2)


func _load_update() -> void:
	if not FileAccess.file_exists(PCK_PATH):
		return
	var saved := _json(INFO_PATH)
	var own := _json("res://version.json")
	if not _newer(str(saved.get("version", "")), str(own.get("version", ""))):
		return
	var v := Engine.get_version_info()
	if str(saved.get("engine", "")) != "%d.%d.%d.%s" % [int(v.major), int(v.minor), int(v.patch), str(v.status)]:
		return
	if FileAccess.get_sha256(PCK_PATH) != str(saved.get("sha256", "")):
		return
	if not ProjectSettings.load_resource_pack(PCK_PATH, true):
		return
	print("update loaded: ", saved.get("version", ""))
	# 자동 로드(GameData·Settings)는 이미 옛 스크립트로 떠 있으니 새 스크립트로 바꿔 다시 준비
	for name in ["GameData", "Settings"]:
		var node := get_tree().root.get_node_or_null(name)
		if node == null:
			continue
		var path := str(ProjectSettings.get_setting("autoload/" + name, "")).trim_prefix("*")
		var scr := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as Script
		if scr != null:
			node.set_script(scr)
			if node.has_method("reload"):
				node.call("reload")  # GameData: 새 게임 파일의 데이터로
			if node.has_method("_ready"):
				node.call("_ready")


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


static func _newer(a: String, b: String) -> bool:
	if a == "":
		return false
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false
