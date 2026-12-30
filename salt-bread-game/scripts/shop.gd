extends Node
## 가게 상태 (한 곳에 모음):
##   - 하루 흐름: 새벽 제작 → 판매 → 마감 → 정산·발주 (data "day")
##   - 돈, 판매가, 평판, 재료 재고(유통기한), 월세·독촉·압류
##   - 손님 오기, 계산 줄, 손님 반응
##   - 저장/불러오기 (user://save.json). 하루를 마치고 "다음 날"을 누를 때 저장된다.
## main.gd 가 만들고 그룹 "shop" 으로 찾는다.

const CustomerScript := preload("res://scripts/customer.gd")
const DoughScript := preload("res://scripts/dough_item.gd")
const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")
const SettlementScript := preload("res://scripts/settlement.gd")

const PRODUCT := "plain_salt_bread"
const SAVE_PATH := "user://save.json"
const PHASES := ["prep", "sales", "cleanup"]
const PHASE_NAMES := {"prep": "새벽 제작", "sales": "판매", "cleanup": "마감", "settle": "정산"}
## 단계별 게임 속 시각 (분): 새벽 05:00 → 07:50 에서 멈춰 기다림 → 가게를 열면 08:00 판매 → 20:00 → 21:00
const PHASE_CLOCK := {"prep": [300, 470], "sales": [480, 1200], "cleanup": [1200, 1260]}

# ---- 저장되는 것
var day := 1
var money := 0
var price := 0
var reputation := 50.0
var days_to_rent := 7
var debt := 0
var notice_deadline := 0  ## 이 날까지 밀린 돈을 내야 함 (0 = 독촉 없음)
var revisit_day := 0  ## 이 날 압류하러 옴 (0 = 없음)
var taken: Array = []  ## 압류로 가져간 기구 id
var stock: Dictionary = {}  ## 재료 id -> [{"g": 그램, "exp": 마지막으로 쓸 수 있는 날}]
var bankrupt := false
## 아침에 보여 줄 소식 (월세 냄, 독촉장, 압류, 버린 재료…)
var morning_news: Array = []
## 산 기구·도구 id (data equipment), 고용한 알바 일 (data staff.jobs), 광고 [{kind, until_day}]
var owned: Array = []
var hired: Array = []
## 오늘 정산 화면에서 새로 고용한 알바 (아직 일을 안 했으니 이번엔 일당을 안 냄)
var new_hires: Array = []
var ads: Array = []
## 냉동실에 넣어 둔 성형 반죽 데이터 (dough_item.freeze_data)
var freezer: Array = []
## 온라인 리뷰 기록 (모니터에서 봄) [{day, stars, text}], 최근 것만
var review_log: Array = []
## 남은 종이봉투 장수 (data service.bags)
var bags := 0

# ---- 오늘만
var phase := "prep"
var phase_time := 0.0
var is_open := false
var sold_today := 0
var revenue_today := 0
var customers: Array[Node] = []
## 계산 줄 (0 = 맨 앞)
var queue: Array[Node] = []
## 오늘 손님 반응 {"key", "line", "score"}
var reviews: Array[Dictionary] = []
## 홀 테이블 id -> 앉아 있는(앉으러 가는) 손님
var seats: Dictionary = {}

var _spawn_timer := 2.0
var _rng := RandomNumberGenerator.new()
var _warned_empty: Dictionary = {}
var _settlement: CanvasLayer
var _hud_timer := 0.0
var _prep_hint_shown := false
## 오늘 예약 주문 [{id, count, pickup_min, status, age, breads, spawned}]
## status: new(답 기다림) accepted(수락) ready(준비 완료) done(완료) declined(거절) expired(답 안 함) failed(준비 못 함)
var reservations: Array = []
var _res_timer := 40.0
var _res_seq := 0
var drinks_today := 0
## 계산을 마치고 봉투·접시·커피를 기다리는 손님 (계산대 옆에 차례로 섬)
var pickup_line: Array[Node] = []


func _ready() -> void:
	add_to_group("shop")
	_rng.randomize()
	_load_or_new()
	_update_hud.call_deferred()
	_apply_open_look.call_deferred(false, false)
	_show_morning_news.call_deferred()


func cfg() -> Dictionary:
	return GameData.section("customers")


func econ() -> Dictionary:
	return GameData.section("economy")


func set_open(open: bool) -> void:
	if open and phase == "cleanup":
		_toast("영업 시간이 끝났어요. 손님이 다 나가면 출입문을 클릭해 하루를 마감해요")
		return
	is_open = open
	if open:
		get_tree().call_group("tutorial", "on_event", "open")
	if open:
		_spawn_timer = 2.0
	_apply_open_look(open, true)
	if open and phase == "prep":
		_start_sales()
	else:
		_toast("가게를 열었어요. 곧 손님이 와요" if open else "가게를 닫았어요. 안에 있는 손님만 받고, 다 나가면 출입문을 클릭해 마감할 수 있어요", 5.0)
	_update_hud()


