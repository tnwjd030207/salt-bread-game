extends SceneTree
## 손님 비교 화면: 윗줄은 여러 손님(계절별), 아랫줄은 한 손님의 표정 9가지.
## 실행: Godot --path . --resolution 1600x900 -s tools/showcase_customers.gd [-- --out=경로.png --season=winter]
## 창으로 보고, out 을 주면 사진을 저장하고 끝낸다.
var f := 0
var main: Node
var out := ""
var day := 1
var mode := "faces"  ## faces: 한 손님 표정 9가지 / crowd: 여러 손님
const EXPR := ["neutral", "expect", "wow", "satisfied", "meh", "disappointed", "angry", "surprised", "bored"]
const EXPR_KO := ["기본", "기대", "감탄", "만족", "애매함", "실망", "화남", "놀람", "지루함"]


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--mode="):
			mode = a.substr(7)
		elif a.begins_with("--season="):
			day = {"spring": 1, "summer": 8, "autumn": 15, "winter": 22}.get(a.substr(9), 1)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main


func _process(_d: float) -> bool:
	f += 1
	if f == 5:
		var b := Node.new(); b.add_to_group("modal"); main.add_child(b); paused = false
		for n in main.get_children():
			if n.name in ["Tutorial", "Player"]:
				n.queue_free()
		var shop = get_first_node_in_group("shop")
		shop.set("day", day)
		shop.set("is_open", false)
		var C = load("res://scripts/customer.gd")
		var base := Vector3(0.0, 0, 4.9)
		var cam := Camera3D.new()
		main.add_child(cam)
		cam.current = true
		if mode == "crowd":
			# 여러 손님 두 줄 (뒷줄은 반 칸 어긋나게)
			for i in 16:
				var c = C.new()
				c.shop = shop
				c.seed_value = 1000 + i * 7919
				main.add_child(c)
				c.set_physics_process(false)
				var row := i / 8
				c.global_position = base + Vector3(-2.45 + (i % 8) * 0.7 + row * 0.35, 0, -0.9 * row)
				c.forced_expr = "neutral"
			cam.global_position = base + Vector3(0, 1.5, 2.3)
			cam.look_at(base + Vector3(0, 1.0, -0.4))
			cam.fov = 75
		else:
			# 같은 손님(같은 얼굴) 9명, 표정만 다르게
			for i in EXPR.size():
				var c = C.new()
				c.shop = shop
				c.seed_value = 777
				c.unique_look = false
				c.look_override = {"glasses": "", "hair": 0, "blush": true}
				main.add_child(c)
				c.set_physics_process(false)
				# 두 줄: 윗줄 5명, 아랫줄 4명 (아랫줄은 앞으로·낮게 놓아 얼굴이 안 가림)
				var row := 0 if i < 5 else 1
				var col := i if i < 5 else i - 5
				c.global_position = base + Vector3(-0.72 + col * 0.36 + row * 0.18, -0.5 * row, 0.35 * row)
				c.forced_expr = EXPR[i]
				var l := Label3D.new()
				l.text = EXPR_KO[i]
				l.font_size = 36
				l.pixel_size = 0.0012
				l.outline_size = 10
				l.modulate = Color("#fff4e0")
				l.position = Vector3(0, 1.36, 0.2)
				l.no_depth_test = true
				c.add_child(l)
			cam.global_position = base + Vector3(0, 1.42, 1.9)
			cam.look_at(base + Vector3(0, 1.4, 0.0))
			cam.fov = 40
	if f > 6:
		# 물리를 꺼 둔 손님도 표정·눈 깜빡임은 움직이게
		for n in main.get_children():
			if n.get("forced_expr") != null and n.get("forced_expr") != "":
				n.call("_animate", 1.0 / 60.0, false)
				n.call("_animate_detail", 1.0 / 60.0)
	if f == 40 and out != "":
		root.get_viewport().get_texture().get_image().save_png(out)
		quit()
	return false
