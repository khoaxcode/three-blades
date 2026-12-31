@tool
extends Node3D

# Cấu hình rải cỏ (mỗi bụi gồm nhiều nhánh nhỏ) và hoa điểm xuyết bám theo địa hình nhiều tầng
@export var scatter_seed: int = 42
@export var field_grass_clumps: int = 72
@export var grass_per_clump: int = 6
@export var path_edge_grass_count: int = 115
@export var flower_clumps: int = 9
@export var flowers_per_clump: int = 3
@export var player_path: NodePath = NodePath("../Player")
@export var terrain_path: NodePath = NodePath("../Terrain")

# Bật chế độ thảm cỏ đồng cỏ dày nhiều biến thể (mặc định tắt để giữ nguyên hành vi cũ / market.tscn)
@export_group("Rich Meadow")
@export var enable_rich_meadow: bool = false
@export var rich_meadow_spacing: float = 0.47
@export var rich_meadow_jitter: float = 0.16
@export var rich_grass_scale_min: float = 0.58
@export var rich_grass_scale_max: float = 0.95
@export var rich_field_grass_clumps: int = 320
@export var rich_grass_per_clump: int = 6
@export var rich_path_edge_grass_count: int = 240
@export var rich_cliff_lip_grass_count: int = 300
@export var rich_grass_target_min: int = 4400
@export var rich_grass_target_max: int = 4800
@export var rich_flower_count: int = 260
@export var carpet_scale_mul: float = 1.0
@export var carpet_keep: float = 1.0

const CELL_SEA: int = 0
const CELL_LAND: int = 1
const CELL_STAIRS: int = 4

@onready var grass_mm: MultiMeshInstance3D = $GrassMultiMesh
@onready var flower_mm: MultiMeshInstance3D = $FlowerMultiMesh
var grass_mm_alt: MultiMeshInstance3D = null
var flower_mm_alt: MultiMeshInstance3D = null

# Danh sách neo & vùng trống được đọc trực tiếp từ các node thật trong main.tscn
var _anchors: Array[Vector4] = []
var _clear_zones: Array[Vector3] = []
var _titan_pos: Vector2 = Vector2(-2.8, 1.2)
var _has_titan: bool = false
var _camp_pos: Vector2 = Vector2(-6.2, 5.2)
var _has_camp: bool = false
var _terrain: Node = null

# Vệt bước chân đàn hồi để cỏ bật ngược lại sau khi người chơi đi qua
const TRAIL_COUNT: int = 4
var _player: Node3D
var _mats: Array[ShaderMaterial] = []
var _last_player_pos: Vector3 = Vector3(999.0, 0.0, 999.0)
var _last_drop_pos: Vector2 = Vector2(999.0, 999.0)
var _last_move_dir: Vector2 = Vector2(1.0, 0.0)
var _trail_pos: Array[Vector2] = []
var _trail_dir: Array[float] = []
var _trail_age: Array[float] = []
var _trail_idx: int = 0


func _ready() -> void:
	_refresh_mm_refs()
	_bind_terrain()
	refresh_scatter()
	if Engine.is_editor_hint():
		return

	_player = get_node_or_null(player_path)
	if _player:
		_last_player_pos = _player.global_position
		_last_drop_pos = Vector2(_last_player_pos.x, _last_player_pos.z)

	_collect_grass_materials()

	for _i in range(TRAIL_COUNT):
		_trail_pos.append(Vector2(999.0, 999.0))
		_trail_dir.append(1.0)
		_trail_age.append(99.0)


func _refresh_mm_refs() -> void:
	if not grass_mm:
		grass_mm = get_node_or_null("GrassMultiMesh") as MultiMeshInstance3D
	if not flower_mm:
		flower_mm = get_node_or_null("FlowerMultiMesh") as MultiMeshInstance3D
	grass_mm_alt = get_node_or_null("GrassMultiMeshAlt") as MultiMeshInstance3D
	flower_mm_alt = get_node_or_null("FlowerMultiMeshAlt") as MultiMeshInstance3D


func _collect_grass_materials() -> void:
	_mats.clear()
	for node: MultiMeshInstance3D in [grass_mm, grass_mm_alt, flower_mm, flower_mm_alt]:
		if not node:
			continue
		var mat: Material = node.material_override
		if not mat and node.multimesh and node.multimesh.mesh:
			mat = node.multimesh.mesh.surface_get_material(0)
		if mat is ShaderMaterial and not _mats.has(mat):
			_mats.append(mat)


