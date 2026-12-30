extends AudioStreamPlayer3D
## 붓는 소리. 노이즈를 실시간으로 만들어 재생한다.
## kind: "powder"(사르르) / "liquid"(졸졸) / "motor"(반죽기) / "roll"(밀대) / "chunk"(소리 없음)

var kind := "powder"
## 0~1. 붓는 세기
var intensity := 0.0

var _playback: AudioStreamGeneratorPlayback
var _level := 0.0
var _lp := 0.0
var _lp2 := 0.0
var _bubble := 0.0
var _phase := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.12
	stream = gen
	unit_size = 4.0
	bus = "SFX"
	play()
	_playback = get_stream_playback() as AudioStreamGeneratorPlayback


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var goal := intensity if kind != "chunk" else 0.0
	# 조용할 때는 소리를 만들지 않는다 (웹에서 계산을 아끼려고)
	if goal <= 0.0 and _level < 0.0005:
		_level = 0.0
		return
	var frames := _playback.get_frames_available()
	for i in frames:
		_level += (goal - _level) * 0.0006
		var n := _rng.randf_range(-1.0, 1.0)
		var s := 0.0
		if kind == "motor":
			# 웅 하는 모터 + 기어 소음
			_phase = fmod(_phase + TAU * 58.0 / 22050.0, TAU)
			_lp += (n - _lp) * 0.05
			s = sin(_phase) * 0.35 + sin(_phase * 2.0) * 0.2 + sin(_phase * 5.0) * 0.06 + _lp * 0.5
		elif kind == "roll":
			# 밀대가 반죽 위를 구르는 낮은 소리
			_lp += (n - _lp) * 0.02
			_lp2 += (_lp - _lp2) * 0.05
			s = _lp2 * 6.0
		elif kind == "liquid":
			# 고역 노이즈 + 출렁이는 크기 → 졸졸
			_lp += (n - _lp) * 0.25
			_bubble += (_rng.randf() - _bubble) * 0.003
			s = (n - _lp) * (0.35 + _bubble * 1.3)
		else:
			# 낮게 깎은 노이즈 → 사르르
			_lp += (n - _lp) * 0.12
			_lp2 += (_lp - _lp2) * 0.3
			s = _lp2 * 1.6
		_playback.push_frame(Vector2.ONE * s * _level * 0.7)
