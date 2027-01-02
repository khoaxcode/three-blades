@tool
extends Node3D

# Xây dựng địa hình nhiều tầng từ file text heightmap (1 ô = 1 m), hiển thị trực tiếp trong Editor
signal terrain_rebuilt

const CELL_SEA: int = 0
const CELL_LAND: int = 1
const CELL_PATH: int = 2
const CELL_RAMP: int = 3
const CELL_STAIRS: int = 4
const MAX_TIERS: int = 10

const SUB: int = 2
const PATH_DIST_MAX: float = 4.0
const SHORE_DIST_MAX: float = 6.0
const PATH_TEX_PPM: int = 4
const SHORE_TEX_PPM: int = 3
const SHORE_PAD_M: float = 4.0

@export_file("*.txt") var heightmap_path: String = "res://levels/titan.txt":
	set(value):
		heightmap_path = value
		if is_node_ready():
			rebuild_terrain()

@export var terrain_material: ShaderMaterial:
	set(value):
		terrain_material = value
		if is_node_ready():
			rebuild_terrain()

@export var sea_material: ShaderMaterial:
	set(value):
		sea_material = value
		if is_node_ready():
			rebuild_terrain()

@export var tuft_material: ShaderMaterial:
	set(value):
		tuft_material = value
		if is_node_ready():
			rebuild_terrain()

@export var stone_stairs_material: Material:
	set(value):
		stone_stairs_material = value
		if is_node_ready():
			rebuild_terrain()

@export var cell_size: float = 1.0
@export var tier_height: float = 1.0
@export var sea_level: float = -1.5
@export var sea_extent: float = 110.0
@export_range(0.0, 0.24, 0.01) var cliff_jitter: float = 0.21
@export_range(0.0, 0.25, 0.01) var wall_crag: float = 0.13
@export_range(0.05, 0.35, 0.01) var lip_overhang: float = 0.21
@export_range(0, 6, 1) var ramp_steps_per_tier: int = 4
@export var smooth_dirt_ramps: bool = false:
	set(value):
		smooth_dirt_ramps = value
		if is_node_ready():
			rebuild_terrain()
@export var organic_cliff_contours: bool = false:
	set(value):
		organic_cliff_contours = value
		if is_node_ready():
			rebuild_terrain()
@export_range(1, 8, 1) var stair_steps_per_tier: int = 4:
	set(value):
		stair_steps_per_tier = value
		if is_node_ready():
			rebuild_terrain()
@export var terrain_seed: int = 1337

@export var rebuild_now: bool = false:
	set(value):
		if value:
			rebuild_now = false
			if is_node_ready():
				rebuild_terrain()

# Dữ liệu lưới đã phân tích để các script khác (như vegetation_scatter) tra cứu
var grid_w: int = 0
var grid_h: int = 0
var origin_x: float = 0.0
var origin_z: float = 0.0

var _cell_type: PackedInt32Array = PackedInt32Array()
var _cell_height: PackedInt32Array = PackedInt32Array()
# Thông tin dốc theo từng ô: {y_nw, y_ne, y_se, y_sw, dir_x, dir_z, low_y, high_y}
var _ramp_info: Dictionary = {}
# Tọa độ XZ chuẩn hóa của các đỉnh lưới phụ (SUB*W+1) x (SUB*H+1) để vách đá lởm chởm mà kín khít
var _sub_xz: PackedVector2Array = PackedVector2Array()
var _sub_w: int = 0
var _sub_h: int = 0

# Dữ liệu khoảng cách đường đất (m) dùng chung cho shader và rải cỏ
var _path_dist_grid: PackedFloat32Array = PackedFloat32Array()
var _path_grid_w: int = 0
var _path_grid_h: int = 0

# Theo dõi thay đổi file titan.txt trong Editor để tự động cập nhật
var _last_mtime: int = 0
var _poll_accum: float = 0.0

# Các node con sinh tự động (không đặt owner để không phình to main.tscn)
var _terrain_mesh_inst: MeshInstance3D
var _stone_stairs_mesh_inst: MeshInstance3D
var _terrain_body: StaticBody3D
var _terrain_col: CollisionShape3D
var _walls_body: StaticBody3D
var _sea_mesh_inst: MeshInstance3D
var _tufts_mm: MultiMeshInstance3D

var _runtime_terrain_mat: ShaderMaterial
var _runtime_sea_mat: ShaderMaterial


func _ready() -> void:
	_ensure_generated_nodes()
	rebuild_terrain()
	if Engine.is_editor_hint() and FileAccess.file_exists(heightmap_path):
		_last_mtime = FileAccess.get_modified_time(heightmap_path)


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	_poll_accum += delta
	if _poll_accum < 0.6:
		return
	_poll_accum = 0.0
	if FileAccess.file_exists(heightmap_path):
		var mtime := FileAccess.get_modified_time(heightmap_path)
		if mtime != _last_mtime:
			_last_mtime = mtime
			rebuild_terrain()


func _ensure_generated_nodes() -> void:
	_terrain_mesh_inst = get_node_or_null("TerrainMesh") as MeshInstance3D
	if not _terrain_mesh_inst:
		_terrain_mesh_inst = MeshInstance3D.new()
		_terrain_mesh_inst.name = "TerrainMesh"
		add_child(_terrain_mesh_inst)

	_stone_stairs_mesh_inst = get_node_or_null("StoneStairsMesh") as MeshInstance3D
	if not _stone_stairs_mesh_inst:
		_stone_stairs_mesh_inst = MeshInstance3D.new()
		_stone_stairs_mesh_inst.name = "StoneStairsMesh"
		add_child(_stone_stairs_mesh_inst)

	_terrain_body = get_node_or_null("TerrainBody") as StaticBody3D
	if not _terrain_body:
		_terrain_body = StaticBody3D.new()
		_terrain_body.name = "TerrainBody"
		add_child(_terrain_body)

	_terrain_col = _terrain_body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if not _terrain_col:
		_terrain_col = CollisionShape3D.new()
		_terrain_col.name = "CollisionShape3D"
		_terrain_body.add_child(_terrain_col)

	_walls_body = get_node_or_null("InvisibleWalls") as StaticBody3D
	if not _walls_body:
		_walls_body = StaticBody3D.new()
		_walls_body.name = "InvisibleWalls"
		add_child(_walls_body)

	_sea_mesh_inst = get_node_or_null("SeaMesh") as MeshInstance3D
	if not _sea_mesh_inst:
		_sea_mesh_inst = MeshInstance3D.new()
		_sea_mesh_inst.name = "SeaMesh"
		_sea_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_sea_mesh_inst)

	_tufts_mm = get_node_or_null("CliffTufts") as MultiMeshInstance3D
	if not _tufts_mm:
		_tufts_mm = MultiMeshInstance3D.new()
		_tufts_mm.name = "CliffTufts"
		_tufts_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_tufts_mm)


func rebuild_terrain() -> void:
	_ensure_generated_nodes()
	if not _parse_heightmap(heightmap_path):
		return
	_resolve_path_heights()
	_resolve_ramps()
	_build_subgrid_xz()

	var path_tex := _build_path_distance_texture()
	var shore_tex := _build_shore_distance_texture()
	_apply_materials(path_tex, shore_tex)
	_build_geometry_and_collision()
	_build_sea_mesh()

	terrain_rebuilt.emit()


# ------------------------------------------------------------------------------
# 1. ĐỌC & PHÂN TÍCH FILE HEIGHTMAP TEXT
# ------------------------------------------------------------------------------
func _parse_heightmap(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("TerrainBuilder: Không tìm thấy file heightmap: %s" % path)
		return false

	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false

	var rows: PackedStringArray = PackedStringArray()
	var max_w := 0
	while not file.eof_reached():
		var line := file.get_line().strip_edges(false, true).replace("\r", "")
		var trimmed := line.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue
		rows.append(line)
		max_w = maxi(max_w, line.length())

	if rows.is_empty() or max_w == 0:
		push_warning("TerrainBuilder: File heightmap rỗng: %s" % path)
		return false

	grid_w = max_w
	grid_h = rows.size()
	origin_x = -float(grid_w) * 0.5 * cell_size
	origin_z = -float(grid_h) * 0.5 * cell_size

	_cell_type.resize(grid_w * grid_h)
	_cell_height.resize(grid_w * grid_h)
	_ramp_info.clear()

	for r in range(grid_h):
		var line := rows[r]
		for c in range(grid_w):
			var ch := "~" if c >= line.length() else line.substr(c, 1)
			var idx := r * grid_w + c
			match ch:
				"0", "1", "2", "3", "4", "5", "6", "7", "8", "9":
					_cell_type[idx] = CELL_LAND
					_cell_height[idx] = int(ch)
				"P", "p":
					_cell_type[idx] = CELL_PATH
					_cell_height[idx] = -1
				"R", "r":
					_cell_type[idx] = CELL_RAMP
					_cell_height[idx] = -1
				"S", "s":
					_cell_type[idx] = CELL_STAIRS
					_cell_height[idx] = -1
				_:
					_cell_type[idx] = CELL_SEA
					_cell_height[idx] = -1
	return true


func _is_ramp_or_stairs(ct: int) -> bool:
	return ct == CELL_RAMP or ct == CELL_STAIRS


func _idx(c: int, r: int) -> int:
	return r * grid_w + c


func _in_bounds(c: int, r: int) -> bool:
	return c >= 0 and c < grid_w and r >= 0 and r < grid_h


func _resolve_path_heights() -> void:
	# Lan truyền độ cao từ các ô số 0-3 vào các ô đường đất P (ưu tiên độ cao xuất hiện nhiều nhất, hòa chọn thấp hơn)
	var unresolved: Array[Vector2i] = []
	for r in range(grid_h):
		for c in range(grid_w):
			if _cell_type[_idx(c, r)] == CELL_PATH:
				unresolved.append(Vector2i(c, r))

	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var dirs8: Array[Vector2i] = [
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)
	]

	var max_passes := grid_w + grid_h
	for _pass in range(max_passes):
		if unresolved.is_empty():
			break
		var next_unresolved: Array[Vector2i] = []
		var resolved_this_pass: Array[Vector3i] = []

		for cell in unresolved:
			var scores: Array[int] = []
			scores.resize(MAX_TIERS)
			scores.fill(0)
			var found := false
			for d in dirs4:
				var nc := cell.x + d.x
				var nr := cell.y + d.y
				if not _in_bounds(nc, nr):
					continue
				var nh := _cell_height[_idx(nc, nr)]
				if nh >= 0:
					scores[nh] += 2
					found = true
			if not found:
				for d in dirs8:
					var nc := cell.x + d.x
					var nr := cell.y + d.y
					if not _in_bounds(nc, nr):
						continue
					var nh := _cell_height[_idx(nc, nr)]
					if nh >= 0:
						scores[nh] += 1
						found = true
			else:
				for d in dirs8:
					var nc := cell.x + d.x
					var nr := cell.y + d.y
					if not _in_bounds(nc, nr):
						continue
					var nh := _cell_height[_idx(nc, nr)]
					if nh >= 0:
						scores[nh] += 1

			if found:
				var best_h := 0
				var best_score := -1
				for h in range(MAX_TIERS):
					if scores[h] > best_score:
						best_score = scores[h]
						best_h = h
				resolved_this_pass.append(Vector3i(cell.x, cell.y, best_h))
			else:
				next_unresolved.append(cell)

		for res in resolved_this_pass:
			_cell_height[_idx(res.x, res.y)] = res.z

		if resolved_this_pass.is_empty():
			for cell in next_unresolved:
				_cell_height[_idx(cell.x, cell.y)] = 0
			break
		unresolved = next_unresolved