func _bind_terrain() -> void:
	_terrain = get_node_or_null(terrain_path)
	if _terrain and _terrain.has_signal("terrain_rebuilt"):
		if not _terrain.terrain_rebuilt.is_connected(refresh_scatter):
			_terrain.terrain_rebuilt.connect(refresh_scatter)
	if _terrain and _terrain.has_method("has_terrain_data") and not _terrain.has_terrain_data():
		if _terrain.has_method("rebuild_terrain"):
			_terrain.rebuild_terrain()


func refresh_scatter() -> void:
	_refresh_mm_refs()
	_collect_scene_nodes()
	_scatter_all()
	if not Engine.is_editor_hint():
		_collect_grass_materials()


func _collect_scene_nodes() -> void:
	# Đọc tọa độ thật của cây, đá, mốc cảnh quan và đồ trại để tự đồng bộ khi kéo trong editor
	_anchors.clear()
	_clear_zones.clear()
	_has_titan = false
	_has_camp = false

	var root := get_parent()
	if not root:
		return

	var trees := get_node_or_null("Trees")
	if trees:
		for child in trees.get_children():
			if child is Node3D:
				var p := _node_pos_in_root(root, child as Node3D)
				_anchors.append(Vector4(p.x, p.z, 0.85, _sample_height(p.x, p.z, p.y)))

	if enable_rich_meadow:
		var bushes := get_node_or_null("Bushes")
		if bushes:
			for child in bushes.get_children():
				if child is Node3D:
					var p := _node_pos_in_root(root, child as Node3D)
					_anchors.append(Vector4(p.x, p.z, 0.55, _sample_height(p.x, p.z, p.y)))

	for rock_name in ["Rock1", "Rock2", "Rock3"]:
		var r := root.get_node_or_null(rock_name)
		if r is Node3D:
			var p := _node_pos_in_root(root, r as Node3D)
			_anchors.append(Vector4(p.x, p.z, 1.1, _sample_height(p.x, p.z, p.y)))

	var landmarks := root.get_node_or_null("Landmarks")
	if landmarks:
		var pillars := landmarks.get_node_or_null("FallenPillars")
		if pillars:
			for child in pillars.get_children():
				if child is Node3D:
					var p := _node_pos_in_root(root, child as Node3D)
					_anchors.append(Vector4(p.x, p.z, 0.85, _sample_height(p.x, p.z, p.y)))

		var sword := landmarks.get_node_or_null("GiantSword")
		if sword is Node3D:
			var p := _node_pos_in_root(root, sword as Node3D)
			_anchors.append(Vector4(p.x, p.z, 0.95, _sample_height(p.x, p.z, p.y)))

		var titan := landmarks.get_node_or_null("TitanHead")
		if titan is Node3D:
			var p := _node_pos_in_root(root, titan as Node3D)
			_titan_pos = Vector2(p.x, p.z)
			_has_titan = true

		var camp_props := landmarks.get_node_or_null("CampProps")
		if camp_props:
			for child in camp_props.get_children():
				if child is Node3D:
					var p := _node_pos_in_root(root, child as Node3D)
					var rad := 1.65 if child.name == "Tent" else 0.95
					_clear_zones.append(Vector3(p.x, p.z, rad))

		if enable_rich_meadow:
			var base_rocks := landmarks.get_node_or_null("BaseRocks")
			if base_rocks:
				_collect_landmark_group(root, base_rocks, true, 0.55)

			var monoliths := landmarks.get_node_or_null("Monoliths")
			if monoliths:
				_collect_landmark_group(root, monoliths, true, 0.78)

			var rubble := landmarks.get_node_or_null("Rubble")
			if rubble:
				_collect_landmark_group(root, rubble, true, 0.52)

			var temple := landmarks.get_node_or_null("TempleRuins")
			if temple:
				_collect_temple_group(root, temple)

	var player_node := get_node_or_null(player_path)
	if player_node is Node3D:
		var p := _node_pos_in_root(root, player_node as Node3D)
		_clear_zones.append(Vector3(p.x, p.z, 2.5))

	var campfire := root.get_node_or_null("Campfire")
	if campfire is Node3D:
		var p := _node_pos_in_root(root, campfire as Node3D)
		_camp_pos = Vector2(p.x, p.z)
		_has_camp = true
		_clear_zones.append(Vector3(p.x, p.z, 2.4))


func _node_pos_in_root(root: Node, node: Node3D) -> Vector3:
	if root is Node3D and node.is_inside_tree() and (root as Node3D).is_inside_tree():
		return (root as Node3D).to_local(node.global_position)
	return node.position


func _is_prop_node(node: Node) -> bool:
	if node is MeshInstance3D or node is StaticBody3D or node is CollisionObject3D:
		return true
	for sub in node.get_children():
		if sub is MeshInstance3D or sub is CollisionShape3D:
			return true
	return false


