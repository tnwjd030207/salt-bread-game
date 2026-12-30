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
signal quality_changed


func get_quality() -> String:
	if quality != "":
		return quality
	var g := GameData.section("graphics")
	var web := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	return str(g.get("default_web" if web else "default_pc", "medium"))


func set_quality(q: String) -> void:
	quality = q
	save()
	quality_changed.emit()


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
	for bus: String in volume:
		cfg.set_value("volume", bus, volume[bus])
	cfg.save(PATH)


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	sensitivity = clampf(float(cfg.get_value("input", "sensitivity", 1.0)), 0.2, 3.0)
	quality = str(cfg.get_value("video", "quality", ""))
	for bus: String in volume:
		volume[bus] = clampf(float(cfg.get_value("volume", bus, volume[bus])), 0.0, 1.0)
