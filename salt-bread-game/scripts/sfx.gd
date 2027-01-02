extends RefCounted
## 효과음을 코드로 만든다 (녹음 파일 없이). 한 번 만든 소리는 저장해 두고 다시 쓴다.
## 소리 버스: 효과음은 "SFX", 계속 나는 주변 소리는 "Ambient" (settings.gd 에서 크기 조절).

const MIX_RATE := 22050

static var _cache: Dictionary = {}
## 미리 만들어 둔 소리 파일 (tools/bake_sfx.gd 가 만듦, build_desktop.sh 가 올릴 때마다 다시 만듦).
## 코드로 소리를 만들면 한 번에 수십~수백 ms 걸려 게임 중에 멈칫하므로, 파일이 있으면 그걸 읽는다.
const BAKED_DIR := "res://assets/sfx/"
static var bake_mode := false  ## true: 파일을 무시하고 새로 만들어 저장 (bake_sfx.gd 전용)


static func _cached(key: String, make: Callable) -> AudioStreamWAV:
	if not _cache.has(key):
		var path := BAKED_DIR + key.md5_text() + ".res"
		if not bake_mode and ResourceLoader.exists(path):
			_cache[key] = load(path)
		else:
			_cache[key] = make.call()
			if bake_mode:
				ResourceSaver.save(_cache[key], path, ResourceSaver.FLAG_COMPRESS)
	return _cache[key]


## 짧은 전자음 (저울 영점 등)
static func tone(freq: float, duration: float, volume: float = 0.4) -> AudioStreamWAV:
	return _cached("tone%s_%s_%s" % [freq, duration, volume], func() -> AudioStreamWAV:
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		for i in count:
			var t := float(i) / MIX_RATE
			var env := minf(1.0, minf(t / 0.004, (duration - t) / 0.01))
			_put(data, i, sin(TAU * freq * t) * volume * env)
		return _wav(data))


## 쏴아 하는 소리 (볼 비우기 등). cutoff 가 작을수록 낮고 부드럽다.
static func noise_burst(duration: float, cutoff: float, volume: float = 0.5) -> AudioStreamWAV:
	return _cached("noise%s_%s_%s" % [duration, cutoff, volume], func() -> AudioStreamWAV:
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		var lp := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			var env := minf(1.0, t / 0.02) * pow(1.0 - t / duration, 1.5)
			lp += (rng.randf_range(-1.0, 1.0) - lp) * cutoff
			_put(data, i, lp * volume * env * 2.0)
		return _wav(data))


## 툭·탁 부딪히는 소리. freq: 울림 높이 (나무 ~300, 금속 ~1500), ring: 울림 길이(초)
static func knock(freq: float, ring: float, volume: float = 0.5, noise: float = 0.5) -> AudioStreamWAV:
	return _cached("knock%s_%s_%s_%s" % [freq, ring, volume, noise], func() -> AudioStreamWAV:
		var duration := ring * 4.0 + 0.02
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(freq)
		var lp := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			var body := sin(TAU * freq * t) * 0.6 + sin(TAU * freq * 2.76 * t) * 0.25 * exp(-t / (ring * 0.4))
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.4
			var click := lp * exp(-t / 0.006) * noise
			_put(data, i, (body * exp(-t / ring) + click) * volume * minf(1.0, t / 0.0015))
		return _wav(data))


## 발소리 한 걸음 (낮은 둔탁한 소리 + 신발 마찰)
static func step(variant: int) -> AudioStreamWAV:
	# 타일 바닥을 걷는 소리: 뒤꿈치·앞꿈치가 살짝 스치는 부드러운 두 번의 "사박" (낮은 쿵 소리 없음)
	return _cached("step2_%d" % variant, func() -> AudioStreamWAV:
		var duration := 0.2
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 300 + variant
		var lp := 0.0
		var hp_prev := 0.0
		var toe := 0.055 + variant * 0.006
		for i in count:
			var t := float(i) / MIX_RATE
			var w := rng.randf_range(-1.0, 1.0)
			lp += (w - lp) * 0.35
			var band := lp - hp_prev * 0.92  # 가운데 대역만 남김 (쿵·치익 빼고)
			hp_prev = lp
			var heel := exp(-t / 0.018) * minf(1.0, t / 0.004)
			var tt := t - toe
			var toe_env := exp(-maxf(tt, 0.0) / 0.03) * clampf(tt / 0.008, 0.0, 1.0) * 0.6
			_put(data, i, band * (heel + toe_env) * 0.55)
		return _wav(data))


