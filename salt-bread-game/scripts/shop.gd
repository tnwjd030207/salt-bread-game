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
const DirtScript := preload("res://scripts/dirt.gd")
const NetScript := preload("res://scripts/net.gd")

const PRODUCT := "plain_salt_bread"
const SAVE_PATH := "user://save.json"  ## 혼자 하기 저장
const MULTI_DIR := "user://multi_saves/"  ## 같이 하기(방장) 가게마다 따로: multi_saves/shop_N.json
## 지금 쓰는 저장 파일 (메인 화면에서 고름: 혼자 하기 = save.json, 방 만들기 = 고른 멀티 가게)
static var save_path := SAVE_PATH
static var multi_friends_now: Array = []  ## 이번에 같이 한 사람 이름 (멀티 가게 저장에 남김)
const PHASES := ["prep", "sales", "cleanup"]
const PHASE_NAMES := {"prep": "새벽 제작", "sales": "판매", "cleanup": "마감", "settle": "정산"}
## 단계별 게임 속 시각 (분): 새벽 05:00 → 07:50 에서 멈춰 기다림 → 가게를 열면 08:00 판매 → 20:00 → 21:00
const PHASE_CLOCK := {"prep": [300, 470], "sales": [480, 1200], "cleanup": [1200, 1260]}

# ---- 저장되는 것
var day := 1
var money := 0
var price := 0:
	set(v):
		price = v
		if is_inside_tree():
			refresh_price_tags.call_deferred()
## 플레인 외 빵 종류별 판매가 {종류 id: 원}. 없으면 기본값 (economy.default_prices). 플레인은 price
var prices: Dictionary = {}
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
var tut_done: Array = []  ## 끝낸 튜토리얼 ("monitor")
var recent_looks: Array = []  ## 최근 손님 겉모습 (똑같은 손님이 연달아 안 나오게, 저장 안 함)
var bought_day: Dictionary = {}  ## 기구 id -> 산 날(일차). 모니터 예약이 열리는 날 계산용
var hired: Array = []
## 알바 일 -> 숙련도 (beginner / intermediate / expert, data staff.skills). 없으면 초보
var staff_skills: Dictionary = {}
## 바꾸기로 한 숙련도 (다음 날 아침에 새 사람으로 바뀜). 알릴 숙련도 지원자 소식은 skill_news 에 한 번만
var pending_skills: Dictionary = {}
var skill_news: Array = []
## 홀·주방 알바: 일 -> 그 사람 {name, skill, trait, wage} (지원자 중에서 고름). 바꾸기로 한 사람은 pending_people (다음 날 아침)
var staff_people: Dictionary = {}
var pending_people: Dictionary = {}
## 오늘의 지원자: 일 -> [사람, ...] (하루에 한 번 새로, candidates_day 가 그 날)
var candidates: Dictionary = {}
var candidates_day := 0
## 오늘 정산 화면에서 새로 고용한 알바 (아직 일을 안 했으니 이번엔 일당을 안 냄)
var new_hires: Array = []
## 산 레시피 (값이 0인 레시피는 처음부터 가진 것으로 침)
var recipes_owned: Array = []
## 마감 때 안 치운 곳 안내 (다음 날 아침 소식, 정산 화면)
var cleaning_note := ""
var cleaning_penalty := 0.0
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
var sold_kinds: Dictionary = {}  ## 오늘 판 빵 종류별 개수 {종류 id: 개수} (정산 화면)
var revenue_today := 0
var tips_today := 0
## 오늘 쓴 돈: 항목 -> 원 ("재료", "포장", "광고", "기구", "레시피"). 알바비·월세는 정산 때 따로 계산
var spent_today: Dictionary = {}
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
var _res_plan: Array = []  ## 오늘 예약 문의가 올 게임 시각(분) 들, 이른 순
var _res_plan_day := -1
var _res_seq := 0
## 어제까지 남은 빵 [{bread: 저장 상태, place: display/pan/world, slot, pan, xf}]
var leftover_breads: Array = []
var _guard_t := 0.0
var _dirt_t := 40.0  ## 다음 얼룩이 생길 때까지 (현실 초)
var _hygiene_t := 20.0  ## 영업 중 청결 점검까지 (현실 초)
var _early_ask_until := 0  ## 일찍 열기 확인 (이 시각까지 한 번 더 누르면 연다, ms)
var drinks_today := 0
## 계산을 마치고 봉투·접시·커피를 기다리는 손님 (계산대 옆에 차례로 섬)
var pickup_line: Array[Node] = []


## 멀티로 들어온 사람: 방장 가게를 보여 주기만 (저장·손님·시각 계산 안 함, net_sync.gd)
var net_guest := false


func _ready() -> void:
	net_guest = NetScript.is_guest(get_tree())
	add_to_group("shop")
	_rng.randomize()
	_load_or_new()
	_update_hud.call_deferred()
	_apply_open_look.call_deferred(false, false)
	_show_morning_news.call_deferred()
	_restore_leftovers()


func cfg() -> Dictionary:
	return GameData.section("customers")


func econ() -> Dictionary:
	return GameData.section("economy")


func set_open(open: bool) -> void:
	if net_guest:
		_toast("영업 팻말은 방장만 돌릴 수 있어요")
		return
	if open and phase == "cleanup":
		_toast("영업 시간이 끝났어요. 손님이 다 나가면 출입문을 클릭해 하루를 마감해요")
		return
	# 07:50 전에 열려고 하면 한 번 알려 주고, 다시 누르면 연다
	if open and phase == "prep" and clock_minutes() < 470.0 and Time.get_ticks_msec() > _early_ask_until:
		_early_ask_until = Time.get_ticks_msec() + 6000
		_toast("아직 %s 이에요. 영업을 시작하면 바로 08:00 이 되고 그때부터 영업 시간이 흘러요 (20:00 마감). 열려면 팻말을 한 번 더 클릭하세요" % clock_text(), 6.0)
		return
	_early_ask_until = 0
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
	if net_guest:
		_guest_process(delta)
		return
	_guard_t -= delta
	Sfx.warm_step()  # 시작 화면에서 다 못 만든 소리를 하나씩
	if phase == "prep" or phase == "sales":
		_dirt_t -= delta
		if _dirt_t <= 0.0:
			var iv: Array = GameData.section("cleaning").get("random_interval_sec", [45, 100])
			_dirt_t = _rng.randf_range(float(iv[0]), float(iv[1]))
			_soil_random()
	if phase == "sales" and is_open:
		_hygiene_t -= delta
		if _hygiene_t <= 0.0:
			_hygiene_t = float(_hygiene_spec().get("check_sec", 20.0))
			_hygiene_tick()
	if _guard_t <= 0.0:
		_guard_t = 0.25
		_bring_back_outside_items()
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
		# 비싸면 덜 오고, 싸면 더 자주 온다
		var pr: Dictionary = cfg().get("pricing", {})
		scale *= clampf(pow(price_ratio(), float(pr.get("spawn_power", 1.6))), float(pr.get("spawn_min", 0.6)), float(pr.get("spawn_max", 2.5)))
		_spawn_timer = _rng.randf_range(float(range_sec[0]), float(range_sec[1])) * scale
		_spawn()


## 손님 몸을 몇 프레임에 나눠 만들기 (customer.gd build_spread). 점검 스크립트가 만들자마자 손님을 만질 땐 false
var spread_build := true


func _spawn(reservation: Dictionary = {}) -> void:
	var c := CustomerScript.new()
	c.shop = self
	c.build_spread = spread_build
	c.seed_value = _rng.randi()
	c.reservation = reservation
	ring_bell()
	get_parent().add_child(c)
	customers.append(c)
	# 들어오는 손님 발자국 (밀대 걸레로 닦기) + 홀 기구 손때
	_soil_hall_by_customer()
	var cl := GameData.section("cleaning")
	if _rng.randf() < float(cl.get("floor_spot_chance", 0.3)):
		var fa: Array = cl.get("floor_area", [[-0.6, 4.4], [2.0, 6.7]])
		var lo := Vector2(float(fa[0][0]), float(fa[0][1]))
		var hi := Vector2(float(fa[1][0]), float(fa[1][1]))
		# 한 번에 조금씩 (같은 자리에 또 생기면 진해짐)
		var fam: Array = cl.get("floor_spot_amount", [0.25, 0.5])
		DirtScript.floor_spot(get_tree(), Vector3(_rng.randf_range(lo.x, hi.x), 0.0, _rng.randf_range(lo.y, hi.y)), _rng.randf_range(float(fam[0]), float(fam[1])))


# ---------------------------------------------------------------- 하루 흐름

func phase_seconds(p: String) -> float:
	var d := GameData.section("day")
	match p:
		"prep": return float(d.get("bake_minutes", 4)) * 60.0
		"sales": return float(d.get("sales_minutes", 10)) * 60.0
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
			_toast("20:00 · 영업 끝. 마감 청소(작업대는 행주, 바닥은 밀대 걸레)를 하고, 손님이 다 나가면 출입문을 클릭해 하루를 마감해요", 8.0)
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
	if phase == "settle" or net_guest:
		return
	get_tree().call_group("tutorial", "on_event", "day_end")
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
	_close_reservations()
	pickup_line.clear()
	_cleaning_penalty()
	# 남은 빵은 버리지 않고 그 자리 그대로 다음 날로 (빵 상하기)
	var wasted := _collect_leftovers()
	_settlement = SettlementScript.new()
	_settlement.shop = self
	_settlement.wasted = wasted
	get_parent().add_child(_settlement)
	get_tree().paused = true


