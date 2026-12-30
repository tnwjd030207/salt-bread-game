extends "res://scripts/fixture_logic.gd"
## 벽에 붙인 레시피 종이 (한 장). 클릭하면 화면 가운데에 크게 보여 주고, 위쪽 탭으로 가진 레시피를 고르며
## (+/- 로 만들 개수를 바꿈, 레시피마다 따로 기억), 닫기·Esc·바깥 클릭으로 닫는다.
## 고른 레시피와 개수가 벽 종이 글씨·계량 기준(새로 채우는 볼)이 된다.

const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")

var recipe_id := ""  ## 맵 data 의 recipe (안 씀: 지금은 GameData.selected_id() 를 따른다)


func _ready() -> void:
	add_to_group("recipe_sheet")
	refresh.call_deferred()


func current_id() -> String:
	return GameData.selected_id()


## 종이에 쓸 레시피 id ("" = 고른 예약 주문 배합)
func _paper_id() -> String:
	return "" if not GameData.selected_res.is_empty() else current_id()


## 오늘 예약 중 아직 상자가 안 찬 것 [[id, 글], ...]
func res_choices() -> Array:
	var shop := get_tree().get_first_node_in_group("shop")
	var out: Array = []
	if shop == null:
		return out
	for r in shop.call("todays_reservations"):
		if str((r as Dictionary).get("status", "")) == "accepted":
			out.append([int(r.get("id", 0)), "%s %d개 · %s" % [str(r.get("name", "")), int(r.get("count", 0)), str(shop.call("res_request_text", r))]])
	return out


## 예약 주문으로 만들기 (id < 0 이면 보통 배합으로)
func select_res(id: int) -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	GameData.selected_res = {}
	if id >= 0 and shop != null:
		var r: Dictionary = shop.call("reservation", id)
		if not r.is_empty():
			GameData.selected_res = shop.call("res_make_info", r)
	refresh()


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 크게 보기 · 레시피 고르기 · 만들 개수 바꾸기" if held == null else ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("show_recipe", current_id())
		Sfx.play_at(self, Sfx.paper(), -6.0)
	get_tree().call_group("tutorial", "on_event", "recipe")
	return {}


## 크게 보기 위쪽 탭: 가진 레시피들 [[id, 이름], ...]
func tabs() -> Array:
	var shop := get_tree().get_first_node_in_group("shop")
	var out: Array = []
	for id in GameData.recipe_ids():
		if shop == null or bool(shop.call("owns_recipe", id)):
			out.append([id, str(GameData.recipe(id).get("name", id))])
	return out


func select(id: String) -> void:
	GameData.selected_recipe = id
	GameData.selected_res = {}
	refresh()


## 크게 보기 화면에 쓸 글 (제목, 재료 줄, 만드는 순서, 메모)
func paper_text() -> Dictionary:
	var id := _paper_id()
	var lines := Props.recipe_lines(id)
	var split := lines.find("")
	return {
		"title": Props.recipe_title(id),
		"ingredients": "\n".join(lines.slice(0, split if split >= 0 else lines.size())),
		"steps": "\n".join(lines.slice(split + 1)) if split >= 0 else "",
		"note": Props.recipe_note(id),
	}


## 만들 개수를 step 만큼 바꾼다 (레시피의 min/max 안에서, 레시피마다 따로)
func change_pieces(step: int) -> void:
	if not GameData.selected_res.is_empty():
		return  # 예약은 주문 개수 그대로
	var recipe: Dictionary = GameData.current_recipe()
	var n := clampi(GameData.pieces(recipe) + step, int(recipe.get("min_pieces", 2)), GameData.max_pieces(recipe))
	GameData.recipe_pieces_by[current_id()] = n
	refresh()


func refresh() -> void:
	var model := get_parent().get_node_or_null("Model")
	if model != null:
		Props.fill_recipe_sheet(model, _paper_id())


## 재고가 모자란 재료 이름들 (크게 보기 화면에 경고로 보여 줌)
func short_items() -> PackedStringArray:
	var out := PackedStringArray()
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null:
		return out
	var recipe: Dictionary = GameData.current_recipe()
	var targets := GameData.recipe_targets(recipe)
	if recipe.has("cheese_per_piece"):
		targets["cheese"] = float(recipe.get("cheese_per_piece", 10)) * GameData.pieces(recipe)
	var supplies: Dictionary = shop.call("supplies")
	var names := GameData.section("ingredients")
	for id in targets:
		if supplies.has(id) and float(shop.call("stock_g", id)) < float(targets[id]):
			out.append(str((names.get(id, {}) as Dictionary).get("name", id)))
	return out
