@tool
extends Node3D

# Cấu hình rải cỏ (mỗi bụi gồm nhiều nhánh nhỏ) và rất ít hoa điểm xuyết
@export var scatter_seed: int = 42
@export var field_grass_clumps: int = 34
@export var grass_per_clump: int = 6
@export var path_edge_grass_count: int = 65
@export var flower_clumps: int = 4
@export var flowers_per_clump: int = 3
@export var player_path: NodePath = NodePath("../Player")

@onready var grass_mm: MultiMeshInstance3D = $GrassMultiMesh
@onready var flower_mm: MultiMeshInstance3D = $FlowerMultiMesh

# Danh sách neo & vùng trống được đọc trực tiếp từ các node thật trong main.tscn
var _anchors: Array[Vector4] = []
var _clear_zones: Array[Vector3] = []
var _titan_pos: Vector2 = Vector2(5.7, -2.0)
var _has_titan: bool = false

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
	_collect_scene_nodes()
	_scatter_all()
	if Engine.is_editor_hint():
		return

	_player = get_node_or_null(player_path)
	if _player:
		_last_player_pos = _player.global_position
		_last_drop_pos = Vector2(_last_player_pos.x, _last_player_pos.z)

	for node: MultiMeshInstance3D in [grass_mm, flower_mm]:
		if node and node.multimesh and node.multimesh.mesh:
			var mat: Material = node.multimesh.mesh.surface_get_material(0)
			if mat is ShaderMaterial:
				_mats.append(mat)

	for _i in range(TRAIL_COUNT):
		_trail_pos.append(Vector2(999.0, 999.0))
		_trail_dir.append(1.0)
		_trail_age.append(99.0)


func _collect_scene_nodes() -> void:
	# Đọc tọa độ thật của cây, đá, mốc cảnh quan và đồ trại để tự đồng bộ khi kéo trong editor
	_anchors.clear()
	_clear_zones.clear()
	_has_titan = false

	var root := get_parent()
	if not root:
		return

	var trees := get_node_or_null("Trees")
	if trees:
		for child in trees.get_children():
			if child is Node3D:
				var p := (child as Node3D).position
				_anchors.append(Vector4(p.x, p.z, 0.8, p.y))

	for rock_name in ["Rock1", "Rock2", "Rock3"]:
		var r := root.get_node_or_null(rock_name)
		if r is Node3D:
			var p := (r as Node3D).position
			_anchors.append(Vector4(p.x, p.z, 1.1, 0.0))

	var landmarks := root.get_node_or_null("Landmarks")
	if landmarks:
		var pillars := landmarks.get_node_or_null("FallenPillars")
		if pillars:
			for child in pillars.get_children():
				if child is Node3D:
					var p := (child as Node3D).position
					_anchors.append(Vector4(p.x, p.z, 0.85, 0.0))

		var sword := landmarks.get_node_or_null("GiantSword")
		if sword is Node3D:
			var p := (sword as Node3D).position
			_anchors.append(Vector4(p.x, p.z, 0.9, p.y))

		var titan := landmarks.get_node_or_null("TitanHead")
		if titan is Node3D:
			var p := (titan as Node3D).position
			_titan_pos = Vector2(p.x, p.z)
			_has_titan = true

		var camp_props := landmarks.get_node_or_null("CampProps")
		if camp_props:
			for child in camp_props.get_children():
				if child is Node3D:
					var p := (child as Node3D).position
					var rad := 1.65 if child.name == "Tent" else 0.95
					_clear_zones.append(Vector3(p.x, p.z, rad))

	var player_node := get_node_or_null(player_path)
	if player_node is Node3D:
		var p := (player_node as Node3D).position
		_clear_zones.append(Vector3(p.x, p.z, 2.7))

	var campfire := root.get_node_or_null("Campfire")
	if campfire is Node3D:
		var p := (campfire as Node3D).position
		_clear_zones.append(Vector3(p.x, p.z, 2.5))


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

	var grass_xforms: Array[Transform3D] = []
	_add_anchor_grass(rng, grass_xforms)
	if _has_titan:
		_add_titan_base_grass(rng, grass_xforms)
	_add_path_edge_grass(rng, grass_xforms)
	_add_field_clumps(rng, grass_xforms, field_grass_clumps, grass_per_clump, 1.25, 0.7, 1.05, 2)

	var flower_xforms: Array[Transform3D] = []
	_add_field_clumps(rng, flower_xforms, flower_clumps, flowers_per_clump, 0.75, 0.78, 0.96, 1)

	_populate_multimesh(grass_mm, grass_xforms)
	_populate_multimesh(flower_mm, flower_xforms)