## 정산 화면에서 "다음 날 시작": 하루를 넘기고 월세·유통기한을 처리한 뒤 저장, 장면을 새로 시작
func start_next_day(to_title: bool = false) -> void:
	day += 1
	morning_news.clear()
	if cleaning_note != "":
		morning_news.append(cleaning_note)
		cleaning_note = ""
	_unlock_news()
	if bags < 5:
		morning_news.append("종이봉투가 %d장 남았어요. 계산대 컴퓨터에서 주문해 두세요" % bags)
	_pay_wages()
	_apply_pending_skills()
	_skill_news()
	refresh_candidates(true)
	_candidate_news()
	_carry_reservations()
	var todays := todays_reservations().size()
	if todays > 0:
		morning_news.append("오늘 찾으러 오는 예약 %d건 · 예약 선반의 상자에 빵을 담아 두세요 (레시피 종이에서 예약을 골라 만들어요)" % todays)
	_expire_stock()
	_rent_tick()
	save_game()
	get_tree().paused = false
	if to_title:
		get_tree().change_scene_to_file("res://scenes/title.tscn")
	else:
		preload("res://scripts/loading_cover.gd").go(get_tree(), "", "다음 날 아침 준비 중…")


# ---------------------------------------------------------------- 평판·가격

## 평판을 리뷰와 같은 5점 만점으로 (속으로는 0~100, 100 = 5.0)
static func rating_of(rep: float) -> float:
	return clampf(rep, 0.0, 100.0) / 20.0


func rating_text() -> String:
	return "평판 ★%.1f / 5.0" % rating_of(reputation)


func add_reputation(score: float) -> void:
	reputation = clampf(reputation * 0.9 + score * 0.1, 0.0, 100.0)


## 진열대 가격표·영업 팻말 메뉴를 지금 판매가로 (props.gd 가 "price_tag" 그룹·format 메타를 달아 둠)
func refresh_price_tags() -> void:
	for n in get_tree().get_nodes_in_group("price_tag"):
		var l := n as Label3D
		if l == null:
			continue
		var product := str(l.get_meta("product", PRODUCT))
		if product == "*":
			l.text = price_tag_text()
			continue
		var p := price_for(product)
		l.text = str(l.get_meta("format", "%s원")) % Props.money_text(p)


## 진열대 가격표 글: 파는 종류마다 "이름 가격", 한 줄에 둘씩 (플레인만 팔면 "플레인 소금빵  3,000원")
func price_tag_text() -> String:
	var kinds := sale_kinds()
	if kinds.size() == 1:
		return "%s  %s원" % [str(GameData.recipe(PRODUCT).get("name", "소금빵")), Props.money_text(price_for(PRODUCT))]
	var parts: Array = []
	for k in kinds:
		var n := str(GameData.recipe(str(k)).get("name", k))
		if str(k) != PRODUCT:
			n = n.replace(" 소금빵", "").replace("소금빵", "")
		else:
			n = "소금빵"
		parts.append("%s %s원" % [n, Props.money_text(price_for(str(k)))])
	var lines: Array = []
	for i in range(0, parts.size(), 2):
		lines.append(" · ".join(parts.slice(i, i + 2)))
	return "\n".join(lines)


## 판매가 / 기본값 (1 = 기본값, 1.3 = 30% 비쌈). 손님이 느끼는 비쌈: 평판이 높으면 조금 비싸도 괜찮게 느낀다
func price_ratio() -> float:
	# 지금 파는 종류들의 (판매가 / 기본값) 평균
	var sum := 0.0
	var kinds := sale_kinds()
	for k in kinds:
		sum += float(price_for(str(k))) / maxf(float(price_of(str(k))), 1.0)
	var raw := sum / maxf(float(kinds.size()), 1.0)
	if raw <= 1.0:
		return raw
	var pr: Dictionary = cfg().get("pricing", {})
	var forgive := lerpf(float(pr.get("rep_forgive_low", 0.0)), float(pr.get("rep_forgive_high", 0.15)), clampf((reputation - 50.0) / 50.0, 0.0, 1.0))
	return maxf(1.0, raw - forgive)


## 비싸서 그냥 나가는 손님 (리뷰에는 남지만 평판은 조금만 깎임)
func price_walkout() -> String:
	var line := pick_line("price_walkout")
	reviews.append({"key": "price_walkout", "line": line, "score": 40.0})
	add_reputation(40.0)
	_toast("손님: \"%s\"" % line, 4.0)
	return line


func unit_price() -> int:
	return price


## 빵 한 개 값: 치즈 소금빵이면 정한 값 + (치즈 소금빵 기본값 - 플레인 기본값)
## 빵 종류 id (치즈를 넣었으면 치즈 소금빵, 아니면 만든 레시피). 종류가 늘면 레시피 id 로 자동 구분
static func kind_of(info: Dictionary) -> String:
	return preload("res://scripts/service.gd").kind_of(info)


## 지금 파는 빵 종류들 (레시피 목록 중 가진 것). 새 레시피를 data 에 넣으면 자동으로 섞여 팔림
func sale_kinds() -> Array:
	var out: Array = []
	for rid in GameData.section("recipes"):
		if str(rid).begins_with("_") or not (GameData.section("recipes")[rid] is Dictionary):
			continue
		if owns_recipe(str(rid)):
			out.append(str(rid))
	if not out.has(PRODUCT):
		out.push_front(PRODUCT)
	return out


func bread_price(info: Dictionary) -> int:
	return price_for(kind_of(info))


## 빵 종류의 지금 판매가 (모니터에서 종류마다 따로 정함)
func price_for(kind: String) -> int:
	if kind == PRODUCT or kind == "":
		return price
	return int(prices.get(kind, price_of(kind)))


func set_price_for(kind: String, v: int) -> void:
	var p := clampi(v, 500, 20000)
	if kind == PRODUCT:
		price = p
		return
	prices[kind] = p
	if is_inside_tree():
		refresh_price_tags.call_deferred()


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
	_spent("재료", cost)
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
	_spent("밀린 월세", paid)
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
	if net_guest:
		return  # 들어온 사람은 저장하지 않음 (방장 저장에만 남음)
	var data := save_dict()
	if is_multi_slot():
		var names: Array = (read_save().get("multi_friends", []) as Array).duplicate()
		for n in get_tree().get_nodes_in_group("remote_player"):
			multi_friends_now.append(str(n.get("nick")))
		for nm in multi_friends_now:
			if nm != "" and not names.has(nm):
				names.append(nm)
		data["multi_friends"] = names.slice(maxi(0, names.size() - 6))
		data["multi_played"] = Time.get_datetime_string_from_system(false, true)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MULTI_DIR))
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))


## 저장 내용 (멀티: 들어온 사람에게도 이걸 보내 같은 가게를 만듦)
func save_dict() -> Dictionary:
	return {
		"version": 1, "day": day, "money": money, "price": price, "prices": prices, "reputation": reputation,
		"days_to_rent": days_to_rent, "debt": debt, "notice_deadline": notice_deadline,
		"revisit_day": revisit_day, "taken": taken, "stock": stock, "bankrupt": bankrupt,
		"morning_news": morning_news, "recipe_pieces_by": GameData.recipe_pieces_by, "selected_recipe": GameData.selected_recipe, "recipes_owned": recipes_owned, "reservations": reservations, "res_seq": _res_seq, "leftover_breads": leftover_breads,
		"owned": owned, "tut_done": tut_done, "bought_day": bought_day, "hired": hired, "staff_skills": staff_skills, "pending_skills": pending_skills, "skill_news": skill_news, "staff_people": staff_people, "pending_people": pending_people, "candidates": candidates, "candidates_day": candidates_day, "ads": ads, "freezer": freezer, "review_log": review_log, "bags": bags,
	}


static func read_save() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and NetScript.is_guest(tree):
		return (tree.root.get_node("Net").get("guest_save") as Dictionary).duplicate(true)
	return read_save_at(save_path)


static func read_save_at(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


# ---------------------------------------------------------------- 저장 칸 (혼자 / 멀티 가게마다)

static func use_solo() -> void:
	save_path = SAVE_PATH
	multi_friends_now = []


static func use_multi_slot(id: String) -> void:
	save_path = MULTI_DIR + id + ".json"
	multi_friends_now = []


static func is_multi_slot() -> bool:
	return save_path != SAVE_PATH


## 저장된 멀티 가게들 (최근에 한 것부터): [{id, n, save}]
static func multi_slots() -> Array:
	var out: Array = []
	var dir := DirAccess.open(MULTI_DIR)
	if dir == null:
		return out
	for fn in dir.get_files():
		if not fn.begins_with("shop_") or not fn.ends_with(".json"):
			continue
		var id := fn.get_basename()
		var sv := read_save_at(MULTI_DIR + fn)
		if sv.is_empty():
			continue
		out.append({"id": id, "n": int(id.trim_prefix("shop_")), "save": sv})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.save.get("multi_played", "")) > str(b.save.get("multi_played", "")))
	return out


## 새 멀티 가게 번호 (지금 있는 것 중 가장 큰 번호 + 1)
static func new_multi_slot_id() -> String:
	var hi := 0
	for e in multi_slots():
		hi = maxi(hi, int(e.n))
	return "shop_%d" % (hi + 1)