## 붓으로 바르는 소리: 부드러운 솔이 스치는 쓱 (variant 0~2 조금씩 다름)
static func brush(variant: int = 0) -> AudioStreamWAV:
	return _cached("brush%d" % variant, func() -> AudioStreamWAV:
		var duration := 0.22 + 0.04 * float(variant)
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 91 + variant
		var lp := 0.0
		var lp2 := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			var n := rng.randf_range(-1.0, 1.0)
			lp += (n - lp) * 0.35
			lp2 += (lp - lp2) * 0.08
			# 솔 털이 걸리는 잔떨림 + 가운데가 큰 쓱
			var bristle := 0.75 + 0.25 * sin(TAU * (38.0 + 6.0 * variant) * t)
			var env := pow(sin(PI * t / duration), 1.6)
			_put(data, i, (lp - lp2) * bristle * env * 0.55)
		return _wav(data))


## 종이 바스락
static func paper() -> AudioStreamWAV:
	return _cached("paper", func() -> AudioStreamWAV:
		var duration := 0.35
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var lp := 0.0
		var crackle := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			if rng.randf() < 0.004:
				crackle = 1.0
			crackle *= 0.995
			var n := rng.randf_range(-1.0, 1.0)
			lp += (n - lp) * 0.6
			var env := sin(PI * t / duration)
			_put(data, i, (n - lp) * (0.15 + crackle * 0.6) * env)
		return _wav(data))


## 계산대: 금전등록기 "철컥 + 땡"
static func register() -> AudioStreamWAV:
	return _cached("register", func() -> AudioStreamWAV:
		var duration := 0.9
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var lp := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.3
			var drawer := lp * exp(-t / 0.04) * 0.9 + lp * 0.5 * exp(-pow((t - 0.12) / 0.03, 2.0))
			var bt := maxf(t - 0.18, 0.0)
			var bell := (sin(TAU * 2093.0 * bt) + 0.5 * sin(TAU * 2637.0 * bt) + 0.25 * sin(TAU * 5274.0 * bt)) * exp(-bt / 0.25) * 0.28
			if t < 0.18:
				bell = 0.0
			_put(data, i, (drawer + bell) * minf(1.0, t / 0.002))
		return _wav(data))


## 바삭 한 입 (매장 손님이 먹을 때)
static func bite(variant: int) -> AudioStreamWAV:
	return _cached("bite%d" % variant, func() -> AudioStreamWAV:
		var duration := 0.22
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 300 + variant
		var lp := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			var n := rng.randf_range(-1.0, 1.0)
			lp += (n - lp) * 0.7
			var crunch := (n - lp) * (0.4 + (0.6 if rng.randf() < 0.05 else 0.0)) * exp(-t / 0.07)
			_put(data, i, crunch * 0.6)
		return _wav(data))


## 새 지저귐 (새벽, 창밖)
static func chirp(variant: int) -> AudioStreamWAV:
	return _cached("chirp%d" % variant, func() -> AudioStreamWAV:
		var rng := RandomNumberGenerator.new()
		rng.seed = 500 + variant
		var notes := 2 + variant % 3
		var note_len := 0.07 + rng.randf() * 0.05
		var gap := 0.04
		var duration := notes * (note_len + gap)
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var base := 2600.0 + rng.randf() * 1400.0
		var sweep := rng.randf_range(-1.0, 1.0) * 1200.0
		var phase := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			var k := fmod(t, note_len + gap)
			if k > note_len:
				_put(data, i, 0.0)
				continue
			var u := k / note_len
			phase += TAU * (base + sweep * u + 300.0 * sin(u * 30.0)) / MIX_RATE
			_put(data, i, sin(phase) * sin(PI * u) * 0.22)
		return _wav(data))


# ---------------------------------------------------------------- 계속 나는 소리 (반복 재생)

