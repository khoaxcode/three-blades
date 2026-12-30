@tool
class_name RiverBridgeBuilder
extends Node3D

# Cầu đá vòm đi bộ bắc ngang sông: vòm đá rỗng cho nước chảy qua, mặt lát đá cuội cong êm (32 px/m),
# lan can đá hai bên có trụ góc, khớp tuyệt đối độ cao cong với MarketTerrainBuilder.

const MAT_DIR := "res://scenes/village/"

@export var span: float = 6.0:
	set(v):
		span = v
		_request_rebuild()

@export var deck_width: float = 3.0:
	set(v):
		deck_width = v
		_request_rebuild()

@export var arch_rise: float = 0.45:
	set(v):
		arch_rise = v
		_request_rebuild()

@export var water_level: float = -2.0:
	set(v):
		water_level = v
		_request_rebuild()

@export_range(6, 20, 2) var segments: int = 12:
	set(v):
		segments = v
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(v):
		if v:
			rebuild_now = false
			_request_rebuild()


func _ready() -> void:
	rebuild_bridge()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_bridge()


func _deck_y(u: float) -> float:
	return arch_rise * sin(clampf(u, 0.0, 1.0) * PI)


func _arch_y(u: float) -> float:
	# Vòm mở hình cung elip từ chân mố cầu dưới mặt nước lên tới đỉnh vòm ngay dưới mặt đường
	var t := (clampf(u, 0.0, 1.0) - 0.5) * 2.0
	var a := absf(t)
	if a >= 0.86:
		return water_level - 0.9
	var norm := a / 0.86
	var semi := sqrt(maxf(0.0, 1.0 - norm * norm))
	return lerpf(water_level + 0.08, -0.06, semi)