func _process(delta: float) -> void:
	for i in range(customers.size() - 1, -1, -1):
		if not is_instance_valid(customers[i]):
			customers.remove_at(i)
	for i in range(queue.size() - 1, -1, -1):
		if not is_instance_valid(queue[i]):
			queue.remove_at(i)
	for i in range(pickup_line.size() - 1, -1, -1):
		if not is_instance_valid(pickup_line[i]):
			pickup_line.remove_at(i)
	if bankrupt or phase == "settle":
		return
	_advance_clock(delta)
	_update_reservations(delta)
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.5
		_update_hud()
	if not is_open or phase != "sales":
		return
	# 광고를 하면 손님이 더 자주, 더 많이 온다
	var boost := ad_boost()
	if customers.size() >= int(cfg().get("max_in_shop", 4)) + int(round(boost * 2.0)):
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		var range_sec: Array = cfg().get("spawn_interval_sec", [15, 30])
		# 평판이 높을수록 손님이 자주 온다
		var scale := lerpf(1.6, 0.65, clampf(reputation / 100.0, 0.0, 1.0))
		scale /= 1.0 + boost
		_spawn_timer = _rng.randf_range(float(range_sec[0]), float(range_sec[1])) * scale
		_spawn()


func _spawn(reservation: Dictionary = {}) -> void:
	var c := CustomerScript.new()
	c.shop = self
	c.seed_value = _rng.randi()
	c.reservation = reservation
	ring_bell()
	get_parent().add_child(c)
	customers.append(c)


# ---------------------------------------------------------------- 하루 흐름

func phase_seconds(p: String) -> float:
	var d := GameData.section("day")
	match p:
		"prep": return float(d.get("bake_minutes", 4)) * 60.0
		"sales": return float(d.get("sales_minutes", 6)) * 60.0
		"cleanup": return float(d.get("cleanup_minutes", 2)) * 60.0
	return 60.0


## 게임 속 시각 (자정부터 분)
func clock_minutes() -> float:
	var range_min: Array = PHASE_CLOCK.get(phase, [1260, 1260])
	var t := clampf(phase_time / phase_seconds(phase), 0.0, 1.0) if PHASE_CLOCK.has(phase) else 1.0
	return lerpf(float(range_min[0]), float(range_min[1]), t)


func clock_text() -> String:
	var m := int(clock_minutes())
	return "%02d:%02d" % [m / 60, m % 60]


func _advance_clock(delta: float) -> void:
	phase_time += delta
	if phase_time < phase_seconds(phase):
		return
	match phase:
		"prep":
			# 새벽은 07:50 에서 멈춰 기다린다. 빵을 진열하고 팻말을 "영업 중"으로 돌리면 08:00 판매 시작.
			phase_time = phase_seconds("prep")
			if not _prep_hint_shown:
				_prep_hint_shown = true
				_toast("07:50 · 준비가 끝나면 빵을 진열하고 영업 팻말을 '영업 중'으로 돌리세요", 6.0)
			return
		"sales":
			phase = "cleanup"
			phase_time = 0.0
			if is_open:
				set_open(false)
			_toast("20:00 · 영업 끝. 새 손님은 안 와요. 안에 있는 손님이 다 나가면 출입문을 클릭해 하루를 마감해요", 7.0)
		"cleanup":
			# 시계는 21:00 에서 멈춘다. 하루 마감은 출입문을 닫아서 (door_logic.gd)
			phase_time = phase_seconds("cleanup")
			return
	_update_hud()


## 새벽 제작을 끝내고 08:00 판매를 시작한다 (가게를 열 때)
func _start_sales() -> void:
	phase = "sales"
	phase_time = 0.0
	_toast("08:00 · 영업 시작! 곧 손님이 와요", 5.0)


## 하루를 마치고 정산 화면을 연다 (영업이 끝나거나 가게를 닫은 뒤, 손님이 다 나가고 출입문을 클릭하면)
func end_day() -> void:
	if phase == "settle":
		return
	phase = "settle"
	if is_open:
		is_open = false
		_apply_open_look(false, false)
	for c in customers:
		if is_instance_valid(c):
			c.queue_free()
	customers.clear()
	seats.clear()
	queue.clear()
	pickup_line.clear()
	# 남은 빵은 버린다
	var wasted := 0
	for node in get_tree().get_nodes_in_group("items"):
		if node.has_method("is_bread") and bool(node.call("is_bread")):
			wasted += 1
			node.queue_free()
	_settlement = SettlementScript.new()
	_settlement.shop = self
	_settlement.wasted = wasted
	get_parent().add_child(_settlement)
	get_tree().paused = true


## 정산 화면에서 "다음 날 시작": 하루를 넘기고 월세·유통기한을 처리한 뒤 저장, 장면을 새로 시작
func start_next_day(to_title: bool = false) -> void:
	day += 1
	morning_news.clear()
	_unlock_news()
	if bags < 5:
		morning_news.append("종이봉투가 %d장 남았어요. 계산대 컴퓨터에서 주문해 두세요" % bags)
	_pay_wages()
	reservations.clear()
	_expire_stock()
	_rent_tick()
	save_game()
	get_tree().paused = false
	if to_title:
		get_tree().change_scene_to_file("res://scenes/title.tscn")
	else:
		get_tree().reload_current_scene()


# ---------------------------------------------------------------- 평판·가격

func add_reputation(score: float) -> void:
	reputation = clampf(reputation * 0.9 + score * 0.1, 0.0, 100.0)


func unit_price() -> int:
	return price


# ---------------------------------------------------------------- 재료 재고

func supplies() -> Dictionary:
	return econ().get("supplies", {})


