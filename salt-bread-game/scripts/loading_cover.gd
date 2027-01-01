extends RefCounted
## 가게 장면으로 넘어가기 전에 "가게 문 여는 중…" 화면을 먼저 한 번 그린다.
## 가게를 만드는 동안(웹은 몇 초) 화면이 멈춘 채 그대로 있으면 게임이 멈춘 것처럼 보여서.
## path 가 비어 있으면 지금 장면을 다시 연다 (다음 날).

static func go(tree: SceneTree, path: String = "", text: String = "가게 문 여는 중…") -> void:
	# 그리는 두 프레임 동안 지금 가게는 멈춰 둠 (다음 날로 넘긴 상태에서 옛 가게가 움직이지 않게)
	tree.paused = true
	var layer := CanvasLayer.new()
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color("#fbf3e3")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(bg)
	var l := Label.new()
	l.text = text
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", Color("#4a2e16"))
	bg.add_child(l)
	var parent: Node = tree.current_scene if tree.current_scene != null else tree.root
	parent.add_child(layer)
	# 두 프레임 그려서 화면에 확실히 보이게 한 뒤 넘어감
	await tree.process_frame
	await tree.process_frame
	tree.paused = false
	if path == "":
		tree.reload_current_scene()
	else:
		tree.change_scene_to_file(path)
