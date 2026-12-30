extends Control
## PC(설치) 버전 자동 업데이트. 시작 화면(title.gd)이 맨 위에 붙인다. 웹·에디터에서는 아무것도 안 함.
##
## 1) 게임 파일(.pck)만 새로 받는다. 실행 파일(.exe, 엔진)은 그대로.
## 2) 사이트의 version.json (data updater.url) 을 보고, 이 게임보다 새 버전이면 game.pck 를 user://update/ 에 받는다.
##    크기와 SHA-256 이 version.json 과 맞을 때만 쓴다.
## 3) 받은 뒤 게임을 다시 켠다. 켤 때마다 첫 장면(boot.gd)이 받아 둔 새 게임 파일을 불러온다.
## 4) 인터넷이 안 되거나 실패하면 지금 버전 그대로 시작.
## 5) 새 버전으로 처음 켜면 "이번에 바뀐 점" 창을 한 번 보여 준다.

const UPDATE_DIR := "user://update/"
const PCK_PATH := "user://update/game.pck"
const INFO_PATH := "user://update/version.json"
const SEEN_PATH := "user://update/seen.txt"

var _http: HTTPRequest
var _panel: PanelContainer
var _label: Label
var _bar: ProgressBar
var _remote: Dictionary = {}
var _downloading := false
var _font: Font


func setup(font: Font) -> void:
	_font = font


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if OS.has_feature("web") or OS.has_feature("editor"):
		return
	var own := own_version()
	_show_notes_once(own)
	_check_online()


## 이 게임 파일에 들어 있는 버전 정보 (res://version.json)
static func own_version() -> Dictionary:
	return _read_json("res://version.json")


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return v if v is Dictionary else {}


static func _engine_id() -> String:
	var v := Engine.get_version_info()
	return "%d.%d.%d.%s" % [int(v.major), int(v.minor), int(v.patch), str(v.status)]


## "2026.12.31.2" 같은 버전을 숫자 단위로 비교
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


## 게임을 다시 켠다: 새로 켜진 게임의 첫 장면(boot.gd)이 받아 둔 새 게임 파일을 불러옴
func _relaunch() -> void:
	OS.create_process(OS.get_executable_path(), [])
	get_tree().quit()


# ---------------------------------------------------------------- 새 버전 확인·받기

## 확인할 주소. 점검할 때만 실행 인자 "-- --update-url=주소" 로 바꿀 수 있음
func _url() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--update-url="):
			return a.substr(13)
	return str(GameData.section("updater").get("url", ""))

func _check_online() -> void:
	var url := _url()
	if url == "":
		return
	_http = HTTPRequest.new()
	_http.timeout = float(GameData.section("updater").get("timeout_sec", 6.0))
	add_child(_http)
	_http.request_completed.connect(_on_version)
	if _http.request(url) != OK:
		_http.queue_free()


func _on_version(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_http.request_completed.disconnect(_on_version)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var v: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (v is Dictionary):
		return
	_remote = v
	if not _newer(str(_remote.get("version", "")), str(own_version().get("version", ""))):
		return
	if str(_remote.get("engine", "")) != _engine_id():
		# 엔진이 바뀐 버전은 게임 파일만으로 안 됨: 새로 받아야 한다고 알림
		_show_box("새 버전(%s)이 나왔어요.\n이번 버전은 사이트에서 설치 파일을 다시 받아야 해요." % str(_remote.get("version", "")), false)
		var ok := Button.new()
		ok.text = "확인"
		ok.pressed.connect(func() -> void: _panel.queue_free())
		(_panel.get_child(0) as VBoxContainer).add_child(ok)
		return
	_start_download()


func _start_download() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(UPDATE_DIR))
	var base := _url().get_base_dir()
	var pck_url := base + "/" + str(_remote.get("pck", "game.pck"))
	_http.download_file = PCK_PATH + ".part"
	_http.timeout = 0.0
	_http.request_completed.connect(_on_pck)
	if _http.request(pck_url) != OK:
		return
	_downloading = true
	_show_box("새 버전 받는 중… (%s)" % str(_remote.get("version", "")), true)


