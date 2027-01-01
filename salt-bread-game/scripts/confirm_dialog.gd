extends CanvasLayer
## 한 번 더 묻는 작은 창 (예: 문 잠그고 하루 마감). 혼자 하기면 게임을 멈추고, 마우스로 버튼을 눌러 답한다 (Esc 는 일시정지 창 전용).
## 쓰는 법: var d := ConfirmDialog.new(); d.title = "…"; d.text = "…"; d.yes_text = "…"; d.on_yes = func(): …; add_child(d)

const UI := preload("res://scripts/ui_style.gd")
const NetScript := preload("res://scripts/net.gd")

var title := "확인"
var text := ""
var yes_text := "확인"
var no_text := "취소"
var on_yes: Callable


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal")
	var player := get_tree().current_scene.get_node_or_null("Player")
	if player != null and player.has_method("cancel_actions"):
		player.call("cancel_actions")
	if not NetScript.active(get_tree()):
		get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var hud := get_tree().get_first_node_in_group("hud")
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.theme = UI.theme(hud.get("font") if hud != null else null)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.window_box())
	dim.add_child(panel)
	UI.keep_fit(panel, Vector2(520, 240))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	_label(v, title, 24, UI.TEXT)
	var body := _label(v, text, 17, UI.MUTED)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(460, 0)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	btns.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(btns)
	UI.ghost_button(_button(btns, "  %s  " % no_text, func() -> void: _close(false)))
	_button(btns, "  %s  " % yes_text, func() -> void: _close(true))


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()


func _close(yes: bool) -> void:
	if is_queued_for_deletion():
		return
	remove_from_group("modal")
	get_tree().paused = false
	queue_free()
	if yes and on_yes.is_valid():
		on_yes.call()
	elif get_tree().get_first_node_in_group("modal") == null:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _label(parent: Control, t: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Control, t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