func _collect_landmark_group(root: Node, group: Node, as_anchor: bool, default_radius: float) -> void:
	for child in group.get_children():
		if not (child is Node3D):
			continue
		if _is_prop_node(child):
			var p := _node_pos_in_root(root, child as Node3D)
			if as_anchor:
				_anchors.append(Vector4(p.x, p.z, default_radius, _sample_height(p.x, p.z, p.y)))
			else:
				_clear_zones.append(Vector3(p.x, p.z, default_radius))
		else:
			_collect_landmark_group(root, child, as_anchor, default_radius)


func _collect_temple_group(root: Node, group: Node) -> void:
	for child in group.get_children():
		if not (child is Node3D):
			continue
		if _is_prop_node(child):
			var p := _node_pos_in_root(root, child as Node3D)
			var lower_name := String(child.name).to_lower()
			var rad := 1.0
			if lower_name.contains("arch") or lower_name.contains("wall") or lower_name.contains("floor") or lower_name.contains("base") or lower_name.contains("platform"):
				rad = 1.45
			elif lower_name.contains("stair"):
				rad = 1.65
			elif lower_name.contains("col") or lower_name.contains("pillar") or lower_name.contains("drum"):
				rad = 0.78
			_clear_zones.append(Vector3(p.x, p.z, rad))
		else:
			_collect_temple_group(root, child)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not _player or _mats.is_empty():
		return

	var pos := _player.global_position
	var move := Vector2(pos.x - _last_player_pos.x, pos.z - _last_player_pos.z)
	if move.length_squared() > 0.0001:
		_last_move_dir = move.normalized()
	_last_player_pos = pos

	var pos_xz := Vector2(pos.x, pos.z)
	if pos_xz.distance_to(_last_drop_pos) >= 0.34:
		_trail_pos[_trail_idx] = _last_drop_pos
		_trail_dir[_trail_idx] = 1.0 if _last_move_dir.x >= 0.0 else -1.0
		_trail_age[_trail_idx] = 0.0
		_trail_idx = (_trail_idx + 1) % TRAIL_COUNT
		_last_drop_pos = pos_xz

	var trails: Array[Vector4] = []
	for i in range(TRAIL_COUNT):
		_trail_age[i] += delta
		var age := _trail_age[i]
		var amp := 0.0 if age > 1.1 else exp(-age * 4.2) * cos(age * 16.0)
		trails.append(Vector4(_trail_pos[i].x, _trail_pos[i].y, _trail_dir[i], amp))

	for mat in _mats:
		mat.set_shader_parameter("player_pos", pos)
		mat.set_shader_parameter("player_dir", _last_move_dir)
		for i in range(TRAIL_COUNT):
			mat.set_shader_parameter("trail_%d" % i, trails[i])


func _scatter_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = scatter_seed

	if not enable_rich_meadow:
		var grass_xforms: Array[Transform3D] = []
		_add_anchor_grass(rng, grass_xforms)
		if _has_titan:
			_add_titan_base_grass(rng, grass_xforms)
		_add_path_edge_grass(rng, grass_xforms)
		_add_field_clumps(rng, grass_xforms, field_grass_clumps, grass_per_clump, 1.35, 0.7, 1.05, 2)

		var flower_xforms: Array[Transform3D] = []
		_add_field_clumps(rng, flower_xforms, flower_clumps, flowers_per_clump, 0.85, 0.78, 0.96, 1)

		_populate_multimesh(grass_mm, grass_xforms)
		_populate_multimesh(flower_mm, flower_xforms)
		var empty_xforms: Array[Transform3D] = []
		_populate_multimesh(grass_mm_alt, empty_xforms)
		_populate_multimesh(flower_mm_alt, empty_xforms)
		return

	_scatter_rich_meadow(rng)


