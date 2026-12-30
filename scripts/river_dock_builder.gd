@tool
class_name RiverDockBuilder
extends Node3D

# Bến gỗ sát mặt nước (3 m x 6 m): ván sàn ghép, cọc gỗ đóng xuống sông, dây thừng buộc cọc,
# đèn lồng bến thuyền, thùng gỗ/bao tải và 2 chiếc thuyền chèo nhấp nhô theo bước nấc pixel art.

const MAT_DIR := "res://scenes/village/"
const GOODS_DIR := "res://assets/sprites/market/"

@export var dock_width: float = 3.0:
	set(v):
		dock_width = v
		_request_rebuild()

@export var dock_length: float = 6.0:
	set(v):
		dock_length = v
		_request_rebuild()

@export var water_offset_y: float = -0.50:
	set(v):
		water_offset_y = v
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(v):
		if v:
			rebuild_now = false
			_request_rebuild()

var _boats: Array[Dictionary] = []
var _anim_time: float = 0.0


func _ready() -> void:
	rebuild_dock()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_dock()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _boats.is_empty():
		return
	_anim_time += delta
	# Nhấp nhô nhẹ theo nhịp 6 FPS và khóa biên độ dịch theo bước 1/32 m (đồng bộ mặt nước pixel)
	var t := floorf(_anim_time * 6.0) / 6.0
	for b in _boats:
		var node := b.node as Node3D
		if not is_instance_valid(node):
			continue
		var phase: float = b.phase
		var base_pos: Vector3 = b.base_pos
		var base_yaw: float = b.base_yaw
		var bob_px := roundf(sin(t * 1.95 + phase) * 2.0) / 32.0
		var roll_step := roundf(cos(t * 1.45 + phase * 1.2) * 2.0) * deg_to_rad(1.1)
		var pitch_step := roundf(sin(t * 1.25 + phase * 0.7) * 1.5) * deg_to_rad(0.85)
		node.position = Vector3(base_pos.x, base_pos.y + bob_px, base_pos.z)
		node.rotation = Vector3(pitch_step, base_yaw, roll_step)


