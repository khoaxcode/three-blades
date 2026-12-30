extends Camera3D

# Mục tiêu để camera bám theo
@export var target: Node3D
# Độ mượt khi bám theo
@export var follow_speed: float = 6.0

var _offset: Vector3


func _ready() -> void:
	# Lưu khoảng cách ban đầu giữa camera và nhân vật
	if target:
		_offset = global_position - target.global_position


func _physics_process(delta: float) -> void:
	if not target:
		return
	# Di chuyển mượt theo nhân vật, giữ nguyên góc nhìn và FOV
	var desired_pos := target.global_position + _offset
	global_position = global_position.lerp(desired_pos, 1.0 - exp(-follow_speed * delta))