func _resolve_ramps() -> void:
	# Gom các ô R liền kề thành cụm dốc và tự động nhận hướng leo (Bắc/Nam/Đông/Tây)
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(grid_w * grid_h)
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for r in range(grid_h):
		for c in range(grid_w):
			var start_idx := _idx(c, r)
			var start_type := _cell_type[start_idx]
			if not _is_ramp_or_stairs(start_type) or visited[start_idx] != 0:
				continue

			var cluster: Array[Vector2i] = []
			var queue: Array[Vector2i] = [Vector2i(c, r)]
			visited[start_idx] = 1
			var min_c := c
			var max_c := c
			var min_r := r
			var max_r := r

			while not queue.is_empty():
				var cur: Vector2i = queue.pop_front()
				cluster.append(cur)
				min_c = mini(min_c, cur.x)
				max_c = maxi(max_c, cur.x)
				min_r = mini(min_r, cur.y)
				max_r = maxi(max_r, cur.y)
				for d in dirs4:
					var nc := cur.x + d.x
					var nr := cur.y + d.y
					if _in_bounds(nc, nr):
						var nidx := _idx(nc, nr)
						if _cell_type[nidx] == start_type and visited[nidx] == 0:
							visited[nidx] = 1
							queue.append(Vector2i(nc, nr))

			# Kiểm tra độ cao tiếp giáp ở 4 cạnh của cụm dốc
			var north_hs: Array[int] = []
			var south_hs: Array[int] = []
			var west_hs: Array[int] = []
			var east_hs: Array[int] = []
			for cell in cluster:
				_collect_border_height(cell.x, cell.y - 1, north_hs)
				_collect_border_height(cell.x, cell.y + 1, south_hs)
				_collect_border_height(cell.x - 1, cell.y, west_hs)
				_collect_border_height(cell.x + 1, cell.y, east_hs)

			var z_score := _axis_gradient_score(north_hs, south_hs)
			var x_score := _axis_gradient_score(west_hs, east_hs)

			var dir_x := 0
			var dir_z := -1
			var low_h := 0
			var high_h := 1

			if z_score.x >= x_score.x and z_score.x > 0:
				var h_n := z_score.y
				var h_s := z_score.z
				if h_n > h_s:
					dir_x = 0
					dir_z = -1
					low_h = h_s
					high_h = h_n
				else:
					dir_x = 0
					dir_z = 1
					low_h = h_n
					high_h = h_s
			elif x_score.x > 0:
				var h_w := x_score.y
				var h_e := x_score.z
				if h_e > h_w:
					dir_x = 1
					dir_z = 0
					low_h = h_w
					high_h = h_e
				else:
					dir_x = -1
					dir_z = 0
					low_h = h_e
					high_h = h_w
			else:
				var fallback_h := _mode_height(north_hs + south_hs + west_hs + east_hs)
				low_h = fallback_h
				high_h = fallback_h

			var low_y := float(low_h) * tier_height
			var high_y := float(high_h) * tier_height
			var span_c := float(max_c - min_c + 1)
			var span_r := float(max_r - min_r + 1)

			for cell in cluster:
				var t0 := 0.0
				var t1 := 1.0
				var y_nw := low_y
				var y_ne := low_y
				var y_se := low_y
				var y_sw := low_y

				if dir_z == -1:
					# Leo lên hướng Bắc (-Z)
					t0 = float(max_r - cell.y) / span_r
					t1 = float(max_r - cell.y + 1) / span_r
					var ys := lerpf(low_y, high_y, t0)
					var yn := lerpf(low_y, high_y, t1)
					y_sw = ys
					y_se = ys
					y_nw = yn
					y_ne = yn
				elif dir_z == 1:
					# Leo lên hướng Nam (+Z)
					t0 = float(cell.y - min_r) / span_r
					t1 = float(cell.y - min_r + 1) / span_r
					var yn := lerpf(low_y, high_y, t0)
					var ys := lerpf(low_y, high_y, t1)
					y_nw = yn
					y_ne = yn
					y_sw = ys
					y_se = ys
				elif dir_x == 1:
					# Leo lên hướng Đông (+X)
					t0 = float(cell.x - min_c) / span_c
					t1 = float(cell.x - min_c + 1) / span_c
					var yw := lerpf(low_y, high_y, t0)
					var ye := lerpf(low_y, high_y, t1)
					y_nw = yw
					y_sw = yw
					y_ne = ye
					y_se = ye
				else:
					# Leo lên hướng Tây (-X)
					t0 = float(max_c - cell.x) / span_c
					t1 = float(max_c - cell.x + 1) / span_c
					var ye := lerpf(low_y, high_y, t0)
					var yw := lerpf(low_y, high_y, t1)
					y_ne = ye
					y_se = ye
					y_nw = yw
					y_sw = yw

				var cidx := _idx(cell.x, cell.y)
				_cell_height[cidx] = high_h
				_ramp_info[cidx] = {
					"y_nw": y_nw,
					"y_ne": y_ne,
					"y_se": y_se,
					"y_sw": y_sw,
					"dir_x": dir_x,
					"dir_z": dir_z,
					"low_y": low_y,
					"high_y": high_y,
					"t0": t0,
					"t1": t1,
				}


func _collect_border_height(c: int, r: int, out: Array[int]) -> void:
	if not _in_bounds(c, r):
		return
	var idx := _idx(c, r)
	if _cell_type[idx] == CELL_LAND or _cell_type[idx] == CELL_PATH:
		out.append(_cell_height[idx])


func _mode_height(arr: Array[int]) -> int:
	if arr.is_empty():
		return 0
	var counts: Array[int] = []
	counts.resize(MAX_TIERS)
	counts.fill(0)
	for h in arr:
		if h >= 0 and h < MAX_TIERS:
			counts[h] += 1
	var best_h := 0
	var best_c := -1
	for h in range(MAX_TIERS):
		if counts[h] > best_c:
			best_c = counts[h]
			best_h = h
	return best_h


func _axis_gradient_score(side_a: Array[int], side_b: Array[int]) -> Vector3i:
	# Trả về (điểm tin cậy, độ cao phía A, độ cao phía B); điểm > 0 khi 2 đầu chênh nhau rõ ràng
	if side_a.is_empty() or side_b.is_empty():
		return Vector3i(0, 0, 0)
	var ha := _mode_height(side_a)
	var hb := _mode_height(side_b)
	if ha == hb:
		return Vector3i(0, ha, hb)
	var match_a := 0
	for v in side_a:
		if v == ha:
			match_a += 1
	var match_b := 0
	for v in side_b:
		if v == hb:
			match_b += 1
	var purity_a := float(match_a) / float(side_a.size())
	var purity_b := float(match_b) / float(side_b.size())
	var score := int(round((purity_a + purity_b) * 100.0)) + mini(side_a.size(), side_b.size()) * 10
	return Vector3i(score, ha, hb)


# ------------------------------------------------------------------------------
# 2. LƯỚI PHỤ CÓ RUNG ĐỈNH (VERTEX JITTER) TẠO MÉP VÁCH LỞM CHỞM
# ------------------------------------------------------------------------------
func _hash2(ix: int, iz: int, salt: int) -> float:
	var n: int = (ix * 374761393 + iz * 668265263 + salt * 1442695041 + terrain_seed * 91815541) & 0x7fffffff
	n = ((n >> 13) ^ n) & 0x7fffffff
	n = (n * 1274126177) & 0x7fffffff
	return float((n >> 16) ^ (n & 0xffff)) / 65535.0