static func delete_multi_slot(id: String) -> void:
	var p := MULTI_DIR + id + ".json"
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _load_or_new() -> void:
	var s := read_save()
	var e := econ()
	GameData.recipe_pieces_by = (s.get("recipe_pieces_by", {}) as Dictionary).duplicate()
	if GameData.recipe_pieces_by.is_empty() and int(s.get("recipe_pieces", 0)) > 0:
		GameData.recipe_pieces_by[PRODUCT] = int(s.get("recipe_pieces", 0))  # 예전 저장 (개수 하나)
	GameData.selected_recipe = str(s.get("selected_recipe", ""))
	recipes_owned = s.get("recipes_owned", [])
	reservations = s.get("reservations", [])
	_res_seq = int(s.get("res_seq", 0))
	leftover_breads = s.get("leftover_breads", [])
	GameData.selected_res = {}
	if not owns_recipe(GameData.selected_recipe):
		GameData.selected_recipe = ""
	if s.is_empty():
		money = int(e.get("starting_money", 0))
		price = int((e.get("default_prices", {}) as Dictionary).get(PRODUCT, 3000))
		days_to_rent = int(e.get("rent_cycle_days", 7))
		for id in supplies():
			var sp: Dictionary = supplies()[id]
			stock[id] = [{"g": float(sp.get("start_g", 0)), "exp": 1 + int(sp.get("shelf_days", 7))}]
		bags = int(_bag_spec().get("start", 0))
		morning_news = ["1일차 새벽 5시. 빵을 만들어 진열하고, 준비되면 영업 팻말을 '영업 중'으로 돌리세요 (그때부터 영업 시간이 흘러요)"]
		if is_multi_slot():
			# 새 멀티 가게: 혼자 하기에서 이미 끝낸 안내(튜토리얼)는 다시 안 띄움
			tut_done = (read_save_at(SAVE_PATH).get("tut_done", []) as Array).duplicate()
		return
	day = int(s.get("day", 1))
	money = int(s.get("money", 0))
	price = int(s.get("price", 3000))
	prices = {}
	for k in (s.get("prices", {}) as Dictionary):
		prices[str(k)] = int(s["prices"][k])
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
	tut_done = s.get("tut_done", [])
	bought_day = s.get("bought_day", {})
	hired = s.get("hired", [])
	staff_skills = s.get("staff_skills", {})
	pending_skills = s.get("pending_skills", {})
	staff_people = s.get("staff_people", {})
	pending_people = s.get("pending_people", {})
	candidates = s.get("candidates", {})
	candidates_day = int(s.get("candidates_day", 0))
	_migrate_staff()
	_migrate_people()
	refresh_candidates()
	skill_news = s.get("skill_news", [])
	ads = s.get("ads", [])
	freezer = s.get("freezer", [])
	review_log = s.get("review_log", [])
	bags = int(s.get("bags", _bag_spec().get("start", 0)))
	morning_news.push_front("%d일차 새벽 5시 (저장된 곳에서 이어서)" % day)


func _show_morning_news() -> void:
	if net_guest:
		var host := str(get_tree().root.get_node("Net").get("host_name"))
		_toast("%s 님의 가게에 들어왔어요 · %d일차\n가게의 물건·기구는 같이 써요. 같은 물건은 먼저 잡은 사람이 가져가요. 모니터는 방장이 정한 대로 (허락 받기 등)" % [host, day], 8.0)
		return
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
	var dp: Dictionary = GameData.section("economy").get("default_prices", {})
	# 기본값이 없는 새 레시피는 레시피의 sell_price, 그것도 없으면 플레인 기본값
	return int(dp.get(product, GameData.recipe(product).get("sell_price", dp.get(PRODUCT, 3000))))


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
		if DirtScript.is_fixture_dirty(get_tree(), id):
			continue  # 먹고 간 자국을 아직 안 닦은 테이블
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


## by_staff: 계산한 알바의 일 ("" = 플레이어). 친절한 알바는 가끔 만족 점수를 더함
func checkout(by_staff: String = "") -> bool:
	var kind := false
	var f := front_customer_ready()
	if f == null:
		return false
	var total := int(f.call("total_price"))
	money += total
	revenue_today += total
	sold_today += int(f.call("bread_count"))
	for b in (f.get("breads") as Array):
		var sk := kind_of(b if b is Dictionary else {})
		sold_kinds[sk] = int(sold_kinds.get(sk, 0)) + 1
	queue.erase(f)
	var review: Dictionary = react(f.get("breads"))
	var bonus := float(f.call("score_bonus"))
	if by_staff != "":
		var sp := skill_spec(by_staff)
		if float(sp.get("kind_chance", 0.0)) > 0.0 and randf() < float(sp.get("kind_chance", 0.0)):
			bonus += float(sp.get("kind_bonus", 0.0))
			kind = true
	review["score"] = clampf(float(review.get("score", 50.0)) + bonus, 0.0, 100.0)
	if bool(f.call("wants_drink")):
		drinks_today += 1
	reviews.append(review)
	_log_review(review)
	add_reputation(float(review.get("score", 50.0)))
	if not (f.get("reservation") as Dictionary).is_empty():
		_res_paid(f.get("reservation"), float(review.get("score", 50.0)))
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
	_soil_counter()
	_update_hud()
	return kind


## 계산할 때마다 계산대에 조금씩 얼룩 (쓸수록 더러워짐). data cleaning.counter_per_checkout
func _soil_counter() -> void:
	soil_by_use("counter", float(GameData.section("cleaning").get("counter_per_checkout", 0.05)))


## 쓸 때만 더러워지는 곳(use_only: 계산대·저울·반죽기)에 amount 만큼 얼룩
func soil_by_use(id: String, amount: float) -> void:
	var tg: Dictionary = (GameData.section("cleaning").get("random_targets", {}) as Dictionary).get(id, {})
	if tg.is_empty() or get_parent().get_node_or_null(id) == null:
		return
	var ar: Array = tg.get("area", [0.3, 0.3])
	DirtScript.soil_fixture(get_tree(), id, str(tg.get("kind", "fixture")), str(tg.get("label", _fixture_name(id) + " 얼룩")), amount, Vector2(float(ar[0]), float(ar[1])), _target_offset(tg))


# ---------------------------------------------------------------- 청결 (영업 중 실시간)

func _hygiene_spec() -> Dictionary:
	return GameData.section("cleaning").get("hygiene", {})


## 지금 더러운 정도 {hall: 홀 얼룩 진하기 합, kitchen: 주방 얼룩 진하기 합, hall_labels: [...]}
func hygiene() -> Dictionary:
	var hall_z := float(_hygiene_spec().get("hall_from_z", 2.5))
	var hall := 0.0
	var kitchen := 0.0
	var labels: Array = []
	for n in get_tree().get_nodes_in_group("dirt"):
		if not is_instance_valid(n) or n.is_queued_for_deletion() or not bool(n.call("is_dirty")):
			continue
		if str(n.get("kind")) == "pan":
			continue  # 철판 기름때는 설거지할 것 (손님 눈엔 안 보임)
		var lv := float(n.get("level"))
		if (n as Node3D).global_position.z > hall_z:
			hall += lv
			if not labels.has(str(n.get("label"))):
				labels.append(str(n.get("label")))
		else:
			kitchen += lv
	return {"hall": hall, "kitchen": kitchen, "hall_labels": labels}


## 영업 중 check_sec 마다: 더러우면 평판 ↓ (홀은 크게, 주방은 작게), 다 깨끗하면 조금씩 ↑
func _hygiene_tick() -> void:
	var hs := _hygiene_spec()
	var h := hygiene()
	var loss := float(h["hall"]) * float(hs.get("hall_loss", 0.6)) + float(h["kitchen"]) * float(hs.get("kitchen_loss", 0.15))
	if loss > 0.0:
		reputation = clampf(reputation - minf(loss, float(hs.get("max_loss", 2.0))), 0.0, 100.0)
	elif customers.size() > 0:
		reputation = clampf(reputation + float(hs.get("clean_gain", 0.3)), 0.0, 100.0)
	_update_hud()


## 손님이 홀에 들어와 더러운 곳을 봤을 때 한마디 할지 (홀 얼룩이 진할수록 자주)
func dirty_line(roll: float) -> String:
	var h := hygiene()
	var hall := float(h["hall"])
	if hall <= 0.05:
		return ""
	if roll > clampf(hall * float(_hygiene_spec().get("complain_per_level", 0.5)), 0.0, float(_hygiene_spec().get("complain_max", 0.8))):
		return ""
	var line := pick_line("dirty_hall")
	var sc := float(_hygiene_spec().get("complain_score", 30.0))
	reviews.append({"key": "dirty_hall", "line": line, "score": sc})
	add_reputation(sc)
	return line


## 진열대에서 탄 빵·덜 익은 빵을 본 손님 (그 빵은 안 사고, 평판이 조금 깎임)
func bad_seen(key: String) -> String:
	var line := pick_line(key)
	var sc := float(cfg().get("bad_seen_score", 20.0))
	reviews.append({"key": key, "line": line, "score": sc})
	add_reputation(sc)
	_toast("손님: \"%s\"" % line, 4.0)
	return line