func _process(_delta: float) -> void:
	if _downloading and _bar != null:
		var total := maxi(int(_remote.get("size", 0)), 1)
		var got := _http.get_downloaded_bytes()
		_bar.value = clampf(float(got) / float(total), 0.0, 1.0) * 100.0
		_label.text = "새 버전 받는 중… %.1f / %.1f MB" % [got / 1048576.0, total / 1048576.0]


func _on_pck(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_downloading = false
	var part := PCK_PATH + ".part"
	var ok := result == HTTPRequest.RESULT_SUCCESS and code == 200 and FileAccess.file_exists(part)
	if ok:
		var f := FileAccess.open(part, FileAccess.READ)
		ok = f != null and f.get_length() == int(_remote.get("size", -1))
		if f != null:
			f.close()
	if ok:
		ok = FileAccess.get_sha256(part) == str(_remote.get("sha256", "")).to_lower()
	if not ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(part))
		_label.text = "새 버전을 받지 못했어요. 지금 버전으로 시작해요"
		get_tree().create_timer(2.5).timeout.connect(func() -> void: _panel.queue_free())
		return
	var dir := ProjectSettings.globalize_path(UPDATE_DIR)
	DirAccess.remove_absolute(dir + "game.pck")
	DirAccess.rename_absolute(dir + "game.pck.part", dir + "game.pck")
	var fw := FileAccess.open(INFO_PATH, FileAccess.WRITE)
	fw.store_string(JSON.stringify(_remote))
	fw.close()
	_label.text = "새 버전으로 다시 시작해요…"
	_bar.value = 100.0
	get_tree().create_timer(0.6).timeout.connect(_relaunch)


# ---------------------------------------------------------------- 화면

func _show_box(text: String, with_bar: bool) -> void:
	if _panel != null:
		_panel.queue_free()
	var dim := ColorRect.new()
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(520, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#fffaf0")
	sb.border_color = Color("#c9a27a")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	_panel.add_theme_stylebox_override("panel", sb)
	dim.free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_panel.add_child(box)
	_label = Label.new()
	_label.text = text
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color("#4a2e16"))
	if _font != null:
		_label.add_theme_font_override("font", _font)
	box.add_child(_label)
	if with_bar:
		_bar = ProgressBar.new()
		_bar.custom_minimum_size = Vector2(0, 22)
		_bar.show_percentage = false
		box.add_child(_bar)
	# 받는 동안엔 뒤 화면을 못 누르게
	mouse_filter = Control.MOUSE_FILTER_STOP if with_bar else Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_center.call_deferred()


## 알림 상자를 화면 가운데로 (글이 들어간 뒤 크기가 정해지므로 한 프레임 뒤에)
func _center() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.reset_size()
	var vp := get_viewport().get_visible_rect().size
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.position = (vp - _panel.size) * 0.5


## 새 버전으로 처음 켰을 때 한 번: 이번에 바뀐 점
func _show_notes_once(own: Dictionary) -> void:
	var ver := str(own.get("version", ""))
	if ver == "":
		return
	var seen := FileAccess.get_file_as_string(SEEN_PATH).strip_edges() if FileAccess.file_exists(SEEN_PATH) else ""
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(UPDATE_DIR))
	var fw := FileAccess.open(SEEN_PATH, FileAccess.WRITE)
	if fw != null:
		fw.store_string(ver)
		fw.close()
	if seen == "" or seen == ver:
		return  # 처음 설치했을 때는 안 띄움
	var notes: Array = own.get("notes", [])
	if notes.is_empty():
		return
	var lines := PackedStringArray()
	for n in notes:
		lines.append("· " + str(n))
	_show_box("이번에 바뀐 점 (%s)\n\n%s" % [ver, "\n".join(lines)], false)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.add_theme_font_size_override("font_size", 19)
	var ok := Button.new()
	ok.text = "확인"
	ok.add_theme_font_size_override("font_size", 20)
	ok.pressed.connect(func() -> void: _panel.queue_free())
	(_panel.get_child(0) as VBoxContainer).add_child(ok)
	_center.call_deferred()