func _build_subgrid_xz() -> void:
	_sub_w = grid_w * SUB + 1
	_sub_h = grid_h * SUB + 1
	_sub_xz.resize(_sub_w * _sub_h)
	var sub_step := cell_size / float(SUB)
	var is_cliff_smooth := PackedByteArray()
	if organic_cliff_contours:
		is_cliff_smooth.resize(_sub_w * _sub_h)

	for sz in range(_sub_h):
		for sx in range(_sub_w):
			var base_x := origin_x + float(sx) * sub_step
			var base_z := origin_z + float(sz) * sub_step

			# Kiểm tra các ô tiếp giáp đỉnh phụ để chỉ rung đỉnh trên mép vách/bờ biển, giữ bậc dốc thẳng
			var c_min := maxi(0, (sx - 1) / SUB) if sx > 0 else 0
			var c_max := mini(grid_w - 1, sx / SUB)
			var r_min := maxi(0, (sz - 1) / SUB) if sz > 0 else 0
			var r_max := mini(grid_h - 1, sz / SUB)

			var touches_ramp := false
			var touches_sea := false
			var min_land_h := 99
			var max_land_h := -99
			var has_land := false

			for r in range(r_min, r_max + 1):
				for c in range(c_min, c_max + 1):
					var idx := _idx(c, r)
					var ct := _cell_type[idx]
					if _is_ramp_or_stairs(ct):
						touches_ramp = true
					elif ct == CELL_SEA:
						touches_sea = true
					else:
						has_land = true
						var h := _cell_height[idx]
						min_land_h = mini(min_land_h, h)
						max_land_h = maxi(max_land_h, h)

			var is_cliff_edge := has_land and not touches_ramp and (touches_sea or min_land_h != max_land_h)
			var on_border := sx == 0 or sz == 0 or sx == _sub_w - 1 or sz == _sub_h - 1
			var jx := 0.0
			var jz := 0.0
			if is_cliff_edge and not on_border:
				if organic_cliff_contours:
					is_cliff_smooth[sz * _sub_w + sx] = 1
					# Kết hợp uốn lượn đa tần số (macro-scallop ~0.18-0.26 m) và rung chi tiết nhẹ
					var safe_j := minf(cliff_jitter, sub_step * 0.42)
					var scallop_x := (
						sin(base_z * 0.58 + 0.9) * 0.14
						+ cos(base_z * 1.15 - base_x * 0.22 + 2.1) * 0.075
						+ sin(base_x * 0.44 + base_z * 0.31) * 0.045
					)
					var scallop_z := (
						cos(base_x * 0.52 + 0.4) * 0.14
						+ sin(base_x * 1.08 + base_z * 0.25 + 1.4) * 0.075
						+ cos(base_z * 0.42 - base_x * 0.29) * 0.045
					)
					var fine_x := (_hash2(sx, sz, 11) - 0.5) * 2.0
					var fine_z := (_hash2(sx, sz, 29) - 0.5) * 2.0
					jx = scallop_x + fine_x * safe_j * 0.38
					jz = scallop_z + fine_z * safe_j * 0.38
				else:
					# Kết hợp nhiễu thô và nhiễu chi tiết để đường mép vách gãy khúc tự nhiên
					var safe_j := minf(cliff_jitter, sub_step * 0.45)
					var coarse_x := (sin(float(sz) * 0.65 + 1.3) * 0.4 + cos(float(sx) * 0.45) * 0.25)
					var coarse_z := (cos(float(sx) * 0.62 + 0.7) * 0.4 + sin(float(sz) * 0.48) * 0.25)
					var fine_x := (_hash2(sx, sz, 11) - 0.5) * 2.0
					var fine_z := (_hash2(sx, sz, 29) - 0.5) * 2.0
					jx = clampf((fine_x * 0.78 + coarse_x * 0.35) * safe_j, -safe_j, safe_j)
					jz = clampf((fine_z * 0.78 + coarse_z * 0.35) * safe_j, -safe_j, safe_j)

			_sub_xz[sz * _sub_w + sx] = Vector2(base_x + jx, base_z + jz)

	if organic_cliff_contours:
		_smooth_organic_cliff_contours(is_cliff_smooth, sub_step)


func _is_cliff_edge_segment(sx0: int, sz0: int, sx1: int, sz1: int) -> bool:
	# Kiểm tra đoạn nối giữa 2 đỉnh phụ liền kề có thật sự nằm trên biên chênh độ cao/bờ biển không
	if sx0 == sx1:
		var z_mid := mini(sz0, sz1)
		var r := z_mid / SUB
		var c_l := (sx0 - 1) / SUB if sx0 > 0 else -1
		var c_r := sx0 / SUB
		var tl := _cell_type[_idx(c_l, r)] if _in_bounds(c_l, r) else CELL_SEA
		var tr := _cell_type[_idx(c_r, r)] if _in_bounds(c_r, r) else CELL_SEA
		if _is_ramp_or_stairs(tl) or _is_ramp_or_stairs(tr):
			return false
		if tl == CELL_SEA and tr == CELL_SEA:
			return false
		if tl == CELL_SEA or tr == CELL_SEA:
			return true
		return _cell_height[_idx(c_l, r)] != _cell_height[_idx(c_r, r)]
	else:
		var x_mid := mini(sx0, sx1)
		var c := x_mid / SUB
		var r_u := (sz0 - 1) / SUB if sz0 > 0 else -1
		var r_d := sz0 / SUB
		var tu := _cell_type[_idx(c, r_u)] if _in_bounds(c, r_u) else CELL_SEA
		var td := _cell_type[_idx(c, r_d)] if _in_bounds(c, r_d) else CELL_SEA
		if _is_ramp_or_stairs(tu) or _is_ramp_or_stairs(td):
			return false
		if tu == CELL_SEA and td == CELL_SEA:
			return false
		if tu == CELL_SEA or td == CELL_SEA:
			return true
		return _cell_height[_idx(c, r_u)] != _cell_height[_idx(c, r_d)]


func _smooth_organic_cliff_contours(is_cliff_smooth: PackedByteArray, sub_step: float) -> void:
	# 2 lượt làm mượt đường đồng mức: kéo mỗi đỉnh mép vách 35% về trung bình XZ các đỉnh lân cận cùng biên
	var next_xz := PackedVector2Array()
	next_xz.resize(_sub_xz.size())
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var max_shift := sub_step * 0.72

	for _pass in range(2):
		for i in range(_sub_xz.size()):
			next_xz[i] = _sub_xz[i]
		for sz in range(1, _sub_h - 1):
			for sx in range(1, _sub_w - 1):
				var vidx := sz * _sub_w + sx
				if is_cliff_smooth[vidx] == 0:
					continue
				var avg := Vector2.ZERO
				var count := 0
				for d in dirs4:
					var nx := sx + d.x
					var nz := sz + d.y
					var nidx := nz * _sub_w + nx
					if is_cliff_smooth[nidx] != 0 and _is_cliff_edge_segment(sx, sz, nx, nz):
						avg += _sub_xz[nidx]
						count += 1
				if count > 0:
					avg /= float(count)
					var relaxed := _sub_xz[vidx].lerp(avg, 0.35)
					var base := Vector2(origin_x + float(sx) * sub_step, origin_z + float(sz) * sub_step)
					var off := relaxed - base
					if off.length() > max_shift:
						relaxed = base + off.normalized() * max_shift
					next_xz[vidx] = relaxed
		for i in range(_sub_xz.size()):
			_sub_xz[i] = next_xz[i]

	# Kéo nhẹ đỉnh đất liền bên cạnh mép vách để mặt cỏ 2x2 đều đặn, tuyệt đối không gập tam giác
	for i in range(_sub_xz.size()):
		next_xz[i] = _sub_xz[i]
	for sz in range(1, _sub_h - 1):
		for sx in range(1, _sub_w - 1):
			var vidx := sz * _sub_w + sx
			if is_cliff_smooth[vidx] != 0:
				continue
			# Bỏ qua mọi đỉnh chạm vào cầu thang/dốc
			var c_min := maxi(0, (sx - 1) / SUB)
			var c_max := mini(grid_w - 1, sx / SUB)
			var r_min := maxi(0, (sz - 1) / SUB)
			var r_max := mini(grid_h - 1, sz / SUB)
			var touches_ramp := false
			for r in range(r_min, r_max + 1):
				for c in range(c_min, c_max + 1):
					if _is_ramp_or_stairs(_cell_type[_idx(c, r)]):
						touches_ramp = true
						break
				if touches_ramp:
					break
			if touches_ramp:
				continue
			var avg_disp := Vector2.ZERO
			var ncount := 0
			for d in dirs4:
				var nx := sx + d.x
				var nz := sz + d.y
				var nidx := nz * _sub_w + nx
				if is_cliff_smooth[nidx] != 0:
					var nbase := Vector2(origin_x + float(nx) * sub_step, origin_z + float(nz) * sub_step)
					avg_disp += (_sub_xz[nidx] - nbase)
					ncount += 1
			if ncount > 0:
				var base := Vector2(origin_x + float(sx) * sub_step, origin_z + float(sz) * sub_step)
				next_xz[vidx] = base + (avg_disp / float(ncount)) * 0.35
	for i in range(_sub_xz.size()):
		_sub_xz[i] = next_xz[i]

	# Bảo đảm thứ tự đơn điệu trên lưới phụ để 100% không bao giờ lật tam giác
	var min_span := sub_step * 0.25
	for _guard in range(3):
		var adjusted := false
		for sz in range(_sub_h):
			for sx in range(_sub_w - 1):
				var i0 := sz * _sub_w + sx
				var i1 := i0 + 1
				var dx := _sub_xz[i1].x - _sub_xz[i0].x
				if dx < min_span:
					var mid := (_sub_xz[i0].x + _sub_xz[i1].x) * 0.5
					if sx > 0 and is_cliff_smooth[i0] != 0:
						_sub_xz[i0].x = mid - min_span * 0.5
					if sx + 1 < _sub_w - 1 and is_cliff_smooth[i1] != 0:
						_sub_xz[i1].x = mid + min_span * 0.5
					adjusted = true
		for sz in range(_sub_h - 1):
			for sx in range(_sub_w):
				var i0 := sz * _sub_w + sx
				var i1 := i0 + _sub_w
				var dz := _sub_xz[i1].y - _sub_xz[i0].y
				if dz < min_span:
					var mid := (_sub_xz[i0].y + _sub_xz[i1].y) * 0.5
					if sz > 0 and is_cliff_smooth[i0] != 0:
						_sub_xz[i0].y = mid - min_span * 0.5
					if sz + 1 < _sub_h - 1 and is_cliff_smooth[i1] != 0:
						_sub_xz[i1].y = mid + min_span * 0.5
					adjusted = true
		if not adjusted:
			break


func _get_sub_xz(sx: int, sz: int) -> Vector2:
	return _sub_xz[sz * _sub_w + sx]


# ------------------------------------------------------------------------------
# 3. TẠO BẢN ĐỒ KHOẢNG CÁCH ĐƯỜNG ĐẤT & BỜ BIỂN (CHO SHADER + BỌT SÓNG)
# ------------------------------------------------------------------------------
func _compute_distance_field(w: int, h: int, seeds: PackedByteArray, meters_per_texel: float) -> PackedFloat32Array:
	var dist := PackedFloat32Array()
	dist.resize(w * h)
	for i in range(w * h):
		dist[i] = 0.0 if seeds[i] != 0 else 1e6

	const DIAG := 1.41421356
	# Lượt 1: từ trên-trái xuống dưới-phải
	for y in range(h):
		var row_off := y * w
		for x in range(w):
			var idx := row_off + x
			var d := dist[idx]
			if d == 0.0:
				continue
			if x > 0:
				d = minf(d, dist[idx - 1] + 1.0)
			if y > 0:
				var up := idx - w
				d = minf(d, dist[up] + 1.0)
				if x > 0:
					d = minf(d, dist[up - 1] + DIAG)
				if x + 1 < w:
					d = minf(d, dist[up + 1] + DIAG)
			dist[idx] = d

	# Lượt 2: từ dưới-phải lên trên-trái
	for y in range(h - 1, -1, -1):
		var row_off := y * w
		for x in range(w - 1, -1, -1):
			var idx := row_off + x
			var d := dist[idx]
			if d == 0.0:
				continue
			if x + 1 < w:
				d = minf(d, dist[idx + 1] + 1.0)
			if y + 1 < h:
				var dn := idx + w
				d = minf(d, dist[dn] + 1.0)
				if x + 1 < w:
					d = minf(d, dist[dn + 1] + DIAG)
				if x > 0:
					d = minf(d, dist[dn - 1] + DIAG)
			dist[idx] = d

	for i in range(w * h):
		dist[i] *= meters_per_texel
	return dist


