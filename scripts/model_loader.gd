extends RefCounted
## Blender GLB 에셋 로더. 파일이 없으면 null → 호출 쪽에서 기본 도형 모델로 대체.

const DIR := "res://assets/models/"


static func instance(name: String) -> Node3D:
	var path := DIR + name + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	return scene.instantiate() as Node3D if scene else null


## 모델 안의 첫 애니메이션을 반복 재생하고 AnimationPlayer를 돌려준다 (없으면 null).
static func play_loop(model: Node) -> AnimationPlayer:
	var found := model.find_children("*", "AnimationPlayer", true, false)
	if found.is_empty():
		return null
	var ap := found[0] as AnimationPlayer
	for anim_name in ap.get_animation_list():
		if anim_name == "RESET":
			continue
		ap.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
		ap.play(anim_name)
		return ap
	return null