func _add_blade_cluster(rng: RandomNumberGenerator, out: Array[Transform3D], p: Vector2, y: float, min_s: float, max_s: float, blades: int) -> void:
	out.append(_make_transform(rng, p, y, min_s, max_s))
	for _b in range(blades - 1):
		var offset := Vector2(rng.randf_range(-0.22, 0.22), rng.randf_range(-0.18, 0.18))
		out.append(_make_transform(rng, p + offset, y, min_s * 0.85, max_s * 0.95))


func _add_titan_base_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	# Hàng cỏ rậm dọc chân đầu tượng đá để che đường tiếp giáp với mặt đất
	for i in range(26):
		var t := float(i) / 25.0
		var x := _titan_pos.x + lerpf(-3.3, 3.2, t) + rng.randf_range(-0.18, 0.18)
		var z := _titan_pos.y + rng.randf_range(-0.15, 0.55)
		_add_blade_cluster(rng, out, Vector2(x, z), 0.0, 0.85, 1.22, 2)


func _add_anchor_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	for a in _anchors:
		var center := Vector2(a.x, a.y)
		var on_platform := a.w > 1.0
		var count := 9 if a.z > 0.95 else 7
		for _i in range(count):
			var ang := rng.randf() * TAU
			var dist := a.z + rng.randf_range(0.08, 0.95)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point(p, on_platform, 1.05):
				continue
			_add_blade_cluster(rng, out, p, a.w, 0.72, 1.08, 2)


func _add_path_edge_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	var attempts := 0
	var placed := 0
	while placed < path_edge_grass_count and attempts < path_edge_grass_count * 12:
		attempts += 1
		var p := Vector2(rng.randf_range(-2.6, 4.4), rng.randf_range(-0.3, 4.6))
		var d_path := _path_distance(p)
		if d_path < 1.02 or d_path > 1.85:
			continue
		if not _is_valid_point(p, false, 1.0):
			continue
		_add_blade_cluster(rng, out, p, 0.0, 0.68, 1.0, 2)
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
	var attempts := 0
	var placed_clumps := 0
	while placed_clumps < clump_count and attempts < clump_count * 14:
		attempts += 1
		var on_platform := rng.randf() < 0.22
		var cx := rng.randf_range(-5.2, 5.2) if on_platform else rng.randf_range(-11.5, 11.5)
		var cz := rng.randf_range(-9.2, -4.6) if on_platform else rng.randf_range(-8.5, 8.8)
		var center := Vector2(cx, cz)
		if not _is_valid_point(center, on_platform, 1.2):
			continue

		placed_clumps += 1
		for _i in range(per_clump):
			var ang := rng.randf() * TAU
			var dist := sqrt(rng.randf()) * radius
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point(p, on_platform, 1.1):
				continue
			_add_blade_cluster(rng, out, p, 2.0 if on_platform else 0.0, min_s, max_s, blades)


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


func _is_valid_point(p: Vector2, on_platform: bool, path_margin: float) -> bool:
	if _path_distance(p) < path_margin:
		return false

	for z in _clear_zones:
		if p.distance_to(Vector2(z.x, z.y)) < z.z:
			return false

	for a in _anchors:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
			return false

	if _has_titan and not on_platform:
		if absf(p.x - _titan_pos.x) < 3.4 and p.y > _titan_pos.y - 1.0 and p.y < _titan_pos.y + 0.35:
			return false

	if on_platform:
		if p.x < -5.4 or p.x > 5.4 or p.y < -9.4 or p.y > -4.5:
			return false
	else:
		if p.x > -6.5 and p.x < 6.5 and p.y > -10.5 and p.y < -3.5:
			return false
		if p.x > -1.9 and p.x < 1.9 and p.y > -4.2 and p.y < 0.35:
			return false

	return true


func _sd_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


func _path_distance(p: Vector2) -> float:
	var d := _sd_segment(p, Vector2(2.4, 3.0), Vector2(1.7, 2.3))
	d = minf(d, _sd_segment(p, Vector2(1.7, 2.3), Vector2(1.85, 1.35)))
	d = minf(d, _sd_segment(p, Vector2(1.85, 1.35), Vector2(0.8, 0.75)))
	d = minf(d, _sd_segment(p, Vector2(0.8, 0.75), Vector2(0.0, 0.0)))
	d = minf(d, _sd_segment(p, Vector2(0.0, 0.0), Vector2(0.0, -4.35)))
	return d
