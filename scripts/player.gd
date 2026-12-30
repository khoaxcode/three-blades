extends CharacterBody3D

# Tốc độ di chuyển của nhân vật
@export var speed: float = 5.0

@onready var sprite: AnimatedSprite3D = $AnimatedSprite3D

# Lưu hướng nhìn cuối cùng (front / back / side) và vị trí trại ban đầu
var _facing: String = "front"
var _camp_spawn: Vector3 = Vector3.ZERO


func _ready() -> void:
	# Hỗ trợ leo dốc/bậc thang mượt và bám mặt đất ổn định khi xuống dốc
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.25
	_camp_spawn = global_position
	add_to_group("player")
	if sprite:
		sprite.frame_changed.connect(_sync_sprite_material)
		sprite.animation_changed.connect(_sync_sprite_material)
		_sync_sprite_material()


func _unhandled_input(event: InputEvent) -> void:
	# Nhấn R để quay ngay về vị trí trại lửa
	var pressed_r := event.is_action_pressed("return_camp")
	if not pressed_r and event is InputEventKey:
		var key_ev := event as InputEventKey
		pressed_r = key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_R
	if pressed_r:
		return_to_camp()


func return_to_camp() -> void:
	global_position = _camp_spawn
	velocity = Vector3.ZERO
	_facing = "front"
	sprite.flip_h = false
	_play_if_needed("idle_front")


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
	_sync_sprite_material()


func _sync_sprite_material() -> void:
	if not sprite or not sprite.sprite_frames:
		return
	var mat := sprite.material_override as ShaderMaterial
	if not mat:
		return
	var tex := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	if tex:
		mat.set_shader_parameter("albedo_tex", tex)