## 평판이 많이 떨어지면 손님 대부분이 불만을 말한다 (평판 low_rep_from 아래일수록 자주)
func low_rep_grumble(roll: float) -> bool:
	var from := float(cfg().get("low_rep_from", 30.0))
	if reputation >= from:
		return false
	return roll < clampf(1.0 - reputation / from, 0.0, 1.0) * float(cfg().get("low_rep_max_chance", 0.85)) + 0.15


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
	# 기본값보다 비싸면 만족도가 떨어지고 한마디, 싸면 조금 오른다
	var pr: Dictionary = cfg().get("pricing", {})
	var ratio := price_ratio()
	if ratio > 1.0:
		score = maxf(score - (ratio - 1.0) * float(pr.get("pricey_score", 60.0)), 0.0)
	if ratio > float(pr.get("pricey_from", 1.15)):
		sev["pricey"] = maxi(int(sev.get("pricey", 0)), 1)
	var cheap := ratio <= float(pr.get("cheap_from", 0.85))
	if cheap:
		score = minf(score + (1.0 - ratio) * float(pr.get("cheap_score", 40.0)), 100.0)
	var keys: Array = sev.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(sev[a]) > int(sev[b]))
	var rl: Array = cfg().get("review_lines", [1, 1])
	var max_n := _rng.randi_range(int(rl[0]), int(rl[rl.size() - 1]))
	if keys.size() > max_n:
		keys.resize(max_n)
	# 소금 안 뿌린 빵은 다른 문제가 있어도 반드시 한마디 (말풍선·찡그린 표정)
	if sev.has("no_salt_top") and not keys.has("no_salt_top"):
		keys.append("no_salt_top")
	if keys.is_empty():
		# 특별한 종류를 샀으면 가끔 그 빵 칭찬 (reactions.<종류>_good, 예: cheese_good·sausage_good)
		var special: Array = []
		for b in breads:
			var k := kind_of(b if b is Dictionary else {})
			var rk := k.replace("_salt_bread", "") + "_good"
			if k != PRODUCT and GameData.section("reactions").has(rk) and not special.has(rk):
				special.append(rk)
		keys = [str(special[_rng.randi_range(0, special.size() - 1)]) if not special.is_empty() and _rng.randf() < 0.6 else "good"]
		if cheap and _rng.randf() < float(pr.get("cheap_praise_chance", 0.6)):
			keys = ["cheap_good"]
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
	if int(b.get("age_days", 0)) >= int(GameData.section("spoilage").get("stale_days", 1)):
		out.append([4, "stale"])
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
		s -= float(cfg().get("no_salt_penalty", 30.0))
	if int(b.get("age_days", 0)) >= int(GameData.section("spoilage").get("stale_days", 1)):
		s -= float(GameData.section("spoilage").get("stale_score_penalty", 40))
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
	var status := "%d일차 · %s %s\n%s원 · %s\n오늘 %d개 판매 · %s\n%s" % [day, PHASE_NAMES.get(phase, ""), clock_text(), Props.money_text(money), state, sold_today, rent_line, rating_text()]
	var pending := reservations.filter(func(r: Variant) -> bool: return str((r as Dictionary).get("status", "")) == "new").size()
	if pending > 0:
		status += "\n예약 문의 %d건 답 기다림 · 계산대 모니터" % pending
	hud.call("set_status", status)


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
		_spent("기구", cost)
		if not owned.has(id):
			owned.append(id)
			bought_day[id] = day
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
	_spent("광고", cost)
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


func staff_skill(job: String) -> String:
	return str(staff_skills.get(job, "beginner"))


func skill_spec(job: String, skill: String = "") -> Dictionary:
	var skills: Dictionary = GameData.section("staff").get("skills", {})
	var sk := skill if skill != "" else staff_skill(job)
	var spec: Dictionary = (skills.get(sk, skills.get("beginner", {})) as Dictionary).duplicate()
	# 역할마다 숙련도 차이를 따로 정할 수 있다 (data staff.jobs.*.skill_override.숙련도)
	var over: Variant = ((staff_jobs().get(job, {}) as Dictionary).get("skill_override", {}) as Dictionary).get(sk, {})
	if over is Dictionary:
		spec.merge(over, true)
	# 고용한 사람의 특징 (홀·주방): 일 속도·오차·실수·친절
	if skill == "" and staff_people.has(job):
		var t := trait_spec(job, str((staff_people[job] as Dictionary).get("trait", "")))
		if not t.is_empty():
			spec["trait"] = str((staff_people[job] as Dictionary).get("trait", ""))
			spec["speed"] = float(spec.get("speed", 1.0)) * float(t.get("speed_mult", 1.0))
			var sm := float(t.get("spread_mult", 1.0))
			spec["measure_spread"] = float(spec.get("measure_spread", 0.02)) * sm
			spec["divide_spread"] = float(spec.get("divide_spread", 0.1)) * sm
			spec["mistake_chance"] = float((t.get("mistake_chance", {}) as Dictionary).get(sk, 0.0))
			spec["mistake_mult"] = float(t.get("mistake_mult", 1.0))
			spec["kind_chance"] = float(t.get("kind_chance", 0.0))
			spec["kind_bonus"] = float((t.get("kind_bonus", {}) as Dictionary).get(sk, 0.0))
	return spec


func skill_specs() -> Dictionary:
	return GameData.section("staff").get("skills", {})


## 평판이 되어 지금 구할 수 있는 숙련도인지
func skill_available(skill: String) -> bool:
	return reputation >= float((skill_specs().get(skill, {}) as Dictionary).get("min_reputation", 0))


## 이 일을 이 숙련도로 할 때 하루 일당
func wage_of(job: String, skill: String = "") -> int:
	if skill == "" and staff_people.has(job):
		return int((staff_people[job] as Dictionary).get("wage", 0))
	var s := skill if skill != "" else staff_skill(job)
	var base := float((staff_jobs().get(job, {}) as Dictionary).get("wage", 0))
	return int(roundf(base * float(skill_spec(job, s).get("wage_mult", 1.0)) / 1000.0) * 1000.0)


## 고용 (안 쓰던 일) 또는 다른 숙련도 사람으로 바꾸기 (다음 날 아침부터). 안 되면 이유, 되면 ""
func hire(job: String, skill: String) -> String:
	if not unlocked(staff_jobs().get(job, {})):
		return "아직 구할 수 없어요"
	if not skill_available(skill):
		return "평판이 더 올라야 이 숙련도 지원자가 와요"
	if is_candidate_job(job):
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		return _take_person(job, make_person(job, skill, rng, ""))
	if not hired.has(job):
		hired.append(job)
		new_hires.append(job)
		staff_skills[job] = skill
		pending_skills.erase(job)
		return ""
	if new_hires.has(job):
		staff_skills[job] = skill
		return ""
	if skill == staff_skill(job):
		pending_skills.erase(job)
	else:
		pending_skills[job] = skill
	return ""


func _apply_pending_skills() -> void:
	for job in pending_people:
		if hired.has(job):
			var p: Dictionary = pending_people[job]
			staff_people[job] = p
			staff_skills[job] = str(p.get("skill", "beginner"))
			morning_news.append("알바(%s) 새 사람 %s 님이 왔어요 · %s" % [str((staff_jobs().get(job, {}) as Dictionary).get("name", job)), str(p.get("name", "")), person_text(job, p)])
	pending_people.clear()
	for job in pending_skills:
		if hired.has(job):
			staff_skills[job] = pending_skills[job]
			morning_news.append("알바(%s) 새 사람이 왔어요 · %s" % [str((staff_jobs().get(job, {}) as Dictionary).get("name", job)), str((skill_specs().get(pending_skills[job], {}) as Dictionary).get("name", ""))])
	pending_skills.clear()


## 평판이 올라 새 숙련도 지원자가 오기 시작하면 아침에 한 번 알린다
func _skill_news() -> void:
	if day < int(GameData.section("staff").get("skill_news_from_day", 3)):
		return
	var specs := skill_specs()
	for s in specs:
		if float((specs[s] as Dictionary).get("min_reputation", 0)) > 0.0 and skill_available(s) and not skill_news.has(s):
			skill_news.append(s)
			morning_news.append("평판이 올라 %s 청소부를 구할 수 있어요 (모니터 알바 탭 · 빠르지만 일당이 비싸요)" % str((specs[s] as Dictionary).get("name", s)))

## 예전 알바(계산·음료·계량·분할)를 새 역할(홀·주방)로. 숙련도는 둘 중 높은 쪽
func _migrate_staff() -> void:
	var old := {"cashier": "hall", "barista": "hall", "measure": "kitchen", "divide": "kitchen"}
	var rank := {"beginner": 0, "intermediate": 1, "expert": 2}
	var out: Array = []
	var sk := {}
	var pend := {}
	for j0 in hired:
		var j := str(old.get(str(j0), str(j0)))
		if not staff_jobs().has(j):
			continue
		if not out.has(j):
			out.append(j)
		var s0 := str(staff_skills.get(str(j0), "beginner"))
		if not sk.has(j) or int(rank.get(s0, 0)) > int(rank.get(str(sk[j]), 0)):
			sk[j] = s0
		if pending_skills.has(str(j0)):
			pend[j] = pending_skills[str(j0)]
	hired = out
	staff_skills = sk
	pending_skills = pend


# ---------------------------------------------------------------- 알바 지원자 (홀·주방)

func candidate_spec() -> Dictionary:
	return GameData.section("staff").get("candidates", {})


func is_candidate_job(job: String) -> bool:
	return (candidate_spec().get("candidate_jobs", []) as Array).has(job)


## 특징 한 가지 (data staff.traits.일.id). 없으면 {}
func trait_spec(job: String, id: String) -> Dictionary:
	var t: Variant = ((GameData.section("staff").get("traits", {}) as Dictionary).get(job, {}) as Dictionary).get(id, {})
	return t if t is Dictionary else {}


func staff_person(job: String) -> Dictionary:
	return staff_people.get(job, {})