func _scatter_rich_meadow(rng: RandomNumberGenerator) -> void:
	var all_grass: Array[Transform3D] = []

	# 1. Thảm cỏ đồng cỏ liên tục dạng lưới lệch (jittered grid) phủ kín mọi tầng đất 0..6 không hở khoảng trọc
	_add_jittered_meadow_carpet(rng, all_grass)

	# 2. Cỏ ôm chân cây, đá, cột đổ, thanh kiếm, monolith, mảnh đá vụn và bụi cây
	_add_anchor_grass_rich(rng, all_grass)

	# 3. Cỏ rậm quanh vành hố tượng Titan (che đường tiếp giáp + ôm hai bên)
	if _has_titan:
		_add_titan_crater_grass(rng, all_grass)

	# 4. Cỏ mọc sát mép vách đá (sau trại, kệ tiền cảnh, bậc đá phải/trái)
	_add_cliff_lip_grass(rng, all_grass, rich_cliff_lip_grass_count)

	# 5. Cỏ viền mềm dọc hai bên đường đất uốn lượn (giữ mặt đường & bậc thang đá S thông thoáng)
	_add_path_edge_grass_rich(rng, all_grass, rich_path_edge_grass_count)

	# Cân chỉnh về vùng mật độ mục tiêu (~4400..4800)
	if all_grass.size() < rich_grass_target_min:
		_top_up_grass_all_tiers(rng, all_grass, rich_grass_target_min + 120)
	if all_grass.size() > rich_grass_target_max:
		_trim_transforms_random(rng, all_grass, rich_grass_target_max)

	# 6. Hoa dại trắng nhỏ gọn gàng ở các gờ cảnh quan E2, A2/A3, C2, D3, C4/D4
	var all_flowers: Array[Transform3D] = []
	_add_rich_wildflowers(rng, all_flowers, rich_flower_count)

	_distribute_pair(rng, grass_mm, grass_mm_alt, all_grass, 0.55)
	_distribute_pair(rng, flower_mm, flower_mm_alt, all_flowers, 0.50)


