extends SceneTree

# Kiểm tra bản đồ bằng flood-fill (lưới + va chạm 3D thực tế):
# Báo cáo mọi vị trí người chơi có thể đi vào nhưng không thể quay ra trại, rãnh hẹp < 3 ô, hoặc khe hở va chạm.
# Chạy bằng: Godot_v4.8-stable_win64_console.exe --headless --path "." --script res://tools/check_map.gd

const PLAYER_RADIUS: float = 0.35
const PLAYER_HEIGHT: float = 1.60
const MAX_CLIMB_SLOPE_TAN: float = 1.28 # ~52°

var _root_node: Node3D
var _ticks: int = 0


func _initialize() -> void:
	var scene_path := "res://scenes/main.tscn"
	var uargs := OS.get_cmdline_user_args()
	if uargs.size() > 0 and not uargs[0].is_empty():
		scene_path = uargs[0]
	var packed := load(scene_path) as PackedScene
	if not packed:
		printerr("[CHECK_MAP] Không tải được ", scene_path)
		quit(1)
		return
	print("[CHECK_MAP] Kiểm tra bản đồ: ", scene_path)
	_root_node = packed.instantiate() as Node3D
	root.add_child(_root_node)


func _physics_process(_delta: float) -> bool:
	_ticks += 1
	if _ticks < 3:
		return false
	var exit_code := _run_all_checks()
	quit(exit_code)
	return true


func _run_all_checks() -> int:
	var terrain := _root_node.get_node_or_null("Terrain")
	var player := _root_node.get_node_or_null("Player") as CharacterBody3D
	if not terrain or not player:
		printerr("[CHECK_MAP] Thiếu node Terrain hoặc Player trong main.tscn")
		return 1

	var gw: int = terrain.grid_w
	var gh: int = terrain.grid_h
	var spawn_cell: Vector2i = terrain.get_cell_coords(player.global_position.x, player.global_position.z)
	print("[CHECK_MAP] Lưới %dx%d | Xuất phát trại: cell=%s pos=%s" % [gw, gh, str(spawn_cell), str(player.global_position)])

	# 1. Flood-fill trên đồ thị lưới (kiểm tra tính thông suốt & quay về giữa các tầng)
	var grid_reach := _grid_flood_fill(terrain, spawn_cell)
	var grid_traps: Array[Vector2i] = []
	for cell in grid_reach.keys():
		if not grid_reach[cell]:
			grid_traps.append(cell)

	# 2. Kiểm tra rãnh hẹp < 3 ô trong toàn bộ vùng người chơi đi tới được
	var narrow_trenches := _find_narrow_trenches(terrain, grid_reach)

	# 3. Flood-fill bằng va chạm Physics3D thật (gồm địa hình, tường vô hình và toàn bộ props)
	var space_state := _root_node.get_world_3d().direct_space_state
	var phys_res := _physics_flood_fill(terrain, player, space_state, spawn_cell)
	var phys_traps: Array[Vector2i] = phys_res.traps
	var leaks: Array[String] = phys_res.leaks

	# 4. Thống kê các tầng người chơi đi tới được
	var tiers_hit := {}
	for cell in phys_res.reachable.keys():
		var h: int = terrain.get_cell_height_at_grid(cell.x, cell.y)
		tiers_hit[h] = tiers_hit.get(h, 0) + 1

	print("[CHECK_MAP] Ô đi tới được (lưới): %d | (va chạm 3D): %d | Phân bố tầng: %s" % [
		grid_reach.size(), phys_res.reachable.size(), str(tiers_hit)
	])

	var ok := true

	if not narrow_trenches.is_empty():
		ok = false
		printerr("[CHECK_MAP] PHÁT HIỆN %d Ô NẰM TRONG RÃNH HẸP < 3 Ô:" % narrow_trenches.size())
		for c in narrow_trenches:
			printerr("  - cell (%d, %d) world (%.1f, %.1f) height=%d" % [
				c.x, c.y,
				terrain.origin_x + (float(c.x) + 0.5) * terrain.cell_size,
				terrain.origin_z + (float(c.y) + 0.5) * terrain.cell_size,
				terrain.get_cell_height_at_grid(c.x, c.y)
			])

	if not grid_traps.is_empty():
		ok = false
		printerr("[CHECK_MAP] PHÁT HIỆN %d Ô KẸT (LƯỚI) - ĐI VÀO ĐƯỢC NHƯNG KHÔNG RA ĐƯỢC:" % grid_traps.size())
		for c in grid_traps:
			printerr("  - cell (%d, %d)" % [c.x, c.y])

	if not phys_traps.is_empty():
		ok = false
		printerr("[CHECK_MAP] PHÁT HIỆN %d Ô KẸT (VA CHẠM 3D) - ĐI VÀO ĐƯỢC NHƯNG KHÔNG QUAY VỀ TRẠI ĐƯỢC:" % phys_traps.size())
		for c in phys_traps:
			printerr("  - cell (%d, %d) world (%.1f, %.1f)" % [
				c.x, c.y,
				terrain.origin_x + (float(c.x) + 0.5) * terrain.cell_size,
				terrain.origin_z + (float(c.y) + 0.5) * terrain.cell_size
			])

	if not leaks.is_empty():
		ok = false
		printerr("[CHECK_MAP] PHÁT HIỆN %d KHE HỞ VA CHẠM QUA MÉP CHÊNH ĐỘ CAO:" % leaks.size())
		for msg in leaks:
			printerr("  - %s" % msg)

	if ok:
		print("[CHECK_MAP] ĐẠT! Không có rãnh hẹp < 3 ô, không có khe hở va chạm, mọi ô đi vào được đều quay về trại an toàn.")
		return 0
	return 1


