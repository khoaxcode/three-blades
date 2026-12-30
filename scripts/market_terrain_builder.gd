@tool
extends Node3D

# Xây dựng quảng trường chợ & khu ven sông từ file text heightmap (1 ô = 1 m):
# Đá cuội, đường đất, thảm cỏ mở rộng, bậc thềm cao, dòng sông kè đá, bến gỗ, cầu đá vòm & tường vô hình kín.
signal terrain_rebuilt

const CELL_WATER: int = 0
const CELL_GRASS: int = 1
const CELL_COBBLE: int = 2
const CELL_PATH: int = 3
const CELL_RAMP: int = 4
const CELL_DOCK: int = 5
const CELL_BRIDGE: int = 6

const HEIGHT_DOCK: int = -2
const DIST_MAX: float = 4.0
const DIST_PPM: int = 4
const SHORE_DIST_MAX: float = 6.0
const SHORE_TEX_PPM: int = 3
const SHORE_PAD_M: float = 4.0

@export_file("*.txt") var heightmap_path: String = "res://levels/market.txt":
	set(value):
		heightmap_path = value
		if is_node_ready():
			rebuild_terrain()

@export var terrain_material: ShaderMaterial:
	set(value):
		terrain_material = value
		if is_node_ready():
			rebuild_terrain()

@export var water_material: ShaderMaterial:
	set(value):
		water_material = value
		if is_node_ready():
			rebuild_terrain()

@export var cell_size: float = 1.0
@export var tier_height: float = 1.0
@export var water_level: float = -2.0
@export var dock_level: float = -1.5
@export var bridge_arch_rise: float = 0.45
@export_range(1, 6, 1) var stairs_per_tier: int = 4
@export var surround_extend: float = 85.0
@export var houses_root: NodePath = NodePath("../Houses")

@export var rebuild_now: bool = false:
	set(value):
		if value:
			rebuild_now = false
			if is_node_ready():
				rebuild_terrain()

var grid_w: int = 0
var grid_h: int = 0
var origin_x: float = 0.0
var origin_z: float = 0.0

var _cell_type: PackedInt32Array = PackedInt32Array()
var _cell_height: PackedInt32Array = PackedInt32Array()
var _ramp_info: Dictionary = {}
var _bridge_info: Dictionary = {}
var _has_water: bool = false
var _water_x_min: float = 0.0
var _water_x_max: float = 0.0

var _last_mtime: int = 0
var _poll_accum: float = 0.0

var _terrain_mesh_inst: MeshInstance3D
var _terrain_body: StaticBody3D
var _terrain_col: CollisionShape3D
var _walls_body: StaticBody3D
var _water_mesh_inst: MeshInstance3D
var _runtime_mat: ShaderMaterial
var _runtime_water_mat: ShaderMaterial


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

	_water_mesh_inst = get_node_or_null("WaterMesh") as MeshInstance3D
	if not _water_mesh_inst:
		_water_mesh_inst = MeshInstance3D.new()
		_water_mesh_inst.name = "WaterMesh"
		_water_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_water_mesh_inst)


func rebuild_terrain() -> void:
	_ensure_generated_nodes()
	if not _parse_heightmap(heightmap_path):
		return
	_resolve_bridges()
	_resolve_ramps()

	var cobble_tex := _build_surface_distance_texture(true)
	var path_tex := _build_surface_distance_texture(false)
	var wall_tex := _build_wall_distance_texture()
	var shore_tex := _build_shore_distance_texture() if _has_water else null
	_apply_material(cobble_tex, path_tex, wall_tex, shore_tex)
	_build_geometry_and_collision()
	_build_water_mesh()
	if _has_water:
		call_deferred("_sync_water_lanterns")
	terrain_rebuilt.emit()


func _height_to_y(h: int) -> float:
	if h == HEIGHT_DOCK:
		return dock_level
	return float(h) * tier_height


