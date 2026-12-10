extends Node
## 효과음 / 배경음 재생. main의 Audio 노드. 일시정지 중에도 동작(UI 클릭음).

const STREAMS := {
	"hit": preload("res://assets/sounds/hit.wav"),
	"plop": preload("res://assets/sounds/plop.wav"),
	"horn": preload("res://assets/sounds/horn.wav"),
	"success": preload("res://assets/sounds/success.wav"),
	"fail": preload("res://assets/sounds/fail.wav"),
	"click": preload("res://assets/sounds/click.wav"),
}
const BGM := preload("res://assets/sounds/bgm.wav")
const ENGINE := preload("res://assets/sounds/engine.wav")

const BGM_VOLUME_DB := -14.0
## 소리 전체(배경음·효과음·차 엔진음) 잠시 끔 — 음악·효과음은 나중에 새로 넣을 예정. 다시 켜려면 true.
const SOUND_ENABLED := false

var _bgm: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), not SOUND_ENABLED)
	_bgm = AudioStreamPlayer.new()
	_bgm.stream = make_loop(BGM)
	_bgm.volume_db = BGM_VOLUME_DB
	add_child(_bgm)


func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = STREAMS[name]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func start_bgm() -> void:
	if not _bgm.playing:
		_bgm.play()


func stop_bgm() -> void:
	_bgm.stop()


## WAV를 끊김 없이 반복되도록 설정 (리소스 공유이므로 한 번만 바뀜).
static func make_loop(stream: AudioStreamWAV) -> AudioStreamWAV:
	if stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	return stream


## 다른 노드(자동차, 열매)가 쓰는 3D 사운드 플레이어.
static func make_3d(stream: AudioStream, volume_db := 0.0, max_distance := 40.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.max_distance = max_distance
	p.unit_size = 6.0
	return p
