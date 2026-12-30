@tool
class_name BuntingBuilder
extends Node3D

# Dây cờ hội tam giác treo võng giữa các mái nhà/cột đèn với hiệu ứng rung nấc pixel art.

@export var point_a: Vector3 = Vector3(-5.0, 5.2, -6.0):
	set(v):
		point_a = v
		_request_rebuild()

@export var point_b: Vector3 = Vector3(4.0, 5.8, -8.0):
	set(v):
		point_b = v
		_request_rebuild()

@export_range(0.2, 2.2, 0.05) var sag: float = 0.85:
	set(v):
		sag = v
		_request_rebuild()

@export_range(4, 24, 1) var flag_count: int = 12:
	set(v):
		flag_count = v
		_request_rebuild()

@export_range(0.25, 0.65, 0.02) var flag_height: float = 0.44:
	set(v):
		flag_height = v
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(v):
		if v:
			rebuild_now = false
			_request_rebuild()


func _ready() -> void:
	rebuild_bunting()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_bunting()


func rebuild_bunting() -> void:
	var old := get_node_or_null("GeneratedBunting")
	if old:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = "GeneratedBunting"
	add_child(root)

	var mat_bunting := load("res://scenes/village/mat_bunting.tres") as Material
	var mat_rope := StandardMaterial3D.new()
	mat_rope.albedo_color = Color(0.24, 0.18, 0.13, 1.0)
	mat_rope.roughness = 1.0
	mat_rope.metallic_specular = 0.0

	# 1. Dây thừng võng nối hai đầu
	var rope_segs := maxi(12, flag_count * 2)
	var st_rope := SurfaceTool.new()
	st_rope.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dir_xz := Vector3(point_b.x - point_a.x, 0.0, point_b.z - point_a.z).normalized()
	var perp := Vector3(-dir_xz.z, 0.0, dir_xz.x) * 0.025
	var up_off := Vector3(0.0, 0.028, 0.0)

	for i in range(rope_segs):
		var t0 := float(i) / float(rope_segs)
		var t1 := float(i + 1) / float(rope_segs)
		var p0 := _catenary(t0)
		var p1 := _catenary(t1)
		_add_quad_plain(st_rope, p0 - perp, p1 - perp, p1 + perp, p0 + perp, Vector3.UP)
		_add_quad_plain(st_rope, p0 + up_off, p1 + up_off, p1 - up_off, p0 - up_off, perp.normalized())

	var rope_mi := MeshInstance3D.new()
	rope_mi.name = "Rope"
	rope_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rope_mesh := st_rope.commit()
	rope_mesh.surface_set_material(0, mat_rope)
	rope_mi.mesh = rope_mesh
	root.add_child(rope_mi)

	# 2. Các lá cờ tam giác rực rỡ kiểu chợ lễ hội Octopath (đỏ, vàng, xanh lá, xanh lam)
	var palette := [
		Color(0.76, 0.22, 0.18, 1.0),
		Color(0.86, 0.66, 0.22, 1.0),
		Color(0.24, 0.54, 0.28, 1.0),
		Color(0.22, 0.36, 0.66, 1.0),
	]

	var st_flags := SurfaceTool.new()
	st_flags.begin(Mesh.PRIMITIVE_TRIANGLES)
	var flag_n := perp.normalized()

	for i in range(flag_count):
		var t_mid := (float(i) + 0.5) / float(flag_count)
		var half_span := 0.36 / float(flag_count)
		var p_l := _catenary(clampf(t_mid - half_span, 0.02, 0.98))
		var p_r := _catenary(clampf(t_mid + half_span, 0.02, 0.98))
		var p_tip := (p_l + p_r) * 0.5 - Vector3(0.0, flag_height, 0.0)
		var col: Color = palette[i % palette.size()]
		# Kênh A điều khiển biên độ rung trong cloth_flutter.gdshader: 0 trên dây, 1 ở chóp cờ
		var c_top := Color(col.r, col.g, col.b, 0.0)
		var c_tip := Color(col.r * 0.92, col.g * 0.92, col.b * 0.92, 1.0)

		st_flags.set_normal(flag_n)
		st_flags.set_color(c_top)
		st_flags.add_vertex(p_l)
		st_flags.set_normal(flag_n)
		st_flags.set_color(c_top)
		st_flags.add_vertex(p_r)
		st_flags.set_normal(flag_n)
		st_flags.set_color(c_tip)
		st_flags.add_vertex(p_tip)

	var flags_mi := MeshInstance3D.new()
	flags_mi.name = "Flags"
	flags_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flags_mesh := st_flags.commit()
	if mat_bunting:
		flags_mesh.surface_set_material(0, mat_bunting)
	flags_mi.mesh = flags_mesh
	root.add_child(flags_mi)


func _catenary(t: float) -> Vector3:
	var p := point_a.lerp(point_b, t)
	p.y -= 4.0 * sag * t * (1.0 - t)
	return p


func _add_quad_plain(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_normal(n)
		st.add_vertex(v)