func _grid_flood_fill(terrain: Node, start: Vector2i) -> Dictionary:
	# Trả về Dict[Vector2i -> bool]: khóa là ô đi tới được, giá trị true nếu quay ngược được về start
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var reachable := {}
	var queue: Array[Vector2i] = [start]
	reachable[start] = false

	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in dirs:
			var nxt := cur + d
			if reachable.has(nxt):
				continue
			if terrain.is_edge_passable(cur.x, cur.y, nxt.x, nxt.y):
				reachable[nxt] = false
				queue.append(nxt)

	# Reverse BFS về start
	var rqueue: Array[Vector2i] = [start]
	reachable[start] = true
	while not rqueue.is_empty():
		var cur: Vector2i = rqueue.pop_front()
		for d in dirs:
			var prev := cur + d
			if not reachable.has(prev) or reachable[prev]:
				continue
			if terrain.is_edge_passable(prev.x, prev.y, cur.x, cur.y):
				reachable[prev] = true
				rqueue.append(prev)

	return reachable


func _find_narrow_trenches(terrain: Node, reachable: Dictionary) -> Array[Vector2i]:
	# Báo các ô phẳng (không phải cầu thang R) nằm trong rãnh hẹp < 3 ô bị kẹp hai bên bởi vách/biển
	var trenches: Array[Vector2i] = []
	for cell in reachable.keys():
		var ct: int = terrain.get_cell_type_at_grid(cell.x, cell.y)
		if ct == terrain.CELL_RAMP:
			continue

		# Kiểm tra bề ngang theo trục X
		var xl: int = cell.x
		while terrain.is_edge_passable(xl, cell.y, xl - 1, cell.y):
			xl -= 1
		var xr: int = cell.x
		while terrain.is_edge_passable(xr, cell.y, xr + 1, cell.y):
			xr += 1
		var span_x := xr - xl + 1

		# Kiểm tra bề ngang theo trục Z
		var zt: int = cell.y
		while terrain.is_edge_passable(cell.x, zt, cell.x, zt - 1):
			zt -= 1
		var zb: int = cell.y
		while terrain.is_edge_passable(cell.x, zb, cell.x, zb + 1):
			zb += 1
		var span_z := zb - zt + 1

		# Bị kẹp hẹp < 3 ô theo trục X (cả hai bên đều là vách/biển) hoặc theo trục Z
		if span_x < 3 or span_z < 3:
			trenches.append(cell)

	return trenches