## 웅 하는 기계 소리 (냉장고·오븐 팬·발효기). freq 는 정수 주기가 맞게 반복된다.
static func hum_loop(freq: float, noise: float, volume: float = 0.3) -> AudioStreamWAV:
	return _cached("hum%s_%s_%s" % [freq, noise, volume], func() -> AudioStreamWAV:
		var duration := 2.0
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(freq * 10)
		var lp := 0.0
		for i in count:
			var t := float(i) / MIX_RATE
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.05
			var s := sin(TAU * freq * t) * 0.5 + sin(TAU * freq * 2.0 * t) * 0.25 + sin(TAU * freq * 3.0 * t) * 0.08
			_put(data, i, (s + lp * noise * 3.0) * volume)
		return _loop(_wav(data), count))


## 쏴아 (수도꼭지 물·홀 웅성임). cutoff 가 작을수록 낮다. wobble: 크기가 출렁이는 정도
## 끝부분을 처음과 겹쳐 섞어서 반복할 때 이음매가 안 들린다.
static func noise_loop(cutoff: float, volume: float, wobble: float = 0.0, seed_v: int = 1) -> AudioStreamWAV:
	return _cached("nloop%s_%s_%s_%s" % [cutoff, volume, wobble, seed_v], func() -> AudioStreamWAV:
		var count := MIX_RATE * 3
		var fade := int(MIX_RATE * 0.25)
		var raw := PackedFloat32Array()
		raw.resize(count + fade)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_v
		var lp := 0.0
		var lp2 := 0.0
		var amp := 1.0
		var amp_goal := 1.0
		for i in count + fade:
			lp += (rng.randf_range(-1.0, 1.0) - lp) * cutoff
			lp2 += (lp - lp2) * cutoff
			if wobble > 0.0 and i % 2205 == 0:
				amp_goal = 1.0 - rng.randf() * wobble
			amp += (amp_goal - amp) * 0.0008
			raw[i] = lp2 * volume * 3.0 * amp
		var data := _buffer(count)
		for i in count:
			var s := raw[i]
			if i < fade:
				var k := float(i) / fade
				s = raw[i] * k + raw[count + i] * (1.0 - k)
			_put(data, i, s)
		return _loop(_wav(data), count))


## 시계 똑딱 (1초에 한 번씩, 반복)
static func tick_loop() -> AudioStreamWAV:
	return _cached("tick", func() -> AudioStreamWAV:
		var count := MIX_RATE * 2
		var data := _buffer(count)
		for i in count:
			var t := fmod(float(i) / MIX_RATE, 1.0)
			var hi := 1.0 if i < MIX_RATE else 0.8
			_put(data, i, sin(TAU * 3200.0 * hi * t) * exp(-t / 0.004) * 0.35)
		return _loop(_wav(data), count))


# ---------------------------------------------------------------- 재생

## 3D 위치에서 한 번 재생. pitch 로 같은 소리도 조금씩 다르게.
static func play_at(parent: Node3D, stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0, bus: String = "SFX") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.bus = bus
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## 화면 소리 (버튼 등, 위치 없음)
static func play_ui(tree_node: Node, stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if tree_node == null or not tree_node.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.bus = "SFX"
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	tree_node.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## 계속 나는 3D 소리를 붙인다 (Ambient 버스). 돌려받은 플레이어로 켜고 끄거나 크기를 바꾼다.
static func attach_loop(parent: Node3D, stream: AudioStream, volume_db: float, unit_size: float = 3.0, bus: String = "Ambient") -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.unit_size = unit_size
	p.bus = bus
	parent.add_child(p)
	p.play()
	return p


# ---------------------------------------------------------------- 내부

static func _buffer(count: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(count * 2)
	return data


static func _put(data: PackedByteArray, i: int, s: float) -> void:
	data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))


static func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav


static func _loop(wav: AudioStreamWAV, count: int) -> AudioStreamWAV:
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


