extends Node3D
## 횡단보도 하나. 신호가 있으면 보행 신호 RED 8초 ⇄ GREEN 6초 (플레이어가 40m 안에 오면 RED부터 시작).
## GREEN이면 차들이 정지선에서 멈춘다(cars_must_stop). 신호 없는 곳은 늘 NONE.
## 신호등 소품(TrafficLight.glb의 Red/Green 노드)을 props의 signal 위치에 세우고 불빛을 바꾼다.

signal passed(index: int)

enum Light { NONE, RED, GREEN }

const Props = preload("res://scripts/props.gd")
const RED_TIME := 8.0
const GREEN_TIME := 6.0
const START_DIST := 40.0
const STOP_GAP := 3.5  # 횡단보도 끝에서 정지한 차 중심까지 (차 길이 절반 2m + 여유 1.5m)

var index := -1
var section: Dictionary = {}
var light: Light = Light.NONE
var course
var _player: Node3D
var _t := 0.0
var _running := false
var _passed := false
var _lamps: Array = []  # [{red: MeshInstance3D, green: MeshInstance3D}]
var _mat_on := {}
var _mat_off: StandardMaterial3D


func setup(p_index: int, p_section: Dictionary, p_course, p_player: Node3D, signal_props: Array) -> void:
	index = p_index
	section = p_section
	course = p_course
	_player = p_player
	process_mode = Node.PROCESS_MODE_PAUSABLE
	light = Light.RED if section.get("signal", false) else Light.NONE
	if light == Light.NONE:
		return
	_mat_off = _mat(Color(0.18, 0.18, 0.18), false)
	_mat_on = {"red": _mat(Color(1.0, 0.15, 0.1), true), "green": _mat(Color(0.2, 1.0, 0.45), true)}
	for node in Props.place(self, signal_props, ["signal"]):
		_lamps.append({"red": node.find_child("Red", true, false), "green": node.find_child("Green", true, false)})
	_show()


## 셰이더 워밍업용: 신호가 바뀔 때 처음 쓰는 재질들
func warm_materials() -> Array:
	return ([_mat_off] + _mat_on.values()) if _mat_off else []


func cars_must_stop() -> bool:
	return light == Light.GREEN


## 이 방향(dir)으로 달리는 차의 정지선 s
func stop_line(dir: int) -> float:
	return section.from - STOP_GAP if dir > 0 else section.to + STOP_GAP


## 교차 차량이 횡단보도 중심에서 떨어져 멈춰야 하는 거리 (사람이 지나는 폭 절반 + 차 절반 + 여유)
func cross_clearance() -> float:
	var half: float = (section.to - section.from) / 2.0
	var lanes: Array = course.cross_at(section.from + 0.01).lanes
	for o in lanes:
		half = maxf(half, absf(o) + 0.5)
	return half + STOP_GAP


func _process(delta: float) -> void:
	if _player == null:
		return
	var ps: float = _player.s
	if not _passed and ps > section.to:
		_passed = true
		print("CROSS: %d passed t_light=%s" % [index, Light.keys()[light]])
		passed.emit(index)
	if light == Light.NONE:
		return
	if not _running and section.from - ps <= START_DIST:
		_running = true
		_t = 0.0
		_set_light(Light.RED)
	if not _running:
		return
	_t += delta
	var limit := RED_TIME if light == Light.RED else GREEN_TIME
	if _t >= limit:
		_t = 0.0
		_set_light(Light.GREEN if light == Light.RED else Light.RED)


func _set_light(l: Light) -> void:
	print("LIGHT: %d %s" % [index, Light.keys()[l]])
	light = l
	_show()


func _show() -> void:
	for lamp in _lamps:
		for key in ["red", "green"]:
			var mi = lamp[key]
			if mi is MeshInstance3D:
				var on: bool = (key == "red" and light == Light.RED) or (key == "green" and light == Light.GREEN)
				mi.material_override = _mat_on[key] if on else _mat_off


func _mat(c: Color, emit: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if emit:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.0
	return m
