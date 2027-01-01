extends CanvasLayer
## 냉동실 꺼내기 창: 넣어 둔 반죽을 종류마다 몇 개 꺼낼지 정한다 (게임은 멈춤).
## [꺼내기]를 누르면 고른 반죽이 손에 한꺼번에 들린다 (최대 carry_shaped_max 개, 종류는 섞여도 됨).

const UI := preload("res://scripts/ui_style.gd")
const Service := preload("res://scripts/service.gd")

var freezer_logic: Node  ## 꺼낸 뒤 take_selected 를 부를 냉동실
var _shop: Node
var _pick: Dictionary = {}  ## 종류 id -> 꺼낼 개수
var _rows: VBoxContainer
var _total: Label


func _ready() -> void:
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("modal")
	_shop = get_tree().get_first_node_in_group("shop")
	var player := get_tree().current_scene.get_node_or_null("Player")
	if player != null and player.has_method("cancel_actions"):
		player.call("cancel_actions")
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
	UI.keep_fit(panel, Vector2(560, 420))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	_label(v, "냉동실에서 꺼내기", 24, UI.TEXT)
	_label(v, "종류마다 꺼낼 개수를 정하세요. 한 번에 최대 %d개 들 수 있어요." % _max(), 16, UI.MUTED)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	v.add_child(_rows)
	_total = _label(v, "", 18, UI.TEXT)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	btns.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(btns)
	UI.ghost_button(_button(btns, "  닫기  ", _close))
	_button(btns, "  꺼내기  ", _confirm)
	# 처음엔 종류가 하나면 전부(최대까지), 여럿이면 0개
	var counts := stock()
	if counts.size() == 1:
		_pick[counts.keys()[0]] = mini(int(counts.values()[0]), _max())
	_refresh()


func _max() -> int:
	return int(GameData.section("process").get("carry_shaped_max", 12))


## 냉동실에 든 종류별 개수 (넣은 순서대로)
func stock() -> Dictionary:
	var out := {}
	for data in (_shop.get("freezer") as Array):
		var k := Service.kind_of(data)
		out[k] = int(out.get(k, 0)) + 1
	return out


func picked_total() -> int:
	var n := 0
	for k in _pick:
		n += int(_pick[k])
	return n


func set_pick(kind: String, n: int) -> void:
	var have := int(stock().get(kind, 0))
	var others := picked_total() - int(_pick.get(kind, 0))
	_pick[kind] = clampi(n, 0, mini(have, _max() - others))
	_refresh()


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	var counts := stock()
	for k0 in counts:
		var kind := str(k0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_rows.add_child(row)
		var nm := _label(row, "%s 반죽 · %d개 있음" % [str(GameData.recipe(kind).get("name", kind)), int(counts[kind])], 18, UI.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_button(row, " − ", func() -> void: set_pick(kind, int(_pick.get(kind, 0)) - 1))
		var n := _label(row, "%d개" % int(_pick.get(kind, 0)), 20, UI.ACCENT_DARK)
		n.custom_minimum_size = Vector2(56, 0)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_button(row, " + ", func() -> void: set_pick(kind, int(_pick.get(kind, 0)) + 1))
		_button(row, " 전부 ", func() -> void: set_pick(kind, int(counts[kind])))
	_total.text = "꺼낼 반죽 %d개 / 최대 %d개" % [picked_total(), _max()]


func _confirm() -> void:
	var pick := _pick.duplicate()
	_close()
	if picked_total() > 0 and is_instance_valid(freezer_logic):
		freezer_logic.call("take_selected", pick)


func _input(event: InputEvent) -> void:
	# Esc 는 일시정지(설정) 창 전용: 이 창은 마우스로 닫기 버튼을 눌러서만 닫음
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()


func _close() -> void:
	if not is_queued_for_deletion():
		remove_from_group("modal")
		get_tree().paused = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		queue_free()


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b