func _add_jittered_meadow_carpet(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	var bounds := _get_scatter_bounds()
	var step := maxf(rich_meadow_spacing, 0.25)
	var jit := minf(rich_meadow_jitter, step * 0.48)
	var row_idx := 0
	var z := bounds.position.y
	while z <= bounds.end.y:
		var x_offset := step * 0.5 if (row_idx & 1) == 1 else 0.0
		var x := bounds.position.x + x_offset
		while x <= bounds.end.x:
			var p := Vector2(
				x + rng.randf_range(-jit, jit),
				z + rng.randf_range(-jit, jit)
			)
			if rng.randf() > carpet_keep:
				x += step
				continue
			if _is_valid_point_rich(p, 0.72, 0.18):
				var y := _sample_height(p.x, p.y, -999.0)
				if y > -100.0:
					# Bỏ qua dải đáy tầng 0 không thể đi tới và nằm ngoài khung nhìn phía Nam
					if y < 0.05 and p.y > 15.2:
						x += step
						continue
					var d_path := _path_distance(p)
					var edge_blend := clampf((d_path - 0.72) / 0.65, 0.0, 1.0)
					var s_min := lerpf(rich_grass_scale_min * 0.88, rich_grass_scale_min, edge_blend)
					var s_max := lerpf(rich_grass_scale_max * 0.82, rich_grass_scale_max, edge_blend)
					out.append(_make_transform_varied(rng, p, y, s_min * carpet_scale_mul, s_max * carpet_scale_mul, 0.30))
			x += step
		z += step
		row_idx += 1


func _distribute_pair(
	rng: RandomNumberGenerator,
	primary: MultiMeshInstance3D,
	alt: MultiMeshInstance3D,
	items: Array[Transform3D],
	primary_ratio: float
) -> void:
	if alt and alt.multimesh:
		var a: Array[Transform3D] = []
		var b: Array[Transform3D] = []
		for xf in items:
			if rng.randf() < primary_ratio:
				a.append(xf)
			else:
				b.append(xf)
		_populate_multimesh(primary, a)
		_populate_multimesh(alt, b)
	else:
		_populate_multimesh(primary, items)


func _trim_transforms_random(rng: RandomNumberGenerator, items: Array[Transform3D], max_count: int) -> void:
	while items.size() > max_count:
		var idx := rng.randi_range(0, items.size() - 1)
		items[idx] = items[items.size() - 1]
		items.pop_back()


func _is_pure_land_cell(world_x: float, world_z: float) -> bool:
	if not _terrain:
		return true
	if _terrain.has_method("get_cell_type_at"):
		return int(_terrain.get_cell_type_at(world_x, world_z)) == CELL_LAND
	return true


func _collect_land_cells_by_tier() -> Dictionary:
	var by_tier: Dictionary = {}
	if not _terrain or not _terrain.has_method("get_cell_type_at_grid") or not _terrain.has_method("get_cell_height_at_grid"):
		return by_tier
	var gw: int = int(_terrain.get("grid_w"))
	var gh: int = int(_terrain.get("grid_h"))
	for r in range(gh):
		for c in range(gw):
			if int(_terrain.get_cell_type_at_grid(c, r)) != CELL_LAND:
				continue
			var h: int = int(_terrain.get_cell_height_at_grid(c, r))
			if h < 0:
				continue
			if not by_tier.has(h):
				by_tier[h] = []
			by_tier[h].append(Vector2i(c, r))
	return by_tier


func _cell_to_world_center(c: int, r: int) -> Vector2:
	var ox: float = float(_terrain.get("origin_x"))
	var oz: float = float(_terrain.get("origin_z"))
	var cs: float = float(_terrain.get("cell_size"))
	return Vector2(ox + (float(c) + 0.5) * cs, oz + (float(r) + 0.5) * cs)


func _add_rich_tuft_cluster(
	rng: RandomNumberGenerator,
	out: Array[Transform3D],
	p: Vector2,
	min_s: float,
	max_s: float,
	blades: int,
	cliff_margin: float = 0.24
) -> int:
	if not _is_pure_land_cell(p.x, p.y):
		return 0
	if _terrain and _terrain.has_method("is_flat_grass") and not _terrain.is_flat_grass(p.x, p.y, cliff_margin):
		return 0
	var y0 := _sample_height(p.x, p.y, -999.0)
	if y0 < -100.0:
		return 0
	out.append(_make_transform_varied(rng, p, y0, min_s, max_s, 0.24))
	var added := 1
	for _b in range(blades - 1):
		var offset := Vector2(rng.randf_range(-0.20, 0.20), rng.randf_range(-0.16, 0.16))
		var np := p + offset
		if not _is_pure_land_cell(np.x, np.y):
			continue
		if _terrain and _terrain.has_method("is_flat_grass") and not _terrain.is_flat_grass(np.x, np.y, cliff_margin):
			continue
		var ny := _sample_height(np.x, np.y, -999.0)
		if absf(ny - y0) > 0.08:
			continue
		if _path_distance(np) < 0.72:
			continue
		out.append(_make_transform_varied(rng, np, ny, min_s * 0.86, max_s * 0.96, 0.24))
		added += 1
	return added


func _add_anchor_grass_rich(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	for a in _anchors:
		var center := Vector2(a.x, a.y)
		var count := 6 if a.z > 0.82 else 4
		for _i in range(count):
			var ang := rng.randf() * TAU
			var dist := a.z + rng.randf_range(0.05, 0.72)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point_rich(p, 0.72, 0.18):
				continue
			_add_rich_tuft_cluster(rng, out, p, rich_grass_scale_min * 1.05, rich_grass_scale_max * 1.04, 1, 0.18)


func _add_titan_crater_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	# Hàng cỏ rậm dọc chân trước đầu tượng Titan
	for i in range(28):
		var t := float(i) / 27.0
		var x := _titan_pos.x + lerpf(-3.25, 3.25, t) + rng.randf_range(-0.18, 0.18)
		var z := _titan_pos.y + rng.randf_range(0.02, 0.92)
		var p := Vector2(x, z)
		if not _is_pure_land_cell(p.x, p.y):
			continue
		if _path_distance(p) < 0.72:
			continue
		_add_rich_tuft_cluster(rng, out, p, 0.72, 0.98, 2, 0.20)

	# Vành cỏ hình móng ngựa ôm hai sườn và sau gáy hố tượng
	for i in range(24):
		var t := float(i) / 23.0
		var ang := lerpf(-0.22 * PI, 1.22 * PI, t) + rng.randf_range(-0.08, 0.08)
		var rx := rng.randf_range(3.2, 4.45)
		var rz := rng.randf_range(1.15, 2.25)
		var p := _titan_pos + Vector2(cos(ang) * rx, sin(ang) * rz * 0.85)
		if not _is_valid_point_rich(p, 0.72, 0.20):
			continue
		_add_rich_tuft_cluster(rng, out, p, 0.68, 0.95, 1, 0.20)


func _add_cliff_lip_grass(rng: RandomNumberGenerator, out: Array[Transform3D], target_placements: int) -> void:
	if not _terrain or not _terrain.has_method("get_cell_type_at_grid") or not _terrain.has_method("get_cell_height_at_grid"):
		return
	var gw: int = int(_terrain.get("grid_w"))
	var gh: int = int(_terrain.get("grid_h"))
	var cs: float = float(_terrain.get("cell_size"))
	var south_lips: Array[Vector2i] = []
	var side_lips: Array[Vector2i] = []

	for r in range(gh):
		for c in range(gw):
			if int(_terrain.get_cell_type_at_grid(c, r)) != CELL_LAND:
				continue
			var h: int = int(_terrain.get_cell_height_at_grid(c, r))
			var s_drop := false
			var any_drop := false
			var near_stairs := false
			var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
			for d: Vector2i in dirs:
				var nc: int = c + d.x
				var nr: int = r + d.y
				if nc < 0 or nc >= gw or nr < 0 or nr >= gh:
					continue
				var nct: int = int(_terrain.get_cell_type_at_grid(nc, nr))
				if nct == CELL_STAIRS:
					near_stairs = true
					break
				var nh: int = int(_terrain.get_cell_height_at_grid(nc, nr))
				if nct == CELL_SEA or (nh >= 0 and nh < h):
					any_drop = true
					if d.y == 1:
						s_drop = true
			if near_stairs or not any_drop:
				continue
			if s_drop:
				south_lips.append(Vector2i(c, r))
			else:
				side_lips.append(Vector2i(c, r))

	# Ưu tiên mép vách hướng Nam (quay về phía camera) + mép vách quanh trại
	var placed := 0
	var attempts := 0
	var south_ratio := 0.72
	while placed < target_placements and attempts < target_placements * 8:
		attempts += 1
		var use_south := not south_lips.is_empty() and (side_lips.is_empty() or rng.randf() < south_ratio)
		var pool: Array[Vector2i] = south_lips if use_south else side_lips
		if pool.is_empty():
			break
		var cell := pool[rng.randi_range(0, pool.size() - 1)]
		var center := _cell_to_world_center(cell.x, cell.y)
		var jitter := Vector2(rng.randf_range(-cs * 0.26, cs * 0.26), rng.randf_range(-cs * 0.26, cs * 0.26))
		var p := center + jitter
		if not _is_valid_point_rich(p, 0.72, 0.14):
			continue
		_add_rich_tuft_cluster(rng, out, p, rich_grass_scale_min, rich_grass_scale_max, 1, 0.14)
		placed += 1


func _add_path_edge_grass_rich(rng: RandomNumberGenerator, out: Array[Transform3D], target_count: int) -> void:
	var bounds := _get_scatter_bounds()
	var attempts := 0
	var placed := 0
	while placed < target_count and attempts < target_count * 24:
		attempts += 1
		var p := Vector2(
			rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y)
		)
		var d_path := _path_distance(p)
		if d_path < 0.70 or d_path > 1.35:
			continue
		if not _is_valid_point_rich(p, 0.70, 0.18):
			continue
		_add_rich_tuft_cluster(rng, out, p, rich_grass_scale_min * 0.94, rich_grass_scale_max * 0.88, 1, 0.18)
		placed += 1


func _add_stratified_tier_grass(
	rng: RandomNumberGenerator,
	out: Array[Transform3D],
	total_clumps: int,
	per_clump: int
) -> void:
	var by_tier := _collect_land_cells_by_tier()
	if by_tier.is_empty():
		_add_field_clumps(rng, out, total_clumps, per_clump, 1.45, 0.68, 1.06, 2)
		return

	var total_cells := 0
	var tier_keys := by_tier.keys()
	tier_keys.sort()
	for t in tier_keys:
		total_cells += (by_tier[t] as Array).size()

	var cs: float = float(_terrain.get("cell_size"))
	var remaining_clumps := total_clumps
	for i in range(tier_keys.size()):
		var t: int = int(tier_keys[i])
		var cells: Array = by_tier[t]
		var share := float(cells.size()) / maxf(float(total_cells), 1.0)
		var tier_clumps := maxi(10, int(round(share * float(total_clumps))))
		if i == tier_keys.size() - 1:
			tier_clumps = maxi(10, remaining_clumps)
		remaining_clumps -= tier_clumps

		var placed_clumps := 0
		var attempts := 0
		while placed_clumps < tier_clumps and attempts < tier_clumps * 16:
			attempts += 1
			var cell: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
			var center := _cell_to_world_center(cell.x, cell.y) + Vector2(
				rng.randf_range(-cs * 0.35, cs * 0.35),
				rng.randf_range(-cs * 0.35, cs * 0.35)
			)
			if not _is_valid_point_rich(center, 0.80, 0.28):
				continue
			placed_clumps += 1
			for _j in range(per_clump):
				var ang := rng.randf() * TAU
				var dist := sqrt(rng.randf()) * 1.18
				var p := center + Vector2(cos(ang), sin(ang)) * dist
				if not _is_valid_point_rich(p, 0.76, 0.24):
					continue
				var blades := 2 if rng.randf() < 0.65 else 1
				_add_rich_tuft_cluster(rng, out, p, 0.72, 1.18, blades, 0.22)


func _top_up_grass_all_tiers(rng: RandomNumberGenerator, out: Array[Transform3D], target_total: int) -> void:
	var by_tier := _collect_land_cells_by_tier()
	if by_tier.is_empty():
		return
	var all_cells: Array[Vector2i] = []
	for t in by_tier.keys():
		for cell in by_tier[t]:
			all_cells.append(cell)
	if all_cells.is_empty():
		return
	var cs: float = float(_terrain.get("cell_size"))
	var attempts := 0
	var max_attempts := (target_total - out.size()) * 12
	while out.size() < target_total and attempts < max_attempts:
		attempts += 1
		var cell := all_cells[rng.randi_range(0, all_cells.size() - 1)]
		var p := _cell_to_world_center(cell.x, cell.y) + Vector2(
			rng.randf_range(-cs * 0.42, cs * 0.42),
			rng.randf_range(-cs * 0.42, cs * 0.42)
		)
		if not _is_valid_point_rich(p, 0.76, 0.24):
			continue
		_add_rich_tuft_cluster(rng, out, p, 0.72, 1.18, 1, 0.22)


func _add_rich_wildflowers(rng: RandomNumberGenerator, out: Array[Transform3D], target_count: int) -> void:
	var bounds := _get_scatter_bounds()
	# Các vùng gờ cảnh quan E2, A2/A3, C2, D3, C4/D4 tính theo tỉ lệ bản đồ để tự khớp khi đổi cell_size
	var zones: Array[Rect2] = [
		Rect2(bounds.position.x + bounds.size.x * 0.66, bounds.position.y + bounds.size.y * 0.24, bounds.size.x * 0.28, bounds.size.y * 0.28), # E2
		Rect2(bounds.position.x + bounds.size.x * 0.04, bounds.position.y + bounds.size.y * 0.32, bounds.size.x * 0.24, bounds.size.y * 0.30), # A2/A3
		Rect2(bounds.position.x + bounds.size.x * 0.34, bounds.position.y + bounds.size.y * 0.26, bounds.size.x * 0.24, bounds.size.y * 0.22), # C2
		Rect2(bounds.position.x + bounds.size.x * 0.56, bounds.position.y + bounds.size.y * 0.48, bounds.size.x * 0.26, bounds.size.y * 0.26), # D3
		Rect2(bounds.position.x + bounds.size.x * 0.36, bounds.position.y + bounds.size.y * 0.70, bounds.size.x * 0.36, bounds.size.y * 0.20), # C4/D4
	]

	var attempts := 0
	var max_attempts := target_count * 35
	while out.size() < target_count and attempts < max_attempts:
		attempts += 1
		var zone := zones[rng.randi_range(0, zones.size() - 1)]
		var center := Vector2(
			rng.randf_range(zone.position.x, zone.end.x),
			rng.randf_range(zone.position.y, zone.end.y)
		)
		if not _is_valid_point_rich(center, 0.84, 0.26):
			continue
		var cluster_size := mini(rng.randi_range(3, 6), target_count - out.size())
		var y0 := _sample_height(center.x, center.y, -999.0)
		if y0 < -100.0:
			continue
		out.append(_make_transform_varied(rng, center, y0, 0.66, 0.98, 0.28))
		for _k in range(cluster_size - 1):
			var ang := rng.randf() * TAU
			var dist := rng.randf_range(0.18, 0.88)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point_rich(p, 0.78, 0.22):
				continue
			var y := _sample_height(p.x, p.y, -999.0)
			if y < -100.0 or absf(y - y0) > 0.12:
				continue
			out.append(_make_transform_varied(rng, p, y, 0.64, 0.96, 0.28))


func _make_transform_varied(rng: RandomNumberGenerator, p: Vector2, y: float, min_s: float, max_s: float, yaw_range: float) -> Transform3D:
	var s := rng.randf_range(min_s, max_s)
	var rot_y := rng.randf_range(-yaw_range, yaw_range)
	var basis := Basis(Vector3.UP, rot_y).scaled(Vector3(s, s, s))
	return Transform3D(basis, Vector3(p.x, y, p.y))


func _is_valid_point_rich(p: Vector2, path_margin: float, cliff_margin: float) -> bool:
	if not _is_pure_land_cell(p.x, p.y):
		return false
	return _is_valid_point(p, path_margin, cliff_margin)


func _sample_height(x: float, z: float, fallback: float = 0.0) -> float:
	if _terrain and _terrain.has_method("get_ground_height"):
		var h: float = _terrain.get_ground_height(x, z)
		if h > -100.0:
			return h
	return fallback


func _get_scatter_bounds() -> Rect2:
	if _terrain and _terrain.has_method("get_world_bounds"):
		var rect: Rect2 = _terrain.get_world_bounds()
		return rect.grow(-1.0)
	return Rect2(-12.0, -10.0, 24.0, 20.0)


func _add_blade_cluster(rng: RandomNumberGenerator, out: Array[Transform3D], p: Vector2, min_s: float, max_s: float, blades: int) -> void:
	var y0 := _sample_height(p.x, p.y, -999.0)
	if y0 < -100.0:
		return
	out.append(_make_transform(rng, p, y0, min_s, max_s))
	for _b in range(blades - 1):
		var offset := Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.18, 0.18))
		var np := p + offset
		if _terrain and _terrain.has_method("is_flat_grass") and not _terrain.is_flat_grass(np.x, np.y, 0.3):
			continue
		var ny := _sample_height(np.x, np.y, -999.0)
		if absf(ny - y0) > 0.1:
			continue
		out.append(_make_transform(rng, np, ny, min_s * 0.85, max_s * 0.95))