## 재고가 관리되는 재료면 쓴 만큼 빼고, 실제로 뺀 양을 돌려준다 (물처럼 관리 안 하면 그대로)
func consume(id: String, grams: float) -> float:
	if not supplies().has(id):
		return grams
	var batches: Array = stock.get(id, [])
	var left := grams
	while left > 0.0 and not batches.is_empty():
		var b: Dictionary = batches[0]
		var take := minf(float(b["g"]), left)
		b["g"] = float(b["g"]) - take
		left -= take
		if float(b["g"]) <= 0.0001:
			batches.remove_at(0)
	stock[id] = batches
	var used := grams - left
	if used <= 0.0 and not _warned_empty.has(id):
		_warned_empty[id] = true
		var ing_name := str((GameData.section("ingredients").get(id, {}) as Dictionary).get("name", id))
		_toast("%s이(가) 다 떨어졌어요. 계산대 컴퓨터에서 주문하세요" % ing_name, 4.0)
	return used


func stock_g(id: String) -> float:
	var sum := 0.0
	for b in stock.get(id, []):
		sum += float(b["g"])
	return sum


## 오늘 지나면 못 쓰는 양 (정산 화면에 "곧 버림"으로 표시)
func expiring_g(id: String) -> float:
	var sum := 0.0
	for b in stock.get(id, []):
		if int(b["exp"]) <= day:
			sum += float(b["g"])
	return sum


func buy(id: String, packs: int) -> bool:
	var s: Dictionary = supplies().get(id, {})
	var cost := int(s.get("price", 0)) * packs
	if packs <= 0 or cost > money:
		return false
	money -= cost
	var batches: Array = stock.get(id, [])
	batches.append({"g": float(s.get("pack_g", 0)) * packs, "exp": day + 1 + int(s.get("shelf_days", 7))})
	stock[id] = batches
	return true


func _expire_stock() -> void:
	for id in stock.keys():
		var batches: Array = stock[id]
		var thrown := 0.0
		for i in range(batches.size() - 1, -1, -1):
			if int(batches[i]["exp"]) < day:
				thrown += float(batches[i]["g"])
				batches.remove_at(i)
		if thrown > 0.0:
			var ing_name := str((GameData.section("ingredients").get(id, {}) as Dictionary).get("name", id))
			morning_news.append("유통기한이 지나 %s %sg 을 버렸어요" % [ing_name, Props.num(thrown)])


# ---------------------------------------------------------------- 월세·독촉·압류

func rent_amount() -> int:
	return int(econ().get("rent_per_month", 0))


func pay_debt() -> int:
	var paid := mini(money, debt)
	money -= paid
	debt -= paid
	if debt <= 0:
		debt = 0
		notice_deadline = 0
		revisit_day = 0
	return paid


func _rent_tick() -> void:
	days_to_rent -= 1
	if days_to_rent <= 0:
		days_to_rent = int(econ().get("rent_cycle_days", 7))
		var rent := rent_amount()
		if money >= rent and debt == 0:
			money -= rent
			morning_news.append("월세·관리비 %s원을 냈어요" % Props.money_text(rent))
		else:
			debt += rent
			if notice_deadline == 0:
				notice_deadline = day + int(econ().get("notice_grace_days", 3))
			morning_news.append("우편물: 독촉장이 왔어요. %d일차까지 %s원을 내야 해요" % [notice_deadline, Props.money_text(debt)])
	if debt > 0 and notice_deadline > 0 and day > notice_deadline and (revisit_day == 0 or day >= revisit_day):
		_seize()


## 밀린 돈 대신 기구·가구를 하나 가져간다. 가져갈 게 없으면 폐업.
func _seize() -> void:
	for entry in econ().get("seizable", []):
		var id := str(entry.get("id", ""))
		if taken.has(id):
			continue
		taken.append(id)
		var value := int(entry.get("value", 0))
		debt = maxi(debt - value, 0)
		morning_news.append("집주인이 찾아와 %s(%s원)을(를) 가져갔어요" % [str(entry.get("name", id)), Props.money_text(value)])
		if debt > 0:
			revisit_day = day + int(econ().get("revisit_days", 3))
			morning_news.append("아직 %s원이 밀렸어요. %d일차에 다시 와요" % [Props.money_text(debt), revisit_day])
		else:
			notice_deadline = 0
			revisit_day = 0
		return
	bankrupt = true


# ---------------------------------------------------------------- 저장

func save_game() -> void:
	var data := {
		"version": 1, "day": day, "money": money, "price": price, "reputation": reputation,
		"days_to_rent": days_to_rent, "debt": debt, "notice_deadline": notice_deadline,
		"revisit_day": revisit_day, "taken": taken, "stock": stock, "bankrupt": bankrupt,
		"morning_news": morning_news, "recipe_pieces": GameData.recipe_pieces,
		"owned": owned, "hired": hired, "ads": ads, "freezer": freezer, "review_log": review_log, "bags": bags,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))


static func read_save() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return parsed if parsed is Dictionary else {}


