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
## 배경음악: 사용자 저장소 nyearha의 악보 렌더 음원 (tools/import_bgm.sh로 가져옴). 무작위 순서로 이어 재생.
const BGM_TRACKS := [
	preload("res://assets/sounds/bgm/canon.mp3"),
	preload("res://assets/sounds/bgm/godfather.mp3"),
	preload("res://assets/sounds/bgm/cinema_paradiso.mp3"),
	preload("res://assets/sounds/bgm/you_raise_me_up.mp3"),
	preload("res://assets/sounds/bgm/blue.mp3"),
	preload("res://assets/sounds/bgm/golden.mp3"),
	preload("res://assets/sounds/bgm/riverlight.mp3"),
	preload("res://assets/sounds/bgm/shampoo.mp3"),
]
const ENGINE := preload("res://assets/sounds/engine.wav")

const BGM_VOLUME_DB := -10.0
## 자동차 엔진음 (car_system.gd가 씀). 배경음이 묻히지 않게 작게·가까이서만
## 경적: 원본이 다른 소리보다 20dB 가까이 커서(-7.8 LUFS) 크게 줄임
const HORN_VOLUME_DB := -16.0
const ENGINE_VOLUME_DB := -16.0
const ENGINE_MAX_DISTANCE := 30.0
## 소리 전체(배경음·효과음·차 엔진음) 켜기/끄기
const SOUND_ENABLED := true

var _bgm: AudioStreamPlayer
var _last_track := -1
var _bgm_on := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), not SOUND_ENABLED)
	_bgm = AudioStreamPlayer.new()
	_bgm.volume_db = BGM_VOLUME_DB
	_bgm.finished.connect(_next_track)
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
	_bgm_on = true
	if not _bgm.playing:
		_next_track()


func stop_bgm() -> void:
	_bgm_on = false
	_bgm.stop()


## 직전 곡과 다른 곡을 무작위로 골라 재생 (곡이 끝나면 다시 불림)
func _next_track() -> void:
	if not _bgm_on:
		return
	_last_track = pick_track(_last_track, BGM_TRACKS.size())
	var s: AudioStream = BGM_TRACKS[_last_track]
	if s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = false
	_bgm.stream = s
	_bgm.play()


## 0..n-1 중 last가 아닌 번호 (n이 1이면 0)
static func pick_track(last: int, n: int) -> int:
	if n <= 1:
		return 0
	if last < 0 or last >= n:
		return randi() % n
	var i := randi() % (n - 1)
	return i + 1 if i >= last else i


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