func rebuild_dock() -> void:
	_boats.clear()
	var old := get_node_or_null("GeneratedDock")
	if old:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = "GeneratedDock"
	add_child(root)

	var mat_wood := _make_clean_wood_mat(MAT_DIR + "mat_village_wood.tres", Color(1.06, 1.02, 0.96, 1.0))
	var mat_plank_a := _make_clean_wood_mat(MAT_DIR + "mat_village_wood_prop.tres", Color(1.12, 1.06, 0.98, 1.0))
	var mat_plank_b := _make_clean_wood_mat(MAT_DIR + "mat_village_wood_door.tres", Color(1.08, 1.02, 0.96, 1.0))
	var mat_barrel := load("res://scenes/mat_barrel.tres") as Material
	var barrel_mesh := load("res://assets/meshes/barrel.obj") as Mesh
	var flicker := load("res://scripts/campfire_flicker.gd") as Script

	var mat_rope := StandardMaterial3D.new()
	mat_rope.albedo_color = Color(0.58, 0.46, 0.30, 1.0)
	mat_rope.roughness = 1.0
	mat_rope.metallic_specular = 0.0

	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.16, 0.16, 0.19, 1.0)
	mat_iron.roughness = 0.9
	mat_iron.metallic_specular = 0.0

	var mat_glow := StandardMaterial3D.new()
	mat_glow.albedo_color = Color(1.0, 0.84, 0.48, 1.0)
	mat_glow.emission_enabled = true
	mat_glow.emission = Color(1.0, 0.72, 0.30, 1.0)
	mat_glow.emission_energy_multiplier = 1.85
	mat_glow.roughness = 1.0

	var hw := dock_width * 0.5
	var hl := dock_length * 0.5

	# 1. Dầm đỡ sàn gỗ bên dưới + các tấm ván sàn ghép theo chiều ngang
	for bx in [-hw + 0.22, 0.0, hw - 0.22]:
		_add_box(root, Vector3(0.16, 0.16, dock_length + 0.06), Vector3(bx, -0.15, 0.0), mat_wood)
	for bz in [-hl + 0.22, -hl * 0.33, hl * 0.33, hl - 0.22]:
		_add_box(root, Vector3(dock_width + 0.06, 0.14, 0.14), Vector3(0.0, -0.22, bz), mat_wood)

	var plank_count := int(round(dock_length / 0.23))
	var step_z := dock_length / float(plank_count)
	for i in range(plank_count):
		var pz := -hl + (float(i) + 0.5) * step_z
		var mat_p := mat_plank_a if (i % 3 != 0) else mat_plank_b
		var jitter_y := 0.006 if (i % 2 == 0) else -0.004
		var jitter_w := 0.04 if (i % 4 == 1) else 0.0
		_add_box(root, Vector3(dock_width + jitter_w, 0.08, step_z - 0.025), Vector3(-jitter_w * 0.5, -0.04 + jitter_y, pz), mat_p)

	# Thanh nẹp gỗ chạy dọc mép ngoài bến
	_add_box(root, Vector3(0.12, 0.11, dock_length + 0.06), Vector3(-hw + 0.06, 0.02, 0.0), mat_wood)

	# 2. Cọc gỗ đóng xuống lòng sông (hàng ngoài sát sông + hàng trụ đỡ bên trong)
	var post_zs := [-hl + 0.24, -hl * 0.42, hl * 0.14, hl - 0.26]
	for idx_p in range(post_zs.size()):
		var pz: float = post_zs[idx_p]
		var top_h := 0.68 if (idx_p % 2 == 0) else 0.56
		var post_len := top_h + 1.55
		var post := _add_cylinder(root, 0.11, 0.125, post_len, 7, Vector3(-hw + 0.08, top_h - post_len * 0.5, pz), mat_wood)
		post.rotation.y = float(idx_p) * 0.5
		# Vòng dây thừng quấn quanh đầu cọc neo thuyền
		_add_cylinder(root, 0.135, 0.135, 0.14, 8, Vector3(-hw + 0.08, top_h - 0.22, pz), mat_rope)
		# Cọc đỡ bên dưới sàn (hàng giữa)
		_add_cylinder(root, 0.10, 0.11, 1.45, 6, Vector3(0.0, -0.82, pz), mat_wood)

	# Cọc đèn lồng ấm ở góc Bắc-Tây bến gỗ (soi sáng bến, thuyền và phản chiếu xuống mặt sông)
	var lx := -hw + 0.14
	var lz := -hl + 0.42
	_add_box(root, Vector3(0.13, 2.35, 0.13), Vector3(lx, 1.05, lz), mat_wood)
	_add_box(root, Vector3(0.50, 0.09, 0.09), Vector3(lx - 0.20, 2.16, lz), mat_iron)
	_add_box(root, Vector3(0.24, 0.05, 0.24), Vector3(lx - 0.38, 2.04, lz), mat_iron)
	_add_box(root, Vector3(0.22, 0.05, 0.22), Vector3(lx - 0.38, 1.74, lz), mat_iron)
	var glass := _add_box(root, Vector3(0.18, 0.26, 0.18), Vector3(lx - 0.38, 1.89, lz), mat_glow)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var dock_light := OmniLight3D.new()
	dock_light.name = "DockLanternLight"
	dock_light.position = Vector3(lx - 0.42, 1.82, lz)
	dock_light.light_color = Color(1.0, 0.72, 0.32, 1.0)
	dock_light.light_energy = 1.75
	dock_light.shadow_enabled = false
	dock_light.omni_range = 6.6
	dock_light.omni_attenuation = 1.65
	if flicker:
		dock_light.set_script(flicker)
		dock_light.set("base_energy", 1.75)
		dock_light.set("flicker_amount", 0.14)
		dock_light.set("flicker_speed", 4.6)
	root.add_child(dock_light)

	# 3. Dây thừng nối dọc giữa các cọc bến và dây neo xuống 2 chiếc thuyền
	_add_rope_span(root, Vector3(-hw + 0.08, 0.46, post_zs[0]), Vector3(-hw + 0.08, 0.38, post_zs[1]), 0.18, mat_rope)
	_add_rope_span(root, Vector3(-hw + 0.08, 0.38, post_zs[1]), Vector3(-hw + 0.08, 0.46, post_zs[2]), 0.20, mat_rope)
	_add_rope_span(root, Vector3(-hw + 0.08, 0.46, post_zs[2]), Vector3(-hw + 0.08, 0.38, post_zs[3]), 0.18, mat_rope)

	# 4. Thùng gỗ & bao tải hàng hóa gọn hai đầu bến (giữ thông thoáng hoàn toàn lối đi giữa và chân cầu thang)
	if barrel_mesh:
		_add_barrel(root, barrel_mesh, mat_barrel, Vector3(-hw + 0.46, 0.0, -hl + 0.45), 0.92)
		_add_barrel(root, barrel_mesh, mat_barrel, Vector3(-hw + 0.45, 0.0, hl - 0.46), 0.94)
		_add_barrel(root, barrel_mesh, mat_barrel, Vector3(-hw + 1.02, 0.0, hl - 0.42), 0.84)

	_add_sprite_prop(root, GOODS_DIR + "goods_sacks.png", Vector3(-hw + 1.05, 0.0, -hl + 0.46), 0.96)
	_add_sprite_prop(root, GOODS_DIR + "goods_fish.png", Vector3(-hw + 0.56, 0.0, -hl + 1.02), 0.88)
	_add_sprite_prop(root, GOODS_DIR + "goods_sacks.png", Vector3(-hw + 0.52, 0.0, hl - 1.05), 0.92)

	# Cuộn dây thừng nhỏ đặt sát mép bến
	_add_cylinder(root, 0.22, 0.24, 0.09, 8, Vector3(-hw + 0.48, 0.045, 0.38), mat_rope)

	# 5. Hai chiếc thuyền gỗ chèo tay neo sát bến, nhấp nhô bước nấc pixel
	var b1_pos := Vector3(-hw - 1.05, water_offset_y, 1.35)
	var b1_yaw := deg_to_rad(11.0)
	var boat1 := _build_rowboat(root, "Rowboat_South", b1_pos, b1_yaw, mat_plank_b, mat_wood, mat_plank_a, mat_barrel, barrel_mesh, true)
	_boats.append({"node": boat1, "base_pos": b1_pos, "base_yaw": b1_yaw, "phase": 0.0})
	_add_rope_span(root, Vector3(-hw + 0.08, 0.40, post_zs[2]), b1_pos + Vector3(0.25, 0.34, -1.05), 0.16, mat_rope)

	var b2_pos := Vector3(-hw - 1.18, water_offset_y, -1.95)
	var b2_yaw := deg_to_rad(-9.0)
	var boat2 := _build_rowboat(root, "Rowboat_North", b2_pos, b2_yaw, mat_plank_a, mat_wood, mat_plank_b, mat_barrel, barrel_mesh, false)
	_boats.append({"node": boat2, "base_pos": b2_pos, "base_yaw": b2_yaw, "phase": 2.35})
	_add_rope_span(root, Vector3(-hw + 0.08, 0.42, post_zs[0]), b2_pos + Vector3(0.22, 0.34, -0.95), 0.16, mat_rope)


