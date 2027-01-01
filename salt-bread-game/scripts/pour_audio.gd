extends AudioStreamPlayer3D
## 붓는 소리·기계 소리. 노이즈를 실시간으로 만들어 재생한다 (녹음 파일 없음 → 반복되지 않음).
## kind: 재료 종류("powder"/"liquid"/"chunk") 또는 소리 이름("motor" 반죽기, "roll" 밀대, "sizzle" 오븐 버터)
## ingredient 를 정하면 data sounds.pour[재료] 의 voice·크기(db)를 쓴다 → 재료마다 소리가 다름
## voice: powder(밀가루 사르르) / grain(설탕 사락사락 알갱이) / grain_fine(소금·이스트 고운 알갱이)
##        liquid(물 졸졸, 작게) / sizzle(버터 지글지글) / motor / roll

var kind := "powder"
var ingredient := ""
## 0~1. 붓는 세기
var intensity := 0.0

var _playback: AudioStreamGeneratorPlayback
var _level := 0.0
var _lp := 0.0
var _lp2 := 0.0
var _hp := 0.0
var _bubble := 0.0
var _drift := 0.0
var _phase := 0.0
var _tick := 0.0
var _tick_lp := 0.0
var _voice := ""
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.12
	stream = gen
	unit_size = 4.0
	bus = "SFX"
	_rng.randomize()
	play()
	_playback = get_stream_playback() as AudioStreamGeneratorPlayback


## 지금 쓸 소리 (재료별 설정 → 없으면 kind 그대로)
func _pick_voice() -> String:
	var pour: Dictionary = GameData.section("sounds").get("pour", {})
	var spec: Dictionary = pour.get(ingredient, pour.get(kind, {})) if ingredient != "" else pour.get(kind, {})
	var v := str(spec.get("voice", kind))
	volume_db = float(spec.get("db", 0.0))
	return v


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var goal := intensity if kind != "chunk" else 0.0
	# 조용할 때는 소리를 만들지 않는다 (웹에서 계산을 아끼려고)
	if goal <= 0.0 and _level < 0.0005:
		_level = 0.0
		_voice = ""
		return
	if _voice == "" or (goal > 0.0 and _level < 0.001):
		_voice = _pick_voice()
	var frames := _playback.get_frames_available()
	for i in frames:
		# 켜질 땐 빠르게(≈0.1초), 꺼질 땐 천천히(≈0.3초) 따라가서 뚝 끊기지 않게
		_level += (goal - _level) * (0.0005 if goal > _level else 0.00016)
		# 아주 천천히 흔들리는 값: 같은 소리가 되풀이되는 느낌을 없앤다
		_drift += (_rng.randf_range(-1.0, 1.0) - _drift) * 0.00004
		var n := _rng.randf_range(-1.0, 1.0)
		var s := 0.0
		match _voice:
			"motor":
				# 웅 하는 모터 + 기어 소음
				_phase = fmod(_phase + TAU * (58.0 + _drift * 3.0) / 22050.0, TAU)
				_lp += (n - _lp) * 0.05
				s = sin(_phase) * 0.35 + sin(_phase * 2.0) * 0.2 + sin(_phase * 5.0) * 0.06 + _lp * 0.5
			"roll":
				# 밀대가 반죽 위를 구르는 낮은 소리
				_lp += (n - _lp) * 0.02
				_lp2 += (_lp - _lp2) * 0.05
				s = _lp2 * 6.0
			"liquid":
				# 물: 가운데 대역 노이즈를 천천히 출렁이게 + 가끔 작은 '똑' 방울. 높은 쉿 소리는 깎는다
				_lp += (n - _lp) * 0.18
				_lp2 += (_lp - _lp2) * 0.35
				_bubble += (_rng.randf() - _bubble) * 0.0025
				s = (_lp - _lp2 * 0.6) * (0.25 + _bubble * 0.9)
				if _rng.randf() < 0.00035:
					_tick = 1.0
					_phase = 0.0
				if _tick > 0.001:
					_phase += TAU * (520.0 + 380.0 * _tick) / 22050.0
					s += sin(_phase) * _tick * 0.18
					_tick *= 0.9986
			"grain":
				# 설탕: 굵은 알갱이가 사락사락 (드문드문 또렷한 톡톡 + 옅은 쉬익)
				if _rng.randf() < 0.012 * (0.6 + intensity):
					_tick = _rng.randf_range(0.4, 1.0)
				_tick *= 0.93
				_hp += (n - _hp) * 0.5
				_lp += (n - _lp) * 0.2
				s = (n - _hp) * _tick * 0.9 + _lp * 0.25
			"grain_fine":
				# 소금·이스트: 더 작고 촘촘한 알갱이, 조금 높게
				if _rng.randf() < 0.03 * (0.6 + intensity):
					_tick = _rng.randf_range(0.2, 0.6)
				_tick *= 0.88
				_hp += (n - _hp) * 0.6
				_lp += (n - _lp) * 0.3
				s = (n - _hp) * _tick * 0.8 + _lp * 0.12
			"sizzle":
				# 버터가 녹아 지글지글: 높은 쉬익 + 불규칙하게 탁탁 튀는 소리
				_hp += (n - _hp) * 0.55
				var hiss := n - _hp
				if _rng.randf() < 0.0022 * (0.4 + intensity):
					_tick = _rng.randf_range(0.5, 1.0)
				_tick *= 0.965
				_bubble += (_rng.randf() - _bubble) * 0.0008
				s = hiss * (0.14 + 0.1 * _bubble) + n * _tick * 0.55
			_:
				# 밀가루: 낮게 깎은 노이즈 → 사르르, 가끔 뭉텅이가 떨어지는 듯 살짝 커짐
				_lp += (n - _lp) * (0.12 + _drift * 0.03)
				_lp2 += (_lp - _lp2) * 0.3
				_bubble += (_rng.randf() - _bubble) * 0.0012
				s = _lp2 * (1.3 + _bubble * 0.8)
		_playback.push_frame(Vector2.ONE * s * _level * 0.7)