## "중수 · 친절함" (특징이 없으면 숙련도만)
func person_text(job: String, p: Dictionary) -> String:
	var sk := str((skill_specs().get(str(p.get("skill", "beginner")), {}) as Dictionary).get("name", ""))
	var t := trait_spec(job, str(p.get("trait", "")))
	return sk if t.is_empty() else "%s · %s" % [sk, str(t.get("name", ""))]


## 지금 날짜·평판으로 숙련도 하나 뽑기 (data staff.candidates.odds)
func roll_skill(rng: RandomNumberGenerator) -> String:
	var odds: Dictionary = candidate_spec().get("odds", {})
	var weights := {}
	var total := 0.0
	for sk in odds:
		var o: Dictionary = odds[sk]
		var w := float(o.get("base", 0.0)) + float(o.get("per_day", 0.0)) * float(day - 1) + float(o.get("per_rep", 0.0)) * maxf(reputation - float(o.get("rep_from", 0.0)), 0.0)
		w = clampf(w, float(o.get("min", 0.0)), float(o.get("max", 1.0)))
		weights[sk] = w
		total += w
	var r := rng.randf() * total
	for sk in weights:
		r -= float(weights[sk])
		if r <= 0.0:
			return str(sk)
	return "beginner"


func _random_name(rng: RandomNumberGenerator, taken: Array) -> String:
	var nm: Dictionary = GameData.section("staff").get("names", {})
	var fam: Array = nm.get("family", ["김"])
	var giv: Array = nm.get("given", ["민", "지"])
	var out := ""
	for _try in 20:
		out = str(fam[rng.randi_range(0, fam.size() - 1)]) + str(giv[rng.randi_range(0, giv.size() - 1)]) + str(giv[rng.randi_range(0, giv.size() - 1)])
		if not taken.has(out) and out.substr(1, 1) != out.substr(2, 1):
			break
	return out


## 지원자 한 명. trait "?" 면 그 일의 특징 중 하나를 아무거나
func make_person(job: String, skill: String, rng: RandomNumberGenerator, trait_id: String = "?", taken: Array = []) -> Dictionary:
	var tr := trait_id
	if tr == "?":
		var all: Array = ((GameData.section("staff").get("traits", {}) as Dictionary).get(job, {}) as Dictionary).keys()
		tr = str(all[rng.randi_range(0, all.size() - 1)]) if not all.is_empty() else ""
	var jit := float(candidate_spec().get("wage_jitter", 0.1))
	var w := float(wage_of(job, skill)) * float(trait_spec(job, tr).get("wage_mult", 1.0)) * rng.randf_range(1.0 - jit, 1.0 + jit)
	return {"name": _random_name(rng, taken), "skill": skill, "trait": tr, "wage": int(roundf(w / 1000.0) * 1000.0)}


## 오늘의 지원자 (알바 탭이 열린 역할만, 하루에 한 번 새로). force: 날이 바뀌었을 때
func refresh_candidates(force: bool = false) -> void:
	if candidates_day == day and not force:
		return
	candidates_day = day
	candidates = {}
	if not owns("monitor"):
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var taken: Array = []
	for p in staff_people.values():
		taken.append(str((p as Dictionary).get("name", "")))
	for job in candidate_spec().get("candidate_jobs", []):
		if not unlocked(staff_jobs().get(job, {})):
			continue
		var list: Array = []
		for i in int(candidate_spec().get("count", 3)):
			var p := make_person(str(job), roll_skill(rng), rng, "?", taken)
			taken.append(p["name"])
			list.append(p)
		candidates[job] = list


func _candidate_news() -> void:
	var n := 0
	var best := false
	for job in candidates:
		for p in (candidates[job] as Array):
			n += 1
			best = best or str((p as Dictionary).get("skill", "")) == "expert"
	if n > 0:
		morning_news.append("오늘의 알바 지원자 %d명이 왔어요%s (모니터 알바 탭)" % [n, " · 고수도 있어요!" if best else ""])


## 지원자 고용 (없던 일이면 내일부터 출근, 있던 일이면 내일 아침 이 사람으로 바뀜). 안 되면 이유
func hire_candidate(job: String, index: int) -> String:
	var list: Array = candidates.get(job, [])
	if index < 0 or index >= list.size():
		return "이미 다른 곳에 갔어요"
	if not unlocked(staff_jobs().get(job, {})):
		return "아직 구할 수 없어요"
	var p: Dictionary = list[index]
	list.remove_at(index)
	candidates[job] = list
	return _take_person(job, p)


func _take_person(job: String, p: Dictionary) -> String:
	if not hired.has(job) or new_hires.has(job):
		if not hired.has(job):
			hired.append(job)
			new_hires.append(job)
		staff_people[job] = p
		staff_skills[job] = str(p.get("skill", "beginner"))
		pending_people.erase(job)
		pending_skills.erase(job)
		return ""
	pending_people[job] = p
	pending_skills.erase(job)
	return ""


## 지금 사람 그대로 두기 (바꾸기로 한 것 취소)
func keep_person(job: String) -> void:
	pending_people.erase(job)


## 예전 저장: 홀·주방 알바가 사람 정보 없이 숙련도만 있으면 이름을 붙여 둠 (특징 없음)
func _migrate_people() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for job in hired:
		if is_candidate_job(str(job)) and not staff_people.has(job):
			staff_people[job] = make_person(str(job), staff_skill(str(job)), rng, "")
	for job in pending_skills.keys():
		if is_candidate_job(str(job)):
			pending_people[job] = make_person(str(job), str(pending_skills[job]), rng, "")
			pending_skills.erase(job)


func has_staff(job: String) -> bool:
	return hired.has(job)


func set_hired(job: String, on: bool) -> void:
	if on:
		hire(job, "beginner")
		return
	if on and not unlocked(staff_jobs().get(job, {})):
		return
	if on and not hired.has(job) and staff_jobs().has(job):
		hired.append(job)
		new_hires.append(job)
	elif not on:
		hired.erase(job)
		new_hires.erase(job)
		pending_skills.erase(job)
		staff_skills.erase(job)
		staff_people.erase(job)
		pending_people.erase(job)


func _spent(kind: String, amount: int) -> void:
	spent_today[kind] = int(spent_today.get(kind, 0)) + amount


## 오늘 일한 알바의 일당 (내일 아침에 나감, 오늘 새로 뽑은 알바는 빼고)
func wages_due() -> int:
	var total := 0
	for job in hired:
		if not new_hires.has(job):
			total += wage_of(job)
	return total


## 월세가 내일 아침에 나가면 그 금액, 아니면 0
func rent_due_tomorrow() -> int:
	return rent_amount() if days_to_rent <= 1 else 0


func wages_total() -> int:
	var total := 0
	for job in hired:
		total += wage_of(job)
	return total


## 하루를 마치고 일당을 낸다. 못 받은 알바는 그만둔다.
func _pay_wages() -> void:
	var paid_total := 0
	for job in hired.duplicate():
		if new_hires.has(job):
			continue
		var spec: Dictionary = staff_jobs().get(job, {})
		var wage := wage_of(job)
		if money >= wage:
			money -= wage
			paid_total += wage
		else:
			hired.erase(job)
			pending_skills.erase(job)
			staff_skills.erase(job)
			staff_people.erase(job)
			pending_people.erase(job)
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

func _res_spec() -> Dictionary:
	return GameData.section("reservations")


## 예약이 열리는 날 (모니터를 산 날 + open_after_days). 전에 산 저장 파일은 바로 열림
func res_open_day() -> int:
	if not bought_day.has("monitor"):
		return 0
	return int(bought_day["monitor"]) + int(_res_spec().get("open_after_days", 3))


func res_open() -> bool:
	return owns("monitor") and day >= res_open_day()


## 예약 선반 칸 수 (모니터를 사면 slots_start, 칸을 사면 늘어남)
func reserve_slots() -> int:
	if not owns("monitor"):
		return 0
	var n := int(_res_spec().get("slots_start", 2))
	for e in GameData.section("economy").get("equipment", []):
		if str((e as Dictionary).get("stack", "")) == "reserve_slot" and owns(str((e as Dictionary).get("id", ""))):
			n += 1
	return n


## pickup_day 날 찾으러 오는 수락한 예약들
func reservations_for(pickup_day: int) -> Array:
	return reservations.filter(func(r: Variant) -> bool:
		return int((r as Dictionary).get("day", 0)) == pickup_day and ["accepted", "ready", "done"].has(str((r as Dictionary).get("status", ""))))


## 오늘 찾으러 오는 예약 (선반에 상자가 놓임)
func todays_reservations() -> Array:
	return reservations_for(day)


func _update_reservations(delta: float) -> void:
	var rc := _res_spec()
	var now := clock_minutes()
	for r in reservations:
		match str(r.get("status", "")):
			"new":
				# 답할 때까지 남아 있음 (하루가 끝날 때까지 답이 없으면 거절)
				r["age"] = float(r.get("age", 0.0)) + delta
			"accepted", "ready":
				if int(r.get("day", 0)) == day and phase == "sales" and not bool(r.get("spawned", false)) and now >= float(r.get("pickup_min", 0)):
					r["spawned"] = true
					_spawn(r)
	if not res_open() or (phase != "prep" and phase != "sales"):
		return
	# 하루 문의 계획: 평판에 따라 몇 번, 언제(게임 시각) 올지 아침에 정함
	if _res_plan_day != day:
		_res_plan_day = day
		_res_plan = _plan_reservations()
	if _res_plan.is_empty() or clock_minutes() < float(_res_plan[0]):
		return
	_res_plan.pop_front()
	var open_n := 0
	for r in reservations:
		if str(r.get("status", "")) == "new":
			open_n += 1
	if open_n >= int(rc.get("max_open", 1)):
		return  # 앞 문의에 답(수락·거절)해야 다음 문의가 옴
	if reservations_for(day + 1).size() >= reserve_slots():
		return  # 내일 선반 칸이 다 찼으면 문의가 안 옴
	_res_seq += 1
	reservations.append(_make_offer())
	_reserve_chime()
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("alert", "딩동! 내일 예약 문의가 들어왔어요\n계산대 모니터의 예약 탭에서 수락·거절해요", 6.5)