func _build_rowboat(
	parent: Node,
	boat_name: String,
	pos: Vector3,
	yaw: float,
	mat_hull: Material,
	mat_trim: Material,
	mat_bench: Material,
	mat_barrel: Material,
	barrel_mesh: Mesh,
	with_cargo: bool
) -> Node3D:
	var boat := Node3D.new()
	boat.name = boat_name
	boat.position = pos
	boat.rotation.y = yaw
	parent.add_child(boat)

	# Khung thân thuyền chia 5 lát cắt dọc trục Z tạo dáng mũi nhọn & mạn thuyền loe tự nhiên
	var zs := [-1.32, -0.78, 0.0, 0.78, 1.28]
	var top_w := [0.06, 0.46, 0.56, 0.44, 0.12]
	var bot_w := [0.03, 0.30, 0.38, 0.28, 0.07]
	var top_y := [0.36, 0.30, 0.28, 0.30, 0.35]
	var bot_y := [-0.04, -0.10, -0.12, -0.10, -0.05]

	var st_hull := SurfaceTool.new()
	st_hull.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(zs.size() - 1):
		var z0: float = zs[i]
		var z1: float = zs[i + 1]
		var tw0: float = top_w[i]
		var tw1: float = top_w[i + 1]
		var bw0: float = bot_w[i]
		var bw1: float = bot_w[i + 1]
		var ty0: float = top_y[i]
		var ty1: float = top_y[i + 1]
		var by0: float = bot_y[i]
		var by1: float = bot_y[i + 1]

		# Đáy thuyền (mặt trên nhìn từ trong thuyền)
		_add_quad_auto(st_hull, Vector3(-bw0, by0, z0), Vector3(bw0, by0, z0), Vector3(bw1, by1, z1), Vector3(-bw1, by1, z1))
		# Mạn trái (-X): cả mặt ngoài và mặt trong lòng thuyền
		_add_quad_auto(st_hull, Vector3(-tw0, ty0, z0), Vector3(-tw1, ty1, z1), Vector3(-bw1, by1, z1), Vector3(-bw0, by0, z0))
		_add_quad_auto(st_hull, Vector3(-tw1, ty1, z1), Vector3(-tw0, ty0, z0), Vector3(-bw0, by0, z0), Vector3(-bw1, by1, z1))
		# Mạn phải (+X): cả mặt ngoài và mặt trong lòng thuyền
		_add_quad_auto(st_hull, Vector3(tw1, ty1, z1), Vector3(tw0, ty0, z0), Vector3(bw0, by0, z0), Vector3(bw1, by1, z1))
		_add_quad_auto(st_hull, Vector3(tw0, ty0, z0), Vector3(tw1, ty1, z1), Vector3(bw1, by1, z1), Vector3(bw0, by0, z0))

	# Đuôi thuyền (transom) và mũi thuyền
	_add_quad_auto(st_hull, Vector3(-top_w[4], top_y[4], zs[4]), Vector3(top_w[4], top_y[4], zs[4]), Vector3(bot_w[4], bot_y[4], zs[4]), Vector3(-bot_w[4], bot_y[4], zs[4]))
	_add_quad_auto(st_hull, Vector3(top_w[0], top_y[0], zs[0]), Vector3(-top_w[0], top_y[0], zs[0]), Vector3(-bot_w[0], bot_y[0], zs[0]), Vector3(bot_w[0], bot_y[0], zs[0]))

	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "Hull"
	var hull_mesh := st_hull.commit()
	if mat_hull:
		hull_mesh.surface_set_material(0, mat_hull)
	hull_mi.mesh = hull_mesh
	boat.add_child(hull_mi)

	# 2 băng ghế ngồi chèo + nẹp mũi/đuôi + cặp mái chèo đặt gọn trong thuyền
	_add_box(boat, Vector3(0.86, 0.06, 0.22), Vector3(0.0, 0.16, -0.34), mat_bench)
	_add_box(boat, Vector3(0.84, 0.06, 0.22), Vector3(0.0, 0.16, 0.42), mat_bench)
	_add_box(boat, Vector3(0.28, 0.06, 0.34), Vector3(0.0, 0.24, -1.04), mat_trim)
	_add_box(boat, Vector3(0.32, 0.06, 0.30), Vector3(0.0, 0.23, 1.02), mat_trim)

	# Hai mái chèo gỗ gác dọc trên băng ghế
	for side in [-1.0, 1.0]:
		var oar := _add_box(boat, Vector3(0.045, 0.04, 1.52), Vector3(side * 0.26, 0.21, 0.04), mat_trim)
		oar.rotation.y = side * deg_to_rad(5.0)
		var blade := _add_box(boat, Vector3(0.12, 0.025, 0.34), Vector3(side * 0.32, 0.21, 0.82), mat_bench)
		blade.rotation.y = side * deg_to_rad(5.0)

	if with_cargo:
		_add_box(boat, Vector3(0.46, 0.34, 0.42), Vector3(-0.04, 0.12, 0.05), mat_bench)
		if barrel_mesh:
			var b := MeshInstance3D.new()
			b.mesh = barrel_mesh
			b.position = Vector3(0.06, -0.02, 0.72)
			b.scale = Vector3(0.55, 0.55, 0.55)
			if mat_barrel:
				b.set_surface_override_material(0, mat_barrel)
			boat.add_child(b)

	return boat