func _add_titan_base_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	# Hàng cỏ rậm dọc chân đầu tượng đá để che đường tiếp giáp với mặt đất
	for i in range(26):
		var t := float(i) / 25.0
		var x := _titan_pos.x + lerpf(-3.0, 3.0, t) + rng.randf_range(-0.16, 0.16)
		var z := _titan_pos.y + rng.randf_range(-0.1, 0.55)
		if _terrain and _terrain.has_method("is_flat_grass") and not _terrain.is_flat_grass(x, z, 0.32):
			continue
		_add_blade_cluster(rng, out, Vector2(x, z), 0.85, 1.22, 2)


func _add_anchor_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	for a in _anchors:
		var center := Vector2(a.x, a.y)
		var count := 9 if a.z > 0.95 else 7
		for _i in range(count):
			var ang := rng.randf() * TAU
			var dist := a.z + rng.randf_range(0.08, 0.95)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point(p, 0.95, 0.45):
				continue
			_add_blade_cluster(rng, out, p, 0.72, 1.08, 2)


func _add_path_edge_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	var bounds := _get_scatter_bounds()
	var attempts := 0
	var placed := 0
	while placed < path_edge_grass_count and attempts < path_edge_grass_count * 26:
		attempts += 1
		var p := Vector2(
			rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y)
		)
		var d_path := _path_distance(p)
		if d_path < 0.85 or d_path > 1.75:
			continue
		if not _is_valid_point(p, 0.82, 0.42):
			continue
		_add_blade_cluster(rng, out, p, 0.68, 1.0, 2)
		placed += 1


