extends "res://scripts/fixture_logic.gd"
## 반죽기. 볼을 끼우고 작동하면 훅이 돌며 반죽이 된다.
## 위쪽(머리·버튼)을 보고 클릭 = 작동/정지, 아래쪽(볼)을 보고 클릭 = 볼 꺼내기.

const BowlScript := preload("res://scripts/bowl_item.gd")
const PourAudio := preload("res://scripts/pour_audio.gd")
const Sfx := preload("res://scripts/sfx.gd")

var bowl: BowlScript = null
var running := false

var _hook: Node3D
var _seat: Transform3D = Transform3D.IDENTITY
var _audio: PourAudio
var _warned_dry := false


func _ready() -> void:
	_hook = get_parent().get_node_or_null("Model/Hook") as Node3D
	var seat := get_parent().get_node_or_null("Model/Seat") as Node3D
	if seat != null:
		_seat = seat.transform
	_audio = PourAudio.new()
	_audio.kind = "motor"
	add_child(_audio)
	_audio.position = Vector3(0, size.y * 0.4, 0)


func _is_head(hit_pos: Vector3) -> bool:
	return body().to_local(hit_pos).y > (_hook.position.y - 0.005 if _hook != null else _seat.origin.y + 0.12)


func get_action(held: Object, hit_pos: Vector3) -> String:
	if held != null:
		return "클릭: 볼 끼우기" if bowl == null and held is BowlScript else ""
	if bowl == null:
		return ""
	if running:
		return "클릭: 정지"
	return "클릭: 작동" if _is_head(hit_pos) else "클릭: 볼 꺼내기"


func interact(held: Object, hit_pos: Vector3) -> Dictionary:
	if held != null:
		if bowl == null and held is BowlScript:
			bowl = held
			hold_item(bowl, _seat)
			Sfx.play_at(self, Sfx.noise_burst(0.12, 0.3), -8.0)
			Sfx.play_at(self, Sfx.knock(1250.0, 0.15, 0.4, 0.5), -8.0)
			return {"take": true}
		return {}
	if bowl == null:
		return {}
	if running:
		_set_running(false)
		return {}
	if _is_head(hit_pos):
		_set_running(true)
		return {}
	var b := bowl
	bowl = null
	release_item(b)
	return {"give": b}


func _set_running(on: bool) -> void:
	running = on
	Sfx.play_at(self, Sfx.tone(900.0 if on else 600.0, 0.06, 0.2), -10.0)
	Sfx.play_at(self, Sfx.knock(260.0, 0.05, 0.5, 0.8), -8.0)  # 스위치 딸깍
	if on:
		get_tree().call_group("tutorial", "on_event", "mixer_on")
		# 반죽기는 돌릴 때만 더러워진다
		if bowl != null:
			var shop := get_tree().get_first_node_in_group("shop")
			if shop != null:
				shop.call("soil_by_use", "mixer", float(GameData.section("cleaning").get("mixer_per_use", 0.15)))
	if on and bowl != null:
		if bowl.measure_result.is_empty() and bowl.is_doughable():
			bowl.add_knead(0.0)
			var score := float(bowl.measure_result.get("score", 0.0))
			# 100점이면 점수만, 아니면 무엇이 많거나 부족한지 한마디
			hud_toast("계량 점수 %d점" % roundi(score) + ("" if roundi(score) >= 100 else _measure_hint(bowl.measure_result)))
		elif not bowl.is_doughable() and not _warned_dry:
			_warned_dry = true
			hud_toast("밀가루와 물이 알맞게 있어야 반죽이 돼요")


func net_state() -> Dictionary:
	return {"running": running, "bowl": bowl}


func apply_net(d: Dictionary) -> void:
	running = bool(d.get("running", false))
	var b: Variant = d.get("bowl")
	bowl = b if b is BowlScript else null


## 가장 많이 틀린 재료 하나를 알려준다 ("물이 많아요" 처럼 고칠 방향)
func _measure_hint(result: Dictionary) -> String:
	var details: Dictionary = result.get("details", {})
	var worst := ""
	var worst_err := 0.0
	for id in details:
		var d: Dictionary = details[id]
		var err := float(d.get("error_percent", 0.0))
		if err > worst_err:
			worst_err = err
			worst = id
	var tol := float(bowl._recipe().get("tolerance_percent", 5.0))
	if worst == "" or worst_err <= tol:
		return " · 정확해요"
	var d: Dictionary = details[worst]
	var info: Dictionary = GameData.section("ingredients").get(worst, {})
	var ing_name := str(info.get("name", worst))
	var more := float(d.get("actual", 0.0)) > float(d.get("target", 0.0))
	return " · %s%s %s" % [ing_name, _subject_josa(ing_name), "많아요" if more else "부족해요"]


## 받침이 있으면 "이", 없으면 "가"
static func _subject_josa(word: String) -> String:
	if word.is_empty():
		return "이"
	var code := word.unicode_at(word.length() - 1)
	if code >= 0xAC00 and code <= 0xD7A3 and (code - 0xAC00) % 28 != 0:
		return "이"
	return "가"


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_audio.intensity = 1.0 if running else 0.0
	if not running:
		return
	if _hook != null:
		_hook.rotate_y(delta * 9.0)
	if bowl != null:
		var contents := bowl.get_node_or_null("Contents") as Node3D
		if contents != null:
			contents.rotate_y(-delta * 2.0)
		if bowl.is_doughable() and not net_view_only():
			var seconds := float(GameData.section("process").get("knead_seconds", 30.0))
			bowl.add_knead(delta / maxf(seconds, 1.0))