func _add_rope_span(parent: Node, p_a: Vector3, p_b: Vector3, sag: float, mat: Material) -> void:
	var segs := 8
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dir_xz := Vector3(p_b.x - p_a.x, 0.0, p_b.z - p_a.z)
	if dir_xz.length_squared() < 0.0001:
		dir_xz = Vector3(1, 0, 0)
	dir_xz = dir_xz.normalized()
	var perp := Vector3(-dir_xz.z, 0.0, dir_xz.x) * 0.026
	var up := Vector3(0.0, 0.028, 0.0)

	for i in range(segs):
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var q0 := p_a.lerp(p_b, t0) - Vector3(0.0, 4.0 * sag * t0 * (1.0 - t0), 0.0)
		var q1 := p_a.lerp(p_b, t1) - Vector3(0.0, 4.0 * sag * t1 * (1.0 - t1), 0.0)
		_add_quad_auto(st, q0 - perp, q1 - perp, q1 + perp, q0 + perp)
		_add_quad_auto(st, q0 + up, q1 + up, q1 - up, q0 - up)

	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	mi.mesh = mesh
	parent.add_child(mi)


func _make_clean_wood_mat(path: String, tint_col: Color) -> Material:
	# Bến gỗ và thuyền nằm dưới y=0 nên tắt hiệu ứng tối chân tường ở y<0.78 của village_surface.gdshader
	var base := load(path) as Material
	if not base:
		return null
	var dup := base.duplicate() as ShaderMaterial
	if dup:
		dup.set_shader_parameter("tint", tint_col)
		dup.set_shader_parameter("base_darken", 0.0)
		dup.set_shader_parameter("base_dirt_strength", 0.0)
		dup.set_shader_parameter("base_moss_strength", 0.0)
		return dup
	return base


func _add_barrel(parent: Node, mesh: Mesh, mat: Material, pos: Vector3, scl: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = Vector3.ONE * scl
	if mat:
		mi.set_surface_override_material(0, mat)
	parent.add_child(mi)


func _add_sprite_prop(parent: Node, tex_path: String, pos: Vector3, scale_mult: float) -> void:
	var tex := load(tex_path) as Texture2D
	if not tex:
		return
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.pixel_size = 0.03125 * scale_mult
	spr.offset = Vector2(0.0, float(tex.get_height()) * 0.5)
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = true
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	spr.modulate = Color(1.06, 1.06, 1.06, 1.0)
	spr.position = pos
	parent.add_child(spr)


func _add_box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node, top_r: float, bot_r: float, h: float, segs: int, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_quad_auto(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	var n := (v2 - v0).cross(v1 - v0)
	n = n.normalized() if n.length_squared() > 1e-8 else Vector3.UP
	for v in [v0, v1, v2, v0, v2, v3]:
		st.set_normal(n)
		st.add_vertex(v)