static func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func _load_or_new() -> void:
	var s := read_save()
	var e := econ()
	GameData.recipe_pieces = int(s.get("recipe_pieces", 0))
	if s.is_empty():
		money = int(e.get("starting_money", 0))
		price = int((e.get("default_prices", {}) as Dictionary).get(PRODUCT, 3000))
		days_to_rent = int(e.get("rent_cycle_days", 7))
		for id in supplies():
			var sp: Dictionary = supplies()[id]
			stock[id] = [{"g": float(sp.get("start_g", 0)), "exp": 1 + int(sp.get("shelf_days", 7))}]
		bags = int(_bag_spec().get("start", 0))
		morning_news = ["1일차 새벽 5시. 빵을 만들어 진열하고, 준비되면 영업 팻말을 '영업 중'으로 돌리세요 (그때부터 영업 시간이 흘러요)"]
		return
	day = int(s.get("day", 1))
	money = int(s.get("money", 0))
	price = int(s.get("price", 3000))
	reputation = float(s.get("reputation", 50.0))
	days_to_rent = int(s.get("days_to_rent", 7))
	debt = int(s.get("debt", 0))
	notice_deadline = int(s.get("notice_deadline", 0))
	revisit_day = int(s.get("revisit_day", 0))
	taken = s.get("taken", [])
	stock = s.get("stock", {})
	bankrupt = bool(s.get("bankrupt", false))
	morning_news = s.get("morning_news", [])
	owned = s.get("owned", [])
	hired = s.get("hired", [])
	ads = s.get("ads", [])
	freezer = s.get("freezer", [])
	review_log = s.get("review_log", [])
	bags = int(s.get("bags", _bag_spec().get("start", 0)))
	morning_news.push_front("%d일차 새벽 5시 (저장된 곳에서 이어서)" % day)


func _show_morning_news() -> void:
	if bankrupt:
		_settlement = SettlementScript.new()
		_settlement.shop = self
		_settlement.game_over = true
		get_parent().add_child(_settlement)
		get_tree().paused = true
		return
	if not morning_news.is_empty():
		_toast("\n".join(morning_news), 7.0)


func display() -> Node:
	return get_parent().get_node_or_null("display_case/Logic")


func price_of(product: String) -> int:
	var prices: Dictionary = GameData.section("economy").get("default_prices", {})
	return int(prices.get(product, 0))


# ---------------------------------------------------------------- 홀 자리

## 홀 테이블(의자 하나씩) 중 빈 곳을 손님에게 잡아 준다. 없으면 {}.
## 돌려주는 것: pos(앉는 곳) · yaw(앉아서 보는 방향) · approach(의자 옆) · lane(통로) · id
func reserve_seat(c: Node) -> Dictionary:
	for id in seats.keys():
		if not is_instance_valid(seats[id]):
			seats.erase(id)
	for spec in GameData.list("fixtures"):
		var id := str(spec.get("id", ""))
		if str(spec.get("model", "")) != "hall_table" or seats.has(id):
			continue
		var table := get_parent().get_node_or_null(id) as Node3D
		if table == null:
			continue  # 압류로 없어진 테이블
		var t := table.global_transform
		var floor_y := 0.0
		# 의자는 테이블 모델의 +x 쪽 (props._hall_table), 의자에 앉으면 테이블(-x) 쪽을 본다
		var seat_pos := t * Vector3(0.5, 0, 0)
		var side := t * Vector3(0.5, 0, -0.5)
		var lane := t * Vector3(-0.6, 0, -0.5)
		var facing := t.basis * Vector3(-1, 0, 0)
		seats[id] = c
		return {
			"id": id,
			"pos": Vector3(seat_pos.x, floor_y, seat_pos.z),
			"approach": Vector3(side.x, floor_y, side.z),
			"lane": Vector3(lane.x, floor_y, lane.z),
			"yaw": atan2(facing.x, facing.z),
		}
	return {}


func release_seat(c: Node) -> void:
	for id in seats.keys():
		if seats[id] == c:
			seats.erase(id)


## 손님이 한 말을 화면 알림으로도 보여 준다
func notify(text: String, seconds: float = 3.5) -> void:
	_toast(text, seconds)


# ---------------------------------------------------------------- 계산 줄

func join_queue(c: Node) -> void:
	if not queue.has(c):
		queue.append(c)


func leave_queue(c: Node) -> void:
	queue.erase(c)


func queue_index(c: Node) -> int:
	return queue.find(c)


## 맨 앞에서 계산을 기다리는 손님 (없으면 null)
func front_customer_ready() -> Node:
	if queue.is_empty():
		return null
	var f := queue[0]
	return f if bool(f.call("is_ready_to_pay")) else null


func checkout() -> void:
	var f := front_customer_ready()
	if f == null:
		return
	var total := int(f.call("total_price"))
	money += total
	revenue_today += total
	sold_today += int(f.call("bread_count"))
	queue.erase(f)
	var review: Dictionary = react(f.get("breads"))
	review["score"] = clampf(float(review.get("score", 50.0)) + float(f.call("score_bonus")), 0.0, 100.0)
	if bool(f.call("wants_drink")):
		drinks_today += 1
	reviews.append(review)
	_log_review(review)
	add_reputation(float(review.get("score", 50.0)))
	# 매장에서 먹는 손님은 빈 자리가 있으면 앉으러 간다 (없으면 포장)
	var seat := {}
	if bool(f.call("wants_eat_in")):
		seat = reserve_seat(f)
	f.call("paid", review.get("lines", []), seat)
	Sfx.play_at(get_parent().get_node_or_null("counter"), Sfx.register(), -6.0)
	get_tree().call_group("tutorial", "on_event", "checkout")
	var need := "접시에 담아" if not seat.is_empty() else "봉투에 포장해"
	if bool(f.call("wants_drink")):
		need += " + 아메리카노"
	_toast("+%s원 · 계산대에서 %s 손님에게 건네세요" % [Props.money_text(total), need], 4.0)
	_update_hud()


