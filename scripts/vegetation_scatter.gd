@tool
extends Node3D

# Cấu hình rải cỏ (mỗi bụi gồm nhiều nhánh nhỏ tạo độ dày) và rất ít hoa điểm xuyết
@export var scatter_seed: int = 42
@export var field_grass_clumps: int = 34
@export var grass_per_clump: int = 6
@export var path_edge_grass_count: int = 65
@export var flower_clumps: int = 4
@export var flowers_per_clump: int = 3
@export var player_path: NodePath = NodePath("../Player")

@onready var grass_mm: MultiMeshInstance3D = $GrassMultiMesh
@onready var flower_mm: MultiMeshInstance3D = $FlowerMultiMesh

# Vị trí đá, cây và trụ đổ để gom cụm cỏ dày hơn quanh chân gốc (x, z, bán kính thân, y)
const ANCHORS: Array[Vector4] = [
	Vector4(-4.5, 2.0, 1.05, 0.0),   # Rock1
	Vector4(4.5, 0.5, 1.15, 0.0),    # Rock2
	Vector4(-3.0, -2.0, 1.05, 0.0),  # Rock3
	Vector4(-7.8, 1.5, 0.75, 0.0),   # Tree1
	Vector4(-8.5, -4.5, 0.75, 0.0),  # Tree2
	Vector4(-4.8, -9.2, 0.75, 2.0),  # Tree3
	Vector4(4.6, -9.0, 0.75, 2.0),   # Tree4
	Vector4(9.2, -2.6, 0.75, 0.0),   # Tree5
	Vector4(2.95, -1.1, 0.85, 0.0),  # Pillar1
	Vector4(7.2, 1.35, 0.75, 0.0),   # Pillar2
	Vector4(-3.4, -4.3, 0.9, 2.0),   # GiantSword
]

# Vùng thoáng quanh người chơi, lửa trại và đồ cắm trại (x, z, bán kính thoáng)
const CLEAR_ZONES: Array[Vector3] = [
	Vector3(0.0, 3.5, 2.7),    # Player start
	Vector3(2.4, 3.0, 2.5),    # Campfire
	Vector3(5.1, 3.7, 1.65),   # Tent
	Vector3(3.9, 4.5, 1.15),   # Crates
	Vector3(3.85, 2.15, 0.85), # Barrel
]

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


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not _player or _mats.is_empty():
		return

	var pos := _player.global_position
	var move := Vector2(pos.x - _last_player_pos.x, pos.z - _last_player_pos.z)
	if move.length_squared() > 0.0001:
		_last_move_dir = move.normalized()
	_last_player_pos = pos

	# Ghi nhận vị trí vừa bước qua để tạo nhịp đàn hồi bật lại cho cỏ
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
		# Dao động tắt dần (rẽ ra -> bật ngược nhẹ -> đứng yên)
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
	# 1. Cỏ mọc dày quanh chân đá, gốc cây và trụ đổ
	_add_anchor_grass(rng, grass_xforms)
	# 2. Cỏ mọc dày che chân đế đầu tượng đá TitanHead (x: 2.2..9.6, z: -0.9..-0.2)
	_add_titan_base_grass(rng, grass_xforms)
	# 3. Cỏ mọc dọc hai bên mép đường đất
	_add_path_edge_grass(rng, grass_xforms)
	# 4. Cụm cỏ tự nhiên trên bãi cỏ và bục cao (nhiều nhánh nhỏ mỗi bụi)
	_add_field_clumps(rng, grass_xforms, field_grass_clumps, grass_per_clump, 1.25, 0.7, 1.05, 2)

	# Rất ít cụm hoa nhỏ điểm xuyết, đặt xa người chơi và lửa trại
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
	# Hàng cỏ rậm dọc mép chân đầu tượng đá để che đường cắt sát đất
	for i in range(28):
		var t := float(i) / 27.0
		var x := lerpf(2.2, 9.6, t) + rng.randf_range(-0.2, 0.2)
		var z := -0.45 + rng.randf_range(-0.35, 0.45)
		_add_blade_cluster(rng, out, Vector2(x, z), 0.0, 0.85, 1.25, 2)


func _add_anchor_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	for a in ANCHORS:
		var center := Vector2(a.x, a.y)
		var on_platform := a.w > 1.0
		var count := 9 if a.z > 0.9 else 7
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

	for z in CLEAR_ZONES:
		if p.distance_to(Vector2(z.x, z.y)) < z.z:
			return false

	for a in ANCHORS:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
			return false

	# Tránh phần thân trong của đầu tượng đá TitanHead
	if not on_platform and p.x > 2.0 and p.x < 10.0 and p.y > -1.7 and p.y < -0.5:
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
