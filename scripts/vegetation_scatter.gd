@tool
extends Node3D

# Cấu hình rải cỏ (nhiều, dày quanh đá/cây/mép đường) và rất ít hoa điểm xuyết
@export var scatter_seed: int = 42
@export var field_grass_clumps: int = 34
@export var grass_per_clump: int = 6
@export var path_edge_grass_count: int = 65
@export var flower_clumps: int = 4
@export var flowers_per_clump: int = 3

@onready var grass_mm: MultiMeshInstance3D = $GrassMultiMesh
@onready var flower_mm: MultiMeshInstance3D = $FlowerMultiMesh

# Vị trí đá và cây để gom cụm cỏ dày hơn quanh chân gốc (x, z, bán kính thân, y)
const ANCHORS: Array[Vector4] = [
	Vector4(-4.5, 2.0, 1.05, 0.0),   # Rock1
	Vector4(4.5, 0.5, 1.15, 0.0),    # Rock2
	Vector4(-3.0, -2.0, 1.05, 0.0),  # Rock3
	Vector4(-7.8, 1.5, 0.75, 0.0),   # Tree1
	Vector4(-8.5, -4.5, 0.75, 0.0),  # Tree2
	Vector4(-4.8, -9.2, 0.75, 2.0),  # Tree3
	Vector4(4.6, -9.0, 0.75, 2.0),   # Tree4
	Vector4(7.6, -1.8, 0.75, 0.0),   # Tree5
]

# Vùng thoáng quanh người chơi và lửa trại (x, z, bán kính thoáng)
const CLEAR_ZONES: Array[Vector3] = [
	Vector3(0.0, 3.5, 2.7),   # Player start
	Vector3(2.4, 3.0, 2.5),   # Campfire
]


func _ready() -> void:
	_scatter_all()


func _scatter_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = scatter_seed

	var grass_xforms: Array[Transform3D] = []
	# 1. Cỏ mọc dày quanh chân đá và gốc cây
	_add_anchor_grass(rng, grass_xforms)
	# 2. Cỏ mọc dọc hai bên mép đường đất
	_add_path_edge_grass(rng, grass_xforms)
	# 3. Cụm cỏ tự nhiên trên bãi cỏ và bục cao
	_add_field_clumps(rng, grass_xforms, field_grass_clumps, grass_per_clump, 1.25, 0.75, 1.1)

	# Rất ít cụm hoa nhỏ điểm xuyết, đặt xa người chơi và lửa trại
	var flower_xforms: Array[Transform3D] = []
	_add_field_clumps(rng, flower_xforms, flower_clumps, flowers_per_clump, 0.75, 0.78, 0.96)

	_populate_multimesh(grass_mm, grass_xforms)
	_populate_multimesh(flower_mm, flower_xforms)


func _add_anchor_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	for a in ANCHORS:
		var center := Vector2(a.x, a.y)
		var on_platform := a.w > 1.0
		var count := 11 if a.z > 0.9 else 9
		for _i in range(count):
			var ang := rng.randf() * TAU
			var dist := a.z + rng.randf_range(0.08, 0.95)
			var p := center + Vector2(cos(ang), sin(ang)) * dist
			if not _is_valid_point(p, on_platform, 1.05):
				continue
			out.append(_make_transform(rng, p, a.w, 0.75, 1.12))


func _add_path_edge_grass(rng: RandomNumberGenerator, out: Array[Transform3D]) -> void:
	var attempts := 0
	var placed := 0
	while placed < path_edge_grass_count and attempts < path_edge_grass_count * 12:
		attempts += 1
		var p := Vector2(rng.randf_range(-2.6, 4.4), rng.randf_range(-0.3, 4.6))
		var d_path := _path_distance(p)
		# Bám sát hai mép đường đất (không đè lên lòng đường)
		if d_path < 1.02 or d_path > 1.85:
			continue
		if not _is_valid_point(p, false, 1.0):
			continue
		out.append(_make_transform(rng, p, 0.0, 0.72, 1.05))
		placed += 1


func _add_field_clumps(
	rng: RandomNumberGenerator,
	out: Array[Transform3D],
	clump_count: int,
	per_clump: int,
	radius: float,
	min_s: float,
	max_s: float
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
			out.append(_make_transform(rng, p, 2.0 if on_platform else 0.0, min_s, max_s))


func _make_transform(rng: RandomNumberGenerator, p: Vector2, y: float, min_s: float, max_s: float) -> Transform3D:
	# Luôn giữ scale dương (lật ngang xử lý bằng UV trong shader để không lật normal)
	var s := rng.randf_range(min_s, max_s)
	var rot_y := rng.randf_range(-0.28, 0.28)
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

	# Giữ khoảng thoáng quanh người chơi và lửa trại
	for z in CLEAR_ZONES:
		if p.distance_to(Vector2(z.x, z.y)) < z.z:
			return false

	# Tránh thân đá và thân cây
	for a in ANCHORS:
		if p.distance_to(Vector2(a.x, a.y)) < a.z:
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