## 빵을 못 사거나 오래 기다리다 간 손님
func add_complaint(key: String) -> String:
	var line := pick_line(key)
	reviews.append({"key": key, "line": line, "score": 0.0})
	add_reputation(0.0)
	_toast("손님: \"%s\"" % line, 4.0)
	return line


# ---------------------------------------------------------------- 손님 반응

## 산 빵들을 보고 가장 큰 문제 하나를 말한다. 문제가 없으면 칭찬.
## 손님이 산 빵들에 대한 반응. 문제가 여러 개면 심각한 순서로 한마디씩 (customers.review_lines 범위에서 랜덤 개수).
## {"key": 가장 심각한 것, "keys": [...], "lines": [...], "line": 첫 마디, "score": 만족도 0~100}
func react(breads: Array) -> Dictionary:
	var sev := {}  # 반응 키 -> 심각도 (빵 여러 개면 가장 심한 값)
	var score_sum := 0.0
	for b in breads:
		var info: Dictionary = b
		score_sum += bread_score(info)
		for issue in issues(info):
			var k := str(issue[1])
			sev[k] = maxi(int(sev.get(k, 0)), int(issue[0]))
	var score := score_sum / maxf(float(breads.size()), 1.0)
	# 기본값보다 비싸게 받으면 만족도가 떨어진다
	var ratio := float(price) / maxf(float(price_of(PRODUCT)), 1.0)
	if ratio > 1.0:
		score = maxf(score - (ratio - 1.0) * 60.0, 0.0)
	if ratio > 1.25:
		sev["pricey"] = maxi(int(sev.get("pricey", 0)), 1)
	var keys: Array = sev.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(sev[a]) > int(sev[b]))
	var rl: Array = cfg().get("review_lines", [1, 1])
	var max_n := _rng.randi_range(int(rl[0]), int(rl[rl.size() - 1]))
	if keys.size() > max_n:
		keys.resize(max_n)
	if keys.is_empty():
		keys = ["good"]
	var lines: Array = []
	for k in keys:
		lines.append(pick_line(str(k)))
	return {"key": str(keys[0]), "keys": keys, "lines": lines, "line": str(lines[0]), "score": score}


func pick_line(key: String) -> String:
	return pick_from(GameData.section("reactions").get(key, []))


## 최근에 한 말은 피해서 하나 고른다 (손님들이 같은 말만 되풀이하지 않게)
var _recent_lines: Array = []

func pick_from(lines: Array) -> String:
	if lines.is_empty():
		return "..."
	var fresh := lines.filter(func(l: Variant) -> bool: return not _recent_lines.has(l))
	if fresh.is_empty():
		fresh = lines.filter(func(l: Variant) -> bool: return _recent_lines.is_empty() or l != _recent_lines[_recent_lines.size() - 1])
	if fresh.is_empty():
		fresh = lines
	var line := str(fresh[_rng.randi_range(0, fresh.size() - 1)])
	_recent_lines.append(line)
	if _recent_lines.size() > 12:
		_recent_lines.remove_at(0)
	return line


## 빵 하나의 문제들 [[심각도, 반응 키], ...]
func issues(b: Dictionary) -> Array:
	var out: Array = []
	var sec := float(b.get("baked_sec", 0.0))
	if sec <= 0.0:
		return [[5, "raw"]]
	var res := str(DoughScript.bake_result(sec).get("result", ""))
	match res:
		"undercooked": out.append([4, "undercooked"])
		"burnt": out.append([4, "burnt"])
		"low": out.append([2, "pale" if sec < _best_bake_start() else "dark"])

	var recipe: Dictionary = GameData.section("recipes").get(PRODUCT, {})
	var tol := float(recipe.get("tolerance_percent", 5.0))
	var measure: Dictionary = b.get("measure_result", {})
	var details: Dictionary = measure.get("details", {})
	for id in details:
		var d: Dictionary = details[id]
		if float(d.get("error_percent", 0.0)) <= tol * 2.0:
			continue
		var over := float(d.get("actual", 0.0)) > float(d.get("target", 0.0))
		match str(id):
			"salt": out.append([3, "salty" if over else "bland"])
			"sugar":
				if over:
					out.append([2, "sweet"])
			"water": out.append([3, "wet" if over else "dry"])
			"flour": out.append([3, "dry" if over else "wet"])
			"butter":
				if not over:
					out.append([2, "weak_butter"])
			"yeast":
				if not over:
					out.append([2, "dense"])

	var q: Dictionary = b.get("quality", {})
	if float(q.get("knead", 100.0)) < 60.0:
		out.append([2, "rough"])
	if float(q.get("proof", 100.0)) < 60.0:
		out.append([2, "dense" if float(b.get("proof", 1.0)) < 0.85 else "overproofed"])
	if float(b.get("butter_g", 0.0)) <= 0.0:
		out.append([2, "no_butter"])
	if not bool(b.get("salted", false)):
		out.append([1, "no_salt_top"])
	var target := DoughScript.piece_target_g()
	var g := float(b.get("grams", target))
	if g < target * 0.8:
		out.append([1, "small"])
	elif g > target * 1.25:
		out.append([1, "big"])
	return out