## 스크래퍼로 반죽을 써는 소리: 쫀득한 반죽이 늘어나다 "쭈욱" 갈라지고 "뽁" 떨어지는 소리 (사각거리는 잡음 없이)
static func dough_cut(variant: int) -> AudioStreamWAV:
	return _cached("dough_cut2_%d" % variant, func() -> AudioStreamWAV:
		var duration := 0.36
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var rng := RandomNumberGenerator.new()
		rng.seed = 700 + variant
		var lp := 0.0
		var lp2 := 0.0
		var phase := 0.0
		var stretch_end := 0.24 + variant * 0.015
		for i in count:
			var t := float(i) / MIX_RATE
			# 늘어나는 동안: 낮게 울리는 고무 같은 소리, 음이 점점 내려감 + 끈적하게 떨림
			var k := clampf(t / stretch_end, 0.0, 1.0)
			var freq := lerpf(210.0 + variant * 15.0, 95.0, k)
			phase += TAU * freq / MIX_RATE
			var wobble := 0.65 + 0.35 * sin(TAU * 23.0 * t + variant)
			var env := sin(PI * k) * (1.0 if t < stretch_end else 0.0)
			lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.03
			lp2 += (lp - lp2) * 0.03
			var body := (sin(phase) * 0.55 + sin(phase * 2.0) * 0.15 + lp2 * 3.0) * env * wobble
			# 끝: 반죽이 떨어지며 "뽁"
			var tt := t - stretch_end
			var pop := 0.0
			if tt > 0.0:
				pop = sin(TAU * (320.0 - tt * 1800.0) * tt) * exp(-tt / 0.025) * 0.7
			_put(data, i, (body + pop) * 0.6 * minf(1.0, t / 0.015))
		return _wav(data))


## 가게 문 위 종 (손님이 들어올 때): 맑은 금속 종이 두세 번 흔들려 울림
static func door_bell() -> AudioStreamWAV:
	return _cached("door_bell", func() -> AudioStreamWAV:
		var duration := 1.8
		var count := int(MIX_RATE * duration)
		var data := _buffer(count)
		var partials := [[1.0, 1.0, 1.1], [2.76, 0.45, 0.6], [5.4, 0.25, 0.35], [8.93, 0.12, 0.2]]
		var strikes := [[0.0, 1.0], [0.16, 0.7], [0.34, 0.45]]
		var base := 1480.0
		for i in count:
			var t := float(i) / MIX_RATE
			var s := 0.0
			for st in strikes:
				var tt: float = t - float(st[0])
				if tt < 0.0:
					continue
				for p in partials:
					s += sin(TAU * base * float(p[0]) * tt) * float(p[1]) * exp(-tt / float(p[2])) * float(st[1])
			_put(data, i, s * 0.22)
		return _wav(data))


# ---------------------------------------------------------------- 미리 만들기

## 게임 중에 처음 나는 소리를 그 자리에서 만들면 잠깐 멈칫하므로, 시작 화면에서 미리 만들어 둔다.
## warm_step() 을 한 프레임에 한 번씩 부르면 하나씩 만든다 (다 만들면 false).
static var _warm_i := 0


