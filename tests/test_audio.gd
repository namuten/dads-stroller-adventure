extends SceneTree
## Run: godot --headless --path . -s tests/test_audio.gd

const Audio = preload("res://scripts/audio.gd")

var _failures := 0


func _init() -> void:
	var n: int = Audio.BGM_TRACKS.size()
	_true(n >= 1, "1곡 이상")
	var seen := {}
	for i in 400:
		var first: int = Audio.pick_track(-1, n)
		seen[first] = true
		_true(first >= 0 and first < n, "첫 곡 범위")
	_true(seen.size() == n, "첫 곡으로 모든 곡이 나올 수 있음")
	for last in (n if n > 1 else 0):
		for i in 50:
			var k: int = Audio.pick_track(last, n)
			_true(k != last and k >= 0 and k < n, "직전 곡과 다름 (last=%d, got=%d)" % [last, k])
	_true(Audio.pick_track(0, 1) == 0, "1곡이면 0")
	for s in Audio.BGM_TRACKS:
		_true(s is AudioStreamMP3 and s.get_length() > 60.0, "곡 길이 60초 이상")
	_true(Audio.HORN_VOLUME_DB <= -16.0, "경적 줄임")
	_true(Audio.ENGINE_VOLUME_DB <= -16.0 and Audio.ENGINE_MAX_DISTANCE <= 30.0, "엔진음 줄임")
	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _true(c: bool, label: String) -> void:
	if not c:
		_failures += 1
		printerr("FAIL: " + label)