func _physics_flood_fill(
	terrain: Node,
	player: CharacterBody3D,
	space: PhysicsDirectSpaceState3D,
	start: Vector2i
) -> Dictionary:
	var capsule := CapsuleShape3D.new()
	capsule.radius = PLAYER_RADIUS
	capsule.height = PLAYER_HEIGHT
	var exclude: Array[RID] = [player.get_rid()]

	var dirs8: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
	]

	var adj := {}
	var rev_adj := {}
	var reachable := {}
	var leaks: Array[String] = []

	var queue: Array[Vector2i] = [start]
	reachable[start] = true

	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var p_cur := _cell_world_center(terrain, cur)
		var y_cur: float = terrain.get_ground_height(p_cur.x, p_cur.y)
		if y_cur < -100.0:
			continue

		for d in dirs8:
			var nxt := cur + d
			if nxt.x < 0 or nxt.x >= terrain.grid_w or nxt.y < 0 or nxt.y >= terrain.grid_h:
				continue
			var p_nxt := _cell_world_center(terrain, nxt)
			var y_nxt: float = terrain.get_ground_height(p_nxt.x, p_nxt.y)

			var can_go := _can_capsule_move(terrain, space, capsule, exclude, p_cur, y_cur, p_nxt, y_nxt)
			var is_cardinal := absi(d.x) + absi(d.y) == 1

			# Kiểm tra rò rỉ va chạm qua cạnh bị chặn (chênh độ cao hoặc ra biển)
			if is_cardinal and can_go and not terrain.is_edge_passable(cur.x, cur.y, nxt.x, nxt.y):
				leaks.append("Rò va chạm từ (%d,%d) y=%.1f -> (%d,%d) y=%.1f" % [
					cur.x, cur.y, y_cur, nxt.x, nxt.y, y_nxt
				])

			if can_go and y_nxt > -100.0:
				if not adj.has(cur):
					adj[cur] = []
				adj[cur].append(nxt)
				if not rev_adj.has(nxt):
					rev_adj[nxt] = []
				rev_adj[nxt].append(cur)
				if not reachable.has(nxt):
					reachable[nxt] = true
					queue.append(nxt)

	# Reverse BFS trên đồ thị va chạm 3D thực tế để tìm mọi ô không quay về trại được
	var can_return := {}
	var rqueue: Array[Vector2i] = [start]
	can_return[start] = true
	while not rqueue.is_empty():
		var cur: Vector2i = rqueue.pop_front()
		if not rev_adj.has(cur):
			continue
		for prev in rev_adj[cur]:
			if not can_return.has(prev):
				can_return[prev] = true
				rqueue.append(prev)

	var traps: Array[Vector2i] = []
	for cell in reachable.keys():
		if not can_return.has(cell):
			traps.append(cell)

	return {"reachable": reachable, "traps": traps, "leaks": leaks}


func _cell_world_center(terrain: Node, cell: Vector2i) -> Vector2:
	return Vector2(
		terrain.origin_x + (float(cell.x) + 0.5) * terrain.cell_size,
		terrain.origin_z + (float(cell.y) + 0.5) * terrain.cell_size
	)


func _can_capsule_move(
	terrain: Node,
	space: PhysicsDirectSpaceState3D,
	capsule: CapsuleShape3D,
	exclude: Array[RID],
	p_from: Vector2,
	y_from: float,
	p_to: Vector2,
	y_to: float
) -> bool:
	var horiz_dist := p_from.distance_to(p_to)
	var dy := (y_to - y_from) if y_to > -100.0 else 0.0
	# Không thể leo tường thẳng đứng lớn hơn độ dốc cho phép
	if dy > horiz_dist * MAX_CLIMB_SLOPE_TAN + 0.08:
		return false

	# Quét theo 2 đoạn qua trung điểm cạnh (theo sát bề mặt khi qua đỉnh bậc cầu thang)
	var p_mid := (p_from + p_to) * 0.5
	var y_mid := y_from
	if y_to > -100.0:
		var sampled_mid: float = terrain.get_ground_height(p_mid.x, p_mid.y)
		if sampled_mid > -100.0 and sampled_mid >= minf(y_from, y_to) - 0.05 and sampled_mid <= maxf(y_from, y_to) + 0.05:
			y_mid = sampled_mid
		elif dy >= 0.0:
			y_mid = (y_from + y_to) * 0.5

	# Nếu đi xuống/rơi xuống hoặc ra biển, giữ độ cao hiện tại để xem tường vô hình có chặn không
	var target_y := y_to if (y_to > -100.0 and dy >= 0.0) else y_from
	var mid_y := y_mid if (y_to > -100.0 and dy >= 0.0) else y_from
	var half_h := PLAYER_HEIGHT * 0.5 + 0.12

	var a := Vector3(p_from.x, y_from + half_h, p_from.y)
	var m := Vector3(p_mid.x, mid_y + half_h, p_mid.y)
	var b := Vector3(p_to.x, target_y + half_h, p_to.y)

	if not _sweep_segment(space, capsule, exclude, a, m):
		return false
	if not _sweep_segment(space, capsule, exclude, m, b):
		return false

	# Kiểm tra điểm đích có đứng lọt không bị kẹt trong prop không (nếu là đất liền)
	if y_to > -100.0:
		var stand_q := PhysicsShapeQueryParameters3D.new()
		stand_q.shape = capsule
		stand_q.transform = Transform3D(Basis.IDENTITY, Vector3(p_to.x, y_to + half_h, p_to.y))
		stand_q.exclude = exclude
		var overlaps := space.intersect_shape(stand_q, 1)
		if not overlaps.is_empty():
			return false
	return true


func _sweep_segment(
	space: PhysicsDirectSpaceState3D,
	capsule: CapsuleShape3D,
	exclude: Array[RID],
	from_pos: Vector3,
	to_pos: Vector3
) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.transform = Transform3D(Basis.IDENTITY, from_pos)
	q.motion = to_pos - from_pos
	q.exclude = exclude
	var hit := space.cast_motion(q)
	return hit.size() >= 2 and hit[0] >= 0.92