func _add_field_clumps(
	rng: RandomNumberGenerator,
	out: Array[Transform3D],
	clump_count: int,
	per_clump: int,
	radius: float,
	min_s: float,
	max_s: float,
	blades: int
) -> void:
	var bounds := _get_scatter_bounds()
	var attempts := 0
	var placed_clumps := 0
	while placed_clumps < clump_count and attempts < clump_count * 20:
		attempts += 1
		var cx := rng.randf_range(bounds.position.x, bounds.end.x)
		var cz := rng.randf_range(bounds.position.y, bounds.end.y)
		var center := Vector2(cx, cz)
		if not _is_valid_point(center, 1.05, 0.55):
			continue

		placed_clumps += 1
		for _i in range(per_clump):
			var ang := rng.randf() * TAU
			var dist := sqrt(rng.randf()) * radius
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point(p, 0.95, 0.50):
				continue
			_add_blade_cluster(rng, out, p, min_s, max_s, blades)


func _make_transform(rng: RandomNumberGenerator, p: Vector2, y: float, min_s: float, max_s: float) -> Transform3D:
	var s := rng.randf_range(min_s, max_s)
	var rot_y := rng.randf_range(-0.18, 0.18)
	var basis := Basis(Vector3.UP, rot_y).scaled(Vector3(s, s, s))
	return Transform3D(basis, Vector3(p.x, y, p.y))


func _populate_multimesh(node: MultiMeshInstance3D, transforms: Array[Transform3D]) -> void:
	if not node or not node.multimesh:
		return
	var mm := node.multimesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])


func _is_valid_point(p: Vector2, path_margin: float, cliff_margin: float) -> bool:
	if _terrain and _terrain.has_method("is_flat_grass"):
		if not _terrain.is_flat_grass(p.x, p.y, cliff_margin):
			return false

	if _path_distance(p) < path_margin:
		return false

	for z in _clear_zones:
		if p.distance_to(Vector2(z.x, z.y)) < z.z:
			return false

	for a in _anchors:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
			return false

	if _has_titan:
		if absf(p.x - _titan_pos.x) < 3.1 and p.y > _titan_pos.y - 0.95 and p.y < _titan_pos.y + 0.35:
			return false

	return true


func _path_distance(p: Vector2) -> float:
	if _terrain and _terrain.has_method("get_path_distance"):
		return _terrain.get_path_distance(p.x, p.y)
	return 99.0