func _make_distance_texture(w: int, h: int, dist: PackedFloat32Array, max_dist: float) -> ImageTexture:
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	var inv_max := 1.0 / maxf(max_dist, 0.001)
	for i in range(w * h):
		bytes[i] = clampi(int(round(clampf(dist[i] * inv_max, 0.0, 1.0) * 255.0)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(img)


func _build_path_distance_texture() -> ImageTexture:
	_path_grid_w = grid_w * PATH_TEX_PPM
	_path_grid_h = grid_h * PATH_TEX_PPM
	var seeds := PackedByteArray()
	seeds.resize(_path_grid_w * _path_grid_h)

	# Đánh dấu vùng tâm của các ô P và R để shader tự mở rộng thành đường đất viền lởm chởm
	for r in range(grid_h):
		for c in range(grid_w):
			var ct := _cell_type[_idx(c, r)]
			if ct != CELL_PATH and not _is_ramp_or_stairs(ct):
				continue
			for sy in range(1, PATH_TEX_PPM - 1):
				for sx in range(1, PATH_TEX_PPM - 1):
					var px := c * PATH_TEX_PPM + sx
					var py := r * PATH_TEX_PPM + sy
					seeds[py * _path_grid_w + px] = 1
			# Nối liền hai ô đường/dốc liền kề (cả ngang, dọc và chéo)
			for dr in range(-1, 2):
				for dc in range(-1, 2):
					if dc == 0 and dr == 0:
						continue
					var nc := c + dc
					var nr := r + dr
					if _in_bounds(nc, nr):
						var nct := _cell_type[_idx(nc, nr)]
						if nct == CELL_PATH or _is_ramp_or_stairs(nct):
							var bx := clampi(c * PATH_TEX_PPM + (PATH_TEX_PPM / 2) + dc, 0, _path_grid_w - 1)
							var by := clampi(r * PATH_TEX_PPM + (PATH_TEX_PPM / 2) + dr, 0, _path_grid_h - 1)
							seeds[by * _path_grid_w + bx] = 1

	var m_per_px := cell_size / float(PATH_TEX_PPM)
	_path_dist_grid = _compute_distance_field(_path_grid_w, _path_grid_h, seeds, m_per_px)
	return _make_distance_texture(_path_grid_w, _path_grid_h, _path_dist_grid, PATH_DIST_MAX)


func _build_shore_distance_texture() -> ImageTexture:
	var pad_px := int(round(SHORE_PAD_M * float(SHORE_TEX_PPM)))
	var w := grid_w * SHORE_TEX_PPM + pad_px * 2
	var h := grid_h * SHORE_TEX_PPM + pad_px * 2
	var seeds := PackedByteArray()
	seeds.resize(w * h)

	var m_per_px := cell_size / float(SHORE_TEX_PPM)
	var min_x := origin_x - SHORE_PAD_M
	var min_z := origin_z - SHORE_PAD_M

	# Đánh dấu các điểm thuộc đất liền (bao gồm cả biên lởm chởm) để bọt sóng ôm sát chân vách đá
	for r in range(grid_h):
		for c in range(grid_w):
			if _cell_type[_idx(c, r)] == CELL_SEA:
				continue
			# Lấy khung bao thực tế sau khi rung đỉnh của ô đất
			var sx0 := c * SUB
			var sz0 := r * SUB
			var x_min := 1e9
			var x_max := -1e9
			var z_min := 1e9
			var z_max := -1e9
			for dz in range(SUB + 1):
				for dx in range(SUB + 1):
					var p := _get_sub_xz(sx0 + dx, sz0 + dz)
					x_min = minf(x_min, p.x)
					x_max = maxf(x_max, p.x)
					z_min = minf(z_min, p.y)
					z_max = maxf(z_max, p.y)

			var px0 := clampi(int(floor((x_min - min_x) / m_per_px)), 0, w - 1)
			var px1 := clampi(int(ceil((x_max - min_x) / m_per_px)), 0, w - 1)
			var py0 := clampi(int(floor((z_min - min_z) / m_per_px)), 0, h - 1)
			var py1 := clampi(int(ceil((z_max - min_z) / m_per_px)), 0, h - 1)
			for py in range(py0, py1 + 1):
				for px in range(px0, px1 + 1):
					seeds[py * w + px] = 1

	var dist := _compute_distance_field(w, h, seeds, m_per_px)
	return _make_distance_texture(w, h, dist, SHORE_DIST_MAX)


func _apply_materials(path_tex: ImageTexture, shore_tex: ImageTexture) -> void:
	if terrain_material:
		_runtime_terrain_mat = terrain_material.duplicate() as ShaderMaterial
		_runtime_terrain_mat.set_shader_parameter("use_path_map", true)
		_runtime_terrain_mat.set_shader_parameter("path_dist_tex", path_tex)
		_runtime_terrain_mat.set_shader_parameter(
			"terrain_bounds",
			Vector4(origin_x, origin_z, float(grid_w) * cell_size, float(grid_h) * cell_size)
		)
		_runtime_terrain_mat.set_shader_parameter("path_dist_max", PATH_DIST_MAX)
	else:
		_runtime_terrain_mat = null

	if sea_material:
		_runtime_sea_mat = sea_material.duplicate() as ShaderMaterial
		_runtime_sea_mat.set_shader_parameter("shore_dist_tex", shore_tex)
		_runtime_sea_mat.set_shader_parameter(
			"shore_bounds",
			Vector4(
				origin_x - SHORE_PAD_M,
				origin_z - SHORE_PAD_M,
				float(grid_w) * cell_size + SHORE_PAD_M * 2.0,
				float(grid_h) * cell_size + SHORE_PAD_M * 2.0
			)
		)
		_runtime_sea_mat.set_shader_parameter("shore_dist_max", SHORE_DIST_MAX)
	else:
		_runtime_sea_mat = null


# ------------------------------------------------------------------------------
# 4. DỰNG MESH ĐỊA HÌNH, VÁCH ĐÁ, MÉP CỎ NHÔ, CỎ RỦ & VA CHẠM + TƯỜNG VÔ HÌNH
# ------------------------------------------------------------------------------
func _build_geometry_and_collision() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_stairs := SurfaceTool.new()
	st_stairs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_stairs := false

	var col_faces := PackedVector3Array()
	var tuft_xforms: Array[Transform3D] = []

	# Danh sách các đoạn vách đá & mép cỏ để tính pháp tuyến đỉnh chung, khép kín tuyệt đối các góc
	var cliff_segments: Array[Dictionary] = []
	var lip_segments: Array[Dictionary] = []
	var wall_normals: Dictionary = {}
	var lip_normals: Dictionary = {}
	var anchored_levels: Dictionary = {}
	var ramp_verts: Dictionary = {}

	# 4 hướng cạnh của 1 ô (khi nhìn từ trên xuống, p0 -> p1 đặt đất bên trái và vực bên phải)
	# S (+Z): sw -> se | N (-Z): ne -> nw | E (+X): se -> ne | W (-X): nw -> sw
	var cliff_bottom_sea := sea_level - 1.65

	for r in range(grid_h):
		for c in range(grid_w):
			var idx := _idx(c, r)
			var ct := _cell_type[idx]
			if ct == CELL_SEA:
				continue

			var sx0 := c * SUB
			var sz0 := r * SUB

			if _is_ramp_or_stairs(ct):
				for dz in range(SUB + 1):
					for dx in range(SUB + 1):
						ramp_verts[Vector2i(sx0 + dx, sz0 + dz)] = true
				var is_stone := (ct == CELL_STAIRS)
				if is_stone:
					has_stairs = true
				_emit_ramp_cell(st_stairs if is_stone else st, col_faces, c, r, cliff_bottom_sea, is_stone)
				continue

			var h := _cell_height[idx]
			var y_top := float(h) * tier_height
			var y_key := int(round(y_top * 2.0))
			for dz in range(SUB + 1):
				for dx in range(SUB + 1):
					anchored_levels[Vector3i(sx0 + dx, sz0 + dz, y_key)] = true

			# Va chạm mặt đất dùng tọa độ lưới chuẩn (không rung đỉnh để tuyệt đối không hở khe)
			var gx0 := origin_x + float(c) * cell_size
			var gx1 := gx0 + cell_size
			var gz0 := origin_z + float(r) * cell_size
			var gz1 := gz0 + cell_size
			_add_quad_col(
				col_faces,
				Vector3(gx0, y_top, gz0),
				Vector3(gx1, y_top, gz0),
				Vector3(gx1, y_top, gz1),
				Vector3(gx0, y_top, gz1)
			)

			# Mặt trên hiển thị chia 2x2 ô phụ dùng tọa độ đã rung đỉnh
			for dz in range(SUB):
				for dx in range(SUB):
					var p00 := _get_sub_xz(sx0 + dx, sz0 + dz)
					var p10 := _get_sub_xz(sx0 + dx + 1, sz0 + dz)
					var p11 := _get_sub_xz(sx0 + dx + 1, sz0 + dz + 1)
					var p01 := _get_sub_xz(sx0 + dx, sz0 + dz + 1)
					var v0 := Vector3(p00.x, y_top, p00.y)
					var v1 := Vector3(p10.x, y_top, p10.y)
					var v2 := Vector3(p11.x, y_top, p11.y)
					var v3 := Vector3(p01.x, y_top, p01.y)
					_add_quad_visual(st, v0, v1, v2, v3, Vector3.UP, Color(1.0, 0.0, 0.0, 1.0))

			# Kiểm tra 4 cạnh của ô để dựng vách đá, mép cỏ nhô, cỏ rủ và tường vô hình
			var sides := [
				{"dc": 0, "dr": 1, "s0": Vector2i(sx0, sz0 + SUB), "step": Vector2i(1, 0)},
				{"dc": 0, "dr": -1, "s0": Vector2i(sx0 + SUB, sz0), "step": Vector2i(-1, 0)},
				{"dc": 1, "dr": 0, "s0": Vector2i(sx0 + SUB, sz0 + SUB), "step": Vector2i(0, -1)},
				{"dc": -1, "dr": 0, "s0": Vector2i(sx0, sz0), "step": Vector2i(0, 1)},
			]

			for side in sides:
				var nc: int = c + side.dc
				var nr: int = r + side.dr
				var out_of_map := not _in_bounds(nc, nr)
				var ntype := CELL_SEA if out_of_map else _cell_type[_idx(nc, nr)]

				# Xác định xem cạnh này có phải vách rơi xuống hay không
				var needs_cliff := false
				var is_sea_drop := false

				if out_of_map or ntype == CELL_SEA:
					needs_cliff = true
					is_sea_drop = true
				elif ntype == CELL_LAND or ntype == CELL_PATH:
					var ny := float(_cell_height[_idx(nc, nr)]) * tier_height
					if ny < y_top - 0.05:
						needs_cliff = true
				elif _is_ramp_or_stairs(ntype):
					# Kiểm tra mép dốc ở cạnh tiếp giáp xem có thấp hơn ô hiện tại không
					var rinfo: Dictionary = _ramp_info[_idx(nc, nr)]
					var edge_pair := _ramp_shared_edge_heights(rinfo, side.dc, side.dr)
					var min_ry := minf(edge_pair.x, edge_pair.y)
					if min_ry < y_top - 0.05:
						needs_cliff = true

				if not needs_cliff:
					continue

				# Va chạm vách đá phẳng theo tọa độ lưới chuẩn (không rung đỉnh)
				var g_col_bot := cliff_bottom_sea
				if not is_sea_drop and (ntype == CELL_LAND or ntype == CELL_PATH):
					g_col_bot = float(_cell_height[_idx(nc, nr)]) * tier_height
				var gp0 := Vector2(origin_x + float(side.s0.x) * (cell_size / float(SUB)), origin_z + float(side.s0.y) * (cell_size / float(SUB)))
				var gp1 := Vector2(
					origin_x + float(side.s0.x + side.step.x * SUB) * (cell_size / float(SUB)),
					origin_z + float(side.s0.y + side.step.y * SUB) * (cell_size / float(SUB))
				)
				if _is_ramp_or_stairs(ntype):
					var rinfo_c: Dictionary = _ramp_info[_idx(nc, nr)]
					var ep_c := _ramp_shared_edge_heights(rinfo_c, side.dc, side.dr)
					_add_quad_col(
						col_faces,
						Vector3(gp0.x, y_top, gp0.y),
						Vector3(gp1.x, y_top, gp1.y),
						Vector3(gp1.x, ep_c.y, gp1.y),
						Vector3(gp0.x, ep_c.x, gp0.y)
					)
				else:
					_add_quad_col(
						col_faces,
						Vector3(gp0.x, y_top, gp0.y),
						Vector3(gp1.x, y_top, gp1.y),
						Vector3(gp1.x, g_col_bot, gp1.y),
						Vector3(gp0.x, g_col_bot, gp0.y)
					)

				for k in range(SUB):
					var sv0: Vector2i = side.s0 + side.step * k
					var sv1: Vector2i = side.s0 + side.step * (k + 1)
					var p0 := _get_sub_xz(sv0.x, sv0.y)
					var p1 := _get_sub_xz(sv1.x, sv1.y)
					var edge_vec := p1 - p0
					var out_n := Vector3(-edge_vec.y, 0.0, edge_vec.x).normalized()

					var y_bot0 := cliff_bottom_sea
					var y_bot1 := cliff_bottom_sea
					if not is_sea_drop:
						if ntype == CELL_LAND or ntype == CELL_PATH:
							var ny := float(_cell_height[_idx(nc, nr)]) * tier_height
							y_bot0 = ny
							y_bot1 = ny
						elif _is_ramp_or_stairs(ntype):
							var rinfo: Dictionary = _ramp_info[_idx(nc, nr)]
							var ep := _ramp_shared_edge_heights(rinfo, side.dc, side.dr)
							var f0 := float(k) / float(SUB)
							var f1 := float(k + 1) / float(SUB)
							y_bot0 = lerpf(ep.x, ep.y, f0)
							y_bot1 = lerpf(ep.x, ep.y, f1)

					if y_top - minf(y_bot0, y_bot1) > 0.04:
						wall_normals[sv0] = wall_normals.get(sv0, Vector3.ZERO) + out_n
						wall_normals[sv1] = wall_normals.get(sv1, Vector3.ZERO) + out_n
						cliff_segments.append({
							"sv0": sv0,
							"sv1": sv1,
							"p0": p0,
							"p1": p1,
							"out_n": out_n,
							"y_top": y_top,
							"y_bot0": y_bot0,
							"y_bot1": y_bot1,
							"is_sea_drop": is_sea_drop,
						})

						# Ghi nhận đoạn mép cỏ nhô (đầy đủ trên ô cỏ, gọn nhẹ trên ô đường sát vực)
						var is_grass_cell := (ct == CELL_LAND)
						var key0 := Vector3i(sv0.x, sv0.y, h)
						var key1 := Vector3i(sv1.x, sv1.y, h)
						lip_normals[key0] = lip_normals.get(key0, Vector3.ZERO) + out_n
						lip_normals[key1] = lip_normals.get(key1, Vector3.ZERO) + out_n
						lip_segments.append({
							"sv0": sv0,
							"sv1": sv1,
							"p0": p0,
							"p1": p1,
							"out_n": out_n,
							"h": h,
							"y_top": y_top,
							"is_grass": is_grass_cell,
							"drop": y_top - minf(y_bot0, y_bot1),
						})

	# Dựng toàn bộ vách đá dùng pháp tuyến đỉnh chung để không bao giờ hở khe góc
	for seg in cliff_segments:
		_emit_craggy_cliff_seg(
			st,
			seg.sv0, seg.sv1, seg.p0, seg.p1, seg.out_n,
			seg.y_top, seg.y_bot0, seg.y_bot1, seg.is_sea_drop,
			wall_normals, anchored_levels, ramp_verts
		)

	# Dựng toàn bộ mép cỏ nhô và cỏ rủ qua mép vách đá
	_emit_grass_lips_and_tufts(st, tuft_xforms, lip_segments, lip_normals)

	# Xuất mesh địa hình
	var mesh := st.commit()
	if _runtime_terrain_mat:
		mesh.surface_set_material(0, _runtime_terrain_mat)
	_terrain_mesh_inst.mesh = mesh

	# Xuất mesh bậc thang đá chạm khắc (fallback về terrain material nếu chưa gán)
	if has_stairs:
		var stairs_mesh := st_stairs.commit()
		var smat: Material = stone_stairs_material if stone_stairs_material else _runtime_terrain_mat
		if smat:
			stairs_mesh.surface_set_material(0, smat)
		_stone_stairs_mesh_inst.mesh = stairs_mesh
	else:
		_stone_stairs_mesh_inst.mesh = null

	# Xuất va chạm địa hình chuẩn lưới (không bị hở do rung đỉnh)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	_terrain_col.shape = shape

	# Xuất tường vô hình dạng khối hộp đặc (BoxShape3D) chặn kín mọi mép chênh độ cao trừ lối cầu thang
	_build_invisible_wall_boxes()

	# Xuất MultiMesh cỏ rủ & cỏ viền mép vách
	_populate_cliff_tufts(tuft_xforms)


func _ramp_shared_edge_heights(rinfo: Dictionary, dc: int, dr: int) -> Vector2:
	# Trả về độ cao (đầu p0, đầu p1) của ô ramp trên cạnh tiếp giáp theo hướng (dc, dr) của ô hiện tại
	# S (dr=+1): ô hiện tại đi sw->se, ứng với cạnh N của ô ramp đi nw->ne
	if dr == 1:
		return Vector2(rinfo.y_nw, rinfo.y_ne)
	# N (dr=-1): ô hiện tại đi ne->nw, ứng với cạnh S của ô ramp đi se->sw
	if dr == -1:
		return Vector2(rinfo.y_se, rinfo.y_sw)
	# E (dc=+1): ô hiện tại đi se->ne, ứng với cạnh W của ô ramp đi sw->nw
	if dc == 1:
		return Vector2(rinfo.y_sw, rinfo.y_nw)
	# W (dc=-1): ô hiện tại đi nw->sw, ứng với cạnh E của ô ramp đi ne->se
	return Vector2(rinfo.y_ne, rinfo.y_se)


func _emit_ramp_cell(
	st: SurfaceTool,
	col_faces: PackedVector3Array,
	c: int,
	r: int,
	cliff_bottom_sea: float,
	is_stone_stairs: bool = false
) -> void:
	var info: Dictionary = _ramp_info[_idx(c, r)]
	var sx0 := c * SUB
	var sz0 := r * SUB
	var p_nw := _get_sub_xz(sx0, sz0)
	var p_ne := _get_sub_xz(sx0 + SUB, sz0)
	var p_se := _get_sub_xz(sx0 + SUB, sz0 + SUB)
	var p_sw := _get_sub_xz(sx0, sz0 + SUB)

	var v_nw := Vector3(p_nw.x, info.y_nw, p_nw.y)
	var v_ne := Vector3(p_ne.x, info.y_ne, p_ne.y)
	var v_se := Vector3(p_se.x, info.y_se, p_se.y)
	var v_sw := Vector3(p_sw.x, info.y_sw, p_sw.y)

	# Va chạm dốc phẳng mượt theo tọa độ lưới chuẩn (không rung đỉnh)
	var gx0 := origin_x + float(c) * cell_size
	var gx1 := gx0 + cell_size
	var gz0 := origin_z + float(r) * cell_size
	var gz1 := gz0 + cell_size
	_add_quad_col(
		col_faces,
		Vector3(gx0, info.y_nw, gz0),
		Vector3(gx1, info.y_ne, gz0),
		Vector3(gx1, info.y_se, gz1),
		Vector3(gx0, info.y_sw, gz1)
	)

	# Hình khối hiển thị: bậc thang đá/đất hoặc mặt dốc trơn
	var dir_x: int = info.dir_x
	var dir_z: int = info.dir_z
	var y_start := 0.0
	var y_end := 0.0
	var start_l := Vector2.ZERO
	var start_r := Vector2.ZERO
	var end_l := Vector2.ZERO
	var end_r := Vector2.ZERO

	if dir_z == -1:
		y_start = info.y_sw
		y_end = info.y_nw
		start_l = p_sw
		start_r = p_se
		end_l = p_nw
		end_r = p_ne
	elif dir_z == 1:
		y_start = info.y_nw
		y_end = info.y_sw
		start_l = p_ne
		start_r = p_nw
		end_l = p_se
		end_r = p_sw
	elif dir_x == 1:
		y_start = info.y_nw
		y_end = info.y_ne
		start_l = p_nw
		start_r = p_sw
		end_l = p_ne
		end_r = p_se
	else:
		y_start = info.y_ne
		y_end = info.y_nw
		start_l = p_se
		start_r = p_ne
		end_l = p_sw
		end_r = p_nw

	var rise := absf(y_end - y_start)
	var steps := 0
	if is_stone_stairs:
		steps = 0 if stair_steps_per_tier <= 0 or rise < 0.05 else maxi(1, int(round(rise * float(stair_steps_per_tier) / tier_height)))
	elif not smooth_dirt_ramps:
		steps = 0 if ramp_steps_per_tier <= 0 or rise < 0.05 else maxi(1, int(round(rise * float(ramp_steps_per_tier) / tier_height)))

	if steps == 0:
		var n := (v_se - v_nw).cross(v_ne - v_nw).normalized()
		if n.y < 0.0:
			n = -n
		_add_quad_visual(st, v_nw, v_ne, v_se, v_sw, n, Color(1.0, 0.0, 0.0, 1.0))
	else:
		var riser_n := Vector3(-float(dir_x), 0.0, -float(dir_z)).normalized()
		# Pháp tuyến hai bên trái/phải của bậc thang để bịt kín má bậc (không hở khe tam giác)
		var left_dc := dir_z
		var left_dr := -dir_x
		var right_dc := -dir_z
		var right_dr := dir_x
		var my_type := _cell_type[_idx(c, r)]
		var left_is_ramp := _in_bounds(c + left_dc, r + left_dr) and _cell_type[_idx(c + left_dc, r + left_dr)] == my_type
		var right_is_ramp := _in_bounds(c + right_dc, r + right_dr) and _cell_type[_idx(c + right_dc, r + right_dr)] == my_type
		var left_n := Vector3(float(left_dc), 0.0, float(left_dr)).normalized()
		var right_n := Vector3(float(right_dc), 0.0, float(right_dr)).normalized()
		var cheek_y_bot := minf(y_start, cliff_bottom_sea if (not _in_bounds(c + left_dc, r + left_dr) or _cell_type[_idx(c + left_dc, r + left_dr)] == CELL_SEA) else float(_cell_height[_idx(c + left_dc, r + left_dr)]) * tier_height)
		var cheek_y_bot_r := minf(y_start, cliff_bottom_sea if (not _in_bounds(c + right_dc, r + right_dr) or _cell_type[_idx(c + right_dc, r + right_dr)] == CELL_SEA) else float(_cell_height[_idx(c + right_dc, r + right_dr)]) * tier_height)

		for i in range(steps):
			var fa := float(i) / float(steps)
			var fb := float(i + 1) / float(steps)
			var y_bot := lerpf(y_start, y_end, fa)
			var y_top := lerpf(y_start, y_end, fb)

			var a_l := start_l.lerp(end_l, fa)
			var a_r := start_r.lerp(end_r, fa)
			var b_l := start_l.lerp(end_l, fb)
			var b_r := start_r.lerp(end_r, fb)

			# Mặt đứng bậc thang (shader tự phủ texture vách đá)
			var rl_top := Vector3(a_l.x, y_top, a_l.y)
			var rr_top := Vector3(a_r.x, y_top, a_r.y)
			var rr_bot := Vector3(a_r.x, y_bot, a_r.y)
			var rl_bot := Vector3(a_l.x, y_bot, a_l.y)
			_add_quad_visual(st, rl_top, rr_top, rr_bot, rl_bot, riser_n, Color(0.86, 0.0, 0.0, 1.0))

			# Mặt bậc bước chân (shader tự phủ texture đường đất)
			var tl_back := Vector3(b_l.x, y_top, b_l.y)
			var tr_back := Vector3(b_r.x, y_top, b_r.y)
			_add_quad_visual(st, tl_back, tr_back, rr_top, rl_top, Vector3.UP, Color(1.0, 0.0, 0.0, 1.0))

			# Bịt kín hai má bên của mỗi bậc thang
			if not left_is_ramp:
				var cl0 := Vector3(b_l.x, y_top, b_l.y)
				var cl1 := Vector3(a_l.x, y_top, a_l.y)
				var cl2 := Vector3(a_l.x, cheek_y_bot, a_l.y)
				var cl3 := Vector3(b_l.x, cheek_y_bot, b_l.y)
				_add_quad_visual(st, cl0, cl1, cl2, cl3, left_n, Color(0.86, 0.0, 0.0, 1.0))
			if not right_is_ramp:
				var cr0 := Vector3(a_r.x, y_top, a_r.y)
				var cr1 := Vector3(b_r.x, y_top, b_r.y)
				var cr2 := Vector3(b_r.x, cheek_y_bot_r, b_r.y)
				var cr3 := Vector3(a_r.x, cheek_y_bot_r, a_r.y)
				_add_quad_visual(st, cr0, cr1, cr2, cr3, right_n, Color(0.86, 0.0, 0.0, 1.0))

	# Vách bên hông dốc & tường vô hình nếu hai bên hông là vực hoặc biển
	var sides := [
		{"dc": 0, "dr": 1, "p0": p_sw, "p1": p_se, "y0": info.y_sw, "y1": info.y_se},
		{"dc": 0, "dr": -1, "p0": p_ne, "p1": p_nw, "y0": info.y_ne, "y1": info.y_nw},
		{"dc": 1, "dr": 0, "p0": p_se, "p1": p_ne, "y0": info.y_se, "y1": info.y_ne},
		{"dc": -1, "dr": 0, "p0": p_nw, "p1": p_sw, "y0": info.y_nw, "y1": info.y_sw},
	]
	for s in sides:
		var nc: int = c + s.dc
		var nr: int = r + s.dr
		var out_of_map := not _in_bounds(nc, nr)
		var ntype := CELL_SEA if out_of_map else _cell_type[_idx(nc, nr)]
		if _is_ramp_or_stairs(ntype):
			continue

		var ny0 := cliff_bottom_sea
		var ny1 := cliff_bottom_sea
		var is_sea := out_of_map or ntype == CELL_SEA
		if not is_sea:
			var nh := float(_cell_height[_idx(nc, nr)]) * tier_height
			ny0 = nh
			ny1 = nh

		if maxf(s.y0, s.y1) > maxf(ny0, ny1) + 0.05:
			var edge_vec: Vector2 = s.p1 - s.p0
			var out_n := Vector3(-edge_vec.y, 0.0, edge_vec.x).normalized()
			var vt0 := Vector3(s.p0.x, s.y0, s.p0.y)
			var vt1 := Vector3(s.p1.x, s.y1, s.p1.y)
			var vb1 := Vector3(s.p1.x, minf(s.y1, ny1), s.p1.y)
			var vb0 := Vector3(s.p0.x, minf(s.y0, ny0), s.p0.y)
			_add_quad_visual(st, vt0, vt1, vb1, vb0, out_n, Color(0.88, 0.0, 0.0, 1.0))
			_add_quad_col(col_faces, vt0, vt1, vb1, vb0)


func _emit_craggy_cliff_seg(
	st: SurfaceTool,
	sv0: Vector2i,
	sv1: Vector2i,
	p0: Vector2,
	p1: Vector2,
	out_n: Vector3,
	y_top: float,
	y_bot0: float,
	y_bot1: float,
	is_sea_drop: bool,
	wall_normals: Dictionary,
	anchored_levels: Dictionary,
	ramp_verts: Dictionary
) -> void:
	var max_drop := y_top - minf(y_bot0, y_bot1)
	var v_steps := maxi(2, int(round(max_drop * 2.0)))

	var ct0 := Vector3(p0.x, y_top, p0.y)
	var ct1 := Vector3(p1.x, y_top, p1.y)

	# Dùng pháp tuyến đỉnh chung để mọi góc vách tiếp giáp khép kín hoàn toàn, không hở khe
	var wn0: Vector3 = wall_normals.get(sv0, out_n)
	var wn1: Vector3 = wall_normals.get(sv1, out_n)
	wn0 = wn0.normalized() if wn0.length_squared() > 0.001 else out_n
	wn1 = wn1.normalized() if wn1.length_squared() > 0.001 else out_n
	var lock0 := ramp_verts.has(sv0)
	var lock1 := ramp_verts.has(sv1)

	# Dựng các tầng vách đá lồi lõm tạo khối đá gồ ghề tự nhiên
	var prev0 := ct0
	var prev1 := ct1
	var prev_ao := 0.56
	var prev_wet := _water_wetness(y_top, is_sea_drop)
	var prev_d := 0.0

	for step in range(1, v_steps + 1):
		var frac := float(step) / float(v_steps)
		var cur_y0 := lerpf(y_top, y_bot0, frac)
		var cur_y1 := lerpf(y_top, y_bot1, frac)
		var yk0 := int(round(cur_y0 * 2.0))
		var yk1 := int(round(cur_y1 * 2.0))

		var disp0 := 0.0
		var disp1 := 0.0
		if organic_cliff_contours:
			# Độ thoải chân vách tự nhiên (talus batter) để mặt đá hứng ánh nắng ấm thay vì tối phẳng
			var batter := frac * 0.28
			if not lock0:
				var crag0 := (_hash2(sv0.x, sv0.y, 100 + yk0 * 13) - 0.5) * 2.0 * wall_crag
				disp0 = crag0 + batter
			if not lock1:
				var crag1 := (_hash2(sv1.x, sv1.y, 100 + yk1 * 13) - 0.5) * 2.0 * wall_crag
				disp1 = crag1 + batter
			if not is_sea_drop and step == v_steps:
				cur_y0 -= 0.02
				cur_y1 -= 0.02
		else:
			if not lock0 and not anchored_levels.has(Vector3i(sv0.x, sv0.y, yk0)):
				var batter0 := 0.09 if cur_y0 <= sea_level + 0.2 else 0.03
				disp0 = ((_hash2(sv0.x, sv0.y, 100 + yk0 * 13) - 0.5) * 2.0 * wall_crag) + batter0
			if not lock1 and not anchored_levels.has(Vector3i(sv1.x, sv1.y, yk1)):
				var batter1 := 0.09 if cur_y1 <= sea_level + 0.2 else 0.03
				disp1 = ((_hash2(sv1.x, sv1.y, 100 + yk1 * 13) - 0.5) * 2.0 * wall_crag) + batter1

		var cur0 := Vector3(p0.x + wn0.x * disp0, cur_y0, p0.y + wn0.z * disp0)
		var cur1 := Vector3(p1.x + wn1.x * disp1, cur_y1, p1.y + wn1.z * disp1)

		var cur_ao := clampf(lerpf(0.56, 0.98, clampf(frac * 2.2, 0.0, 1.0)), 0.56, 1.0)
		var cur_wet := _water_wetness(minf(cur_y0, cur_y1), is_sea_drop)
		var cur_d0 := clampf((y_top - cur_y0) / 4.0, 0.0, 1.0)
		var cur_d1 := clampf((y_top - cur_y1) / 4.0, 0.0, 1.0)

		var c_top := Color(prev_ao, 0.0, prev_wet, prev_d)
		var c_bot0 := Color(cur_ao, 0.0, cur_wet, cur_d0)
		var c_bot1 := Color(cur_ao, 0.0, cur_wet, cur_d1)

		_add_tri_flat(st, prev0, prev1, cur1, c_top, c_top, c_bot1)
		_add_tri_flat(st, prev0, cur1, cur0, c_top, c_bot1, c_bot0)

		prev0 = cur0
		prev1 = cur1
		prev_ao = cur_ao
		prev_wet = cur_wet
		prev_d = maxf(cur_d0, cur_d1)


func _water_wetness(y: float, is_sea_drop: bool) -> float:
	if not is_sea_drop:
		return 0.0
	return clampf((sea_level + 0.65 - y) / 0.65, 0.0, 1.0)


func _emit_grass_lips_and_tufts(
	st: SurfaceTool,
	tuft_xforms: Array[Transform3D],
	segments: Array[Dictionary],
	lip_normals: Dictionary
) -> void:
	for seg in segments:
		var sv0: Vector2i = seg.sv0
		var sv1: Vector2i = seg.sv1
		var p0: Vector2 = seg.p0
		var p1: Vector2 = seg.p1
		var out_n: Vector3 = seg.out_n
		var h: int = seg.h
		var y_top: float = seg.y_top
		var is_grass: bool = seg.is_grass

		var n0: Vector3 = lip_normals.get(Vector3i(sv0.x, sv0.y, h), out_n)
		var n1: Vector3 = lip_normals.get(Vector3i(sv1.x, sv1.y, h), out_n)
		if n0.length_squared() > 0.001:
			n0 = n0.normalized()
		if n1.length_squared() > 0.001:
			n1 = n1.normalized()
		# Bù góc vát nhẹ ở góc lồi 90 độ để mép cỏ khép kín
		var miter0 := clampf(1.0 / maxf(n0.dot(out_n), 0.68), 1.0, 1.38)
		var miter1 := clampf(1.0 / maxf(n1.dot(out_n), 0.68), 1.0, 1.38)

		var scale_lip := 1.0 if is_grass else 0.35
		var ov0 := lip_overhang * scale_lip * (0.72 + _hash2(sv0.x, sv0.y, 41) * 0.62) * miter0
		var ov1 := lip_overhang * scale_lip * (0.72 + _hash2(sv1.x, sv1.y, 41) * 0.62) * miter1
		var thick0 := (0.14 + _hash2(sv0.x, sv0.y, 53) * 0.12) * (1.0 if is_grass else 0.65)
		var thick1 := (0.14 + _hash2(sv1.x, sv1.y, 53) * 0.12) * (1.0 if is_grass else 0.65)
		var droop0 := 0.02 + _hash2(sv0.x, sv0.y, 67) * 0.045
		var droop1 := 0.02 + _hash2(sv1.x, sv1.y, 67) * 0.045

		# A: mép trong nối mặt cỏ | B: đỉnh mép cỏ nhô | C: đáy mép cỏ rủ | D: gập vào thân đá
		var a0 := Vector3(p0.x - n0.x * 0.06, y_top + 0.008, p0.y - n0.z * 0.06)
		var a1 := Vector3(p1.x - n1.x * 0.06, y_top + 0.008, p1.y - n1.z * 0.06)
		var b0 := Vector3(p0.x + n0.x * ov0, y_top + 0.014 - droop0, p0.y + n0.z * ov0)
		var b1 := Vector3(p1.x + n1.x * ov1, y_top + 0.014 - droop1, p1.y + n1.z * ov1)
		var c0 := Vector3(p0.x + n0.x * (ov0 * 0.86), y_top - thick0, p0.y + n0.z * (ov0 * 0.86))
		var c1 := Vector3(p1.x + n1.x * (ov1 * 0.86), y_top - thick1, p1.y + n1.z * (ov1 * 0.86))
		var d0 := Vector3(p0.x - n0.x * 0.02, y_top - thick0 - 0.05, p0.y - n0.z * 0.02)
		var d1 := Vector3(p1.x - n1.x * 0.02, y_top - thick1 - 0.05, p1.y - n1.z * 0.02)

		var col_top := Color(1.0, 1.0, 0.0, 1.0)
		var col_rim := Color(0.76, 1.0, 0.0, 1.0)
		var col_under := Color(0.42, 1.0, 0.0, 1.0)
		var rim_n := (out_n * 0.42 + Vector3.UP * 0.91).normalized()

		_add_quad_visual(st, a0, a1, b1, b0, Vector3.UP, col_top)
		_add_quad_visual(st, b0, b1, c1, c0, rim_n, col_rim)
		_add_quad_visual(st, c0, c1, d1, d0, Vector3.DOWN, col_under)

		# Rải bụi cỏ rủ xuống qua mép vách và bụi cỏ viền trên mép cỏ
		if not is_grass:
			continue

		var mid_p := (p0 + p1) * 0.5
		var seg_hash := _hash2(sv0.x + sv1.x, sv0.y + sv1.y, 79)
		var seg_hash2 := _hash2(sv0.x * 3 + sv1.x, sv0.y * 5 + sv1.y, 97)
		var ov_mid := (ov0 + ov1) * 0.5

		# Hướng mặt quad hơi xoay về camera (+Z) để vách trái/phải vẫn nhìn thấy đầy đặn
		var view_bias := (out_n + Vector3(0.0, 0.0, 0.55)).normalized()
		var base_yaw := atan2(view_bias.x, view_bias.z)

		# 1. Cỏ rủ ngược xuống thân vách đá ngay dưới mép cỏ nhô (tắt khi bật organic_cliff_contours để lộ rõ vách đất đá)
		if not organic_cliff_contours and seg_hash < 0.84:
			var var_w := _hash2(sv0.x, sv1.y, 157)
			var hang_s := 0.62 + seg_hash2 * 0.48
			var hang_y_s := 0.72 + _hash2(sv0.x, sv1.y, 131) * 0.68
			var hang_drop := 0.03 + var_w * 0.06
			var hang_pos := Vector3(
				mid_p.x + out_n.x * (ov_mid + 0.04 + (var_w - 0.5) * 0.05),
				y_top - hang_drop,
				mid_p.y + out_n.z * (ov_mid + 0.04 + (var_w - 0.5) * 0.05)
			)
			# Xoay 180° quanh trục Z cục bộ để phần gốc bám vào mép cỏ và ngọn cỏ rủ xuống đung đưa theo gió
			var hang_yaw := base_yaw + (seg_hash2 - 0.5) * 0.48
			var hang_tilt := 0.09 + var_w * 0.14
			var hang_basis := Basis(Vector3.UP, hang_yaw) * Basis(Vector3.FORWARD, PI + (var_w - 0.5) * 0.16) * Basis(Vector3.RIGHT, hang_tilt)
			hang_basis = hang_basis.scaled(Vector3(hang_s, hang_y_s, hang_s))
			tuft_xforms.append(Transform3D(hang_basis, hang_pos))

		# 2. Cỏ đứng viền trên đỉnh mép vách tạo bóng dáng rậm rạp tự nhiên
		if seg_hash2 < 0.68:
			var var_c := _hash2(sv1.x, sv0.y, 173)
			var crest_s := 0.64 + seg_hash * 0.48
			var crest_y_s := crest_s * (0.85 + var_c * 0.35)
			var crest_pos := Vector3(
				mid_p.x + out_n.x * (ov_mid * (0.28 + var_c * 0.28)),
				y_top - 0.015,
				mid_p.y + out_n.z * (ov_mid * (0.28 + var_c * 0.28))
			)
			var crest_basis := Basis(Vector3.UP, (seg_hash - 0.5) * 0.58) * Basis(Vector3.RIGHT, 0.08 + var_c * 0.12)
			crest_basis = crest_basis.scaled(Vector3(crest_s, crest_y_s, crest_s))
			tuft_xforms.append(Transform3D(crest_basis, crest_pos))


func _populate_cliff_tufts(xforms: Array[Transform3D]) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.66, 0.52)
	quad.center_offset = Vector3(0.0, 0.26, 0.0)
	if tuft_material:
		quad.material = tuft_material

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	_tufts_mm.multimesh = mm


func is_edge_passable(c1: int, r1: int, c2: int, r2: int) -> bool:
	# Chỉ cho phép đi qua cạnh giữa 2 ô cùng độ cao hoặc đúng đầu lên/xuống của cầu thang R
	if not _in_bounds(c1, r1) or not _in_bounds(c2, r2):
		return false
	var dc := c2 - c1
	var dr := r2 - r1
	if absi(dc) + absi(dr) != 1:
		return false

	var i1 := _idx(c1, r1)
	var i2 := _idx(c2, r2)
	var t1 := _cell_type[i1]
	var t2 := _cell_type[i2]
	if t1 == CELL_SEA or t2 == CELL_SEA:
		return false

	if (t1 == CELL_LAND or t1 == CELL_PATH) and (t2 == CELL_LAND or t2 == CELL_PATH):
		return _cell_height[i1] == _cell_height[i2]

	if _is_ramp_or_stairs(t1) and _is_ramp_or_stairs(t2):
		var r1_info: Dictionary = _ramp_info[i1]
		var r2_info: Dictionary = _ramp_info[i2]
		var e1 := _ramp_shared_edge_heights(r2_info, dc, dr)
		var e2 := _ramp_shared_edge_heights(r1_info, -dc, -dr)
		# Hai cạnh tiếp giáp ngược chiều nhau nên đảo cặp điểm khi so sánh
		return absf(e1.x - e2.y) <= 0.05 and absf(e1.y - e2.x) <= 0.05

	# Một bên là cầu thang R/S, bên kia là mặt đất/đường phẳng
	var ramp_idx := i1 if _is_ramp_or_stairs(t1) else i2
	var land_idx := i2 if _is_ramp_or_stairs(t1) else i1
	var dir_to_land := Vector2i(dc, dr) if _is_ramp_or_stairs(t1) else Vector2i(-dc, -dr)
	var rinfo: Dictionary = _ramp_info[ramp_idx]
	var climb := Vector2i(rinfo.dir_x, rinfo.dir_z)
	if dir_to_land != climb and dir_to_land != -climb:
		return false
	var land_y := float(_cell_height[land_idx]) * tier_height
	var ep := _ramp_shared_edge_heights(rinfo, -dir_to_land.x, -dir_to_land.y)
	return absf(ep.x - land_y) <= 0.05 and absf(ep.y - land_y) <= 0.05


func _edge_needs_wall(c1: int, r1: int, c2: int, r2: int) -> bool:
	var w1 := _in_bounds(c1, r1) and _cell_type[_idx(c1, r1)] != CELL_SEA
	var w2 := _in_bounds(c2, r2) and _cell_type[_idx(c2, r2)] != CELL_SEA
	if not w1 and not w2:
		return false
	return not is_edge_passable(c1, r1, c2, r2)


func _build_invisible_wall_boxes() -> void:
	# Xóa các khối tường cũ trước khi dựng mới
	for child in _walls_body.get_children():
		_walls_body.remove_child(child)
		child.queue_free()

	# Dựng các khối BoxShape3D đặc, dày 0.26 m và chồng mép góc 0.13 m để tuyệt đối không hở khe
	var max_tier := 0
	for h in _cell_height:
		if h > max_tier:
			max_tier = h
	const WALL_THICK: float = 0.26
	var y_bot := sea_level - 2.0
	var y_top := float(max_tier) * tier_height + 4.0
	var wall_h := y_top - y_bot
	var wall_cy := (y_bot + y_top) * 0.5
	var box_idx := 0

	# 1. Các cạnh ngang (giữa hàng r-1 và hàng r)
	for r in range(grid_h + 1):
		var c := 0
		while c < grid_w:
			if not _edge_needs_wall(c, r - 1, c, r):
				c += 1
				continue
			var c_start := c
			while c < grid_w and _edge_needs_wall(c, r - 1, c, r):
				c += 1
			var c_end := c - 1
			var len_x := float(c_end - c_start + 1) * cell_size + WALL_THICK
			var cx := origin_x + float(c_start + c_end + 1) * 0.5 * cell_size
			var cz := origin_z + float(r) * cell_size
			_add_wall_box(box_idx, Vector3(cx, wall_cy, cz), Vector3(len_x, wall_h, WALL_THICK))
			box_idx += 1

	# 2. Các cạnh dọc (giữa cột c-1 và cột c)
	for c in range(grid_w + 1):
		var r := 0
		while r < grid_h:
			if not _edge_needs_wall(c - 1, r, c, r):
				r += 1
				continue
			var r_start := r
			while r < grid_h and _edge_needs_wall(c - 1, r, c, r):
				r += 1
			var r_end := r - 1
			var len_z := float(r_end - r_start + 1) * cell_size + WALL_THICK
			var cx := origin_x + float(c) * cell_size
			var cz := origin_z + float(r_start + r_end + 1) * 0.5 * cell_size
			_add_wall_box(box_idx, Vector3(cx, wall_cy, cz), Vector3(WALL_THICK, wall_h, len_z))
			box_idx += 1


func _add_wall_box(index: int, pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	cs.name = "Wall_%d" % index
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	_walls_body.add_child(cs)


func _build_sea_mesh() -> void:
	# Mặt biển trải rộng tới đường chân trời phía xa (-Z) và hai bên (-X/+X) để không thấy mép cắt
	var ext := maxf(sea_extent, 110.0)
	var x_min := origin_x - ext
	var x_max := origin_x + float(grid_w) * cell_size + ext
	var z_min := origin_z - ext
	var z_max := origin_z + float(grid_h) * cell_size + 40.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_stairs := SurfaceTool.new()
	st_stairs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_stairs := false
	var v0 := Vector3(x_min, sea_level, z_min)
	var v1 := Vector3(x_max, sea_level, z_min)
	var v2 := Vector3(x_max, sea_level, z_max)
	var v3 := Vector3(x_min, sea_level, z_max)
	_add_quad_visual(st, v0, v1, v2, v3, Vector3.UP, Color.WHITE)
	var mesh := st.commit()
	if _runtime_sea_mat:
		mesh.surface_set_material(0, _runtime_sea_mat)
	_sea_mesh_inst.mesh = mesh


func _add_quad_visual(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	v3: Vector3,
	normal: Vector3,
	color: Color
) -> void:
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v0)
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v1)
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v2)

	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v0)
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v2)
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(v3)