## 빵 하나 점수 (0~100): 계량·반죽·발효·성형·굽기 평균, 소금 토핑 없으면 감점
func bread_score(b: Dictionary) -> float:
	if float(b.get("baked_sec", 0.0)) <= 0.0:
		return 0.0
	var q: Dictionary = b.get("quality", {})
	var keys := ["measure", "knead", "proof", "shape"]
	var sum := 0.0
	for k in keys:
		sum += float(q.get(k, 60.0))
	sum += float(DoughScript.bake_result(float(b.get("baked_sec", 0.0))).get("score", 0.0))
	var s := sum / float(keys.size() + 1)
	if not bool(b.get("salted", false)):
		s -= 10.0
	return clampf(s, 0.0, 100.0)


func _best_bake_start() -> float:
	var start := 0.0
	for e in GameData.list("bake_colors"):
		if str(e.get("result", "")) == "best":
			return start
		start = float(e.get("until_sec", 0.0))
	return 35.0


# ---------------------------------------------------------------- 화면

func _update_hud() -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		return
	var state := "영업 중" if is_open else "닫힘"
	var rent_line := "월세까지 %d일" % days_to_rent if debt == 0 else "밀린 돈 %s원" % Props.money_text(debt)
	hud.call("set_status", "%d일차 · %s %s\n%s원 · %s\n오늘 %d개 판매 · %s" % [day, PHASE_NAMES.get(phase, ""), clock_text(), Props.money_text(money), state, sold_today, rent_line])


func _toast(text: String, seconds: float = 3.0) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("toast", text, seconds)


# ---------------------------------------------------------------- 열림·닫힘 모습

## 열면: 출입문이 열리고, 창문 간판에 "영업 중"이 켜지고, 홀 조명이 밝아지고, 문 종이 울린다.
## 닫으면: 문이 닫히고, 네온이 꺼지고, 홀이 어두워진다.
func _apply_open_look(open: bool, animate: bool) -> void:
	get_tree().call_group("open_sign_logic", "_refresh")
	var t := 0.8 if animate else 0.0
	var tw: Tween = create_tween().set_parallel(true) if animate else null
	if tw != null:
		tw.tween_interval(0.01)  # 대상이 하나도 없어도 빈 트윈 오류가 나지 않게
	for door in get_tree().get_nodes_in_group("entrance_door"):
		var goal := deg_to_rad(-95.0) if open else 0.0
		if tw != null:
			tw.tween_property(door, "rotation:y", goal, t).set_trans(Tween.TRANS_SINE)
		else:
			(door as Node3D).rotation.y = goal
	var dim := float(cfg().get("closed_light_ratio", 0.3))
	for light in get_tree().get_nodes_in_group("hall_lights"):
		var e := float(light.get_meta("base_energy", 1.0)) * (1.0 if open else dim)
		if tw != null:
			tw.tween_property(light, "light_energy", e, t)
		else:
			(light as Light3D).light_energy = e
	for lamp in get_tree().get_nodes_in_group("hall_lamps"):
		var mat := (lamp as MeshInstance3D).material_override as StandardMaterial3D
		if mat == null:
			continue
		var base := float(mat.get_meta("base_energy", 3.0))
		mat.emission_energy_multiplier = base if open else base * dim
	for neon in get_tree().get_nodes_in_group("open_neon"):
		var l := neon as Label3D
		l.text = str(l.get_meta("open_text" if open else "closed_text", l.text))
		l.modulate = Color(3.2, 1.5, 0.55) if open else Color(0.62, 0.58, 0.52)
		l.outline_modulate = Color(1.0, 0.35, 0.1, 0.9) if open else Color(0, 0, 0, 0.6)
	for glow in get_tree().get_nodes_in_group("open_neon_light"):
		(glow as Light3D).light_energy = 1.2 if open else 0.0
	if animate:
		var door_node := get_tree().get_first_node_in_group("entrance_door") as Node3D
		if door_node == null:
			return
		if open:
			Sfx.play_at(door_node, Sfx.tone(1568.0, 0.25, 0.25), -6.0)
			get_tree().create_timer(0.18).timeout.connect(func() -> void:
				Sfx.play_at(door_node, Sfx.tone(1318.0, 0.35, 0.25), -6.0))
		else:
			Sfx.play_at(door_node, Sfx.noise_burst(0.12, 0.01, 0.3), -4.0)


## 손님이 들어올 때 문 종소리
func ring_bell() -> void:
	var door_node := get_tree().get_first_node_in_group("entrance_door") as Node3D
	if door_node != null:
		Sfx.play_at(door_node, Sfx.door_bell(), -12.0, randf_range(0.97, 1.03))


# ---------------------------------------------------------------- 기구·도구 구매

func equipment_list() -> Array:
	return GameData.section("equipment").get("list", [])


## 산 기구가 지금 가게에 있는지 (압류된 건 없음)
func owns(id: String) -> bool:
	return owned.has(id) and not taken.has(id)


