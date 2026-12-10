extends RefCounted
## 장애물 배치 계획 (순수 함수, 시드 고정).
## 줄(row) 단위: {"distance": float, "items": [{"lane": int, "kind": String}, ...]}
## 회피 가능 보장: 한 줄에 최대 2레인만 막고, 줄 간격은 MIN_GAP 이상.

const KINDS := ["pot", "sign", "pedestrian", "fruit_pile", "falling_fruit"]
## 종류별 가중치 (KINDS 순서)
const WEIGHTS := [1.0, 1.0, 1.0, 1.2, 1.8]

const MIN_GAP := 12.0
const MAX_GAP := 22.0
const START_SAFE := 30.0
const END_SAFE := 25.0
const LANE_COUNT := 3


static func generate(seed: int, course_length: float, start_safe := START_SAFE, end_safe := END_SAFE) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rows: Array = []
	var d := start_safe
	while d <= course_length - end_safe:
		var blocked := 1 if rng.randf() < 0.55 else 2
		var lanes := [0, 1, 2]
		_shuffle(lanes, rng)
		var items: Array = []
		for i in blocked:
			items.append({"lane": lanes[i], "kind": _pick_kind(rng)})
		rows.append({"distance": d, "items": items})
		d += rng.randf_range(MIN_GAP, MAX_GAP)
	return rows


## 구간 길이에 맞춘 시작/끝 여유 거리: (min(30, 15%), min(25, 10%))
static func margins_for(length: float) -> Vector2:
	return Vector2(minf(START_SAFE, length * 0.15), minf(END_SAFE, length * 0.1))


static func free_lanes(row: Dictionary) -> Array:
	var used := {}
	for it in row["items"]:
		used[it["lane"]] = true
	var free: Array = []
	for lane in LANE_COUNT:
		if not used.has(lane):
			free.append(lane)
	return free


static func is_passable(rows: Array) -> bool:
	var prev := -INF
	for row in rows:
		if free_lanes(row).is_empty():
			return false
		if row["distance"] - prev < MIN_GAP:
			return false
		prev = row["distance"]
	return true


static func _pick_kind(rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for w in WEIGHTS:
		total += w
	var r := rng.randf() * total
	for i in KINDS.size():
		r -= WEIGHTS[i]
		if r <= 0.0:
			return KINDS[i]
	return KINDS[KINDS.size() - 1]


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