## 오늘 예약 문의 수와 시각. 평판이 낮으면 1~3번, 높을수록 많이
func _plan_reservations() -> Array:
	var rc := GameData.section("reservations")
	var pd: Dictionary = rc.get("per_day", {})
	var lo: Array = pd.get("low", [1, 3])
	var hi: Array = pd.get("high", [4, 6])
	var from := float(pd.get("high_from", 60))
	var k := clampf((reputation - from) / maxf(100.0 - from, 1.0), 0.0, 1.0)
	var n := _rng.randi_range(roundi(lerpf(float(lo[0]), float(hi[0]), k)), roundi(lerpf(float(lo[1]), float(hi[1]), k)))
	var om: Array = rc.get("offer_minutes", [310, 1140])
	var start := maxf(float(om[0]), clock_minutes())
	var out: Array = []
	for i in n:
		out.append(_rng.randf_range(start, float(om[1])))
	out.sort()
	return out


## 예약 알림 소리: 딩동-딩동 (두 번)
func _reserve_chime() -> void:
	for k in 2:
		get_tree().create_timer(0.5 * k).timeout.connect(func() -> void:
			Sfx.play_ui(self, Sfx.tone(1175.0, 0.22, 0.35), -4.0)
			get_tree().create_timer(0.16).timeout.connect(func() -> void: Sfx.play_ui(self, Sfx.tone(880.0, 0.32, 0.35), -4.0)))


## 새 예약 문의 하나 (내일 찾으러 옴)
func _make_offer() -> Dictionary:
	var rc := _res_spec()
	var kinds: Dictionary = rc.get("kinds", {})
	var pool: Array = []
	var total := 0.0
	for k in kinds:
		var ks: Dictionary = kinds[k]
		if reputation < float(ks.get("min_reputation", 0)):
			continue
		pool.append(k)
		total += float(ks.get("chance", 0.0))
	var pick := _rng.randf() * total
	var kind := "normal"
	for k in pool:
		pick -= float((kinds[k] as Dictionary).get("chance", 0.0))
		if pick <= 0.0:
			kind = k
			break
	var ks: Dictionary = kinds.get(kind, {})
	var cnt: Array = ks.get("count", [3, 8])
	# 평판이 오를수록 주문 개수도 늘어남 (count_grow: 평판 100 에서 최대 개수 배율)
	var grow := lerpf(1.0, float(rc.get("count_grow", 1.6)), clampf((reputation - 50.0) / 50.0, 0.0, 1.0))
	var count := mini(_rng.randi_range(int(cnt[0]), roundi(float(cnt[1]) * grow)), int(GameData.section("process").get("bowl_max_pieces", 20)))
	var names: Array = rc.get("names", ["김"])
	var name := "%s○○ 님" % str(names[_rng.randi_range(0, names.size() - 1)])
	if kind == "group":
		var gn: Array = rc.get("group_names", ["단체"])
		name = str(gn[_rng.randi_range(0, gn.size() - 1)])
	# 가진 레시피 중에서 (플레인이 절반쯤, 나머지는 산 레시피 중 아무거나)
	var recipe := PRODUCT
	var others: Array = sale_kinds().filter(func(k: Variant) -> bool: return str(k) != PRODUCT)
	if not others.is_empty() and _rng.randf() < float(rc.get("special_chance", 0.5)):
		recipe = str(others[_rng.randi_range(0, others.size() - 1)])
	var request := ""
	if kind == "custom" or (kind == "group" and _rng.randf() < float(ks.get("request_chance", 0.0))):
		var reqs: Array = (rc.get("requests", {}) as Dictionary).keys()
		request = str(reqs[_rng.randi_range(0, reqs.size() - 1)])
	var pm: Array = rc.get("pickup_minutes", [600, 1140])
	return {"id": _res_seq, "kind": kind, "name": name, "count": count, "recipe": recipe, "request": request,
		"pickup_min": snappedf(_rng.randf_range(float(pm[0]), float(pm[1])), 30.0), "day": day + 1,
		"status": "new", "age": 0.0, "breads": [], "spawned": false}


func reservation(id: int) -> Dictionary:
	for r in reservations:
		if int(r.get("id", 0)) == id:
			return r
	return {}


func res_kind_name(r: Dictionary) -> String:
	return str(((_res_spec().get("kinds", {}) as Dictionary).get(str(r.get("kind", "normal")), {}) as Dictionary).get("name", "일반"))


func res_request_text(r: Dictionary) -> String:
	var req := str(r.get("request", ""))
	if req == "":
		return "기본 맛"
	return str(((_res_spec().get("requests", {}) as Dictionary).get(req, {}) as Dictionary).get("text", req))


func res_adjust(r: Dictionary) -> Dictionary:
	var req := str(r.get("request", ""))
	return ((((_res_spec().get("requests", {}) as Dictionary).get(req, {}) as Dictionary).get("adjust", {})) as Dictionary).duplicate()


## 이름표 한 줄: "김○○ 님 · 8개 · 덜 짜게 · 14:00"
func res_label(r: Dictionary) -> String:
	return "%s · %d개 · %s · %s" % [str(r.get("name", "")), int(r.get("count", 0)), res_request_text(r), time_text(float(r.get("pickup_min", 0)))]


## 레시피 종이에서 고를 때 넘기는 정보
func res_make_info(r: Dictionary) -> Dictionary:
	return {"id": int(r.get("id", 0)), "label": "%s · %s" % [str(r.get("name", "")), res_request_text(r)],
		"count": int(r.get("count", 0)), "recipe": str(r.get("recipe", PRODUCT)), "adjust": res_adjust(r)}


## 받을 값: 빵 값 × 개수 (단체는 price_mult 배), 맞춤 맛을 맞췄으면 팁
func reservation_total(r: Dictionary) -> int:
	var ks: Dictionary = (_res_spec().get("kinds", {}) as Dictionary).get(str(r.get("kind", "normal")), {})
	var one := price_for(str(r.get("recipe", PRODUCT)))
	var base := float(one * int(r.get("count", 0))) * float(ks.get("price_mult", 1.0))
	var tip := 0.0
	if str(r.get("request", "")) != "" and res_matched(r):
		tip = base * float(ks.get("tip_percent", 0)) / 100.0
	return int(roundf((base + tip) / 100.0) * 100.0)


## 맛 요청을 맞췄는지: 담은 빵의 밀가루 대비 소금·설탕 비율이 기본 배합 × 요청 배율에 가까운지
func res_matched(r: Dictionary) -> bool:
	var adj := res_adjust(r)
	if adj.is_empty():
		return true
	var breads: Array = r.get("breads", [])
	if breads.is_empty():
		return false
	var base: Dictionary = GameData.recipe(str(r.get("recipe", PRODUCT))).get("ingredients", {})
	var tol := float(_res_spec().get("match_percent", 12)) / 100.0
	var ok := 0
	for b in breads:
		var details: Dictionary = ((b as Dictionary).get("measure_result", {}) as Dictionary).get("details", {})
		var flour := float((details.get("flour", {}) as Dictionary).get("actual", 0.0))
		var good := flour > 0.0
		for id in adj:
			var actual := float((details.get(id, {}) as Dictionary).get("actual", 0.0))
			var want := float(base.get(id, 0.0)) / maxf(float(base.get("flour", 1.0)), 1.0) * float(adj[id])
			# 정수 g 로 반올림한 만큼(0.6 g)은 봐준다
			if flour <= 0.0 or absf(actual - want * flour) > maxf(want * flour * tol, 0.6):
				good = false
		if good:
			ok += 1
	return ok * 2 >= breads.size()


## 모니터에서 수락·거절. 안 되면 이유
func answer_reservation(id: int, accept: bool) -> String:
	var r := reservation(id)
	if r.is_empty() or str(r.get("status", "")) != "new":
		return ""
	if accept and reservations_for(int(r.get("day", day + 1))).size() >= reserve_slots():
		return "예약 선반 칸이 다 찼어요 (정산 화면 기구 사기에서 칸을 늘려요)"
	r["status"] = "accepted" if accept else "declined"
	get_tree().call_group("tutorial", "on_event", "res_answer")
	return ""


## 모니터 튜토리얼: 답할 문의가 없으면 하나 바로 보낸다 (알림 소리·자막도)
func tutorial_offer() -> void:
	for r in reservations:
		if str(r.get("status", "")) == "new":
			return
	_res_seq += 1
	reservations.append(_make_offer())
	_reserve_chime()


## 예약 상자에 빵을 담았을 때 (reserve_box_logic.gd). 다 차면 ready
func res_add_bread(id: int, info: Dictionary) -> void:
	var r := reservation(id)
	if r.is_empty():
		return
	(r["breads"] as Array).append(info)
	if (r["breads"] as Array).size() >= int(r.get("count", 0)) and str(r.get("status", "")) == "accepted":
		r["status"] = "ready"


