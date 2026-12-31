@tool
extends Camera3D

# Mục tiêu để camera bám theo
@export var target: Node3D
# Độ mượt khi bám theo
@export_range(1.0, 25.0, 0.5) var follow_speed: float = 6.0

# Chế độ góc nhìn diorama mới (bật trong main.tscn để khớp concept Titan, giữ tắt mặc định cho các scene khác)
@export_group("Diorama Camera (Concept Framing)")
@export var enable_diorama_preset: bool = false:
	set(value):
		enable_diorama_preset = value
		if is_node_ready():
			_apply_active_camera(true)

@export_range(-45.0, -5.0, 0.25, "suffix:°") var diorama_pitch: float = -17.5:
	set(value):
		diorama_pitch = value
		if is_node_ready() and enable_diorama_preset and not _using_legacy:
			_apply_active_camera(true)

@export_range(-30.0, 30.0, 0.5, "suffix:°") var diorama_yaw: float = 0.0:
	set(value):
		diorama_yaw = value
		if is_node_ready() and enable_diorama_preset and not _using_legacy:
			_apply_active_camera(true)

@export_range(18.0, 65.0, 0.5, "suffix:°") var diorama_fov: float = 38.0:
	set(value):
		diorama_fov = value
		if is_node_ready() and enable_diorama_preset and not _using_legacy:
			_apply_active_camera(true)

@export_range(10.0, 45.0, 0.25, "suffix:m") var diorama_distance: float = 25.5:
	set(value):
		diorama_distance = value
		if is_node_ready() and enable_diorama_preset and not _using_legacy:
			_apply_active_camera(true)

@export var diorama_focus_offset: Vector3 = Vector3(-1.4, 1.0, -4.6):
	set(value):
		diorama_focus_offset = value
		if is_node_ready() and enable_diorama_preset and not _using_legacy:
			_apply_active_camera(true)

@export_group("Legacy Camera (Key C Toggle)")
@export var allow_legacy_toggle: bool = true
# Góc cúi camera cũ theo độ (mặc định -35° giữ nguyên góc nhìn ban đầu)
@export_range(-80.0, -5.0, 0.5, "suffix:°") var camera_pitch: float = -35.0:
	set(value):
		camera_pitch = value
		if is_node_ready() and (not enable_diorama_preset or _using_legacy):
			_apply_active_camera(Engine.is_editor_hint() or _using_legacy)

@export_range(15.0, 60.0, 0.5, "suffix:°") var legacy_fov: float = 30.0
@export var legacy_offset: Vector3 = Vector3(0.0, 11.985, 12.773)
@export_range(1.0, 30.0, 0.5) var mode_blend_speed: float = 9.0

var _offset: Vector3 = Vector3(0.0, 11.985, 12.773)
var _orbit_distance: float = 20.8952
var _focus_offset: Vector3 = Vector3(0.0, 0.0, -4.3434)
var _initialized: bool = false
var _using_legacy: bool = false
var _target_fov: float = 30.0
var _target_rot: Vector3 = Vector3(-35.0, 0.0, 0.0)


func _ready() -> void:
	_using_legacy = not enable_diorama_preset
	_cache_legacy_orbit_from_transform()
	_apply_active_camera(true)


func set_camera_mode(use_legacy: bool, instant: bool = true) -> void:
	_using_legacy = use_legacy
	_apply_active_camera(instant)


func is_using_legacy_camera() -> bool:
	return _using_legacy


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not enable_diorama_preset or not allow_legacy_toggle:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_C:
			_using_legacy = not _using_legacy
			_apply_active_camera(false)


func _cache_legacy_orbit_from_transform() -> void:
	# Giữ nguyên hành vi tương thích ngược cho các scene không bật diorama preset (như market.tscn)
	if not enable_diorama_preset and target:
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
	else:
		var sin_p := sin(deg_to_rad(-camera_pitch))
		var cos_p := cos(deg_to_rad(-camera_pitch))
		if sin_p > 0.05 and legacy_offset.y > 0.1:
			_orbit_distance = legacy_offset.y / sin_p
			_focus_offset = Vector3(
				legacy_offset.x,
				0.0,
				legacy_offset.z - _orbit_distance * cos_p
			)
	_initialized = true


func _compute_diorama_offset() -> Vector3:
	var rot_basis := Basis.from_euler(Vector3(deg_to_rad(diorama_pitch), deg_to_rad(diorama_yaw), 0.0))
	# Camera nhìn dọc theo -Z cục bộ, nên lùi về phía +Z cục bộ theo diorama_distance tính từ điểm focus
	return diorama_focus_offset + rot_basis.z * diorama_distance


func _compute_legacy_offset() -> Vector3:
	var pitch_rad := deg_to_rad(-camera_pitch)
	return Vector3(
		_focus_offset.x,
		sin(pitch_rad) * _orbit_distance,
		_focus_offset.z + cos(pitch_rad) * _orbit_distance
	)


func _apply_active_camera(snap_position: bool) -> void:
	if not _initialized:
		_cache_legacy_orbit_from_transform()

	if enable_diorama_preset and not _using_legacy:
		_offset = _compute_diorama_offset()
		_target_rot = Vector3(diorama_pitch, diorama_yaw, 0.0)
		_target_fov = diorama_fov
	else:
		_offset = _compute_legacy_offset()
		_target_rot = Vector3(camera_pitch, 0.0, 0.0)
		_target_fov = legacy_fov if enable_diorama_preset else fov

	if snap_position:
		rotation_degrees = _target_rot
		fov = _target_fov
		if target:
			global_position = target.global_position + _offset


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not target:
		return
	var pos_alpha := 1.0 - exp(-follow_speed * delta)
	var desired_pos := target.global_position + _offset
	global_position = global_position.lerp(desired_pos, pos_alpha)

	if enable_diorama_preset:
		var blend_alpha := 1.0 - exp(-mode_blend_speed * delta)
		rotation_degrees = rotation_degrees.lerp(_target_rot, blend_alpha)
		fov = lerpf(fov, _target_fov, blend_alpha)