static func _warm_jobs() -> Array[Callable]:
	var jobs: Array[Callable] = []
	jobs.append(func() -> void: tone(1175.0, 0.22, 0.35))
	jobs.append(func() -> void: tone(880.0, 0.32, 0.35))
	jobs.append(func() -> void: knock(1100.0, 0.05, 0.35, 0.6))
	jobs.append(func() -> void: knock(1250.0, 0.15, 0.4, 0.5))
	jobs.append(func() -> void: knock(1400.0, 0.05, 0.3, 0.4))
	jobs.append(func() -> void: knock(1700.0, 0.04, 0.3, 0.5))
	jobs.append(func() -> void: knock(1800.0, 0.02, 0.2, 0.4))
	jobs.append(func() -> void: knock(1800.0, 0.03, 0.3, 0.5))
	jobs.append(func() -> void: knock(1900.0, 0.04, 0.35, 0.5))
	jobs.append(func() -> void: knock(2400.0, 0.02, 0.2, 0.3))
	jobs.append(func() -> void: knock(260.0, 0.05, 0.5, 0.8))
	jobs.append(func() -> void: knock(2600.0, 0.05, 0.25, 0.3))
	jobs.append(func() -> void: knock(300.0, 0.06, 0.4, 0.5))
	jobs.append(func() -> void: knock(330.0, 0.06, 0.3, 0.2))
	jobs.append(func() -> void: knock(520.0, 0.03, 0.25, 0.8))
	jobs.append(func() -> void: knock(700.0, 0.04, 0.4, 0.6))
	jobs.append(func() -> void: knock(700.0, 0.05, 0.4, 0.6))
	jobs.append(func() -> void: knock(760.0, 0.12, 0.4, 0.6))
	jobs.append(func() -> void: knock(900.0, 0.02, 0.25, 0.3))
	jobs.append(func() -> void: knock(900.0, 0.02, 0.3, 0.4))
	jobs.append(func() -> void: knock(900.0, 0.03, 0.3, 0.5))
	jobs.append(func() -> void: knock(900.0, 0.04, 0.35, 0.6))
	jobs.append(func() -> void: knock(980.0, 0.08, 0.5, 0.8))
	jobs.append(func() -> void: noise_burst(0.06, 0.02, 0.5))
	jobs.append(func() -> void: noise_burst(0.07, 0.03, 0.5))
	jobs.append(func() -> void: noise_burst(0.07, 0.15, 0.35))
	jobs.append(func() -> void: noise_burst(0.08, 0.02, 0.4))
	jobs.append(func() -> void: noise_burst(0.08, 0.03, 0.6))
	jobs.append(func() -> void: noise_burst(0.1, 0.02, 0.5))
	jobs.append(func() -> void: noise_burst(0.12, 0.01, 0.3))
	jobs.append(func() -> void: noise_burst(0.12, 0.02, 0.6))
	jobs.append(func() -> void: noise_burst(0.12, 0.05, 0.7))
	jobs.append(func() -> void: noise_burst(0.12, 0.3))
	jobs.append(func() -> void: noise_burst(0.15, 0.04, 0.8))
	jobs.append(func() -> void: noise_burst(0.15, 0.25))
	jobs.append(func() -> void: noise_burst(0.18, 0.05, 0.5))
	jobs.append(func() -> void: noise_burst(0.2, 0.04, 0.8))
	jobs.append(func() -> void: noise_burst(0.22, 0.08, 0.5))
	jobs.append(func() -> void: noise_burst(0.3, 0.05))
	jobs.append(func() -> void: noise_burst(0.3, 0.05, 0.6))
	jobs.append(func() -> void: noise_burst(0.3, 0.1, 0.5))
	jobs.append(func() -> void: noise_burst(0.35, 0.05, 0.4))
	jobs.append(func() -> void: noise_burst(0.4, 0.06))
	jobs.append(func() -> void: noise_burst(0.5, 0.08))
	jobs.append(func() -> void: noise_burst(0.5, 0.12, 0.25))
	jobs.append(func() -> void: noise_burst(0.5, 0.3, 0.12))
	jobs.append(func() -> void: tone(1318.0, 0.35, 0.25))
	jobs.append(func() -> void: tone(1320.0, 0.12, 0.25))
	jobs.append(func() -> void: tone(1560.0, 0.15, 0.25))
	jobs.append(func() -> void: tone(1568.0, 0.12, 0.2))
	jobs.append(func() -> void: tone(1568.0, 0.25, 0.25))
	jobs.append(func() -> void: tone(2400.0, 0.09, 0.25))
	for v in 4:
		jobs.append(func() -> void: step(v))
	for v in 3:
		jobs.append(func() -> void: bite(v))
		jobs.append(func() -> void: dough_cut(v))
	for v in 6:
		jobs.append(func() -> void: chirp(v))
	jobs.append(func() -> void: paper())
	jobs.append(func() -> void: register())
	for v in 3:
		jobs.append(func() -> void: brush(v))
	jobs.append(func() -> void: door_bell())
	jobs.append(func() -> void: tick_loop())
	# 물건이 부딪히는 소리 (data sounds.impacts)
	var impacts: Dictionary = GameData.section("sounds").get("impacts", {})
	for k in impacts:
		var a: Array = impacts[k]
		jobs.append(func() -> void: knock(float(a[0]), float(a[1]), float(a[2]), float(a[3])))
	return jobs


static var _jobs: Array[Callable] = []


static func warm_step() -> bool:
	if _jobs.is_empty() and _warm_i == 0:
		_jobs = _warm_jobs()
	if _warm_i >= _jobs.size():
		return false
	_jobs[_warm_i].call()
	_warm_i += 1
	return true
