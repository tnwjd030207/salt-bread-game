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