# ------------------------------------------------------------------------------
# 1. ĐỌC FILE HEIGHTMAP TEXT
# ------------------------------------------------------------------------------
func _parse_heightmap(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("MarketTerrainBuilder: Không tìm thấy file heightmap: %s" % path)
		return false

	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return false

	var rows: PackedStringArray = PackedStringArray()
	var max_w := 0
	var has_explicit_origin := false
	var explicit_origin := Vector2.ZERO

	while not file.eof_reached():
		var line := file.get_line().strip_edges(false, true).replace("\r", "")
		var trimmed := line.strip_edges()
		if trimmed.is_empty():
			continue
		if trimmed.begins_with("#"):
			# Hỗ trợ khai báo gốc tọa độ tùy chọn: "# origin: -33, -15"
			var lower := trimmed.to_lower()
			if lower.begins_with("# origin:"):
				var parts := trimmed.substr(9).split(",")
				if parts.size() >= 2:
					explicit_origin = Vector2(parts[0].strip_edges().to_float(), parts[1].strip_edges().to_float())
					has_explicit_origin = true
			continue
		rows.append(line)
		max_w = maxi(max_w, line.length())

	if rows.is_empty() or max_w == 0:
		return false

	grid_w = max_w
	grid_h = rows.size()
	if has_explicit_origin:
		origin_x = explicit_origin.x
		origin_z = explicit_origin.y
	else:
		origin_x = -float(grid_w) * 0.5 * cell_size
		origin_z = -float(grid_h) * 0.5 * cell_size

	_cell_type.resize(grid_w * grid_h)
	_cell_height.resize(grid_w * grid_h)
	_ramp_info.clear()
	_bridge_info.clear()
	_has_water = false
	_water_x_min = 1e9
	_water_x_max = -1e9

	for r in range(grid_h):
		var line := rows[r]
		for c in range(grid_w):
			var ch := "0" if c >= line.length() else line.substr(c, 1)
			var idx := r * grid_w + c
			match ch:
				"~":
					_cell_type[idx] = CELL_WATER
					_cell_height[idx] = -99
					_has_water = true
					_water_x_min = minf(_water_x_min, origin_x + float(c) * cell_size)
					_water_x_max = maxf(_water_x_max, origin_x + float(c + 1) * cell_size)
				"D", "d":
					_cell_type[idx] = CELL_DOCK
					_cell_height[idx] = HEIGHT_DOCK
					_has_water = true
					_water_x_min = minf(_water_x_min, origin_x + float(c) * cell_size)
					_water_x_max = maxf(_water_x_max, origin_x + float(c + 1) * cell_size)
				"B", "b":
					_cell_type[idx] = CELL_BRIDGE
					_cell_height[idx] = 0
					_has_water = true
					_water_x_min = minf(_water_x_min, origin_x + float(c) * cell_size)
					_water_x_max = maxf(_water_x_max, origin_x + float(c + 1) * cell_size)
				"0", "1", "2", "3":
					_cell_type[idx] = CELL_GRASS
					_cell_height[idx] = int(ch)
				"C", "c":
					_cell_type[idx] = CELL_COBBLE
					_cell_height[idx] = 0
				"K", "k":
					_cell_type[idx] = CELL_COBBLE
					_cell_height[idx] = 1
				"P", "p":
					_cell_type[idx] = CELL_PATH
					_cell_height[idx] = 0
				"R", "r":
					_cell_type[idx] = CELL_RAMP
					_cell_height[idx] = -1
				_:
					_cell_type[idx] = CELL_GRASS
					_cell_height[idx] = 0
	return true


func _idx(c: int, r: int) -> int:
	return r * grid_w + c


func _in_bounds(c: int, r: int) -> bool:
	return c >= 0 and c < grid_w and r >= 0 and r < grid_h


func _is_flat_land(ct: int) -> bool:
	return ct == CELL_GRASS or ct == CELL_COBBLE or ct == CELL_PATH


func _resolve_bridges() -> void:
	var visited := PackedByteArray()
	visited.resize(grid_w * grid_h)
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for r in range(grid_h):
		for c in range(grid_w):
			var start_idx := _idx(c, r)
			if _cell_type[start_idx] != CELL_BRIDGE or visited[start_idx] != 0:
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
						if _cell_type[nidx] == CELL_BRIDGE and visited[nidx] == 0:
							visited[nidx] = 1
							queue.append(Vector2i(nc, nr))

			var axis_x := (max_c - min_c) >= (max_r - min_r)
			var binfo := {
				"min_x": origin_x + float(min_c) * cell_size,
				"max_x": origin_x + float(max_c + 1) * cell_size,
				"min_z": origin_z + float(min_r) * cell_size,
				"max_z": origin_z + float(max_r + 1) * cell_size,
				"axis_x": axis_x,
			}
			for cell in cluster:
				_bridge_info[_idx(cell.x, cell.y)] = binfo


func _resolve_ramps() -> void:
	var visited := PackedByteArray()
	visited.resize(grid_w * grid_h)
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for r in range(grid_h):
		for c in range(grid_w):
			var start_idx := _idx(c, r)
			if _cell_type[start_idx] != CELL_RAMP or visited[start_idx] != 0:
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
						if _cell_type[nidx] == CELL_RAMP and visited[nidx] == 0:
							visited[nidx] = 1
							queue.append(Vector2i(nc, nr))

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
				if z_score.y > z_score.z:
					dir_z = -1
					low_h = z_score.z
					high_h = z_score.y
				else:
					dir_z = 1
					low_h = z_score.y
					high_h = z_score.z
			elif x_score.x > 0:
				dir_z = 0
				if x_score.z > x_score.y:
					dir_x = 1
					low_h = x_score.y
					high_h = x_score.z
				else:
					dir_x = -1
					low_h = x_score.z
					high_h = x_score.y

			var low_y := _height_to_y(low_h)
			var high_y := _height_to_y(high_h)
			var span_c := float(max_c - min_c + 1)
			var span_r := float(max_r - min_r + 1)

			for cell in cluster:
				var y_nw := low_y
				var y_ne := low_y
				var y_se := low_y
				var y_sw := low_y

				if dir_z == -1:
					var ys := lerpf(low_y, high_y, float(max_r - cell.y) / span_r)
					var yn := lerpf(low_y, high_y, float(max_r - cell.y + 1) / span_r)
					y_sw = ys
					y_se = ys
					y_nw = yn
					y_ne = yn
				elif dir_z == 1:
					var yn := lerpf(low_y, high_y, float(cell.y - min_r) / span_r)
					var ys := lerpf(low_y, high_y, float(cell.y - min_r + 1) / span_r)
					y_nw = yn
					y_ne = yn
					y_sw = ys
					y_se = ys
				elif dir_x == 1:
					var yw := lerpf(low_y, high_y, float(cell.x - min_c) / span_c)
					var ye := lerpf(low_y, high_y, float(cell.x - min_c + 1) / span_c)
					y_nw = yw
					y_sw = yw
					y_ne = ye
					y_se = ye
				else:
					var ye := lerpf(low_y, high_y, float(max_c - cell.x) / span_c)
					var yw := lerpf(low_y, high_y, float(max_c - cell.x + 1) / span_c)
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
				}


func _collect_border_height(c: int, r: int, out: Array[int]) -> void:
	if not _in_bounds(c, r):
		return
	var idx := _idx(c, r)
	var ct := _cell_type[idx]
	if _is_flat_land(ct) or ct == CELL_DOCK:
		out.append(_cell_height[idx])


func _mode_height(arr: Array[int]) -> int:
	if arr.is_empty():
		return 0
	var counts := {}
	for h in arr:
		counts[h] = counts.get(h, 0) + 1
	var best_h := 0
	var best_c := -1
	for h in counts.keys():
		if counts[h] > best_c:
			best_c = counts[h]
			best_h = h
	return best_h


func _axis_gradient_score(side_a: Array[int], side_b: Array[int]) -> Vector3i:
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
	var purity := float(match_a) / float(side_a.size()) + float(match_b) / float(side_b.size())
	return Vector3i(int(round(purity * 100.0)) + mini(side_a.size(), side_b.size()) * 10, ha, hb)


# ------------------------------------------------------------------------------
# 2. BẢN ĐỒ KHOẢNG CÁCH ĐÁ CUỘI, ĐƯỜNG ĐẤT, CHÂN TƯỜNG & BỜ SÔNG
# ------------------------------------------------------------------------------
func _compute_distance_field(w: int, h: int, seeds: PackedByteArray, m_per_px: float) -> PackedFloat32Array:
	var dist := PackedFloat32Array()
	dist.resize(w * h)
	for i in range(w * h):
		dist[i] = 0.0 if seeds[i] != 0 else 1e6

	const DIAG := 1.41421356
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
		dist[i] *= m_per_px
	return dist


