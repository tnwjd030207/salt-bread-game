extends RefCounted
## 효과음을 코드로 만든다 (아직 녹음 파일이 없어서). 나중에 실제 소리 파일로 바꿔도 된다.

const MIX_RATE := 22050


## 짧은 전자음 (저울 영점 등)
static func tone(freq: float, duration: float, volume: float = 0.4) -> AudioStreamWAV:
	var count := int(MIX_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / MIX_RATE
		var env := minf(1.0, minf(t / 0.004, (duration - t) / 0.01))
		var s := sin(TAU * freq * t) * volume * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	return _wav(data)


## 쏴아 하는 소리 (볼 비우기 등). cutoff 가 작을수록 낮고 부드럽다.
static func noise_burst(duration: float, cutoff: float, volume: float = 0.5) -> AudioStreamWAV:
	var count := int(MIX_RATE * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var lp := 0.0
	for i in count:
		var t := float(i) / MIX_RATE
		var env := minf(1.0, t / 0.02) * pow(1.0 - t / duration, 1.5)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * cutoff
		data.encode_s16(i * 2, int(clampf(lp * volume * env * 2.0, -1.0, 1.0) * 32767.0))
	return _wav(data)


static func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav


## 3D 위치에서 한 번 재생
static func play_at(parent: Node3D, stream: AudioStream, volume_db: float = 0.0) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