func buy_equipment(id: String) -> bool:
	for e in equipment_list():
		if str(e.get("id", "")) != id or owns(id):
			continue
		var need := str(e.get("requires", ""))
		if need != "" and not owns(need):
			return false
		var cost := int(e.get("price", 0))
		if money < cost:
			return false
		money -= cost
		if not owned.has(id):
			owned.append(id)
		taken.erase(id)
		return true
	return false


# ---------------------------------------------------------------- 광고

func ad_specs() -> Dictionary:
	var out := {}
	var a := GameData.section("ads")
	for k in a:
		if a[k] is Dictionary:
			out[k] = a[k]
	return out


## 오늘 효과가 있는 광고들의 손님 증가 합
func ad_boost() -> float:
	var total := 0.0
	var specs := ad_specs()
	for ad in ads:
		var kind := str(ad.get("kind", ""))
		if int(ad.get("until_day", 0)) >= day and specs.has(kind):
			total += float((specs[kind] as Dictionary).get("boost", 0.0))
	return total


## 광고 kind 가 며칠까지 가는지 (0 = 안 하는 중)
func ad_until(kind: String) -> int:
	var best := 0
	for ad in ads:
		if str(ad.get("kind", "")) == kind and int(ad.get("until_day", 0)) >= day:
			best = maxi(best, int(ad.get("until_day", 0)))
	return best


## 광고하기. 이미 하는 중이면 기간을 늘린다. 실패하면 이유를 돌려준다 ("" = 성공)
func buy_ad(kind: String, next_day: bool = false) -> String:
	var spec: Dictionary = ad_specs().get(kind, {})
	if spec.is_empty():
		return "없는 광고예요"
	if not unlocked(spec):
		return "%d일차부터 할 수 있어요" % int(spec.get("unlock_day", 1))
	if bool(spec.get("needs_monitor", false)) and not owns("monitor"):
		return "모니터가 있어야 해요"
	var cost := int(spec.get("price", 0))
	if money < cost:
		return "돈이 모자라요"
	money -= cost
	var start := day + (1 if next_day else 0)
	start = maxi(start, ad_until(kind) + 1)
	ads.append({"kind": kind, "until_day": start + int(spec.get("days", 1)) - 1})
	# 지난 광고는 지운다
	ads = ads.filter(func(a: Variant) -> bool: return int((a as Dictionary).get("until_day", 0)) >= day)
	_update_hud()
	return ""


# ---------------------------------------------------------------- 알바

func staff_jobs() -> Dictionary:
	return GameData.section("staff").get("jobs", {})


func has_staff(job: String) -> bool:
	return hired.has(job)


func set_hired(job: String, on: bool) -> void:
	if on and not unlocked(staff_jobs().get(job, {})):
		return
	if on and not hired.has(job) and staff_jobs().has(job):
		hired.append(job)
		new_hires.append(job)
	elif not on:
		hired.erase(job)


func wages_total() -> int:
	var total := 0
	for job in hired:
		total += int((staff_jobs().get(job, {}) as Dictionary).get("wage", 0))
	return total


## 하루를 마치고 일당을 낸다. 못 받은 알바는 그만둔다.
func _pay_wages() -> void:
	var paid_total := 0
	for job in hired.duplicate():
		if new_hires.has(job):
			continue
		var spec: Dictionary = staff_jobs().get(job, {})
		var wage := int(spec.get("wage", 0))
		if money >= wage:
			money -= wage
			paid_total += wage
		else:
			hired.erase(job)
			morning_news.append("알바(%s)가 일당을 못 받아 그만뒀어요" % str(spec.get("name", job)))
	new_hires.clear()
	if paid_total > 0:
		morning_news.append("알바 일당 %s원을 냈어요" % Props.money_text(paid_total))


# ---------------------------------------------------------------- 음료

func drink_price() -> int:
	var menu: Dictionary = GameData.section("coffee").get("menu", {})
	return int((menu.get("americano", {}) as Dictionary).get("price", 0))


## 음료를 기다리는 손님들 (계산을 마치고 아직 커피를 안 받음)
func waiting_for(kind: String) -> Array[Node]:
	var out: Array[Node] = []
	for c in customers:
		if is_instance_valid(c) and bool(c.call("needs", kind)):
			out.append(c)
	return out


# ---------------------------------------------------------------- 리뷰

func _log_review(review: Dictionary) -> void:
	var lines: Array = review.get("lines", [])
	var stars := clampi(int(round(float(review.get("score", 50.0)) / 20.0)), 1, 5)
	review_log.push_front({"day": day, "stars": stars, "text": " ".join(lines)})
	if review_log.size() > 40:
		review_log.resize(40)


# ---------------------------------------------------------------- 예약 주문

