@tool
extends StaticBody3D

# Lật ngang và đổi nhẹ độ sáng từng cây qua instance shader parameter để không giống hệt nhau
@export var flip_x: bool = false:
	set(value):
		flip_x = value
		_apply_variant()

@export_range(-0.12, 0.12, 0.01) var shade_shift: float = 0.0:
	set(value):
		shade_shift = value
		_apply_variant()


func _ready() -> void:
	_apply_variant()


func _apply_variant() -> void:
	var flip_val := 1.0 if flip_x else 0.0
	for child in get_children():
		if child is MeshInstance3D:
			child.set_instance_shader_parameter("flip_x", flip_val)
			child.set_instance_shader_parameter("shade_shift", shade_shift)
