extends CharacterBody3D

# Tốc độ di chuyển của nhân vật
@export var speed: float = 5.0

@onready var sprite: AnimatedSprite3D = $AnimatedSprite3D

# Lưu hướng nhìn cuối cùng (front / back / side)
var _facing: String = "front"


func _ready() -> void:
	# Hỗ trợ leo dốc/bậc thang mượt và bám mặt đất ổn định khi xuống dốc
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.25


func _physics_process(delta: float) -> void:
	# Áp dụng trọng lực khi nhân vật ở trên không
	if not is_on_floor():
		velocity += get_gravity() * delta

	# Đọc hướng di chuyển từ WASD / phím mũi tên
	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity.x = input_dir.x * speed
	velocity.z = input_dir.y * speed

	_update_animation(input_dir)
	move_and_slide()


func _update_animation(dir: Vector2) -> void:
	# Đứng yên thì quay về idle theo hướng hiện tại
	if dir.length_squared() < 0.001:
		_play_if_needed("idle_" + _facing)
		return

	if absf(dir.x) >= absf(dir.y):
		_facing = "side"
		sprite.flip_h = dir.x < 0.0
	elif dir.y < 0.0:
		_facing = "back"
		sprite.flip_h = false
	else:
		_facing = "front"
		sprite.flip_h = false

	_play_if_needed("walk_" + _facing)


func _play_if_needed(anim: String) -> void:
	if sprite.animation != anim or not sprite.is_playing():
		sprite.play(anim)
