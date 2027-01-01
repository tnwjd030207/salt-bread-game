extends CanvasLayer
## 튜토리얼 (1일차, 처음 시작할 때만). 먼저 "할까요?" 를 묻고, 예를 누르면 왼쪽 위에 한 단계씩 안내한다.
## 단계는 data 의 tutorial.steps. 다른 스크립트는 행동할 때
##   get_tree().call_group("tutorial", "on_event", "이름")
## 을 부른다 (튜토리얼이 없으면 아무 일도 없음). 미리 해 둔 행동은 그 단계에서 바로 넘어간다.
## main.gd 가 만든다.

const Sfx := preload("res://scripts/sfx.gd")
const BowlScript := preload("res://scripts/bowl_item.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const PanScript := preload("res://scripts/pan_item.gd")
const ItemScript := preload("res://scripts/pickable_item.gd")

var font: Font
## data tutorial 안의 단계 목록 이름 ("steps" = 1일차, "monitor_steps" = 모니터를 산 뒤 예약·리뷰)
var steps_key := "steps"
## 먼저 "할까요?" 를 물을지 (모니터 튜토리얼은 묻지 않고 바로)
var ask := true
## 끝까지 하거나 그만두면 shop.tut_done 에 남길 이름 ("" 이면 안 남김)
var done_id := ""

var _steps: Array = []
var _index := -1
var _seen: Dictionary = {}
var _active := false
var _dialog: Control
var _panel: PanelContainer
var _count: Label
var _text: Label
var _warn: Label  ## 잘못하면 어떻게 되는지 (주황 "주의!")
var _check: Label
var _wait := 0.0
var _start_pos := Vector3.INF
var _moved := 0.0
var _last_pos := Vector3.INF


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 5 if ask else 10  # 모니터 튜토리얼은 모니터 화면 위에
	_steps = GameData.section("tutorial").get(steps_key, [])
	var theme := Theme.new()
	if font != null:
		theme.default_font = font
	theme.default_font_size = 18
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	add_child(root)
	_build_panel(root)
	if not ask:
		_panel.position = Vector2(16, 44)
		_active = true
		add_to_group("tutorial")
		_goto.call_deferred(0)
		return
	_build_dialog(root)
	# 묻는 동안은 멈춤
	add_to_group("modal")
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _style(bg: Color, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 10
	return s


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _build_dialog(root: Control) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	_dialog = dim
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -260
	p.offset_right = 260
	p.offset_top = -130
	p.offset_bottom = 130
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.add_theme_stylebox_override("panel", _style(Color("#f6f1e4"), 12, 30))
	dim.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	p.add_child(box)
	var t := _label(box, "처음 오셨나요?", 28, Color("#2a2420"))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var d := _label(box, "튜토리얼을 할까요?\n1일차 동안 빵 만드는 순서를 하나씩 알려 드려요.", 18, Color("#5a4a3a"))
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	box.add_child(row)
	for pair in [["예", true], ["아니요", false]]:
		var b := Button.new()
		b.text = pair[0]
		b.custom_minimum_size = Vector2(150, 46)
		b.add_theme_font_size_override("font_size", 20)
		var yes: bool = pair[1]
		b.pressed.connect(func() -> void: _answer(yes))
		row.add_child(b)


func _build_panel(root: Control) -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(16, 44)
	_panel.custom_minimum_size = Vector2(430, 0)
	_panel.size = Vector2(430, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", _style(Color(0.1, 0.08, 0.06, 0.78), 10, 16))
	root.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	_count = _label(top, "", 15, Color("#e8b86a"))
	_count.autowrap_mode = TextServer.AUTOWRAP_OFF
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_check = _label(top, "", 15, Color("#8fe39a"))
	_check.autowrap_mode = TextServer.AUTOWRAP_OFF
	_text = _label(box, "", 19, Color("#fff4e0"))
	_text.custom_minimum_size.x = 398
	_warn = _label(box, "", 16, Color("#ffb46a"))
	_warn.custom_minimum_size.x = 398
	_warn.visible = false
	_label(box, "Esc → 튜토리얼 그만하기", 13, Color(1, 1, 1, 0.45)).autowrap_mode = TextServer.AUTOWRAP_OFF
	_panel.visible = false


func _answer(yes: bool) -> void:
	Sfx.play_ui(self, Sfx.knock(900.0, 0.02, 0.25, 0.3), -10.0)
	_dialog.queue_free()
	remove_from_group("modal")
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not yes:
		queue_free()
		return
	_active = true
	add_to_group("tutorial")
	_goto(0)


## 다른 스크립트가 부른다: 플레이어가 어떤 행동을 했음
func on_event(name: String) -> void:
	_seen[name] = true


## 설정 창의 "튜토리얼 그만하기"
func stop() -> void:
	_finish()


func _finish() -> void:
	if done_id != "":
		var shop := get_tree().get_first_node_in_group("shop")
		if shop != null and not (shop.get("tut_done") as Array).has(done_id):
			(shop.get("tut_done") as Array).append(done_id)
	queue_free()


func _goto(i: int) -> void:
	_index = i
	if i >= _steps.size():
		_finish()
		return
	# 예약 문의 답하기 단계: 문의가 아직 없으면 하나 보내 준다
	if bool((_steps[i] as Dictionary).get("spawn_offer", false)):
		var shop := get_tree().get_first_node_in_group("shop")
		if shop != null and shop.has_method("tutorial_offer"):
			shop.call("tutorial_offer")
	var step: Dictionary = _steps[i]
	_count.text = "%s %d / %d" % ["튜토리얼" if ask else "예약·모니터 안내", i + 1, _steps.size()]
	_check.text = ""
	_text.text = str(step.get("text", ""))
	var warn := str(step.get("warn", ""))
	_warn.text = "주의! " + warn if warn != "" else ""
	_warn.visible = warn != ""
	_panel.visible = true
	_panel.reset_size.call_deferred()
	var done := str(step.get("done", ""))
	if done.begins_with("wait:"):
		_wait = float(done.substr(5))


func _process(delta: float) -> void:
	if not ask and _panel != null:
		# 모니터 탭을 가리지 않게 왼쪽 아래 구석에
		_panel.position = Vector2(12, get_viewport().get_visible_rect().size.y - _panel.size.y - 12)
	var paused := get_tree().paused and get_tree().get_first_node_in_group("monitor_panel") == null
	if not _active or paused or _index < 0 or _index >= _steps.size():
		return
	_track_move()
	if _check.text != "":
		_wait -= delta
		if _wait <= 0.0:
			_goto(_index + 1)
		return
	var done := str((_steps[_index] as Dictionary).get("done", ""))
	var ok := false
	if done.begins_with("event:"):
		ok = _seen.has(done.substr(6))
		# 반죽기는 이미 돌고 있으면(반죽이 되기 시작했으면) 통과
		if done == "event:mixer_on" and _best_bowl() != null and _best_bowl().knead > 0.05:
			ok = true
	elif done.begins_with("check:"):
		ok = _check_state(done.substr(6))
	elif done.begins_with("wait:"):
		_wait -= delta
		ok = _wait <= 0.0
		if ok:
			_finish()
			return
	if ok:
		_check.text = "✓ 잘했어요"
		_wait = 1.2
		Sfx.play_ui(self, Sfx.tone(1568.0, 0.12, 0.2), -10.0)


func _track_move() -> void:
	var player := get_tree().current_scene.get_node_or_null("Player") as Node3D
	if player == null:
		return
	var p := player.global_position
	if _last_pos != Vector3.INF:
		_moved += Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
	_last_pos = p


func _check_state(name: String) -> bool:
	var tree := get_tree()
	match name:
		"moved":
			return _moved > 2.0
		"jug_water":
			var need := float(GameData.recipe_targets().get("water", 1.0))
			for n in tree.get_nodes_in_group("items"):
				var it := n as ItemScript
				if it != null and it.capacity_g > 0.0 and it.amount_g >= minf(need, it.capacity_g) and it.holder == null:
					return true
			# 이미 볼에 물을 부었으면 통과
			for n in tree.get_nodes_in_group("items"):
				var bowl := n as BowlScript
				if bowl != null and (bowl.has_dough() or float(bowl.contents.get("water", 0.0)) >= need * 0.9):
					return true
			return false
		"measured":
			# 반죽기를 돌렸으면(계량을 마쳤다고 보고) 통과
			if _seen.has("mixer_on"):
				return true
			var short := _measure_short()
			var base := str((_steps[_index] as Dictionary).get("text", ""))
			_text.text = base if short == "" else base + "\n\n아직 부족: " + short
			return short == ""
		"kneaded":
			var kb := _best_bowl()
			var kv := kb.knead if kb != null else 0.0
			_set_extra("반죽 정도 %d%%" % roundi(clampf(kv, 0.0, 1.0) * 100.0))
			return kv >= 1.0 or (_any_dough() and kb == null)
		"proofed":
			var pb := _best_bowl()
			var pv := pb.proof if pb != null else 0.0
			return pv >= 0.85 or (_any_dough() and pb == null)
		"dumped":
			return _any_dough()
		"flattened":
			for n in tree.get_nodes_in_group("items"):
				var d := n as DoughScript
				if d != null and (d.flatten >= 1.0 or d.rolled):
					return true
			return false
		"on_pan":
			for n in tree.get_nodes_in_group("items"):
				var d := n as DoughScript
				if d != null and d.rolled and PanScript.pan_of(d) != null:
					return true
			return false
		"displayed":
			var shop := tree.get_first_node_in_group("shop")
			var display: Node = shop.call("display") if shop != null else null
			return display != null and int(display.call("available_count")) > 0
		"closing":
			var sh := tree.get_first_node_in_group("shop")
			return sh != null and ["cleanup", "settle"].has(str(sh.get("phase")))
		"clean_pan", "clean_bench", "clean_table", "clean_floor", "clean_all":
			var want := name.substr(6)
			var left := 0
			for n in tree.get_nodes_in_group("dirt"):
				if not is_instance_valid(n) or n.is_queued_for_deletion() or not bool(n.call("is_dirty")):
					continue
				if want == "all" or str(n.get("kind")) == want:
					left += 1
			if left > 0:
				_set_extra("남은 곳 %d군데" % left)
			return left == 0
	return false


func _any_dough() -> bool:
	for n in get_tree().get_nodes_in_group("items"):
		if n is DoughScript:
			return true
	return false


## 저울 위(또는 가장 많이 담긴) 볼에서 레시피보다 부족한 재료 ("버터 0/30 g, 이스트 5/8 g"). 다 됐으면 ""
func _measure_short() -> String:
	var targets := GameData.recipe_targets()
	var names := GameData.section("ingredients")
	var best: BowlScript = null
	var best_sum := -1.0
	for n in get_tree().get_nodes_in_group("items"):
		var bowl := n as BowlScript
		if bowl == null:
			continue
		if bowl.has_dough():
			return ""
		var sum := 0.0
		for id in bowl.contents:
			sum += float(bowl.contents[id])
		if sum > best_sum:
			best_sum = sum
			best = bowl
	if best == null:
		return "볼이 없어요"
	var parts := PackedStringArray()
	for id in targets:
		var have := float(best.contents.get(id, 0.0))
		var need := float(targets[id])
		# 허용 오차보다 조금 넉넉하게 (85% 이상이면 됨)
		if have < need * 0.85:
			parts.append("%s %d/%d g" % [str((names.get(id, {}) as Dictionary).get("name", id)), roundi(have), roundi(need)])
	return ", ".join(parts)


## 반죽이 든 볼 중 가장 많이 된 것 (없으면 null)
func _best_bowl() -> BowlScript:
	var best: BowlScript = null
	for n in get_tree().get_nodes_in_group("items"):
		var bowl := n as BowlScript
		if bowl != null and bowl.has_dough() and (best == null or bowl.knead > best.knead):
			best = bowl
	return best


## 단계 안내 아래에 진행 상황 한 줄
func _set_extra(line: String) -> void:
	var base := str((_steps[_index] as Dictionary).get("text", ""))
	_text.text = base + "\n\n" + line
