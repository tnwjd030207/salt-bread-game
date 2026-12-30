extends Node
## 자동 로드(GameData). 게임 수치는 모두 data/game_data.json 에서 읽는다.

const DATA_PATH := "res://data/game_data.json"

var data: Dictionary = {}


func _init() -> void:
	reload()


func reload() -> void:
	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	if file == null:
		push_error("데이터 파일을 열 수 없음: %s" % DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		data = parsed
	else:
		push_error("데이터 파일 JSON 형식 오류: %s" % DATA_PATH)


func section(key: String) -> Dictionary:
	var value: Variant = data.get(key, {})
	if value is Dictionary:
		return value
	return {}


func list(key: String) -> Array:
	var value: Variant = data.get(key, [])
	if value is Array:
		return value
	return []


static func vec3(value: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


static func color(value: Variant, fallback: Color = Color.WHITE) -> Color:
	if value is String:
		return Color.html(value)
	return fallback


# ---------------------------------------------------------------- 오늘 만들 개수 (레시피 종이에서 +/- 로 바꿈)

## 0 이면 레시피에 적힌 기본 개수. shop.gd 가 저장·불러오기 한다.
var recipe_pieces := 0


func current_recipe() -> Dictionary:
	var id := str(section("process").get("recipe", ""))
	var r: Variant = section("recipes").get(id, {})
	return r if r is Dictionary else {}


## 지금 만들 개수
func pieces(recipe: Dictionary = {}) -> int:
	var r := recipe if not recipe.is_empty() else current_recipe()
	var base := int(r.get("pieces", 12))
	if recipe_pieces <= 0:
		return base
	return clampi(recipe_pieces, int(r.get("min_pieces", 2)), int(r.get("max_pieces", 24)))


## 개수에 맞춘 재료 그램 (정수 g 로 반올림, 최소 1 g). 계량 점수도 이 값으로 매긴다.
func recipe_targets(recipe: Dictionary = {}) -> Dictionary:
	var r := recipe if not recipe.is_empty() else current_recipe()
	var base: Dictionary = r.get("ingredients", {})
	var k := float(pieces(r)) / maxf(float(r.get("pieces", 12)), 1.0)
	var out := {}
	for id in base:
		out[id] = maxf(1.0, roundf(float(base[id]) * k))
	return out