## 예약 손님이 계산을 마쳤을 때: 맞춤 성공이면 단골(평판), 단체면 평판 보너스
func _res_paid(r: Dictionary, score: float = 70.0) -> void:
	var ks: Dictionary = (_res_spec().get("kinds", {}) as Dictionary).get(str(r.get("kind", "normal")), {})
	var bonus := float(ks.get("rep_bonus", 0.0))
	var note := ""
	# 받은 빵이 마음에 들면 평판 ↑ + 팁, 그저 그러면 조금 ↑, 별로면 ↓
	var fb: Dictionary = _res_spec().get("feedback", {})
	if score >= float(fb.get("liked_from", 75.0)):
		bonus += float(fb.get("liked_rep", 3.0))
		var tip := roundi(float(reservation_total(r)) * float(fb.get("tip_percent", 10.0)) / 100.0 / 100.0) * 100
		if tip > 0:
			money += tip
			revenue_today += tip
			tips_today += tip
		note = "예약 손님이 아주 좋아해요! 팁 %s원" % Props.money_text(tip)
	elif score >= float(fb.get("okay_from", 50.0)):
		bonus += float(fb.get("okay_rep", 1.0))
	else:
		bonus += float(fb.get("bad_rep", -4.0))
		note = "예약 손님이 빵이 별로래요 · 평판이 떨어졌어요"
	if str(r.get("request", "")) != "":
		if res_matched(r):
			bonus += float(ks.get("regular_rep", 0.0))
			note = "맛 요청을 맞췄어요! 팁 포함 · 단골이 늘어요"
		else:
			note = "맛 요청(%s)을 못 맞췄어요" % res_request_text(r)
	if bonus != 0.0:
		reputation = clampf(reputation + bonus, 0.0, 100.0)
	if note != "":
		_toast(note, 4.0)


## 하루를 마칠 때: 오늘 예약 중 못 건넨 것은 실패, 하루 동안 답 안 한 문의는 거절
func _close_reservations() -> void:
	for r in reservations:
		var st := str(r.get("status", ""))
		if st == "new":
			r["status"] = "expired"  # 모니터에 "하루 동안 답이 없어 거절됨"
		elif int(r.get("day", 0)) <= day and (st == "accepted" or st == "ready"):
			r["status"] = "failed"
			add_reputation(float(_res_spec().get("fail_score", 0)))


## 다음 날로 넘어갈 때: 내일(이제 오늘) 예약만 남긴다. 못 건넨 상자에 빵이 담겨 있으면 "남은 상자"로 선반에 남김 (빵 상하기)
## 다음 날로 넘어갈 때: 내일(이제 오늘) 예약만 남긴다
func _carry_reservations() -> void:
	for r in reservations:
		if ["failed", "ready", "accepted"].has(str(r.get("status", ""))) and int(r.get("day", 0)) < day and not (r.get("breads", []) as Array).is_empty():
			r["status"] = "leftover"
	reservations = reservations.filter(func(r: Variant) -> bool:
		var st := str((r as Dictionary).get("status", ""))
		return st == "leftover" or (st == "accepted" and int((r as Dictionary).get("day", 0)) >= day))
	for r in reservations:
		if str(r.get("status", "")) == "accepted":
			r["spawned"] = false
			r["breads"] = []


## 남은 예약 상자 (어제 못 건넨 상자, 빵이 상해 감)
func leftover_boxes() -> Array:
	return reservations.filter(func(r: Variant) -> bool: return str((r as Dictionary).get("status", "")) == "leftover")


## 상자를 쓰레기통에 버렸을 때
func discard_reservation(id: int) -> void:
	var r := reservation(id)
	if r.is_empty():
		return
	if str(r.get("status", "")) == "leftover":
		reservations.erase(r)
	elif ["accepted", "ready"].has(str(r.get("status", ""))):
		r["breads"] = []
		r["status"] = "accepted"
		_toast("예약 상자를 버렸어요. 손님이 오기 전에 다시 담아야 해요 (빈 상자는 아침에 다시 생겨요)", 4.0)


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
	for rid in GameData.recipe_ids():
		if int(GameData.recipe(rid).get("unlock_day", 1)) == day and day > 1 and not owns_recipe(rid):
			morning_news.append("새 레시피가 나왔어요: %s (계산대 컴퓨터 레시피 탭에서 살 수 있어요)" % str(GameData.recipe(rid).get("name", rid)))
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
	_spent("포장", cost)
	bags += int(_bag_spec().get("pack", 0))
	return true


## 출입문을 닫아 하루를 마감할 수 있는지. 안 되면 이유, 되면 ""
func close_door_reason() -> String:
	if net_guest:
		return "하루 마감은 방장이 해요"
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


# ---------------------------------------------------------------- 청소

## 아침: 기구 몇 개에 얼룩 (data cleaning.random_targets, random_count)
## 하루 동안 조금씩: 기구 하나에 얼룩을 조금 (같은 기구면 진해짐), 가끔 주방 바닥에도
func _soil_random() -> void:
	var cl := GameData.section("cleaning")
	var targets: Dictionary = cl.get("random_targets", {})
	var ids: Array = []
	for id in targets:
		if get_parent().get_node_or_null(id) != null and not bool((targets[id] as Dictionary).get("use_only", false)):
			ids.append(id)
	var am: Array = cl.get("random_amount", [0.3, 0.6])
	if not ids.is_empty():
		var id: String = ids[_rng.randi_range(0, ids.size() - 1)]
		var tg: Dictionary = targets[id]
		var ar: Array = tg.get("area", [0.3, 0.3])
		# 곳마다 더러워지는 빠르기 (scale: 1 = 보통, 작을수록 천천히)
		var amount := _rng.randf_range(float(am[0]), float(am[1])) * float(tg.get("scale", 1.0))
		if bool(tg.get("hall", false)):
			amount *= float(cl.get("hall_idle_scale", 0.3))  # 홀은 손님이 드나들 때 주로 더러워짐 (아래 _soil_hall_by_customer)
		DirtScript.soil_fixture(get_tree(), id, str(tg.get("kind", "fixture")), str(tg.get("label", _fixture_name(id) + " 얼룩")), amount, Vector2(float(ar[0]), float(ar[1])), _target_offset(tg))
	if _rng.randf() < float(cl.get("kitchen_floor_chance", 0.35)):
		var fa: Array = cl.get("kitchen_floor_area", [[-2.3, -1.3], [2.3, 1.6]])
		DirtScript.floor_spot(get_tree(), Vector3(_rng.randf_range(float(fa[0][0]), float(fa[1][0])), 0.0, _rng.randf_range(float(fa[0][1]), float(fa[1][1]))), _rng.randf_range(float(am[0]), float(am[1])) * float(cl.get("kitchen_floor_scale", 1.0)))


## 손님이 들어올 때: hall_per_customer 확률로 홀 기구(진열대·계산대·커피 머신) 하나에 얼룩 조금.
## 손님이 많이 드나들수록 홀이 빨리 더러워진다.
func _soil_hall_by_customer() -> void:
	var cl := GameData.section("cleaning")
	if _rng.randf() >= float(cl.get("hall_per_customer", 0.15)):
		return
	var targets: Dictionary = cl.get("random_targets", {})
	var ids: Array = []
	for id in targets:
		if bool((targets[id] as Dictionary).get("hall", false)) and not bool((targets[id] as Dictionary).get("use_only", false)) and get_parent().get_node_or_null(id) != null:
			ids.append(id)
	if ids.is_empty():
		return
	var id: String = ids[_rng.randi_range(0, ids.size() - 1)]
	var tg: Dictionary = targets[id]
	var am: Array = cl.get("random_amount", [0.3, 0.6])
	var ar: Array = tg.get("area", [0.3, 0.3])
	DirtScript.soil_fixture(get_tree(), id, str(tg.get("kind", "fixture")), str(tg.get("label", _fixture_name(id) + " 얼룩")), _rng.randf_range(float(am[0]), float(am[1])) * float(tg.get("scale", 1.0)), Vector2(float(ar[0]), float(ar[1])), _target_offset(tg))


## random_targets 의 offset [x, z]: 윗면 가운데에서 얼룩이 생기는 자리까지 (기구 기준)
static func _target_offset(tg: Dictionary) -> Vector2:
	var o: Array = tg.get("offset", [0.0, 0.0])
	return Vector2(float(o[0]), float(o[1]))


func _fixture_name(id: String) -> String:
	for f in GameData.list("fixtures"):
		if str(f.get("id", "")) == id:
			return str(f.get("name", id))
	return id


## 지금 남은 얼룩 수
func dirty_count() -> int:
	var n := 0
	for k in DirtScript.dirty_summary(get_tree()).values():
		n += int(k)
	return n


## 문을 닫을 때: 안 치운 곳마다 평판이 조금 깎인다
func _cleaning_penalty() -> void:
	var cl := GameData.section("cleaning")
	var summary := DirtScript.dirty_summary(get_tree())
	cleaning_penalty = 0.0
	cleaning_note = ""
	if summary.is_empty():
		return
	var parts: Array = []
	var n := 0
	for label in summary:
		n += int(summary[label])
		parts.append("%s %d" % [label, int(summary[label])] if int(summary[label]) > 1 else str(label))
	cleaning_penalty = minf(float(n) * float(cl.get("penalty_per_place", 0.6)), float(cl.get("penalty_max", 4.0)))
	reputation = clampf(reputation - cleaning_penalty, 0.0, 100.0)
	cleaning_note = "어제 청소 안 하고 닫은 곳: %s · 평판 -%.2f" % [", ".join(parts), cleaning_penalty / 20.0]


# ---------------------------------------------------------------- 레시피 (계산대 컴퓨터 레시피 탭)