func _add_tri_flat(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	c0: Color,
	c1: Color,
	c2: Color
) -> void:
	var n := (v2 - v0).cross(v1 - v0)
	if n.length_squared() < 1e-8:
		return
	n = n.normalized()
	st.set_normal(n)
	st.set_color(c0)
	st.add_vertex(v0)
	st.set_normal(n)
	st.set_color(c1)
	st.add_vertex(v1)
	st.set_normal(n)
	st.set_color(c2)
	st.add_vertex(v2)


func _add_quad_col(faces: PackedVector3Array, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	faces.append(v0)
	faces.append(v1)
	faces.append(v2)
	faces.append(v0)
	faces.append(v2)
	faces.append(v3)


# ------------------------------------------------------------------------------
# 5. API TRA CỨU ĐỊA HÌNH CHO VEGETATION_SCATTER & CÁC SCRIPT KHÁC
# ------------------------------------------------------------------------------
func has_terrain_data() -> bool:
	return grid_w > 0 and grid_h > 0 and _cell_type.size() == grid_w * grid_h


func get_world_bounds() -> Rect2:
	return Rect2(origin_x, origin_z, float(grid_w) * cell_size, float(grid_h) * cell_size)


func get_cell_coords(world_x: float, world_z: float) -> Vector2i:
	return Vector2i(
		int(floor((world_x - origin_x) / cell_size)),
		int(floor((world_z - origin_z) / cell_size))
	)


func get_cell_height_at_grid(c: int, r: int) -> int:
	if not _in_bounds(c, r):
		return -1
	return _cell_height[_idx(c, r)]


func get_cell_type_at_grid(c: int, r: int) -> int:
	if not _in_bounds(c, r):
		return CELL_SEA
	return _cell_type[_idx(c, r)]


func get_cell_type_at(world_x: float, world_z: float) -> int:
	if not has_terrain_data():
		return CELL_SEA
	var c := int(floor((world_x - origin_x) / cell_size))
	var r := int(floor((world_z - origin_z) / cell_size))
	if not _in_bounds(c, r):
		return CELL_SEA
	return _cell_type[_idx(c, r)]


func get_ground_height(world_x: float, world_z: float) -> float:
	if not has_terrain_data():
		return -999.0
	var fx := (world_x - origin_x) / cell_size
	var fz := (world_z - origin_z) / cell_size
	var c := int(floor(fx))
	var r := int(floor(fz))
	if not _in_bounds(c, r):
		return -999.0
	var idx := _idx(c, r)
	var ct := _cell_type[idx]
	if ct == CELL_SEA:
		return -999.0
	if _is_ramp_or_stairs(ct) and _ramp_info.has(idx):
		var info: Dictionary = _ramp_info[idx]
		var u := clampf(fx - float(c), 0.0, 1.0)
		var v := clampf(fz - float(r), 0.0, 1.0)
		var y_n := lerpf(info.y_nw, info.y_ne, u)
		var y_s := lerpf(info.y_sw, info.y_se, u)
		return lerpf(y_n, y_s, v)
	return float(_cell_height[idx]) * tier_height


func get_path_distance(world_x: float, world_z: float) -> float:
	if _path_dist_grid.is_empty():
		return 99.0
	var fx := ((world_x - origin_x) / cell_size) * float(PATH_TEX_PPM)
	var fz := ((world_z - origin_z) / cell_size) * float(PATH_TEX_PPM)
	var px := clampi(int(floor(fx)), 0, _path_grid_w - 1)
	var py := clampi(int(floor(fz)), 0, _path_grid_h - 1)
	return _path_dist_grid[py * _path_grid_w + px]


func is_flat_grass(world_x: float, world_z: float, cliff_margin: float = 0.55) -> bool:
	if not has_terrain_data():
		return false
	var c := int(floor((world_x - origin_x) / cell_size))
	var r := int(floor((world_z - origin_z) / cell_size))
	if not _in_bounds(c, r):
		return false
	var idx := _idx(c, r)
	if _cell_type[idx] != CELL_LAND:
		return false
	var h := _cell_height[idx]

	# Tránh đặt cỏ/hoa chênh vênh sát mép vách đá bị rung đỉnh
	var offsets := [
		Vector2(cliff_margin, 0.0),
		Vector2(-cliff_margin, 0.0),
		Vector2(0.0, cliff_margin),
		Vector2(0.0, -cliff_margin),
	]
	for off in offsets:
		var nc := int(floor((world_x + off.x - origin_x) / cell_size))
		var nr := int(floor((world_z + off.y - origin_z) / cell_size))
		if not _in_bounds(nc, nr):
			return false
		var nidx := _idx(nc, nr)
		if _cell_type[nidx] != CELL_LAND and _cell_type[nidx] != CELL_PATH:
			return false
		if _cell_height[nidx] != h:
			return false
	return true
