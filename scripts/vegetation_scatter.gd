@tool
extends Node3D

# Cấu hình rải cụm cỏ và hoa tự nhiên bằng MultiMesh
@export var scatter_seed: int = 42
@export var grass_clumps: int = 30
@export var grass_per_clump: int = 6
@export var flower_clumps: int = 11
@export var flowers_per_clump: int = 4

@onready var grass_mm: MultiMeshInstance3D = $GrassMultiMesh
@onready var flower_mm: MultiMeshInstance3D = $FlowerMultiMesh

# Các điểm chặn (đá, thân cây) để không rải cỏ hoa chồng lên
const BLOCKERS: Array[Vector3] = [
	Vector3(-4.5, 2.0, 1.35),  # Rock1
	Vector3(4.5, 0.5, 1.45),   # Rock2
	Vector3(-3.0, -2.0, 1.35), # Rock3
	Vector3(2.4, 3.0, 1.95),   # Campfire
	Vector3(0.0, 3.5, 0.95),   # Player start
	Vector3(-7.8, 1.5, 1.1),   # Tree1
	Vector3(-8.5, -4.5, 1.1),  # Tree2
	Vector3(-4.8, -9.2, 1.1),  # Tree3
	Vector3(4.6, -9.0, 1.1),   # Tree4
	Vector3(7.6, -1.8, 1.1),   # Tree5
]


func _ready() -> void:
	_scatter_all()


func _scatter_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = scatter_seed

	_populate_multimesh(grass_mm, _generate_clumps(rng, grass_clumps, grass_per_clump, 1.25))
	_populate_multimesh(flower_mm, _generate_clumps(rng, flower_clumps, flowers_per_clump, 0.95))


func _generate_clumps(rng: RandomNumberGenerator, clump_count: int, per_clump: int, radius: float) -> Array[Transform3D]:
	var transforms: Array[Transform3D] = []
	var attempts := 0
	var placed_clumps := 0

	while placed_clumps < clump_count and attempts < clump_count * 12:
		attempts += 1
		# 20% cụm đặt trên bục cao, 80% trên bãi cỏ chính
		var on_platform := rng.randf() < 0.2
		var cx: float
		var cz: float
		if on_platform:
			cx = rng.randf_range(-5.2, 5.2)
			cz = rng.randf_range(-9.2, -4.6)
		else:
			cx = rng.randf_range(-10.5, 10.5)
			cz = rng.randf_range(-8.5, 8.2)

		var center := Vector2(cx, cz)
		if not _is_valid_point(center, on_platform):
			continue

		placed_clumps += 1
		for _i in range(per_clump):
			var angle := rng.randf() * TAU
			var dist := sqrt(rng.randf()) * radius
			var p := center + Vector2(cos(angle), sin(angle)) * dist
			if not _is_valid_point(p, on_platform):
				continue

			var y := 2.0 if on_platform else 0.0
			var s := rng.randf_range(0.85, 1.18)
			var flip := -1.0 if rng.randf() < 0.5 else 1.0
			var rot_y := rng.randf_range(-0.3, 0.3)
			var basis := Basis(Vector3.UP, rot_y).scaled(Vector3(s * flip, s, s))
			transforms.append(Transform3D(basis, Vector3(p.x, y, p.y)))

	return transforms


func _populate_multimesh(node: MultiMeshInstance3D, transforms: Array[Transform3D]) -> void:
	if not node or not node.multimesh:
		return
	var mm := node.multimesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])


func _is_valid_point(p: Vector2, on_platform: bool) -> bool:
	# Không rải trên đường đất (kể cả đoạn lên dốc và đầu bục)
	if _path_distance(p) < 1.35:
		return false

	# Tránh dốc và viền vách đá của bục cao
	if on_platform:
		if p.x < -5.4 or p.x > 5.4 or p.y < -9.4 or p.y > -4.5:
			return false
	else:
		# Vùng chiếm chỗ của bục cao (-6..6, -10..-4) và đường dốc (-1.8..1.8, -4..0.3)
		if p.x > -6.6 and p.x < 6.6 and p.y > -10.5 and p.y < -3.4:
			return false
		if p.x > -2.0 and p.x < 2.0 and p.y > -4.2 and p.y < 0.45:
			return false

	# Tránh đá, lửa trại, vị trí nhân vật và thân cây
	for b in BLOCKERS:
		if p.distance_to(Vector2(b.x, b.y)) < b.z:
			return false

	return true


func _sd_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / ba.dot(ba), 0.0, 1.0)
	return (pa - ba * h).length()


func _path_distance(p: Vector2) -> float:
	# Khớp đúng đường đất trong terrain_triplanar.gdshader (lửa trại -> lên dốc -> đầu bục)
	var d := _sd_segment(p, Vector2(2.4, 3.0), Vector2(1.7, 2.3))
	d = minf(d, _sd_segment(p, Vector2(1.7, 2.3), Vector2(1.85, 1.35)))
	d = minf(d, _sd_segment(p, Vector2(1.85, 1.35), Vector2(0.8, 0.75)))
	d = minf(d, _sd_segment(p, Vector2(0.8, 0.75), Vector2(0.0, 0.0)))
	d = minf(d, _sd_segment(p, Vector2(0.0, 0.0), Vector2(0.0, -4.35)))
	return d
