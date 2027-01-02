extends RefCounted
## 같이 하기 캐릭터 꾸미기: 고른 모습(얼굴·머리·악세서리)을 다루는 곳.
## 고를 수 있는 것과 이름은 data/game_data.json "avatar". 옷·제빵 모자·앞치마는 모두 같아 여기 없음.
## 고른 모습은 user://avatar.json 에 저장하고, 같이 하기 중엔 내 모습 상태(pl.av)에 실어 보낸다
## (누가 언제 들어와도 곧 같은 모습이 보임, 사람 수와 상관없이 사람마다 따로).

const PATH := "user://avatar.json"
## 고르는 칸 (탭: 얼굴·머리 / 옷·악세서리). [키, 이름]. 키·체격·신발은 모두 같아 고르지 않음
const TABS := {
	"얼굴·머리": [["hair", "머리 모양"], ["hair_c", "머리색"], ["skin", "피부색"], ["face", "얼굴형"], ["eye", "눈"], ["eye_color", "눈동자 색"], ["brow", "눈썹"], ["nose", "코"], ["mouth", "입"], ["blush", "볼터치"], ["freckles", "주근깨"]],
	"옷·악세서리": [["apron_c", "앞치마 색"], ["beard", "수염"], ["glasses", "눈"], ["head", "머리 장식"], ["head_c", "머리 장식 색"], ["ear", "귀걸이"], ["mark", "얼굴"], ["neck", "목"], ["neck_c", "목 장식 색"], ["mask", "마스크"]],
}
## 색을 고르는 칸 (동그란 색 단추로 보임)
const COLOR_KEYS := ["skin", "eye_color", "hair_c", "head_c", "neck_c", "apron_c"]

static var _mine: Dictionary = {}


static func spec() -> Dictionary:
	return GameData.section("avatar")


## 고를 수 있는 값들 [[값, 이름], ...]
static func choices(key: String) -> Array:
	return spec().get(key, [])


static func default_look() -> Dictionary:
	return (spec().get("default", {}) as Dictionary).duplicate(true)


## 받은·읽은 모습을 고를 수 있는 값만 남게 (없는 값·빠진 칸은 기본값)
static func normalize(d: Variant) -> Dictionary:
	var out := default_look()
	if not (d is Dictionary):
		return out
	for key in out:
		if not (d as Dictionary).has(key):
			continue
		var v: Variant = (d as Dictionary)[key]
		for ch in choices(key):
			if _same(ch[0], v):
				out[key] = ch[0]
				break
	return out


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_BOOL or typeof(b) == TYPE_BOOL:
		return bool(a) == bool(b) and typeof(b) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT]
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return int(a) == int(b)
	return str(a) == str(b)


## 내가 고른 모습 (저장된 것). 한 번도 안 골랐으면 랜덤으로 하나 정해 저장 (안 꾸민 사람끼리도 서로 다르게)
static func mine() -> Dictionary:
	if _mine.is_empty():
		if FileAccess.file_exists(PATH):
			_mine = normalize(JSON.parse_string(FileAccess.get_file_as_string(PATH)))
		else:
			save_mine(random_look())
	return _mine.duplicate(true)


static func save_mine(d: Dictionary) -> void:
	_mine = normalize(d)
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_mine, "  "))
		f.close()


static func random_look(rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var out := default_look()
	for key in out:
		var ch := choices(key)
		if ch.is_empty():
			continue
		# 악세서리는 절반쯤은 없음으로 (다 달면 어수선)
		if key in ["beard", "glasses", "head", "ear", "mark", "neck", "mask"] and rng.randf() < 0.55:
			out[key] = ch[0][0]
			continue
		out[key] = ch[rng.randi_range(0, ch.size() - 1)][0]
	return out


## 모습 비교용 글자 (받은 모습이 바뀌었는지)
static func key_of(d: Dictionary) -> String:
	return JSON.stringify(normalize(d), "", true)


## 같이 하는 사람은 모두 같은 씨앗: 고른 것 말고는(눈썹 기울기·신발 등) 아무것도 바뀌지 않게
static func seed_of(_d: Dictionary = {}) -> int:
	return 20270102


## customer.gd 가 몸을 만들 때 쓰는 겉모습(look_override)으로
static func to_look(d: Dictionary) -> Dictionary:
	var a := normalize(d)
	var mouth_w := 1.0
	match str(a["mouth"]):
		"small": mouth_w = 0.75
		"wide": mouth_w = 1.25
		"pout": mouth_w = 0.85
	var frame := "#1f1f1f"
	if str(a["glasses"]) == "horn":
		frame = "#5a3a22"
	return {
		"av": true,
		"skin": Color(str(a["skin"])), "face": str(a["face"]), "eye": str(a["eye"]), "eye_color": str(a["eye_color"]),
		"brow": str(a["brow"]), "nose": str(a["nose"]), "mouth": str(a["mouth"]), "mouth_w": mouth_w, "eye_gap": 0.048,
		"blush": str(a["blush"]) != "none", "blush_level": str(a["blush"]), "freckles": bool(a["freckles"]),
		"hair": int(a["hair"]), "hair_c": Color(str(a["hair_c"])),
		"av_height": 0, "av_build": 0, "apron_c": str(a["apron_c"]),
		"beard": false, "beard_kind": str(a["beard"]),
		"glasses": str(a["glasses"]), "frame_color": frame,
		"head_acc": str(a["head"]), "head_c": str(a["head_c"]), "ear_acc": str(a["ear"]), "mark": str(a["mark"]),
		"neck": str(a["neck"]), "neck_c": str(a["neck_c"]), "mask": bool(a["mask"]),
	}


## 제빵 모자 띠 반지름: 머리 모양마다 머리카락이 모자 밖으로 안 나오게
static func hat_radius(hair_style: int) -> float:
	return float((spec().get("hair_fit", {}) as Dictionary).get(str(hair_style), 0.125))


static func skin_color(d: Dictionary) -> Color:
	return Color(str(normalize(d)["skin"]))