func recipe_price(id: String) -> int:
	return int(GameData.recipe(id).get("price", 0))


func owns_recipe(id: String) -> bool:
	if id == "":
		return true
	return recipe_price(id) <= 0 or recipes_owned.has(id)


## 나온 날(unlock_day)이 지났는지
func recipe_released(id: String) -> bool:
	return day >= int(GameData.recipe(id).get("unlock_day", 1))


## 새로 나왔는데 아직 안 산 레시피 (NEW 표시)
func recipe_is_new(id: String) -> bool:
	return recipe_released(id) and not owns_recipe(id)


func new_recipe_count() -> int:
	var n := 0
	for id in GameData.recipe_ids():
		if recipe_is_new(id):
			n += 1
	return n


## 레시피 사기. 안 되면 이유, 되면 ""
func buy_recipe(id: String) -> String:
	if owns_recipe(id):
		return "이미 가진 레시피예요"
	if not recipe_released(id):
		return "%d일차에 나와요" % int(GameData.recipe(id).get("unlock_day", 1))
	var cost := recipe_price(id)
	if money < cost:
		return "돈이 모자라요"
	money -= cost
	_spent("레시피", cost)
	recipes_owned.append(id)
	_update_hud()
	# 레시피에 쓰는 재료 도구(치즈 등)를 바로 놓는다
	get_parent().call("spawn_recipe_items")
	refresh_price_tags.call_deferred()
	return ""


## 이 재료(발주)를 지금 살 수 있는지: 레시피에 딸린 재료는 레시피를 가져야
func supply_available(id: String) -> bool:
	var need := str((supplies().get(id, {}) as Dictionary).get("recipe", ""))
	return need == "" or owns_recipe(need)


# ---------------------------------------------------------------- 남은 빵 (빵 상하기)

const PanScript := preload("res://scripts/pan_item.gd")


static func _xf_arr(t: Transform3D) -> Array:
	var q := t.basis.get_rotation_quaternion()
	return [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w]


static func _arr_xf(a: Array) -> Transform3D:
	if a.size() < 7:
		return Transform3D.IDENTITY
	return Transform3D(Basis(Quaternion(float(a[3]), float(a[4]), float(a[5]), float(a[6]))), Vector3(float(a[0]), float(a[1]), float(a[2])))


## 하루를 마칠 때: 남은 빵의 자리(진열대 칸·철판 위·그 밖)를 기억한다. 남은 빵 수
func _collect_leftovers() -> int:
	leftover_breads.clear()
	var disp := display()
	var on_display := {}
	if disp != null:
		var slots: Array = disp.get("slots")
		for i in slots.size():
			if slots[i] != null and is_instance_valid(slots[i]):
				on_display[slots[i]] = i
	var on_pan := {}
	var pan_gap := {}
	for node in get_tree().get_nodes_in_group("items"):
		if node is PanScript:
			var carried := (node as PanScript).carried_items()
			for b in (node as PanScript).items_on_top():
				# 실은 철판이 먼저, 아니면 바로 아래 철판 (선반 칸이 가까워 두 철판에 걸칠 수 있음)
				var gap := -1.0 if carried.has(b) else absf((b as Node3D).global_position.y - (node as Node3D).global_position.y)
				if not pan_gap.has(b) or gap < float(pan_gap[b]):
					pan_gap[b] = gap
					on_pan[b] = node
	for node in get_tree().get_nodes_in_group("items"):
		if not (node is DoughScript) or not (node as DoughScript).is_bread() or node.is_queued_for_deletion():
			continue
		var b := node as DoughScript
		var e := {"bread": b.save_data()}
		if on_display.has(b):
			e["place"] = "display"
			e["slot"] = int(on_display[b])
		elif on_pan.has(b):
			var pan := on_pan[b] as Node3D
			e["place"] = "pan"
			e["pan"] = str(pan.name)
			e["xf"] = _xf_arr(pan.global_transform.affine_inverse() * b.global_transform)
		else:
			e["place"] = "world"
			e["xf"] = _xf_arr(b.global_transform)
		leftover_breads.append(e)
	return leftover_breads.size()


## 아침: 어제 남은 빵을 그 자리에 되살린다 (구운 지 며칠인지에 따라 딱딱·곰팡이)
func _restore_leftovers() -> void:
	if leftover_breads.is_empty():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var main := get_tree().current_scene
	var disp := display()
	var stale := 0
	var moldy := 0
	for e in leftover_breads:
		var d: Dictionary = e.get("bread", {})
		var age := maxi(day - int(d.get("bake_day", day)), 0)
		var place := str(e.get("place", "world"))
		var xf := _arr_xf(e.get("xf", []))
		var pan := main.get_node_or_null(str(e.get("pan", ""))) as Node3D if place == "pan" else null
		if pan != null:
			xf = pan.global_transform * xf
			xf.origin.y += 0.005
		var b := DoughScript.restore(main, d, xf, age)
		if place == "display" and disp != null:
			disp.call("place_at", b, int(e.get("slot", 0)))
		elif pan != null and pan.has_method("carry"):
			pan.call("carry", b)
		if b.is_moldy():
			moldy += 1
		elif b.is_stale():
			stale += 1
	leftover_breads.clear()
	var note := ""
	if moldy > 0:
		note = "어제 남은 빵 %d개가 상했어요 · 쓰레기통에 버려요 (진열대에 있으면 손님이 보고 실망해요 · 청소부는 진열대 말고 나머지를 버려 줘요)" % moldy
	if stale > 0:
		note = ("어제 남은 빵 %d개가 딱딱해졌어요 · 팔면 평판이 깎여요" % stale) + ("\n" + note if note != "" else "")
	if note != "":
		_toast(note, 7.0)


## 진열대에 곰팡이 핀 빵이 있는지 (손님이 보고 그냥 나감)
func display_has_mold() -> bool:
	var disp := display()
	if disp == null:
		return false
	for b in disp.get("slots"):
		if b != null and is_instance_valid(b) and (b as DoughScript).is_moldy():
			return true
	return false


# ---------------------------------------------------------------- 가게 밖으로 나간 물건

## 이 점이 가게 안(주방·홀)인지
func _inside_shop(p: Vector3) -> bool:
	var room := GameData.section("room")
	var hall := GameData.section("hall")
	var rw := float(room.get("width", 6.0)) * 0.5 - 0.02
	var rd := float(room.get("depth", 5.0)) * 0.5 - 0.02
	if p.y < -0.3 or p.y > float(room.get("height", 2.8)):
		return false
	if absf(p.x) <= rw and absf(p.z) <= rd:
		return true
	if hall.is_empty():
		return false
	var hc := GameData.vec3(hall.get("center"), Vector3(0, 0, 4.9))
	return absf(p.x - hc.x) <= float(hall.get("width", 6.0)) * 0.5 - 0.02 \
		and p.z >= hc.z - float(hall.get("depth", 4.4)) * 0.5 - 0.2 and p.z <= hc.z + float(hall.get("depth", 4.4)) * 0.5 - 0.02


## 창밖·문밖으로 나가거나 바닥 밑으로 빠진 물건을 안으로 들여 놓는다 (제자리가 있으면 제자리, 없으면 작업대 위)
func _bring_back_outside_items() -> void:
	var brought := 0
	for n in get_tree().get_nodes_in_group("items"):
		var it := n as RigidBody3D
		if it == null or bool(it.get("is_held")) or it.get("holder") != null or it.is_queued_for_deletion():
			continue
		if it.freeze and it.collision_layer == 2:
			continue  # 철판에 실린 것 (철판을 따라감)
		if _inside_shop(it.global_position):
			continue
		it.linear_velocity = Vector3.ZERO
		it.angular_velocity = Vector3.ZERO
		if bool(it.get("has_home")):
			it.global_transform = it.get("home_transform")
		else:
			var bench := Vector3(-0.6, 0.95, -2.0)
			for f in GameData.list("fixtures"):
				if str((f as Dictionary).get("id", "")) == "workbench":
					var fp := GameData.vec3((f as Dictionary).get("position"))
					var fsz := GameData.vec3((f as Dictionary).get("size"))
					bench = fp + Vector3(_rng.randf_range(-0.3, 0.3), fsz.y * 0.5 + 0.06, 0.1)
			it.global_transform = Transform3D(Basis.IDENTITY, bench)
		brought += 1
	if brought > 0:
		_toast("가게 밖으로 나간 물건은 안으로 들여 놨어요", 2.5)


# ---------------------------------------------------------------- 멀티 (들어온 사람)

func _guest_process(delta: float) -> void:
	_guard_t -= delta
	Sfx.warm_step()
	if _guard_t <= 0.0:
		_guard_t = 0.25
		_bring_back_outside_items()
	_hud_timer -= delta
	if _hud_timer <= 0.0:
		_hud_timer = 0.5
		_update_hud()


## 방장이 보낸 가게 상태 (시각·영업·돈·평판·판 개수)
func apply_net_state(sh: Dictionary) -> void:
	day = int(sh.get("day", day))
	phase = str(sh.get("phase", phase))
	phase_time = float(sh.get("pt", phase_time))
	money = int(sh.get("money", money))
	reputation = float(sh.get("rep", reputation))
	sold_today = int(sh.get("sold", sold_today))
	revenue_today = int(sh.get("rev", revenue_today))
	bags = int(sh.get("bags", bags))
	var sk: Variant = sh.get("sk", {})
	if sk is Dictionary:
		sold_kinds = sk
	var open := bool(sh.get("open", is_open))
	if open != is_open:
		is_open = open
		_apply_open_look(open, true)
		_update_hud()