func _update_reservations(delta: float) -> void:
	var rc := GameData.section("reservations")
	var now := clock_minutes()
	for r in reservations:
		match str(r.get("status", "")):
			"new":
				r["age"] = float(r.get("age", 0.0)) + delta
				if float(r["age"]) > float(rc.get("answer_sec", 60)):
					r["status"] = "expired"
			"accepted", "ready":
				if phase == "sales" and not bool(r.get("spawned", false)) and now >= float(r.get("pickup_min", 0)):
					r["spawned"] = true
					_spawn(r)
	if not owns("monitor") or (phase != "prep" and phase != "sales"):
		return
	_res_timer -= delta
	if _res_timer > 0.0:
		return
	var iv: Array = rc.get("interval_sec", [70, 140])
	_res_timer = _rng.randf_range(float(iv[0]), float(iv[1]))
	var open_n := 0
	for r in reservations:
		if ["new", "accepted", "ready"].has(str(r.get("status", ""))):
			open_n += 1
	if open_n >= int(rc.get("max_open", 2)):
		return
	var lead: Array = rc.get("lead_minutes", [90, 240])
	var pickup := maxf(now, 480.0) + _rng.randf_range(float(lead[0]), float(lead[1]))
	if pickup > 1170.0:
		return  # 마감 전에 찾으러 올 수 없으면 안 받음
	var cnt: Array = rc.get("count", [3, 8])
	_res_seq += 1
	reservations.append({"id": _res_seq, "count": _rng.randi_range(int(cnt[0]), int(cnt[1])),
		"pickup_min": snappedf(pickup, 10.0), "status": "new", "age": 0.0, "breads": [], "spawned": false})
	Sfx.play_ui(self, Sfx.tone(1320.0, 0.12, 0.25), -8.0)
	_toast("띵! 예약 주문이 들어왔어요 · 모니터에서 확인하세요", 4.0)


func reservation(id: int) -> Dictionary:
	for r in reservations:
		if int(r.get("id", 0)) == id:
			return r
	return {}


## 모니터에서 수락·거절
func answer_reservation(id: int, accept: bool) -> void:
	var r := reservation(id)
	if r.is_empty() or str(r.get("status", "")) != "new":
		return
	r["status"] = "accepted" if accept else "declined"


## 진열대에서 빵을 꺼내 예약 상자에 담는다. 모자라면 "" 아닌 이유
func prepare_reservation(id: int) -> String:
	var r := reservation(id)
	if r.is_empty() or str(r.get("status", "")) != "accepted":
		return ""
	var d := display()
	var need := int(r.get("count", 1))
	if d == null or int(d.call("available_count")) < need:
		return "진열대에 빵이 %d개 있어야 해요" % need
	r["breads"] = d.call("take_for_customer", need)
	r["status"] = "ready"
	Sfx.play_at(get_parent().get_node_or_null("counter"), Sfx.paper(), -10.0)
	return ""


func time_text(minutes: float) -> String:
	var m := int(minutes)
	return "%02d:%02d" % [m / 60, m % 60]


# ---------------------------------------------------------------- 냉동실

func freeze_dough(data: Dictionary) -> void:
	freezer.append(data)


func take_frozen() -> Dictionary:
	if freezer.is_empty():
		return {}
	return freezer.pop_back()


func join_pickup(c: Node) -> void:
	if not pickup_line.has(c):
		pickup_line.append(c)


func leave_pickup(c: Node) -> void:
	pickup_line.erase(c)


func pickup_index(c: Node) -> int:
	return pickup_line.find(c)


# ---------------------------------------------------------------- 해금

## 알바·광고 spec 의 unlock_day 가 지났는지
func unlocked(spec: Dictionary) -> bool:
	return day >= int(spec.get("unlock_day", 1))


## 오늘 새로 풀린 알바·광고 소식
func _unlock_news() -> void:
	var names: Array = []
	for job in staff_jobs():
		if int((staff_jobs()[job] as Dictionary).get("unlock_day", 1)) == day:
			names.append("알바(%s)" % str((staff_jobs()[job] as Dictionary).get("name", job)))
	for kind in ad_specs():
		if int((ad_specs()[kind] as Dictionary).get("unlock_day", 1)) == day:
			names.append("광고(%s)" % str((ad_specs()[kind] as Dictionary).get("name", kind)))
	if not names.is_empty() and day > 1:
		morning_news.append("새로 할 수 있어요: %s (계산대 위 모니터에서)" % ", ".join(names))


# ---------------------------------------------------------------- 진열대·봉투

## 진열대에서 쓸 수 있는 줄 수 (처음엔 display_rows_start, 2단·3단을 사면 늘어남)
func display_rows_owned() -> int:
	var p := GameData.section("process")
	var n := int(p.get("display_rows_start", 1))
	for i in range(2, int(p.get("display_rows", 3)) + 1):
		if owns("display_row_%d" % i):
			n = maxi(n, i)
	return n


func _bag_spec() -> Dictionary:
	return GameData.section("service").get("bags", {})


## 봉투 한 장을 쓴다. 없으면 false
func use_bag() -> bool:
	if bags <= 0:
		return false
	bags -= 1
	return true


func bag_pack_price() -> int:
	return int(_bag_spec().get("price", 0))


func buy_bags() -> bool:
	var cost := bag_pack_price()
	if money < cost:
		return false
	money -= cost
	bags += int(_bag_spec().get("pack", 0))
	return true


## 출입문을 닫아 하루를 마감할 수 있는지. 안 되면 이유, 되면 ""
func close_door_reason() -> String:
	if phase == "prep":
		return "아직 영업 전이에요. 영업 팻말을 클릭해 가게를 열어요"
	if is_open:
		return "영업 중이에요. 영업 팻말을 클릭해 닫거나 20:00 까지 기다려요"
	var inside := 0
	for c in customers:
		if is_instance_valid(c):
			inside += 1
	if inside > 0:
		return "손님이 아직 %d명 있어요. 다 나가면 문을 닫을 수 있어요" % inside
	return ""
