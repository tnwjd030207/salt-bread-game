extends "res://scripts/fixture_logic.gd"
## 벽에 붙인 레시피 종이. 클릭하면 화면 가운데에 크게 보여 주고 (+/- 로 만들 개수를 바꿈),
## 닫기·Esc·바깥 클릭으로 닫는다. 개수를 바꾸면 벽 종이 글씨와 계량 기준이 같이 바뀐다.

const Props := preload("res://scripts/props.gd")
const Sfx := preload("res://scripts/sfx.gd")

var recipe_id := ""


func _ready() -> void:
	add_to_group("recipe_sheet")


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 크게 보기 · 만들 개수 바꾸기" if held == null else ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		hud.call("show_recipe", recipe_id)
		Sfx.play_at(self, Sfx.paper(), -6.0)
	get_tree().call_group("tutorial", "on_event", "recipe")
	return {}


## 크게 보기 화면에 쓸 글 (제목, 재료 줄, 만드는 순서, 메모)
func paper_text() -> Dictionary:
	var lines := Props.recipe_lines(recipe_id)
	var split := lines.find("")
	return {
		"title": Props.recipe_title(recipe_id),
		"ingredients": "\n".join(lines.slice(0, split if split >= 0 else lines.size())),
		"steps": "\n".join(lines.slice(split + 1)) if split >= 0 else "",
		"note": Props.recipe_note(recipe_id),
	}


## 만들 개수를 step 만큼 바꾼다 (레시피의 min/max 안에서)
func change_pieces(step: int) -> void:
	var recipe: Dictionary = GameData.section("recipes").get(recipe_id, {})
	var n := clampi(GameData.pieces(recipe) + step, int(recipe.get("min_pieces", 2)), int(recipe.get("max_pieces", 24)))
	GameData.recipe_pieces = n
	refresh()


func refresh() -> void:
	var model := get_parent().get_node_or_null("Model")
	if model != null:
		Props.fill_recipe_sheet(model, recipe_id)


## 재고가 모자란 재료 이름들 (크게 보기 화면에 경고로 보여 줌)
func short_items() -> PackedStringArray:
	var out := PackedStringArray()
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null:
		return out
	var recipe: Dictionary = GameData.section("recipes").get(recipe_id, {})
	var targets := GameData.recipe_targets(recipe)
	var supplies: Dictionary = shop.call("supplies")
	var names := GameData.section("ingredients")
	for id in targets:
		if supplies.has(id) and float(shop.call("stock_g", id)) < float(targets[id]):
			out.append(str((names.get(id, {}) as Dictionary).get("name", id)))
	return out
