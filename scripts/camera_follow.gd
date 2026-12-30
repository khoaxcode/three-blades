@tool
extends Camera3D

# Mục tiêu để camera bám theo
@export var target: Node3D
# Độ mượt khi bám theo
@export var follow_speed: float = 6.0
# Góc cúi camera theo độ (mặc định -35° giữ nguyên góc nhìn ban đầu)
@export_range(-80.0, -5.0, 0.5, "suffix:°") var camera_pitch: float = -35.0:
	set(value):
		camera_pitch = value
		if is_node_ready():
			_apply_pitch(Engine.is_editor_hint())

var _offset: Vector3 = Vector3(0.0, 11.985, 12.773)
var _orbit_distance: float = 20.8952
var _focus_offset: Vector3 = Vector3(0.0, 0.0, -4.3434)
var _initialized: bool = false


func _ready() -> void:
	var initial_pitch := rotation_degrees.x
	_cache_orbit_from_transform()
	var pitch_changed := absf(camera_pitch - initial_pitch) > 0.01
	_apply_pitch(Engine.is_editor_hint() or pitch_changed)


func _cache_orbit_from_transform() -> void:
	# Tính khoảng cách và điểm ngắm từ vị trí ban đầu để đổi pitch không làm lệch khung hình
	if target:
		var current_offset := global_position - target.global_position
		var sin_p := sin(deg_to_rad(-rotation_degrees.x))
		var cos_p := cos(deg_to_rad(-rotation_degrees.x))
		if sin_p > 0.05 and current_offset.y > 0.1:
			_orbit_distance = current_offset.y / sin_p
			_focus_offset = Vector3(
				current_offset.x,
				0.0,
				current_offset.z - _orbit_distance * cos_p
			)
			_offset = current_offset
	_initialized = true


func _apply_pitch(snap_position: bool) -> void:
	if not _initialized:
		_cache_orbit_from_transform()
	rotation_degrees.x = camera_pitch
	var pitch_rad := deg_to_rad(-camera_pitch)
	_offset = Vector3(
		_focus_offset.x,
		sin(pitch_rad) * _orbit_distance,
		_focus_offset.z + cos(pitch_rad) * _orbit_distance
	)
	if snap_position and target:
		global_position = target.global_position + _offset


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not target:
		return
	# Di chuyển mượt theo nhân vật, giữ nguyên góc nhìn và FOV
	var desired_pos := target.global_position + _offset
	global_position = global_position.lerp(desired_pos, 1.0 - exp(-follow_speed * delta))
