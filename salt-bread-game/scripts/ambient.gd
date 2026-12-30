extends Node3D
## 주변 소리 (설정의 "주변 소리" 크기로 조절):
##   주방 냉장고·환풍기 웅웅, 시계 똑딱, 가게를 열기 전 새벽 창밖 새소리,
##   가게를 열면 바깥 거리 소리, 손님이 많을수록 커지는 홀 웅성임.
## main.gd 가 만든다.

const Sfx := preload("res://scripts/sfx.gd")

var _birds_t := 1.0
var _bird_i := 0
var _rng := RandomNumberGenerator.new()
var _street: AudioStreamPlayer3D
var _murmur: AudioStreamPlayer3D
var _spots: Array[Node3D] = []


func _ready() -> void:
	_rng.randomize()
	var snd := GameData.section("sounds")
	var room_hum := AudioStreamPlayer.new()
	room_hum.stream = Sfx.hum_loop(60.0, 0.4, 0.2)
	room_hum.volume_db = -26.0
	room_hum.bus = "Ambient"
	add_child(room_hum)
	room_hum.play()

	# 시계 째깍 소리는 문 두드리는 소리처럼 들려서 뺌 (data sounds.clock_tick 이 true 면 켬)
	var clock := get_parent().get_node_or_null("clock") as Node3D
	if clock != null and bool(snd.get("clock_tick", false)):
		Sfx.attach_loop(clock, Sfx.tick_loop(), -14.0, 1.2)

	for v in snd.get("bird_spots", []):
		var spot := Node3D.new()
		spot.position = GameData.vec3(v)
		add_child(spot)
		_spots.append(spot)

	var street := Node3D.new()
	street.position = GameData.vec3(snd.get("street_spot"), Vector3(0, 1.4, 9))
	add_child(street)
	_street = Sfx.attach_loop(street, Sfx.noise_loop(0.03, 0.5, 0.5, 31), -60.0, 4.0)

	var hall := Node3D.new()
	hall.position = GameData.vec3(snd.get("hall_spot"), Vector3(0, 1.2, 4.8))
	add_child(hall)
	# 사람 목소리 대역의 출렁이는 잡음 → 웅성웅성
	_murmur = Sfx.attach_loop(hall, Sfx.noise_loop(0.12, 0.35, 0.9, 32), -60.0, 3.0)


func _process(delta: float) -> void:
	var shop := get_tree().get_first_node_in_group("shop")
	if shop == null:
		return
	var open := bool(shop.get("is_open"))
	var prep := str(shop.get("phase")) == "prep"
	# 새벽 새소리 (열기 전)
	if prep and not open and not _spots.is_empty():
		_birds_t -= delta
		if _birds_t <= 0.0:
			var iv: Array = GameData.section("sounds").get("bird_interval_sec", [1.5, 5.0])
			_birds_t = _rng.randf_range(float(iv[0]), float(iv[1]))
			_bird_i += 1
			var spot := _spots[_rng.randi() % _spots.size()]
			Sfx.play_at(spot, Sfx.chirp(_rng.randi() % 6), -8.0, _rng.randf_range(0.9, 1.1), "Ambient")
	var street_goal := -20.0 if open else -60.0
	_street.volume_db = move_toward(_street.volume_db, street_goal, delta * 20.0)
	var n := (shop.get("customers") as Array).size() if shop.get("customers") is Array else 0
	var murmur_goal := -60.0 if n == 0 else lerpf(-26.0, -14.0, clampf(float(n) / 6.0, 0.0, 1.0))
	_murmur.volume_db = move_toward(_murmur.volume_db, murmur_goal, delta * 15.0)