func _build_surface_distance_texture(is_cobble: bool) -> ImageTexture:
	var w := grid_w * DIST_PPM
	var h := grid_h * DIST_PPM
	var seeds := PackedByteArray()
	seeds.resize(w * h)

	for r in range(grid_h):
		for c in range(grid_w):
			var ct := _cell_type[_idx(c, r)]
			var match_cell := (ct == CELL_COBBLE or ct == CELL_RAMP or ct == CELL_BRIDGE) if is_cobble else (ct == CELL_PATH)
			if not match_cell:
				continue
			for sy in range(1, DIST_PPM - 1):
				for sx in range(1, DIST_PPM - 1):
					seeds[(r * DIST_PPM + sy) * w + (c * DIST_PPM + sx)] = 1
			for dr in range(-1, 2):
				for dc in range(-1, 2):
					if dc == 0 and dr == 0:
						continue
					var nc := c + dc
					var nr := r + dr
					if _in_bounds(nc, nr):
						var nct := _cell_type[_idx(nc, nr)]
						var nmatch := (nct == CELL_COBBLE or nct == CELL_RAMP or nct == CELL_BRIDGE) if is_cobble else (nct == CELL_PATH)
						if nmatch:
							var bx := clampi(c * DIST_PPM + (DIST_PPM / 2) + dc, 0, w - 1)
							var by := clampi(r * DIST_PPM + (DIST_PPM / 2) + dr, 0, h - 1)
							seeds[by * w + bx] = 1

	var dist := _compute_distance_field(w, h, seeds, cell_size / float(DIST_PPM))
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	var inv_max := 1.0 / DIST_MAX
	for i in range(w * h):
		bytes[i] = clampi(int(round(clampf(dist[i] * inv_max, 0.0, 1.0) * 255.0)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(img)


func _build_wall_distance_texture() -> ImageTexture:
	var w := grid_w * DIST_PPM
	var h := grid_h * DIST_PPM
	var seeds := PackedByteArray()
	seeds.resize(w * h)
	var m_per_px := cell_size / float(DIST_PPM)

	# 1. Đánh dấu vùng chân tường giữ bậc thềm (tầng 1 -> tầng 0) và mép kè sông
	var dirs4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for r in range(grid_h):
		for c in range(grid_w):
			var idx := _idx(c, r)
			if not _is_flat_land(_cell_type[idx]):
				continue
			var hy := _height_to_y(_cell_height[idx])
			for d in dirs4:
				var nc := c + d.x
				var nr := r + d.y
				if not _in_bounds(nc, nr):
					continue
				var nidx := _idx(nc, nr)
				var nct := _cell_type[nidx]
				var is_drop := (nct == CELL_WATER or nct == CELL_DOCK) or (_is_flat_land(nct) and _height_to_y(_cell_height[nidx]) < hy - 0.05)
				if is_drop:
					for k in range(DIST_PPM):
						var px := c * DIST_PPM + (k if d.x == 0 else (DIST_PPM - 1 if d.x > 0 else 0))
						var py := r * DIST_PPM + (k if d.y == 0 else (DIST_PPM - 1 if d.y > 0 else 0))
						seeds[clampi(py, 0, h - 1) * w + clampi(px, 0, w - 1)] = 1

	# 2. Đánh dấu footprint thực tế của tất cả ngôi nhà dưới Houses
	var houses_node := get_node_or_null(houses_root)
	if houses_node:
		for house in houses_node.get_children():
			if not (house is Node3D):
				continue
			var h3d := house as Node3D
			var wb_val = h3d.get("width_bays")
			var db_val = h3d.get("depth_bays")
			var sc_val = h3d.get("module_scale")
			if wb_val == null or db_val == null or sc_val == null:
				continue
			var half_w := float(wb_val) * float(sc_val) + 0.14
			var half_d := float(db_val) * float(sc_val) + 0.14
			var xform := h3d.transform
			var inv_xform := xform.affine_inverse()
			var max_r := sqrt(half_w * half_w + half_d * half_d) + 0.5
			var px0 := clampi(int(floor((xform.origin.x - max_r - origin_x) / m_per_px)), 0, w - 1)
			var px1 := clampi(int(ceil((xform.origin.x + max_r - origin_x) / m_per_px)), 0, w - 1)
			var py0 := clampi(int(floor((xform.origin.z - max_r - origin_z) / m_per_px)), 0, h - 1)
			var py1 := clampi(int(ceil((xform.origin.z + max_r - origin_z) / m_per_px)), 0, h - 1)
			for py in range(py0, py1 + 1):
				var wz := origin_z + (float(py) + 0.5) * m_per_px
				for px in range(px0, px1 + 1):
					var wx := origin_x + (float(px) + 0.5) * m_per_px
					var lp := inv_xform * Vector3(wx, xform.origin.y, wz)
					if absf(lp.x) <= half_w and absf(lp.z) <= half_d:
						seeds[py * w + px] = 1

	var dist := _compute_distance_field(w, h, seeds, m_per_px)
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	var inv_max := 1.0 / DIST_MAX
	for i in range(w * h):
		bytes[i] = clampi(int(round(clampf(dist[i] * inv_max, 0.0, 1.0) * 255.0)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(img)


func _build_shore_distance_texture() -> ImageTexture:
	# Tính khoảng cách từ mặt nước tới kè đá hai bờ (kể cả phần sông kéo dài Bắc/Nam) và bến gỗ để tạo bọt trắng
	var pad_px := int(round(SHORE_PAD_M * float(SHORE_TEX_PPM)))
	var w := grid_w * SHORE_TEX_PPM + pad_px * 2
	var h := grid_h * SHORE_TEX_PPM + pad_px * 2
	var seeds := PackedByteArray()
	seeds.resize(w * h)
	var m_per_px := cell_size / float(SHORE_TEX_PPM)

	# Đánh dấu toàn bộ ô đất liền & mép bến gỗ (cầu B vẫn cho nước chảy thông bên dưới)
	for r in range(grid_h):
		for c in range(grid_w):
			var ct := _cell_type[_idx(c, r)]
			if ct == CELL_WATER or ct == CELL_BRIDGE:
				continue
			for sy in range(SHORE_TEX_PPM):
				for sx in range(SHORE_TEX_PPM):
					var px := pad_px + c * SHORE_TEX_PPM + sx
					var py := pad_px + r * SHORE_TEX_PPM + sy
					seeds[py * w + px] = 1

	# Kéo dài 2 bờ kè Bắc & Nam vào phần đệm để bọt dọc vách sông không bị đứt ở mép lưới
	for py in range(pad_px):
		var src_n := pad_px * w
		var dst_n := py * w
		var src_s := (pad_px + grid_h * SHORE_TEX_PPM - 1) * w
		var dst_s := (pad_px + grid_h * SHORE_TEX_PPM + py) * w
		for x in range(w):
			seeds[dst_n + x] = seeds[src_n + x]
			seeds[dst_s + x] = seeds[src_s + x]

	# Phần đệm Đông/Tây hoàn toàn là đất liền
	for py in range(h):
		for px in range(pad_px):
			seeds[py * w + px] = 1
			seeds[py * w + (w - 1 - px)] = 1

	var dist := _compute_distance_field(w, h, seeds, m_per_px)
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	var inv_max := 1.0 / SHORE_DIST_MAX
	for i in range(w * h):
		bytes[i] = clampi(int(round(clampf(dist[i] * inv_max, 0.0, 1.0) * 255.0)), 0, 255)
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(img)


func _apply_material(
	cobble_tex: ImageTexture,
	path_tex: ImageTexture,
	wall_tex: ImageTexture,
	shore_tex: ImageTexture
) -> void:
	if terrain_material:
		_runtime_mat = terrain_material.duplicate() as ShaderMaterial
		_runtime_mat.set_shader_parameter("cobble_dist_tex", cobble_tex)
		_runtime_mat.set_shader_parameter("path_dist_tex", path_tex)
		_runtime_mat.set_shader_parameter("wall_dist_tex", wall_tex)
		_runtime_mat.set_shader_parameter("water_level", water_level)
		_runtime_mat.set_shader_parameter(
			"terrain_bounds",
			Vector4(origin_x, origin_z, float(grid_w) * cell_size, float(grid_h) * cell_size)
		)
		_runtime_mat.set_shader_parameter("dist_max", DIST_MAX)
	else:
		_runtime_mat = null

	if _has_water and water_material and shore_tex:
		_runtime_water_mat = water_material.duplicate() as ShaderMaterial
		_runtime_water_mat.set_shader_parameter("shore_dist_tex", shore_tex)
		_runtime_water_mat.set_shader_parameter(
			"shore_bounds",
			Vector4(
				origin_x - SHORE_PAD_M,
				origin_z - SHORE_PAD_M,
				float(grid_w) * cell_size + SHORE_PAD_M * 2.0,
				float(grid_h) * cell_size + SHORE_PAD_M * 2.0
			)
		)
		_runtime_water_mat.set_shader_parameter("shore_dist_max", SHORE_DIST_MAX)
	else:
		_runtime_water_mat = null


func _sync_water_lanterns() -> void:
	# Tự động gom tối đa 6 đèn lồng ven sông (cột đèn cầu, bến thuyền, nhà bờ bên) để tạo vệt phản chiếu ấm trên mặt nước
	if not _runtime_water_mat or not _has_water:
		return
	var scene_root := get_parent()
	if not scene_root:
		return

	var lights: Array[Dictionary] = []
	_collect_river_lights(scene_root, lights)
	lights.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)

	var count := mini(lights.size(), 6)
	_runtime_water_mat.set_shader_parameter("lantern_count", count)
	for i in range(6):
		if i < count:
			var l: Dictionary = lights[i]
			_runtime_water_mat.set_shader_parameter("lantern_%d" % i, Vector4(l.x, l.z, l.radius, l.intensity))
		else:
			_runtime_water_mat.set_shader_parameter("lantern_%d" % i, Vector4(0.0, 0.0, 3.0, 0.0))


func _collect_river_lights(node: Node, out: Array[Dictionary]) -> void:
	if node is OmniLight3D:
		var ol := node as OmniLight3D
		if ol.visible and ol.light_energy > 0.2:
			var gp := ol.global_position
			var dist_x := 0.0
			if gp.x < _water_x_min:
				dist_x = _water_x_min - gp.x
			elif gp.x > _water_x_max:
				dist_x = gp.x - _water_x_max
			if dist_x <= 4.8 and gp.z >= origin_z - 2.0 and gp.z <= origin_z + float(grid_h) * cell_size + 2.0:
				# Kéo tâm phản chiếu nhẹ về phía mặt nước gần đèn nhất
				var refl_x := clampf(gp.x, _water_x_min + 0.35, _water_x_max - 0.35)
				var prox := clampf(1.0 - dist_x / 5.2, 0.22, 1.0)
				out.append({
					"x": lerpf(gp.x, refl_x, 0.45),
					"z": gp.z,
					"radius": clampf(ol.omni_range * 0.56, 2.2, 4.2),
					"intensity": clampf(ol.light_energy * 0.42 * prox, 0.20, 0.72),
					"score": ol.light_energy * prox,
				})
	for child in node.get_children():
		_collect_river_lights(child, out)


# ------------------------------------------------------------------------------
# 3. DỰNG MESH, BẬC THANG ĐÁ, KÈ ĐÁ VEN SÔNG, NỀN CỎ MỞ RỘNG & VA CHẠM KÍN
# ------------------------------------------------------------------------------
func _build_geometry_and_collision() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	var wall_deep_y := water_level - 0.9

	for r in range(grid_h):
		for c in range(grid_w):
			var idx := _idx(c, r)
			var ct := _cell_type[idx]
			if ct == CELL_WATER or ct == CELL_BRIDGE:
				continue
			if ct == CELL_RAMP:
				_emit_stair_cell(st, col_faces, c, r)
				continue

			var x0 := origin_x + float(c) * cell_size
			var x1 := x0 + cell_size
			var z0 := origin_z + float(r) * cell_size
			var z1 := z0 + cell_size

			if ct == CELL_DOCK:
				# Bến gỗ có sàn ván riêng từ RiverDockBuilder; ở đây chỉ dựng va chạm phẳng khớp chân cầu thang
				var yd := dock_level
				_add_quad_col(col_faces, Vector3(x0, yd, z0), Vector3(x1, yd, z0), Vector3(x1, yd, z1), Vector3(x0, yd, z1))
				continue

			var h := _cell_height[idx]
			var y_top := _height_to_y(h)
			var v0 := Vector3(x0, y_top, z0)
			var v1 := Vector3(x1, y_top, z0)
			var v2 := Vector3(x1, y_top, z1)
			var v3 := Vector3(x0, y_top, z1)
			_add_quad_visual(st, v0, v1, v2, v3, Vector3.UP, Color(1.0, 0.0, 0.0, 1.0))
			_add_quad_col(col_faces, v0, v1, v2, v3)

			var sides := [
				{"dc": 0, "dr": 1, "p0": Vector2(x0, z1), "p1": Vector2(x1, z1), "n": Vector3(0, 0, 1)},
				{"dc": 0, "dr": -1, "p0": Vector2(x1, z0), "p1": Vector2(x0, z0), "n": Vector3(0, 0, -1)},
				{"dc": 1, "dr": 0, "p0": Vector2(x1, z1), "p1": Vector2(x1, z0), "n": Vector3(1, 0, 0)},
				{"dc": -1, "dr": 0, "p0": Vector2(x0, z0), "p1": Vector2(x0, z1), "n": Vector3(-1, 0, 0)},
			]
			for s in sides:
				var nc: int = c + s.dc
				var nr: int = r + s.dr
				var y_bot0 := 0.0
				var y_bot1 := 0.0
				var faces_river := false

				if _in_bounds(nc, nr):
					var nidx := _idx(nc, nr)
					var nct := _cell_type[nidx]
					if nct == CELL_WATER or nct == CELL_DOCK:
						y_bot0 = wall_deep_y
						y_bot1 = wall_deep_y
						faces_river = true
					elif nct == CELL_BRIDGE:
						# Lối vào cầu mở ngang mặt đường (y=0), còn tường kè bên dưới cầu vẫn xây kín tới đáy sông
						if is_edge_passable(c, r, nc, nr):
							y_bot0 = wall_deep_y
							y_bot1 = wall_deep_y
							faces_river = false
							# Vẽ tường kè bệ mố cầu ngay dưới mặt đường (không vẽ gờ chặn lối đi)
							var ap0: Vector2 = s.p0
							var ap1: Vector2 = s.p1
							var an: Vector3 = s.n
							_add_quad_visual(
								st,
								Vector3(ap0.x, y_top, ap0.y),
								Vector3(ap1.x, y_top, ap1.y),
								Vector3(ap1.x, wall_deep_y, ap1.y),
								Vector3(ap0.x, wall_deep_y, ap0.y),
								an,
								Color(0.86, 0.0, 0.0, 1.0)
							)
							continue
						else:
							y_bot0 = wall_deep_y
							y_bot1 = wall_deep_y
							faces_river = true
					elif nct == CELL_RAMP:
						var ep := _ramp_shared_edge_heights(_ramp_info[nidx], s.dc, s.dr)
						y_bot0 = ep.x
						y_bot1 = ep.y
					else:
						var ny := _height_to_y(_cell_height[nidx])
						y_bot0 = ny
						y_bot1 = ny
				else:
					if s.dr == -1 or s.dc == 1 or s.dc == -1:
						y_bot0 = y_top
						y_bot1 = y_top

				if y_top - minf(y_bot0, y_bot1) <= 0.04:
					continue

				var p0: Vector2 = s.p0
				var p1: Vector2 = s.p1
				var out_n: Vector3 = s.n
				var wt0 := Vector3(p0.x, y_top, p0.y)
				var wt1 := Vector3(p1.x, y_top, p1.y)
				var wb1 := Vector3(p1.x, minf(y_top, y_bot1), p1.y)
				var wb0 := Vector3(p0.x, minf(y_top, y_bot0), p0.y)
				_add_quad_visual(st, wt0, wt1, wb1, wb0, out_n, Color(0.92, 0.0, 0.0, 1.0))
				_add_quad_col(col_faces, wt0, wt1, wb1, wb0)

				# Viền đá gờ sáng trên đỉnh tường thềm và toàn bộ bờ kè sông
				if ct == CELL_COBBLE or faces_river:
					_emit_stone_curb(st, p0, p1, y_top, out_n)

	# Mở rộng nền cỏ & kéo dài kênh sông kè đá 4 phía để không bao giờ lộ mép bản đồ
	_emit_grass_surround(st)

	var mesh := st.commit()
	if _runtime_mat:
		mesh.surface_set_material(0, _runtime_mat)
	_terrain_mesh_inst.mesh = mesh

	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	_terrain_col.shape = shape

	_build_invisible_wall_boxes()


func _emit_stone_curb(st: SurfaceTool, p0: Vector2, p1: Vector2, y_top: float, out_n: Vector3) -> void:
	var curb_out := 0.09
	var curb_h := 0.13
	var ct0 := Vector3(p0.x + out_n.x * curb_out, y_top + 0.016, p0.y + out_n.z * curb_out)
	var ct1 := Vector3(p1.x + out_n.x * curb_out, y_top + 0.016, p1.y + out_n.z * curb_out)
	var cb1 := Vector3(ct1.x, y_top - curb_h, ct1.z)
	var cb0 := Vector3(ct0.x, y_top - curb_h, ct0.z)
	var in0 := Vector3(p0.x - out_n.x * 0.11, y_top + 0.016, p0.y - out_n.z * 0.11)
	var in1 := Vector3(p1.x - out_n.x * 0.11, y_top + 0.016, p1.y - out_n.z * 0.11)
	_add_quad_visual(st, in0, in1, ct1, ct0, Vector3.UP, Color(0.95, 1.0, 1.0, 1.0))
	_add_quad_visual(st, ct0, ct1, cb1, cb0, out_n, Color(0.78, 0.0, 0.0, 1.0))


func _emit_grass_surround(st: SurfaceTool) -> void:
	var x_in0 := origin_x
	var x_in1 := origin_x + float(grid_w) * cell_size
	var z_in0 := origin_z
	var z_in1 := origin_z + float(grid_h) * cell_size

	var x_out0 := x_in0 - surround_extend
	var x_out1 := x_in1 + surround_extend
	var z_out0 := z_in0 - surround_extend
	var z_out1 := z_in1 + surround_extend

	var grass_col := Color(1.0, 1.0, 0.0, 1.0)
	var wall_deep_y := water_level - 0.9

	# Dải Tây và Đông nằm phẳng ở tầng 0
	_add_quad_visual(st, Vector3(x_out0, 0.0, z_out0), Vector3(x_in0, 0.0, z_out0), Vector3(x_in0, 0.0, z_out1), Vector3(x_out0, 0.0, z_out1), Vector3.UP, grass_col)
	_add_quad_visual(st, Vector3(x_in1, 0.0, z_out0), Vector3(x_out1, 0.0, z_out0), Vector3(x_out1, 0.0, z_out1), Vector3(x_in1, 0.0, z_out1), Vector3.UP, grass_col)

	# Dải Nam: mở kênh sông nối thẳng xuống phía Nam kèm 2 tường kè đá liên tục
	var c := 0
	while c < grid_w:
		var is_w := _cell_type[_idx(c, grid_h - 1)] == CELL_WATER
		var c0 := c
		while c < grid_w and (_cell_type[_idx(c, grid_h - 1)] == CELL_WATER) == is_w:
			c += 1
		var sx0 := origin_x + float(c0) * cell_size
		var sx1 := origin_x + float(c) * cell_size
		if is_w:
			# Hai tường kè đá kéo dài dòng sông về phía Nam
			_add_quad_visual(st, Vector3(sx0, 0.0, z_out1), Vector3(sx0, 0.0, z_in1), Vector3(sx0, wall_deep_y, z_in1), Vector3(sx0, wall_deep_y, z_out1), Vector3(1, 0, 0), Color(0.92, 0.0, 0.0, 1.0))
			_emit_stone_curb(st, Vector2(sx0, z_out1), Vector2(sx0, z_in1), 0.0, Vector3(1, 0, 0))
			_add_quad_visual(st, Vector3(sx1, 0.0, z_in1), Vector3(sx1, 0.0, z_out1), Vector3(sx1, wall_deep_y, z_out1), Vector3(sx1, wall_deep_y, z_in1), Vector3(-1, 0, 0), Color(0.92, 0.0, 0.0, 1.0))
			_emit_stone_curb(st, Vector2(sx1, z_in1), Vector2(sx1, z_out1), 0.0, Vector3(-1, 0, 0))
		else:
			_add_quad_visual(st, Vector3(sx0, 0.0, z_in1), Vector3(sx1, 0.0, z_in1), Vector3(sx1, 0.0, z_out1), Vector3(sx0, 0.0, z_out1), Vector3.UP, grass_col)

	# Dải Bắc: mở kênh sông kè đá kéo dài về thượng nguồn + giữ dốc cỏ thoải cho bậc thềm cao
	var slope_len := 12.0
	var z_mid := z_in0 - slope_len
	c = 0
	while c < grid_w:
		var ct0 := _cell_type[_idx(c, 0)]
		var h0 := _cell_height[_idx(c, 0)] if ct0 != CELL_WATER else -99
		var c0 := c
		while c < grid_w:
			var ct_cur := _cell_type[_idx(c, 0)]
			var h_cur := _cell_height[_idx(c, 0)] if ct_cur != CELL_WATER else -99
			if h_cur != h0:
				break
			c += 1
		var sx0 := origin_x + float(c0) * cell_size
		var sx1 := origin_x + float(c) * cell_size
		if h0 == -99:
			# Kênh sông mở kéo dài về phía Bắc kèm 2 tường kè đá liên tục
			_add_quad_visual(st, Vector3(sx0, 0.0, z_in0), Vector3(sx0, 0.0, z_out0), Vector3(sx0, wall_deep_y, z_out0), Vector3(sx0, wall_deep_y, z_in0), Vector3(1, 0, 0), Color(0.92, 0.0, 0.0, 1.0))
			_emit_stone_curb(st, Vector2(sx0, z_in0), Vector2(sx0, z_out0), 0.0, Vector3(1, 0, 0))
			_add_quad_visual(st, Vector3(sx1, 0.0, z_out0), Vector3(sx1, 0.0, z_in0), Vector3(sx1, wall_deep_y, z_in0), Vector3(sx1, wall_deep_y, z_out0), Vector3(-1, 0, 0), Color(0.92, 0.0, 0.0, 1.0))
			_emit_stone_curb(st, Vector2(sx1, z_out0), Vector2(sx1, z_in0), 0.0, Vector3(-1, 0, 0))
		else:
			var sy := _height_to_y(h0)
			_add_quad_visual(st, Vector3(sx0, 0.0, z_out0), Vector3(sx1, 0.0, z_out0), Vector3(sx1, 0.0, z_mid), Vector3(sx0, 0.0, z_mid), Vector3.UP, grass_col)
			if sy <= 0.04:
				_add_quad_visual(st, Vector3(sx0, 0.0, z_mid), Vector3(sx1, 0.0, z_mid), Vector3(sx1, 0.0, z_in0), Vector3(sx0, 0.0, z_in0), Vector3.UP, grass_col)
			else:
				var slope_n := Vector3(0.0, slope_len, -sy).normalized()
				_add_quad_visual(st, Vector3(sx0, 0.0, z_mid), Vector3(sx1, 0.0, z_mid), Vector3(sx1, sy, z_in0), Vector3(sx0, sy, z_in0), slope_n, grass_col)
				var side_w := 2.6
				var z_cheek := z_in0 - 2.4
				var left_n := Vector3(-sy, side_w, -sy * 0.2).normalized()
				var right_n := Vector3(sy, side_w, -sy * 0.2).normalized()
				var cheek_l_n := Vector3(-0.6, 0.6, 0.5).normalized()
				var cheek_r_n := Vector3(0.6, 0.6, 0.5).normalized()
				_add_tri_visual(st, Vector3(sx0, sy, z_in0), Vector3(sx0 - side_w, 0.0, z_cheek), Vector3(sx0, 0.0, z_mid), left_n, grass_col)
				_add_tri_visual(st, Vector3(sx0, sy, z_in0), Vector3(sx0, 0.0, z_in0), Vector3(sx0 - side_w, 0.0, z_cheek), cheek_l_n, grass_col)
				_add_tri_visual(st, Vector3(sx1, sy, z_in0), Vector3(sx1, 0.0, z_mid), Vector3(sx1 + side_w, 0.0, z_cheek), right_n, grass_col)
				_add_tri_visual(st, Vector3(sx1, sy, z_in0), Vector3(sx1 + side_w, 0.0, z_cheek), Vector3(sx1, 0.0, z_in0), cheek_r_n, grass_col)


func _build_water_mesh() -> void:
	if not _has_water or _water_x_max <= _water_x_min:
		_water_mesh_inst.mesh = null
		return
	var x0 := _water_x_min - 2.5
	var x1 := _water_x_max + 2.5
	var z0 := origin_z - surround_extend
	var z1 := origin_z + float(grid_h) * cell_size + surround_extend
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_quad_visual(
		st,
		Vector3(x0, water_level, z0),
		Vector3(x1, water_level, z0),
		Vector3(x1, water_level, z1),
		Vector3(x0, water_level, z1),
		Vector3.UP,
		Color.WHITE
	)
	var mesh := st.commit()
	if _runtime_water_mat:
		mesh.surface_set_material(0, _runtime_water_mat)
	_water_mesh_inst.mesh = mesh


func _ramp_shared_edge_heights(rinfo: Dictionary, dc: int, dr: int) -> Vector2:
	if dr == 1:
		return Vector2(rinfo.y_nw, rinfo.y_ne)
	if dr == -1:
		return Vector2(rinfo.y_se, rinfo.y_sw)
	if dc == 1:
		return Vector2(rinfo.y_sw, rinfo.y_nw)
	return Vector2(rinfo.y_ne, rinfo.y_se)


func _neighbor_ground_y(c: int, r: int) -> float:
	if not _in_bounds(c, r):
		return 0.0
	var idx := _idx(c, r)
	var ct := _cell_type[idx]
	if ct == CELL_WATER:
		return water_level - 0.9
	return _height_to_y(_cell_height[idx])


func _emit_stair_cell(st: SurfaceTool, col_faces: PackedVector3Array, c: int, r: int) -> void:
	var info: Dictionary = _ramp_info[_idx(c, r)]
	var x0 := origin_x + float(c) * cell_size
	var x1 := x0 + cell_size
	var z0 := origin_z + float(r) * cell_size
	var z1 := z0 + cell_size

	var p_nw := Vector2(x0, z0)
	var p_ne := Vector2(x1, z0)
	var p_se := Vector2(x1, z1)
	var p_sw := Vector2(x0, z1)

	# Va chạm mặt dốc phẳng mượt để bước lên/xuống bậc thang không giật
	_add_quad_col(
		col_faces,
		Vector3(x0, info.y_nw, z0),
		Vector3(x1, info.y_ne, z0),
		Vector3(x1, info.y_se, z1),
		Vector3(x0, info.y_sw, z1)
	)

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
	var steps := maxi(1, int(round(rise * float(stairs_per_tier) / tier_height)))
	var riser_n := Vector3(-float(dir_x), 0.0, -float(dir_z)).normalized()

	var left_dc := dir_z
	var left_dr := -dir_x
	var right_dc := -dir_z
	var right_dr := dir_x
	var left_is_ramp := _in_bounds(c + left_dc, r + left_dr) and _cell_type[_idx(c + left_dc, r + left_dr)] == CELL_RAMP
	var right_is_ramp := _in_bounds(c + right_dc, r + right_dr) and _cell_type[_idx(c + right_dc, r + right_dr)] == CELL_RAMP
	var left_n := Vector3(float(left_dc), 0.0, float(left_dr)).normalized()
	var right_n := Vector3(float(right_dc), 0.0, float(right_dr)).normalized()
	var cheek_bot_l := minf(_neighbor_ground_y(c + left_dc, r + left_dr), y_start)
	var cheek_bot_r := minf(_neighbor_ground_y(c + right_dc, r + right_dr), y_start)

	for i in range(steps):
		var fa := float(i) / float(steps)
		var fb := float(i + 1) / float(steps)
		var y_bot := lerpf(y_start, y_end, fa)
		var y_top := lerpf(y_start, y_end, fb)

		var a_l := start_l.lerp(end_l, fa)
		var a_r := start_r.lerp(end_r, fa)
		var b_l := start_l.lerp(end_l, fb)
		var b_r := start_r.lerp(end_r, fb)

		var rl_top := Vector3(a_l.x, y_top, a_l.y)
		var rr_top := Vector3(a_r.x, y_top, a_r.y)
		var rr_bot := Vector3(a_r.x, y_bot, a_r.y)
		var rl_bot := Vector3(a_l.x, y_bot, a_l.y)
		_add_quad_visual(st, rl_top, rr_top, rr_bot, rl_bot, riser_n, Color(0.70, 0.0, 0.0, 1.0))

		var edge_f := lerpf(fa, fb, 0.30)
		var e_l := start_l.lerp(end_l, edge_f)
		var e_r := start_r.lerp(end_r, edge_f)
		var el_top := Vector3(e_l.x, y_top + 0.008, e_l.y)
		var er_top := Vector3(e_r.x, y_top + 0.008, e_r.y)

		var nose_out := Vector3(riser_n.x * 0.03, 0.0, riser_n.z * 0.03)
		var nl_top := rl_top + nose_out + Vector3(0.0, 0.008, 0.0)
		var nr_top := rr_top + nose_out + Vector3(0.0, 0.008, 0.0)
		var nr_bot := rr_top + nose_out + Vector3(0.0, -0.055, 0.0)
		var nl_bot := rl_top + nose_out + Vector3(0.0, -0.055, 0.0)
		_add_quad_visual(st, el_top, er_top, nr_top, nl_top, Vector3.UP, Color(1.0, 1.0, 1.0, 1.0))
		_add_quad_visual(st, nl_top, nr_top, nr_bot, nl_bot, riser_n, Color(0.92, 1.0, 1.0, 1.0))

		var tl_back := Vector3(b_l.x, y_top, b_l.y)
		var tr_back := Vector3(b_r.x, y_top, b_r.y)
		_add_quad_visual(st, tl_back, tr_back, er_top, el_top, Vector3.UP, Color(0.96, 0.0, 1.0, 1.0))

		if not left_is_ramp and y_top > cheek_bot_l + 0.04:
			_add_quad_visual(
				st,
				Vector3(b_l.x, y_top, b_l.y),
				Vector3(a_l.x, y_top, a_l.y),
				Vector3(a_l.x, cheek_bot_l, a_l.y),
				Vector3(b_l.x, cheek_bot_l, b_l.y),
				left_n,
				Color(0.88, 0.0, 0.0, 1.0)
			)
		if not right_is_ramp and y_top > cheek_bot_r + 0.04:
			_add_quad_visual(
				st,
				Vector3(a_r.x, y_top, a_r.y),
				Vector3(b_r.x, y_top, b_r.y),
				Vector3(b_r.x, cheek_bot_r, b_r.y),
				Vector3(a_r.x, cheek_bot_r, a_r.y),
				right_n,
				Color(0.88, 0.0, 0.0, 1.0)
			)

	# Va chạm hông bậc thang nếu bên cạnh thấp hơn
	var sides := [
		{"dc": 0, "dr": 1, "p0": p_sw, "p1": p_se, "y0": info.y_sw, "y1": info.y_se},
		{"dc": 0, "dr": -1, "p0": p_ne, "p1": p_nw, "y0": info.y_ne, "y1": info.y_nw},
		{"dc": 1, "dr": 0, "p0": p_se, "p1": p_ne, "y0": info.y_se, "y1": info.y_ne},
		{"dc": -1, "dr": 0, "p0": p_nw, "p1": p_sw, "y0": info.y_nw, "y1": info.y_sw},
	]
	for s in sides:
		var nc: int = c + s.dc
		var nr: int = r + s.dr
		if _in_bounds(nc, nr) and _cell_type[_idx(nc, nr)] == CELL_RAMP:
			continue
		var ny := _neighbor_ground_y(nc, nr)
		if maxf(s.y0, s.y1) > ny + 0.05:
			_add_quad_col(
				col_faces,
				Vector3(s.p0.x, s.y0, s.p0.y),
				Vector3(s.p1.x, s.y1, s.p1.y),
				Vector3(s.p1.x, minf(s.y1, ny), s.p1.y),
				Vector3(s.p0.x, minf(s.y0, ny), s.p0.y)
			)


func is_edge_passable(c1: int, r1: int, c2: int, r2: int) -> bool:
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
	if t1 == CELL_WATER or t2 == CELL_WATER:
		return false

	# Cầu đá vòm: thông suốt bên trong cầu và chỉ mở lối ra/vào hai đầu cầu với đất tầng 0
	if t1 == CELL_BRIDGE and t2 == CELL_BRIDGE:
		return true
	if t1 == CELL_BRIDGE or t2 == CELL_BRIDGE:
		var bidx := i1 if t1 == CELL_BRIDGE else i2
		var oidx := i2 if t1 == CELL_BRIDGE else i1
		var oct := _cell_type[oidx]
		if not _is_flat_land(oct) or _cell_height[oidx] != 0:
			return false
		var binfo: Dictionary = _bridge_info[bidx]
		if binfo.axis_x:
			return dc != 0
		return dr != 0

	if t1 != CELL_RAMP and t2 != CELL_RAMP:
		return _cell_height[i1] == _cell_height[i2]

	if t1 == CELL_RAMP and t2 == CELL_RAMP:
		var e1 := _ramp_shared_edge_heights(_ramp_info[i2], dc, dr)
		var e2 := _ramp_shared_edge_heights(_ramp_info[i1], -dc, -dr)
		return absf(e1.x - e2.y) <= 0.05 and absf(e1.y - e2.x) <= 0.05

	var ramp_idx := i1 if t1 == CELL_RAMP else i2
	var land_idx := i2 if t1 == CELL_RAMP else i1
	var dir_to_land := Vector2i(dc, dr) if t1 == CELL_RAMP else Vector2i(-dc, -dr)
	var rinfo: Dictionary = _ramp_info[ramp_idx]
	var climb := Vector2i(rinfo.dir_x, rinfo.dir_z)
	if dir_to_land != climb and dir_to_land != -climb:
		return false
	var land_y := _height_to_y(_cell_height[land_idx])
	var ep := _ramp_shared_edge_heights(rinfo, -dir_to_land.x, -dir_to_land.y)
	return absf(ep.x - land_y) <= 0.05 and absf(ep.y - land_y) <= 0.05


func _edge_needs_wall(c1: int, r1: int, c2: int, r2: int) -> bool:
	var w1 := _in_bounds(c1, r1) and _cell_type[_idx(c1, r1)] != CELL_WATER
	var w2 := _in_bounds(c2, r2) and _cell_type[_idx(c2, r2)] != CELL_WATER
	if not w1 and not w2:
		return false
	return not is_edge_passable(c1, r1, c2, r2)


func _build_invisible_wall_boxes() -> void:
	for child in _walls_body.get_children():
		_walls_body.remove_child(child)
		child.queue_free()

	# Tường vô hình thuần CollisionShape3D (không mesh, không đổ bóng) chặn kín mọi mép rơi/bờ sông/lan can
	const WALL_THICK: float = 0.24
	var y_bot := water_level - 2.0
	var y_top := 4.8
	var wall_h := y_top - y_bot
	var wall_cy := (y_bot + y_top) * 0.5
	var box_idx := 0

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


func _add_quad_visual(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, normal: Vector3, color: Color) -> void:
	for v in [v0, v1, v2, v0, v2, v3]:
		st.set_normal(normal)
		st.set_color(color)
		st.add_vertex(v)


func _add_tri_visual(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, normal: Vector3, color: Color) -> void:
	for v in [v0, v1, v2]:
		st.set_normal(normal)
		st.set_color(color)
		st.add_vertex(v)


func _add_quad_col(faces: PackedVector3Array, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3) -> void:
	faces.append(v0)
	faces.append(v1)
	faces.append(v2)
	faces.append(v0)
	faces.append(v2)
	faces.append(v3)


# ------------------------------------------------------------------------------
# 4. API TRA CỨU ĐỊA HÌNH (tương thích check_map.gd)
# ------------------------------------------------------------------------------
func has_terrain_data() -> bool:
	return grid_w > 0 and grid_h > 0 and _cell_type.size() == grid_w * grid_h


func get_cell_coords(world_x: float, world_z: float) -> Vector2i:
	return Vector2i(
		int(floor((world_x - origin_x) / cell_size)),
		int(floor((world_z - origin_z) / cell_size))
	)


func get_cell_height_at_grid(c: int, r: int) -> int:
	if not _in_bounds(c, r):
		return -99
	return _cell_height[_idx(c, r)]


func get_cell_type_at_grid(c: int, r: int) -> int:
	if not _in_bounds(c, r):
		return CELL_WATER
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
	if ct == CELL_WATER:
		return -999.0
	if ct == CELL_BRIDGE and _bridge_info.has(idx):
		var binfo: Dictionary = _bridge_info[idx]
		var u := 0.5
		if binfo.axis_x:
			u = clampf((world_x - binfo.min_x) / maxf(binfo.max_x - binfo.min_x, 0.01), 0.0, 1.0)
		else:
			u = clampf((world_z - binfo.min_z) / maxf(binfo.max_z - binfo.min_z, 0.01), 0.0, 1.0)
		return bridge_arch_rise * sin(u * PI)
	if ct == CELL_RAMP and _ramp_info.has(idx):
		var info: Dictionary = _ramp_info[idx]
		var u := clampf(fx - float(c), 0.0, 1.0)
		var v := clampf(fz - float(r), 0.0, 1.0)
		return lerpf(lerpf(info.y_nw, info.y_ne, u), lerpf(info.y_sw, info.y_se, u), v)
	return _height_to_y(_cell_height[idx])
