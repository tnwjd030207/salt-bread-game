extends "res://scripts/fixture_logic.gd"
## 벽에 붙인 레시피 종이. 클릭하면 화면 가운데에 크게 보여 주고, 다시 클릭하면 닫는다.

const Props := preload("res://scripts/props.gd")

var recipe_id := ""


func get_action(held: Object, _hit_pos: Vector3) -> String:
	return "클릭: 크게 보기" if held == null else ""


func interact(held: Object, _hit_pos: Vector3) -> Dictionary:
	if held != null:
		return {}
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null:
		var text := "\n".join(Props.recipe_lines(recipe_id)) + "\n\n" + Props.recipe_note(recipe_id)
		hud.call("show_paper", Props.recipe_title(recipe_id), text)
	return {}
