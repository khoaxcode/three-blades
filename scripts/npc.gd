@tool
class_name VillagerNPC
extends StaticBody3D

# NPC dân làng tái sử dụng: billboard + bóng đổ, nhịp thở nhún 1 px giật nấc pha ngẫu nhiên,
# và chuyển sang hướng nhìn người chơi khi trong bán kính look_range (mặc định 3 m), rồi quay lại hướng cũ.

enum Facing {
	FRONT = 0,
	BACK = 1,
	LEFT = 2,
	RIGHT = 3,
}

@export var texture_front: Texture2D:
	set(v):
		texture_front = v
		_refresh_visual()

@export var texture_back: Texture2D:
	set(v):
		texture_back = v
		_refresh_visual()

@export var texture_side: Texture2D:
	set(v):
		texture_side = v
		_refresh_visual()

@export var default_facing: Facing = Facing.FRONT:
	set(v):
		default_facing = v
		_current_facing = v
		_refresh_visual()

@export_range(0.5, 8.0, 0.1) var look_range: float = 3.0
@export_range(0.6, 3.0, 0.1) var breath_period: float = 1.4

@onready var sprite: Sprite3D = $Sprite3D

var _base_offset_y: float = 32.0
var _breath_time: float = 0.0
var _current_facing: Facing = Facing.FRONT
var _player: Node3D = null
var _shader_mat: ShaderMaterial = null


func _ready() -> void:
	if sprite:
		_base_offset_y = sprite.offset.y
	_ensure_unique_material()
	_current_facing = default_facing
	_refresh_visual()
	if not Engine.is_editor_hint():
		_breath_time = randf() * breath_period
		_find_player()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not sprite:
		return

	# 1. Nhịp thở đứng yên: nhún 1 px theo bước (0 hoặc +1 px), pha ngẫu nhiên
	_breath_time = fmod(_breath_time + delta, breath_period)
	var bob_px := 1.0 if (_breath_time >= breath_period * 0.5) else 0.0
	var target_y := _base_offset_y + bob_px
	if sprite.offset.y != target_y:
		sprite.offset.y = target_y

	# 2. Chuyển sang hướng nhìn người chơi khi trong bán kính look_range (3 m), ra ngoài thì quay lại
	if not is_instance_valid(_player):
		_find_player()

	var target_facing := default_facing
	if is_instance_valid(_player):
		var to_player := Vector2(
			_player.global_position.x - global_position.x,
			_player.global_position.z - global_position.z
		)
		var dist_sq := to_player.length_squared()
		if dist_sq <= look_range * look_range and dist_sq > 0.0001:
			if absf(to_player.x) >= absf(to_player.y):
				target_facing = Facing.LEFT if to_player.x < 0.0 else Facing.RIGHT
			elif to_player.y < 0.0:
				target_facing = Facing.BACK
			else:
				target_facing = Facing.FRONT

	if target_facing != _current_facing:
		_current_facing = target_facing
		_apply_facing(_current_facing)


func _ensure_unique_material() -> void:
	if not sprite:
		return
	var mat := sprite.material_override as ShaderMaterial
	if mat:
		if not mat.resource_local_to_scene or _shader_mat != mat:
			mat = mat.duplicate() as ShaderMaterial
			mat.resource_local_to_scene = true
			sprite.material_override = mat
		_shader_mat = mat


func _refresh_visual() -> void:
	if not is_node_ready():
		return
	_apply_facing(_current_facing)


func _apply_facing(facing: Facing) -> void:
	if not sprite:
		return
	var tex: Texture2D = texture_front
	var flip := false
	match facing:
		Facing.FRONT:
			tex = texture_front
			flip = false
		Facing.BACK:
			tex = texture_back if texture_back else texture_front
			flip = false
		Facing.LEFT:
			tex = texture_side if texture_side else texture_front
			flip = true
		Facing.RIGHT:
			tex = texture_side if texture_side else texture_front
			flip = false

	sprite.texture = tex
	sprite.flip_h = flip
	if _shader_mat == null:
		_ensure_unique_material()
	if _shader_mat and tex:
		_shader_mat.set_shader_parameter("albedo_tex", tex)


func _find_player() -> void:
	var tree := get_tree()
	if not tree:
		return
	var p := tree.get_first_node_in_group("player") as Node3D
	if p:
		_player = p
		return
	if tree.current_scene:
		_player = tree.current_scene.find_child("Player", true, false) as Node3D
