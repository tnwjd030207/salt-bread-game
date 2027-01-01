extends "res://scripts/fixture_logic.gd"
## 주방 타이머 (사야 놓임, 팬 랙 위). 클릭하면 start_sec 으로 시작, 돌아가는 중에 누르면 step_sec 씩 늘어남 (최대 max_sec,
## 최대에서 한 번 더 누르면 꺼짐). 다 되면 ring_sec 동안 삐삐 울리고, 울릴 때 누르면 꺼진다. 시간은 현실 초 (굽기·발효와 같음).
## 값은 data "timer".

const Sfx := preload("res://scripts/sfx.gd")

var remaining := 0.0
var running := false
var _ring_t := 0.0
var _beep_t := 0.0
var _text: Label3D
var _beep: AudioStream


func _ready() -> void:
	_text = get_parent().find_child("TimerText", true, false) as Label3D
	_beep = Sfx.tone(float(_spec().get("beep_hz", 2600.0)), 0.12, 0.35)


func _spec() -> Dictionary:
	return GameData.section("timer")


static func clock_text(sec: float) -> String:
	var s := ceili(maxf(sec, 0.0))
	return "%d:%02d" % [s / 60, s % 60]


func get_action(_held: Object, _hit_pos: Vector3) -> String:
	if _ring_t > 0.0:
		return "클릭: 알람 끄기"
	var step := int(_spec().get("step_sec", 30))
	if not running:
		return "클릭: 타이머 %s 시작 (누를 때마다 +%d초)" % [clock_text(float(_spec().get("start_sec", 60))), step]
	if remaining >= float(_spec().get("max_sec", 600)) - 0.5:
		return "남은 시간 %s · 클릭: 끄기" % clock_text(remaining)
	return "남은 시간 %s · 클릭: +%d초" % [clock_text(remaining), step]


func interact(_held: Object, _hit_pos: Vector3) -> Dictionary:
	var sp := _spec()
	Sfx.play_at(self, Sfx.knock(1800.0, 0.02, 0.2, 0.3), -14.0)
	if _ring_t > 0.0:
		_ring_t = 0.0
	elif not running:
		running = true
		remaining = float(sp.get("start_sec", 60))
	elif remaining >= float(sp.get("max_sec", 600)) - 0.5:
		running = false
		remaining = 0.0
	else:
		remaining = minf(remaining + float(sp.get("step_sec", 30)), float(sp.get("max_sec", 600)))
	_refresh()
	return {}


func _process(delta: float) -> void:
	if running:
		remaining -= delta
		if remaining <= 0.0:
			running = false
			remaining = 0.0
			_ring_t = float(_spec().get("ring_sec", 8.0))
			_beep_t = 0.0
			hud_toast("타이머가 울려요! (발효기·오븐을 확인해요)")
		_refresh()
	if _ring_t > 0.0:
		_ring_t -= delta
		_beep_t -= delta
		if _beep_t <= 0.0:
			_beep_t = 0.5
			Sfx.play_at(self, _beep, float(_spec().get("beep_db", -4.0)))
		if _text != null:
			_text.visible = fmod(_ring_t, 0.5) > 0.2  # 깜빡임
		if _ring_t <= 0.0 and _text != null:
			_text.visible = true


func net_state() -> Dictionary:
	return {"remaining": snappedf(remaining, 0.5), "running": running}


func apply_net(d: Dictionary) -> void:
	var was := running
	running = bool(d.get("running", false))
	remaining = float(d.get("remaining", 0.0))
	if was and not running and remaining <= 0.0:
		_ring_t = float(_spec().get("ring_sec", 8.0))
		_beep_t = 0.0
	_refresh()


func _refresh() -> void:
	if _text != null:
		_text.text = clock_text(remaining)
		_text.visible = true
