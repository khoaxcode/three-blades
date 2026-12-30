extends CharacterBody3D

# Tốc độ di chuyển của nhân vật
@export var speed: float = 5.0

# Texture 3 góc nhìn (mặt trước, sau lưng, nhìn ngang sang phải)
@export var tex_front: Texture2D = preload("res://assets/sprites/knight_idle_front.png")
@export var tex_back: Texture2D = preload("res://assets/sprites/knight_idle_back.png")
@export var tex_side: Texture2D = preload("res://assets/sprites/knight_idle_side.png")

@onready var sprite: Sprite3D = $Sprite3D


func _physics_process(delta: float) -> void:
	# Áp dụng trọng lực khi nhân vật ở trên không
	if not is_on_floor():
		velocity += get_gravity() * delta

	# Đọc hướng di chuyển từ WASD / phím mũi tên
	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	velocity.x = input_dir.x * speed
	velocity.z = input_dir.y * speed

	_update_facing(input_dir)
	move_and_slide()


func _update_facing(dir: Vector2) -> void:
	# Giữ nguyên hướng cũ khi đứng yên
	if dir.length_squared() < 0.001:
		return
	if absf(dir.x) >= absf(dir.y):
		sprite.texture = tex_side
		sprite.flip_h = dir.x < 0.0
	elif dir.y < 0.0:
		sprite.texture = tex_back
		sprite.flip_h = false
	else:
		sprite.texture = tex_front
		sprite.flip_h = false
