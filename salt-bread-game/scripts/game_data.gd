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

## 레시피마다 만들 개수 {레시피 id: 개수}. 없으면 레시피에 적힌 기본 개수. shop.gd 가 저장·불러오기 한다.
var recipe_pieces_by: Dictionary = {}
## 지금 고른 레시피 (레시피 종이 크게 보기의 탭). "" 이면 process.recipe
var selected_recipe := ""
## 레시피 종이에서 고른 예약 주문 (비었으면 보통 배합). {id, label, count, recipe, adjust}
## 고르면 그 주문의 레시피·개수·맛 조절(맞춤·단체만)로 새 볼을 채운다.
var selected_res: Dictionary = {}


func selected_id() -> String:
	if selected_recipe != "" and section("recipes").has(selected_recipe):
		return selected_recipe
	return str(section("process").get("recipe", ""))


## 레시피 하나 (base 가 있으면 그 레시피의 재료·개수를 물려받고 덮어씀). "id" 가 붙어 나온다.
func recipe(id: String) -> Dictionary:
	var all := section("recipes")
	var own: Variant = all.get(id, {})
	if not (own is Dictionary):
		return {}
	var out := {}
	var base_id := str((own as Dictionary).get("base", ""))
	if base_id != "" and base_id != id and all.get(base_id) is Dictionary:
		out = (all[base_id] as Dictionary).duplicate(true)
	for k in own:
		out[k] = own[k]
	out["id"] = id
	return out


## 파는 빵 레시피 id 들 (data 순서)
func recipe_ids() -> Array:
	var out: Array = []
	for k in section("recipes"):
		if not str(k).begins_with("_"):
			out.append(str(k))
	return out


func current_recipe() -> Dictionary:
	if not selected_res.is_empty():
		return with_res(recipe(str(selected_res.get("recipe", selected_id()))), selected_res)
	return recipe(selected_id())


## 예약 주문에 맞춘 레시피: 개수를 주문 개수로, 맛 요청(adjust)을 재료 배율로
func with_res(r: Dictionary, res: Dictionary) -> Dictionary:
	var out := r.duplicate(true)
	out["fixed_pieces"] = int(res.get("count", 0))
	out["adjust"] = (res.get("adjust", {}) as Dictionary).duplicate()
	out["res_label"] = str(res.get("label", ""))
	return out


## 지금 만들 개수
func pieces(rec: Dictionary = {}) -> int:
	var r := rec if not rec.is_empty() else current_recipe()
	if int(r.get("fixed_pieces", 0)) > 0:
		return int(r["fixed_pieces"])
	var base := int(r.get("pieces", 12))
	var n := int(recipe_pieces_by.get(str(r.get("id", selected_id())), 0))
	if n <= 0:
		return base
	return clampi(n, int(r.get("min_pieces", 2)), max_pieces(r))


## 한 번에 만들 수 있는 최대 개수: 레시피의 max_pieces 와 볼 하나에 담기는 개수(process.bowl_max_pieces) 중 작은 쪽
func max_pieces(rec: Dictionary = {}) -> int:
	var r := rec if not rec.is_empty() else current_recipe()
	return mini(int(r.get("max_pieces", 24)), int(section("process").get("bowl_max_pieces", 24)))


## 반죽 한 조각 무게(g): 레시피 기본 재료 합 / 기본 개수
func piece_grams(rec: Dictionary = {}) -> float:
	var r := rec if not rec.is_empty() else current_recipe()
	var sum := 0.0
	var ing: Dictionary = r.get("ingredients", {})
	for id in ing:
		sum += float(ing[id])
	return sum / maxf(float(r.get("pieces", 12)), 1.0)


## 개수에 맞춘 재료 그램 (정수 g 로 반올림, 최소 1 g). 계량 점수도 이 값으로 매긴다.
func recipe_targets(rec: Dictionary = {}) -> Dictionary:
	var r := rec if not rec.is_empty() else current_recipe()
	var base: Dictionary = r.get("ingredients", {})
	var k := float(pieces(r)) / maxf(float(r.get("pieces", 12)), 1.0)
	var out := {}
	var adj: Dictionary = r.get("adjust", {})
	for id in base:
		out[id] = maxf(1.0, roundf(float(base[id]) * k * float(adj.get(id, 1.0))))
	return out
