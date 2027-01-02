extends SceneTree
## 효과음 미리 만들기: assets/sfx/*.res 를 새로 만든다.
##   Godot --headless --path . -s tools/bake_sfx.gd
## 소리 만드는 코드(sfx.gd)를 바꾸면 다시 돌려야 한다 (build_desktop.sh 가 올릴 때마다 돌림).
## 미리 만든 목록(_warm_jobs) + 가게 장면을 잠깐 띄워 기구들이 만드는 소리까지 담는다.
## 가게 장면은 PC 저장 파일을 읽으므로 돌리기 전 내용을 그대로 되돌려 둔다.

var Sfx
var f := 0
var main: Node
var had := false
var backup := ""


func _process(_d: float) -> bool:
	f += 1
	if f == 1:
		Sfx = load("res://scripts/sfx.gd")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Sfx.BAKED_DIR))
		var dir := DirAccess.open(Sfx.BAKED_DIR)
		for fn in dir.get_files():
			if fn.ends_with(".res"):
				dir.remove(fn)
		Sfx.bake_mode = true
		for job: Callable in Sfx.call("_warm_jobs"):
			job.call()
		had = FileAccess.file_exists("user://save.json")
		if had:
			backup = FileAccess.get_file_as_string("user://save.json")
		main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
		root.add_child(main)
	if f == 30:
		main.queue_free()
	if f == 32:
		if had:
			var fw := FileAccess.open("user://save.json", FileAccess.WRITE)
			fw.store_string(backup)
			fw.close()
		print("baked %d sounds" % DirAccess.get_files_at(Sfx.BAKED_DIR).size())
		quit()
	return false