func rebuild_bridge() -> void:
	var old := get_node_or_null("GeneratedBridge")
	if old:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = "GeneratedBridge"
	add_child(root)

	var mat_stone := load(MAT_DIR + "mat_village_stone.tres") as Material
	var mat_trim := load(MAT_DIR + "mat_village_rock_trim.tres") as Material
	var mat_cobble := _make_cobble_material()

	var half_span := span * 0.5
	var hw := deck_width * 0.5
	var deep_y := water_level - 0.9

	# 1. Mặt đường đá cuội uốn vòm + va chạm đi bộ khớp tuyệt đối với công thức arch_rise * sin(u * PI)
	var st_deck := SurfaceTool.new()
	st_deck.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()

	for i in range(segments):
		var u0 := float(i) / float(segments)
		var u1 := float(i + 1) / float(segments)
		var x0 := lerpf(-half_span, half_span, u0)
		var x1 := lerpf(-half_span, half_span, u1)
		var y0 := _deck_y(u0)
		var y1 := _deck_y(u1)

		var tang := Vector3(x1 - x0, y1 - y0, 0.0).normalized()
		var n_up := Vector3(-tang.y, tang.x, 0.0).normalized()
		var v0 := Vector3(x0, y0, -hw)
		var v1 := Vector3(x1, y1, -hw)
		var v2 := Vector3(x1, y1, hw)
		var v3 := Vector3(x0, y0, hw)
		_add_quad(st_deck, v0, v1, v2, v3, n_up)
		_add_quad_col(col_faces, v0, v1, v2, v3)

	# Phần đệm mép nối 10 cm hai đầu cầu để tuyệt đối không hở khe giữa mặt cầu và mặt đường quảng trường
	_add_quad_col(
		col_faces,
		Vector3(-half_span - 0.12, 0.0, -hw),
		Vector3(-half_span, 0.0, -hw),
		Vector3(-half_span, 0.0, hw),
		Vector3(-half_span - 0.12, 0.0, hw)
	)
	_add_quad_col(
		col_faces,
		Vector3(half_span, 0.0, -hw),
		Vector3(half_span + 0.12, 0.0, -hw),
		Vector3(half_span + 0.12, 0.0, hw),
		Vector3(half_span, 0.0, hw)
	)

	var deck_mi := MeshInstance3D.new()
	deck_mi.name = "BridgeDeck"
	var deck_mesh := st_deck.commit()
	if mat_cobble:
		deck_mesh.surface_set_material(0, mat_cobble)
	deck_mi.mesh = deck_mesh
	root.add_child(deck_mi)

	var body := StaticBody3D.new()
	body.name = "BridgeCollision"
	root.add_child(body)
	var col := CollisionShape3D.new()
	var cshape := ConcavePolygonShape3D.new()
	cshape.set_faces(col_faces)
	col.shape = cshape
	body.add_child(col)

	# 2. Thân vòm đá (mặt hông Bắc/Nam + vòm trần phía dưới cầu + mố cầu ngập nước)
	var st_stone := SurfaceTool.new()
	st_stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_trim := SurfaceTool.new()
	st_trim.begin(Mesh.PRIMITIVE_TRIANGLES)

	var par_in := hw - 0.04
	var par_out := hw + 0.24
	var par_h := 0.56

	for i in range(segments):
		var u0 := float(i) / float(segments)
		var u1 := float(i + 1) / float(segments)
		var x0 := lerpf(-half_span, half_span, u0)
		var x1 := lerpf(-half_span, half_span, u1)
		var yd0 := _deck_y(u0)
		var yd1 := _deck_y(u1)
		var ya0 := _arch_y(u0)
		var ya1 := _arch_y(u1)

		# Hai mặt hông đá (spandrel) giữa đỉnh vòm và mặt cầu
		# Mặt Nam (+Z)
		_add_quad(
			st_stone,
			Vector3(x0, yd0, par_out),
			Vector3(x1, yd1, par_out),
			Vector3(x1, ya1, par_out),
			Vector3(x0, ya0, par_out),
			Vector3(0, 0, 1)
		)
		# Mặt Bắc (-Z)
		_add_quad(
			st_stone,
			Vector3(x1, yd1, -par_out),
			Vector3(x0, yd0, -par_out),
			Vector3(x0, ya0, -par_out),
			Vector3(x1, ya1, -par_out),
			Vector3(0, 0, -1)
		)
		# Vòm đá phía dưới mặt cầu (nhìn xuyên qua gầm cầu thấy nước chảy)
		var arch_t := Vector3(x1 - x0, ya1 - ya0, 0.0).normalized()
		var n_down := Vector3(arch_t.y, -arch_t.x, 0.0).normalized()
		_add_quad(
			st_stone,
			Vector3(x0, ya0, par_out),
			Vector3(x1, ya1, par_out),
			Vector3(x1, ya1, -par_out),
			Vector3(x0, ya0, -par_out),
			n_down
		)

		# Vòng đá đỉnh vòm nổi (voussoir ring) trên hai mặt cầu cho rõ dáng cầu đá trung cổ
		if ya0 > deep_y + 0.2 and ya1 > deep_y + 0.2:
			var ring_h := 0.22
			var z_ring := par_out + 0.07
			_add_quad(
				st_trim,
				Vector3(x0, ya0 + ring_h, z_ring),
				Vector3(x1, ya1 + ring_h, z_ring),
				Vector3(x1, ya1, z_ring),
				Vector3(x0, ya0, z_ring),
				Vector3(0, 0, 1)
			)
			_add_quad(
				st_trim,
				Vector3(x0, ya0 + ring_h, par_out),
				Vector3(x1, ya1 + ring_h, par_out),
				Vector3(x1, ya1 + ring_h, z_ring),
				Vector3(x0, ya0 + ring_h, z_ring),
				Vector3.UP
			)
			_add_quad(
				st_trim,
				Vector3(x1, ya1 + ring_h, -z_ring),
				Vector3(x0, ya0 + ring_h, -z_ring),
				Vector3(x0, ya0, -z_ring),
				Vector3(x1, ya1, -z_ring),
				Vector3(0, 0, -1)
			)

		# Lan can đá hai bên (Bắc & Nam) uốn theo độ cong mặt cầu, nằm ngoài lòng đường để không cản va chạm
		for side: float in [-1.0, 1.0]:
			var z_a: float = side * par_in
			var z_b: float = side * par_out
			var z_min := minf(z_a, z_b)
			var z_max := maxf(z_a, z_b)
			var yt0 := yd0 + par_h
			var yt1 := yd1 + par_h

			# Mặt ngoài +Z (nếu side > 0) hoặc -Z (nếu side < 0)
			if side > 0.0:
				_add_quad(st_stone, Vector3(x0, yt0, z_max), Vector3(x1, yt1, z_max), Vector3(x1, yd1, z_max), Vector3(x0, yd0, z_max), Vector3(0, 0, 1))
				_add_quad(st_stone, Vector3(x1, yt1, z_min), Vector3(x0, yt0, z_min), Vector3(x0, yd0, z_min), Vector3(x1, yd1, z_min), Vector3(0, 0, -1))
			else:
				_add_quad(st_stone, Vector3(x1, yt1, z_min), Vector3(x0, yt0, z_min), Vector3(x0, yd0, z_min), Vector3(x1, yd1, z_min), Vector3(0, 0, -1))
				_add_quad(st_stone, Vector3(x0, yt0, z_max), Vector3(x1, yt1, z_max), Vector3(x1, yd1, z_max), Vector3(x0, yd0, z_max), Vector3(0, 0, 1))

			# Thanh đá gờ nóc lan can sáng hơn một chút
			var cap_in := z_min - 0.03
			var cap_out := z_max + 0.03
			var cap_h := 0.08
			_add_quad(st_trim, Vector3(x0, yt0 + cap_h, cap_in), Vector3(x1, yt1 + cap_h, cap_in), Vector3(x1, yt1 + cap_h, cap_out), Vector3(x0, yt0 + cap_h, cap_out), Vector3.UP)
			_add_quad(st_trim, Vector3(x0, yt0 + cap_h, cap_out), Vector3(x1, yt1 + cap_h, cap_out), Vector3(x1, yt1, cap_out), Vector3(x0, yt0, cap_out), Vector3(0, 0, 1))
			_add_quad(st_trim, Vector3(x1, yt1 + cap_h, cap_in), Vector3(x0, yt0 + cap_h, cap_in), Vector3(x0, yt0, cap_in), Vector3(x1, yt1, cap_in), Vector3(0, 0, -1))

	var stone_mi := MeshInstance3D.new()
	stone_mi.name = "BridgeStonework"
	var stone_mesh := st_stone.commit()
	if mat_stone:
		stone_mesh.surface_set_material(0, mat_stone)
	stone_mi.mesh = stone_mesh
	root.add_child(stone_mi)

	var trim_mi := MeshInstance3D.new()
	trim_mi.name = "BridgeTrim"
	var trim_mesh := st_trim.commit()
	if mat_trim:
		trim_mesh.surface_set_material(0, mat_trim)
	trim_mi.mesh = trim_mesh
	root.add_child(trim_mi)

	# 3. 4 trụ đá vững chắc ở 4 góc đầu cầu + nắp trụ
	var post_z := hw + 0.14
	for sx: float in [-half_span - 0.04, half_span + 0.04]:
		for sz: float in [-post_z, post_z]:
			_add_box(root, Vector3(0.38, 0.78, 0.38), Vector3(sx, 0.39, sz), mat_stone)
			_add_box(root, Vector3(0.46, 0.10, 0.46), Vector3(sx, 0.82, sz), mat_trim)


func _make_cobble_material() -> ShaderMaterial:
	var sh := load("res://scripts/village_surface.gdshader") as Shader
	var tex := load("res://assets/textures/village/cobble.png") as Texture2D
	if not sh or not tex:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint", Color(1.02, 1.0, 0.96, 1.0))
	mat.set_shader_parameter("tile_size", 2.0)
	mat.set_shader_parameter("mapping_mode", 2)
	mat.set_shader_parameter("base_darken", 0.0)
	mat.set_shader_parameter("base_moss_strength", 0.0)
	mat.set_shader_parameter("base_dirt_strength", 0.0)
	return mat


func _add_box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, normal: Vector3) -> void:
	for v in [v0, v1, v2, v0, v2, v3]:
		st.set_normal(normal)
		st.add_vertex(v)


func _add_quad_col(faces: PackedVector3Array, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	faces.append(v0)
	faces.append(v1)
	faces.append(v2)
	faces.append(v0)
	faces.append(v2)
	faces.append(v3)
