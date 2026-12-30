extends SceneTree
## 아이콘(icon.png)과 로딩 화면 그림(splash.png)을 만든다. 실행:
##   Godot --headless --path . -s res://tools/make_brand_images.gd
## 기본 도형(초승달 모양 + 결 + 소금 알갱이)만으로 그린다. 크게 그린 뒤 줄여서 테두리를 부드럽게.

const CREAM := Color("#fbf3e3")
const CREAM_DARK := Color("#efd4a6")


func _initialize() -> void:
	var icon := _render(256, true)
	icon.save_png("res://assets/brand/icon.png")
	var splash := _render_splash(640, 360)
	splash.save_png("res://assets/brand/splash.png")
	print("saved icon.png, splash.png")
	quit()


## 정사각 아이콘: 둥근 크림색 배경 위에 소금빵
func _render(size: int, background: bool) -> Image:
	var ss := 3
	var n := size * ss
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for py in n:
		for px in n:
			var x := (float(px) + 0.5) / n
			var y := (float(py) + 0.5) / n
			var c := Color(0, 0, 0, 0)
			if background:
				c = _rounded_bg(x, y)
			c = _over(c, _bread(Vector2(x, y), Vector2(0.5, 0.6), 0.84))
			img.set_pixel(px, py, c)
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return img


## 로딩 화면: 투명 배경, 가운데 소금빵 (배경색은 프로젝트 설정 boot_splash/bg_color)
func _render_splash(w: int, h: int) -> Image:
	var ss := 2
	var img := Image.create(w * ss, h * ss, false, Image.FORMAT_RGBA8)
	var aspect := float(w) / float(h)
	for py in h * ss:
		for px in w * ss:
			var x := (float(px) + 0.5) / (w * ss) * aspect
			var y := (float(py) + 0.5) / (h * ss)
			img.set_pixel(px, py, _bread(Vector2(x, y), Vector2(aspect * 0.5, 0.6), 0.62))
	img.resize(w, h, Image.INTERPOLATE_LANCZOS)
	return img


func _rounded_bg(x: float, y: float) -> Color:
	var r := 0.2
	var q := Vector2(absf(x - 0.5), absf(y - 0.5)) - Vector2(0.5 - r, 0.5 - r)
	var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r
	if d > 0.0:
		return Color(0, 0, 0, 0)
	return CREAM.lerp(CREAM_DARK, clampf(y * 1.1, 0.0, 1.0))


## 앞에서 비스듬히 본 소금빵 한 개. center: 바닥 가운데, w: 전체 폭
func _bread(p: Vector2, center: Vector2, w: float) -> Color:
	var u := (p.x - center.x) / (w * 0.5)          # -1 ~ 1 (양 끝)
	var v := (p.y - center.y) / (w * 0.5)          # 0 = 바닥, 위가 -
	var out := Color(0, 0, 0, 0)
	# 바닥 그림자
	var sh := Vector2(u / 1.08, (v - 0.07) / 0.09).length()
	if sh < 1.0:
		out = Color(0.3, 0.17, 0.06, 0.28 * (1.0 - sh * sh))
	# 버터에 튀겨진 바삭한 테두리 (빵보다 넓고 납작, 진한 갈색, 가장자리 들쭉날쭉)
	var wob := 1.0 + 0.05 * sin(u * 17.0) + 0.03 * sin(u * 31.0 + 1.3)
	var sk := Vector2(u / (1.06 * wob), (v - 0.005) / 0.075).length()
	if sk < 1.0:
		var skc := Color("#9a5a22").lerp(Color("#c07a35"), clampf(-v * 8.0 + 0.4, 0.0, 1.0))
		out = _over(out, Color(skc, _edge(1.0 - sk, 0.06)))
	# 몸통: 말린 반죽 마디 5개가 살짝 겹친 모양 (양 끝 작고 가운데 크게).
	# 바깥 마디부터 그리고 가운데 마디가 맨 위. 마디 둘레의 밝은 띠가 결 사이 속살처럼 보인다.
	# [가운데 x, 가운데 y, 가로 반지름, 세로 반지름, 기울기]
	var lobes := []
	var us := [-0.78, -0.47, -0.16, 0.16, 0.47, 0.78]
	var rys := [0.24, 0.37, 0.45, 0.45, 0.37, 0.24]
	var rxs := [0.2, 0.25, 0.27, 0.27, 0.25, 0.2]
	for i in us.size():
		lobes.append([us[i], -float(rys[i]) * 0.62, rxs[i], rys[i], -0.42])
	for L in lobes:
		var d := Vector2(u - float(L[0]), v - float(L[1]))
		var ca := cos(float(L[4]))
		var sa := sin(float(L[4]))
		var q := Vector2((d.x * ca + d.y * sa) / float(L[2]), (-d.x * sa + d.y * ca) / float(L[3]))
		if v > 0.03:
			continue  # 바닥은 평평
		var r := q.length()
		if r >= 1.0:
			continue
		# 둥근 면 음영: 가운데 밝고 둘레 진하게, 왼쪽 위 빛
		var light := clampf(0.55 - 0.45 * q.x * 0.6 - 0.6 * q.y, 0.0, 1.0)
		var c := Color("#9c561d").lerp(Color("#dd9a48"), clampf((1.0 - r * r) * 0.9 + light * 0.35, 0.0, 1.0))
		# 위쪽은 더 진하게 구움
		c = c.lerp(Color("#8a4716"), 0.25 * clampf(-q.y, 0.0, 1.0))
		# 버터 광택 하이라이트
		var hl := Vector2((q.x + 0.35) / 0.32, (q.y + 0.45) / 0.2).length()
		if hl < 1.0:
			c = c.lerp(Color("#fff0cf"), 0.45 * (1.0 - hl * hl))
		# 아래쪽 그늘
		c = c.darkened(0.2 * smoothstep(0.1, 0.03, -v) )
		# 둘레: 바깥 진한 선 + 그 안쪽 밝은 속살 띠
		if r > 0.9:
			c = c.lerp(Color("#f4d79e"), clampf((r - 0.9) / 0.04, 0.0, 1.0) * clampf((0.97 - r) / 0.03, 0.0, 1.0) * 0.85)
		if r > 0.955:
			c = c.lerp(Color("#6a3510"), clampf((r - 0.955) / 0.045, 0.0, 1.0) * 0.8)
		out = _over(out, Color(c, _edge(1.0 - r, 0.025)))
	# 소금: 윗면 가운데에만 몇 알
	var salt := [Vector2(-0.12, -0.6), Vector2(0.0, -0.65), Vector2(0.1, -0.58), Vector2(-0.04, -0.53), Vector2(0.06, -0.49)]
	for s: Vector2 in salt:
		var d := Vector2(u - s.x, v - s.y)
		var rot := Vector2(d.x * 0.8 - d.y * 0.6, d.x * 0.6 + d.y * 0.8)
		var m := maxf(absf(rot.x), absf(rot.y))
		if m < 0.022:
			out = _over(out, Color("#fffdf6"))
		elif m < 0.03:
			out = _over(out, Color(0.55, 0.45, 0.35, 0.35))
	return out


func _edge(d: float, soft: float) -> float:
	return clampf(d / soft, 0.0, 1.0)


func _over(dst: Color, src: Color) -> Color:
	var a := src.a + dst.a * (1.0 - src.a)
	if a <= 0.0001:
		return Color(0, 0, 0, 0)
	var rgb := (Color(src.r, src.g, src.b) * src.a + Color(dst.r, dst.g, dst.b) * dst.a * (1.0 - src.a)) / a
	return Color(rgb.r, rgb.g, rgb.b, a)
