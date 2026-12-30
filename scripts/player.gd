extends CharacterBody3D

# Tốc độ di chuyển của nhân vật
@export var speed: float = 5.0


func _physics_process(delta: float) -> void:
	# Áp dụng trọng lực khi nhân vật ở trên không
	if not is_on_floor():
		velocity += get_gravity() * delta

	# Đọc hướng di chuyển từ WASD / phím mũi tên
	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity.x = input_dir.x * speed
	velocity.z = input_dir.y * speed

	move_and_slide()
