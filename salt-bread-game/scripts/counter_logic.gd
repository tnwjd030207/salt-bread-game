extends "res://scripts/fixture_logic.gd"
## 계산대. 왼쪽부터 종이봉투 더미 · 접시 더미 · 계산기.
##   - 계산기: 맨 앞 손님이 기다리고 있으면 클릭해서 계산 (화면에 금액)
##   - 봉투 더미: 계산을 마친 포장 손님의 빵을 종이로 싸서 봉투에 담아 손에 든다 → 손님을 클릭해 건넴
##   - 접시 더미: 매장 손님의 빵을 접시에 담아 든다
##   - 계산기(계산대 컴퓨터): 계산할 손님이 없을 때 누르면 재료·봉투 발주 화면 (언제든)
## 다른 데를 눌러도 할 일이 하나뿐이면 그걸 한다.

const Props := preload("res://scripts/props.gd")
const Service := preload("res://scripts/service.gd")
const Sfx := preload("res://scripts/sfx.gd")
const PanelScript := preload("res://scripts/monitor_panel.gd")

var _screen: Label3D


func _ready() -> void:
	_screen = get_parent().find_child("Screen", true, false) as Label3D


func _zone(hit_pos: Vector3) -> String:
	var x := body().to_local(hit_pos).x
	if x < -0.23:
		return "bag"
	if x < 0.08:
		return "plate"
	return "register"


## 이 자리를 눌렀을 때 할 일 (bag / plate / register / "")
func _task(held: Object, hit_pos: Vector3) -> String:
	if held != null:
		return ""
	var shop := _shop()
	if shop == null:
		return ""
	var zone := _zone(hit_pos)
	var can := {
		"bag": not shop.call("waiting_for", "bag").is_empty() and int(shop.get("bags")) > 0,
		"plate": not shop.call("waiting_for", "plate").is_empty(),
		"register": _front() != null,
	}
	if bool(can[zone]):
		return zone
	# 계산기 쪽을 눌렀는데 계산할 손님이 없으면 발주 컴퓨터
	if zone == "register":
		return "pos"
	for k in ["register", "bag", "plate"]:
		if bool(can[k]):
			return k
	return ""


func get_action(held: Object, hit_pos: Vector3) -> String:
	if held == null and _shop() != null and _zone(hit_pos) == "bag" and int(_shop().get("bags")) <= 0:
		return "종이봉투가 다 떨어졌어요 (계산기를 눌러 컴퓨터로 주문)"
	match _task(held, hit_pos):
		"pos":
			return "클릭: 계산대 컴퓨터 (재료·봉투 발주)"
		"register":
			var c := _front()
			return "클릭: 계산하기 (%s · %s원)" % [str(c.call("receipt_text")), Props.money_text(int(c.call("total_price")))]
		"bag":
			var cb: Node = _shop().call("waiting_for", "bag")[0]
			return "클릭: 빵 %d개 종이로 포장하기 · 봉투 %d장 남음" % [(cb.get("breads") as Array).size(), int(_shop().get("bags"))]
		"plate":
			var cp: Node = _shop().call("waiting_for", "plate")[0]
			return "클릭: 빵 %d개 접시에 담기" % (cp.get("breads") as Array).size()
	# 할 일이 없을 때도 봉투 더미에 커서를 올리면 남은 장수
	if held == null and _shop() != null and _zone(hit_pos) == "bag":
		return "종이봉투 %d장 남음" % int(_shop().get("bags"))
	return ""


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	var shop := _shop()
	match _task(held, hit_pos):
		"pos":
			if preload("res://scripts/net.gd").acting_remote(get_tree()):
				shop.call("_toast", "가격·주문 화면은 방장 화면에서 해요")
				return {}
			var p := PanelScript.new()
			p.mode = "pos"
			get_tree().current_scene.add_child(p)
		"register":
			shop.call("checkout")
		"bag", "plate":
			var kind := _task(held, hit_pos)
			var c: Node = shop.call("waiting_for", kind)[0]
			if kind == "bag" and not bool(shop.call("use_bag")):
				return {}
			var x := -0.38 if kind == "bag" else -0.08
			var at := body().to_global(Vector3(x, size.y * 0.5 + 0.15, -0.05))
			var item := Service.spawn(get_tree(), kind, at, c)
			Sfx.play_at(self, Sfx.paper(), -6.0, 1.0 if kind == "bag" else 1.3)
			if kind == "plate":
				Sfx.play_at(self, Sfx.knock(2600.0, 0.05, 0.25, 0.3), -14.0)
			return {"give": item}
	return {}


func _process(_delta: float) -> void:
	# 봉투 더미 높이 = 남은 장수 (최대 4겹으로 보임)
	var s := _shop()
	if s != null:
		var left := int(s.get("bags"))
		for i in 4:
			var layer := get_parent().find_child("BagStack%d" % i, true, false) as Node3D
			if layer != null:
				layer.visible = left > i * 3
	if _screen == null:
		return
	var c := _front()
	if c == null:
		_screen.text = "0"
		_screen.font_size = 52
		return
	# 종류별 개수 × 단가, 합계 (여러 종류를 섞어 사면 줄마다)
	var rows: Array = c.call("receipt_lines")
	if not (c.get("reservation") as Dictionary).is_empty() or rows.size() <= 0:
		_screen.text = Props.money_text(int(c.call("total_price")))
		_screen.font_size = 52
		return
	var lines := PackedStringArray()
	lines.append("[ %s ]" % str(c.call("order_kind_text")))  # 맨 위에 포장 / 매장
	for row in rows:
		lines.append("%s %d × %s" % [str(row[0]), int(row[1]), Props.money_text(int(row[2]))])
	lines.append("합계 %s원" % Props.money_text(int(c.call("total_price"))))
	_screen.text = "\n".join(lines)
	_screen.font_size = clampi(int(150.0 / float(lines.size() + 1)), 22, 40)


func _front() -> Node:
	var shop := _shop()
	if shop == null:
		return null
	var c: Variant = shop.call("front_customer_ready")
	return c as Node


func _shop() -> Node:
	return get_tree().get_first_node_in_group("shop")
