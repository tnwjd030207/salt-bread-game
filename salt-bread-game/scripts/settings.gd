extends Node
## 자동 로드(Settings). 플레이어가 고르는 설정: 마우스 감도, 소리 크기.
## user://settings.cfg 에 저장한다. 소리는 버스 3개로 나눈다:
##   Master(전체) ← SFX(효과음: 붓기·기구·손님), Ambient(주변 소리: 냉장고·시계·새·홀 웅성임)

const PATH := "user://settings.cfg"
const BUSES := ["SFX", "Ambient"]

## 마우스 감도 배율 (1.0 = 기본값, data 의 player.mouse_sensitivity 에 곱함)
var sensitivity := 1.0
## 0~1
var volume := {"Master": 0.8, "SFX": 1.0, "Ambient": 0.8}
## 그래픽 품질 "low" / "medium" / "high" ("" = 처음: PC 는 높음, 웹은 중간)
var quality := ""
## 직접 고르지 않았을 때 렉 때문에 자동으로 낮춘 품질 ("" = 안 낮춤). 직접 고르면 quality 가 우선
var auto_quality := ""
signal quality_changed


func get_quality() -> String:
	if quality != "":
		return quality
	if auto_quality != "":
		return auto_quality
	var g := GameData.section("graphics")
	var web := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	return str(g.get("default_web" if web else "default_pc", "medium"))


func set_quality(q: String) -> void:
	quality = q
	save()
	quality_changed.emit()


## 렉이 심해서 자동으로 한 단계 낮춤 (직접 고른 적이 없을 때만). 낮췄으면 새 품질 이름, 아니면 ""
func auto_lower() -> String:
	if quality != "":
		return ""
	var order := ["high", "medium", "low"]
	var i := order.find(get_quality())
	if i < 0 or i >= order.size() - 1:
		return ""
	auto_quality = order[i + 1]
	save()
	quality_changed.emit()
	return auto_quality


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in BUSES:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	_load()
	apply()


func apply() -> void:
	for bus: String in volume:
		var i := AudioServer.get_bus_index(bus)
		if i < 0:
			continue
		var v := clampf(float(volume[bus]), 0.0, 1.0)
		AudioServer.set_bus_mute(i, v <= 0.001)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


func set_volume(bus: String, v: float) -> void:
	volume[bus] = clampf(v, 0.0, 1.0)
	apply()


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("input", "sensitivity", sensitivity)
	cfg.set_value("video", "quality", quality)
	cfg.set_value("video", "auto_quality", auto_quality)
	for bus: String in volume:
		cfg.set_value("volume", bus, volume[bus])
	cfg.save(PATH)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	sensitivity = clampf(float(cfg.get_value("input", "sensitivity", 1.0)), 0.2, 3.0)
	quality = str(cfg.get_value("video", "quality", ""))
	auto_quality = str(cfg.get_value("video", "auto_quality", ""))
	for bus: String in volume:
		volume[bus] = clampf(float(cfg.get_value("volume", bus, volume[bus])), 0.0, 1.0)
