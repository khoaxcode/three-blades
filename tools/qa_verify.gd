extends SceneTree

# Automated QA verification harness for Aurelith (Godot 4.8 HD-2D).
# Supports both headless (walkability only) and windowed (walkability + 1920x1080 FPS + shimmer capture).
#
# Examples:
#   Headless walkability:
#     Godot_v4.8-stable_win64_console.exe --headless --path "." --script res://tools/qa_verify.gd -- --scene=res://scenes/main.tscn
#   Windowed full QA (120 FPS frames + anti-shimmer pair):
#     Godot_v4.8-stable_win64_console.exe --path "." --windowed --resolution 1920x1080 --script res://tools/qa_verify.gd -- --scene=res://scenes/main.tscn --fps-frames=120 --shimmer-check

const TARGET_SIZE := Vector2i(1920, 1080)
const PLAYER_RADIUS: float = 0.34
const PLAYER_HEIGHT: float = 1.55
const MAX_CLIMB_SLOPE_TAN: float = 1.28 # ~52°
const MIN_TARGET_FPS: float = 60.0
const WARMUP_FRAMES: int = 20
const SHIMMER_SHIFT_X: float = 0.18
const SHIMMER_SETTLE_FRAMES: int = 15

const DIRS_4: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
]

var _scene_path: String = "res://scenes/main.tscn"
var _fps_frames: int = 120
var _shimmer_check: bool = false
var _shimmer_a_path: String = "docs/progress/qa_shimmer_a.png"
var _shimmer_b_path: String = "docs/progress/qa_shimmer_b.png"
var _walk_only: bool = false

var _is_headless: bool = false
var _capture_viewport: SubViewport = null
var _root_scene: Node = null


func _initialize() -> void:
	_parse_args()
	_is_headless = DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("--headless")
	print("[QA] Starting verification | scene=%s | headless=%s | fps_frames=%d | shimmer=%s" % [
		_scene_path, str(_is_headless), _fps_frames, str(_shimmer_check)
	])
	if not _setup_scene():
		quit(1)
		return
	call_deferred("_run_all")


func _parse_args() -> void:
	var uargs := OS.get_cmdline_user_args()
	for arg in uargs:
		if arg.begins_with("--scene="):
			_scene_path = arg.substr(8)
		elif arg.begins_with("--fps-frames="):
			_fps_frames = maxi(10, int(arg.substr(13)))
		elif arg == "--shimmer-check":
			_shimmer_check = true
		elif arg.begins_with("--shimmer-a="):
			_shimmer_a_path = arg.substr(12)
		elif arg.begins_with("--shimmer-b="):
			_shimmer_b_path = arg.substr(12)
		elif arg == "--walk-only":
			_walk_only = true


func _setup_scene() -> bool:
	var packed := load(_scene_path) as PackedScene
	if not packed:
		printerr("[QA] FAIL: Could not load scene: ", _scene_path)
		return false

	_root_scene = packed.instantiate()
	if not _root_scene:
		printerr("[QA] FAIL: Could not instantiate scene: ", _scene_path)
		return false

	if _is_headless:
		root.add_child(_root_scene)
		return true

	# Windowed mode: mirror tools/capture.gd using a dedicated 1920x1080 SubViewport
	var win_size := DisplayServer.window_get_size()
	if win_size.x < 640 or win_size.y < 360:
		DisplayServer.window_set_size(Vector2i(1280, 720))

	_capture_viewport = SubViewport.new()
	_capture_viewport.name = "QACaptureViewport"
	_capture_viewport.size = TARGET_SIZE
	_capture_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_capture_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_capture_viewport.handle_input_locally = true
	_capture_viewport.own_world_3d = true

	var msaa_val: int = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 2))
	_capture_viewport.msaa_3d = msaa_val as Viewport.MSAA
	var screen_aa: int = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/screen_space_aa", 0))
	_capture_viewport.screen_space_aa = screen_aa as Viewport.ScreenSpaceAA
	var use_taa: bool = bool(ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_taa", false))
	_capture_viewport.use_taa = use_taa
	var use_debanding: bool = bool(ProjectSettings.get_setting("rendering/anti_aliasing/quality/use_debanding", false))
	_capture_viewport.use_debanding = use_debanding
	var shadow_size: int = int(ProjectSettings.get_setting("rendering/lights_and_shadows/positional_shadow/atlas_size", 4096))
	_capture_viewport.positional_shadow_atlas_size = shadow_size

	var container := SubViewportContainer.new()
	container.name = "QACaptureContainer"
	container.stretch = false
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.add_child(_capture_viewport)
	root.add_child(container)

	_capture_viewport.add_child(_root_scene)
	return true


func _run_all() -> void:
	# Allow terrain build, collision shapes, and physics world to settle.
	for _i in range(4):
		await physics_frame

	var overall_ok := true

	var terrain := _root_scene.get_node_or_null("Terrain")
	var player := _root_scene.get_node_or_null("Player") as CharacterBody3D
	var cam := _root_scene.get_node_or_null("Camera3D") as Camera3D
	if not terrain or not player:
		printerr("[QA] FAIL: Missing Terrain or Player node in ", _scene_path)
		quit(1)
		return

	var spawn_pos: Vector3 = player.global_position
	var cam_spawn_pos: Vector3 = cam.global_position if cam else Vector3.ZERO

	# 1. Automated Physics3D Full-Path Walkability
	var walk_ok := await _run_walkability_check(terrain, player, spawn_pos)
	if not walk_ok:
		overall_ok = false

	# Reset player and camera back to camp spawn cleanly before rendering benchmarks.
	player.global_position = spawn_pos
	player.velocity = Vector3.ZERO
	player.set_physics_process(true)
	if player.has_method("return_to_camp"):
		player.call("return_to_camp")
	if cam:
		if cam.has_method("_apply_active_camera"):
			cam.call("_apply_active_camera", true)
		else:
			cam.global_position = cam_spawn_pos
	for _i in range(2):
		await physics_frame

	# 2. 1920x1080 FPS & Frame-Time Measurement (non-headless only)
	if not _is_headless and not _walk_only:
		var fps_ok := await _run_fps_benchmark()
		if not fps_ok:
			overall_ok = false
	else:
		print("[QA] FPS benchmark skipped (headless=%s, walk_only=%s)" % [str(_is_headless), str(_walk_only)])

	# 3. Anti-Shimmer Frame Pair Capture (non-headless + --shimmer-check)
	if _shimmer_check:
		if not _is_headless:
			var shimmer_ok := await _run_shimmer_capture(player, cam)
			if not shimmer_ok:
				overall_ok = false
		else:
			print("[QA] Shimmer capture skipped (headless mode)")

	print("[QA] RESULT: %s" % ("PASS" if overall_ok else "FAIL"))
	quit(0 if overall_ok else 1)


# ------------------------------------------------------------------------------
# 1. AUTOMATED FULL-PATH WALKABILITY (REAL CharacterBody3D + Physics3D)
# ------------------------------------------------------------------------------
func _run_walkability_check(terrain: Node, player: CharacterBody3D, spawn_pos: Vector3) -> bool:
	print("[QA] --- Walkability Check ---")
	if not terrain.has_method("is_edge_passable") or not terrain.has_method("get_cell_coords"):
		printerr("[QA] FAIL: Terrain node missing expected grid API (is_edge_passable / get_cell_coords)")
		return false

	var sea_level_val: Variant = terrain.get("sea_level")
	var sea_level: float = float(sea_level_val) if sea_level_val != null else -1.5

	var gw: int = int(terrain.get("grid_w"))
	var gh: int = int(terrain.get("grid_h"))
	var cell_size: float = float(terrain.get("cell_size"))
	var origin_x: float = float(terrain.get("origin_x"))
	var origin_z: float = float(terrain.get("origin_z"))

	var spawn_cell: Vector2i = terrain.get_cell_coords(spawn_pos.x, spawn_pos.z)
	var max_map_tier := _find_max_map_tier(terrain, gw, gh)

	# Build cardinal grid-reachable set via BFS using terrain.is_edge_passable
	var grid_reachable := _bfs_grid_reachable(terrain, spawn_cell)
	var reachable_count := grid_reachable.size()

	# Build physics-clear walkable graph (excludes cells overlapped by static props/landmarks)
	var world_3d: World3D = player.get_world_3d()
	if not world_3d:
		printerr("[QA] FAIL: No World3D available for physics queries")
		return false
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = PLAYER_RADIUS
	capsule.height = PLAYER_HEIGHT
	var exclude: Array[RID] = [player.get_rid()]

	var phys_clear := {}
	for cell in grid_reachable.keys():
		if cell == spawn_cell:
			phys_clear[cell] = true
			continue
		var p := _cell_world_center(origin_x, origin_z, cell_size, cell)
		var y: float = terrain.get_ground_height(p.x, p.y)
		if y <= -100.0:
			continue
		if _is_cell_clear(space, capsule, exclude, p, y):
			phys_clear[cell] = true

	var phys_reachable := _bfs_physics_reachable(terrain, space, capsule, exclude, origin_x, origin_z, cell_size, spawn_cell, phys_clear)
	var phys_reach_cells: Dictionary = phys_reachable.cells
	var adj: Dictionary = phys_reachable.adj

	var max_grid_tier := -1
	for cell in grid_reachable.keys():
		max_grid_tier = maxi(max_grid_tier, int(terrain.get_cell_height_at_grid(cell.x, cell.y)))
	var max_phys_tier := -1
	for cell in phys_reach_cells.keys():
		max_phys_tier = maxi(max_phys_tier, int(terrain.get_cell_height_at_grid(cell.x, cell.y)))

	print("[QA] Grid: %dx%d | spawn_cell=%s pos=(%.2f, %.2f, %.2f) | sea_level=%.2f" % [
		gw, gh, str(spawn_cell), spawn_pos.x, spawn_pos.y, spawn_pos.z, sea_level
	])
	print("[QA] reachable_cells=%d (phys_clear_reachable=%d) | max_map_tier=%d | max_grid_reachable_tier=%d | max_phys_reachable_tier=%d" % [
		reachable_count, phys_reach_cells.size(), max_map_tier, max_grid_tier, max_phys_tier
	])

	if max_map_tier > max_grid_tier:
		print("[QA] WARN: Highest map tier (%d) is NOT grid-reachable from Camp Spawn (max grid reachable tier=%d)" % [
			max_map_tier, max_grid_tier
		])
	elif max_grid_tier > max_phys_tier:
		print("[QA] WARN: Tier %d is grid-reachable but blocked by physics obstacles (max physics tier=%d)" % [
			max_grid_tier, max_phys_tier
		])

	# Discover route targets:
	#   a) Lowest / leftmost camp path point
	#   b) Titan terrace (nearest reachable cell to Landmarks/TitanHead)
	#   c) Highest reachable terrain tier (Temple Sanctuary plateau, if present)
	#   d) Return back to Camp Spawn
	var targets: Array[Dictionary] = []

	var left_path_cell := _pick_lowest_leftmost_path(terrain, phys_reach_cells, spawn_cell)
	targets.append({"label": "leftmost_camp_path", "cell": left_path_cell})

	var titan_node := _root_scene.get_node_or_null("Landmarks/TitanHead") as Node3D
	if titan_node:
		var titan_cell := _pick_nearest_cell(origin_x, origin_z, cell_size, phys_reach_cells, Vector2(titan_node.global_position.x, titan_node.global_position.z))
		targets.append({"label": "titan_terrace", "cell": titan_cell})
	else:
		# Fallback for non-titan scenes (e.g. market.tscn): pick farthest walkable cell from spawn
		var far_cell := _pick_farthest_cell(phys_reach_cells, spawn_cell)
		targets.append({"label": "farthest_reachable", "cell": far_cell})

	if max_phys_tier > 0:
		var high_cell := _pick_highest_tier_cell(terrain, phys_reach_cells, max_phys_tier, spawn_cell)
		targets.append({"label": "highest_tier_%d" % max_phys_tier, "cell": high_cell})

	targets.append({"label": "camp_spawn_return", "cell": spawn_cell})

	# Build full waypoint chain using A* on the physics-clear graph
	var full_legs: Array[Dictionary] = []
	var total_waypoints := 0
	var cur_cell := spawn_cell
	for t in targets:
		var dest: Vector2i = t.cell
		if dest == cur_cell:
			full_legs.append({"label": t.label, "cell": dest, "path": [dest]})
			total_waypoints += 1
			continue
		var path := _astar_path(adj, cur_cell, dest)
		if path.is_empty():
			printerr("[QA] FAIL: No physics-clear A* path from %s to %s (%s)" % [str(cur_cell), str(dest), t.label])
			print("[QA] path_waypoints_passed=0 | total_waypoints=%d" % total_waypoints)
			return false
		# Exclude starting cell except when it's the final explicit waypoint
		var leg_wps: Array[Vector2i] = []
		for i in range(1, path.size()):
			leg_wps.append(path[i])
		full_legs.append({"label": t.label, "cell": dest, "path": leg_wps})
		total_waypoints += leg_wps.size()
		cur_cell = dest

	# Print planned route summary
	var leg_summary: PackedStringArray = []
	for leg in full_legs:
		var c: Vector2i = leg.cell
		var h: int = int(terrain.get_cell_height_at_grid(c.x, c.y))
		leg_summary.append("%s@(%d,%d,t%d,wps=%d)" % [leg.label, c.x, c.y, h, leg.path.size()])
	print("[QA] Route: %s" % " -> ".join(leg_summary))

	# Drive the real CharacterBody3D along every waypoint using physics ticks
	var move_speed: float = 5.0
	var speed_prop: Variant = player.get("speed")
	if speed_prop != null and float(speed_prop) > 0.5:
		move_speed = float(speed_prop)

	var was_physics_active := player.is_physics_processing()
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO

	var waypoints_passed := 0
	var legs_passed := 0
	var max_tier_reached := int(terrain.get_cell_height_at_grid(spawn_cell.x, spawn_cell.y))
	var walk_ok := true
	var fell_below_sea := false

	for leg in full_legs:
		var label: String = leg.label
		var wps: Array[Vector2i] = leg.path
		var leg_ok := true
		var leg_start_pos := player.global_position

		for i in range(wps.size()):
			var wp_cell: Vector2i = wps[i]
			var is_last := (i == wps.size() - 1)
			var wp_world_2d := spawn_pos if (is_last and label == "camp_spawn_return") else Vector3(
				origin_x + (float(wp_cell.x) + 0.5) * cell_size,
				0.0,
				origin_z + (float(wp_cell.y) + 0.5) * cell_size
			)
			var target_xz := Vector2(wp_world_2d.x, wp_world_2d.z)
			var arrive_r := 0.36 if is_last else 0.42
			var step_res := await _drive_player_to(player, terrain, target_xz, move_speed, arrive_r, sea_level, 4.5)
			max_tier_reached = maxi(max_tier_reached, int(step_res.max_tier))
			if step_res.fell:
				fell_below_sea = true
				leg_ok = false
				printerr("[QA] FAIL: Player fell below sea_level (%.2f) on leg '%s' at waypoint %s pos=%s" % [
					sea_level, label, str(wp_cell), str(player.global_position)
				])
				break
			if not step_res.reached:
				leg_ok = false
				printerr("[QA] FAIL: Player stuck/timed out on leg '%s' heading to %s (%s) from pos=%s" % [
					label, str(wp_cell), step_res.reason, str(player.global_position)
				])
				break
			waypoints_passed += 1

		var dist_covered := Vector2(leg_start_pos.x, leg_start_pos.z).distance_to(Vector2(player.global_position.x, player.global_position.z))
		var end_cell: Vector2i = terrain.get_cell_coords(player.global_position.x, player.global_position.z)
		var end_tier: int = int(terrain.get_cell_height_at_grid(end_cell.x, end_cell.y))
		if leg_ok:
			legs_passed += 1
			print("[QA]   Leg PASS: %-20s -> cell=%s tier=%d pos=(%.2f, %.2f, %.2f) disp=%.1fm" % [
				label, str(end_cell), end_tier,
				player.global_position.x, player.global_position.y, player.global_position.z, dist_covered
			])
		else:
			walk_ok = false
			break

	player.velocity = Vector3.ZERO
	player.set_physics_process(was_physics_active)

	print("[QA] reachable_cells=%d" % reachable_count)
	print("[QA] max_tier_reached=%d" % max_tier_reached)
	print("[QA] path_waypoints_passed=%d" % waypoints_passed)
	print("[QA] total_waypoints=%d" % total_waypoints)
	print("[QA] legs_passed=%d/%d | fell_below_sea=%s" % [legs_passed, full_legs.size(), str(fell_below_sea)])

	return walk_ok


func _drive_player_to(
	player: CharacterBody3D,
	terrain: Node,
	target_xz: Vector2,
	move_speed: float,
	arrive_radius: float,
	sea_level: float,
	timeout_s: float
) -> Dictionary:
	var max_tier := -1
	var elapsed := 0.0
	var stall_timer := 0.0
	var last_anchor := Vector2(player.global_position.x, player.global_position.z)

	while elapsed < timeout_s:
		await physics_frame
		var dt: float = player.get_physics_process_delta_time()
		if dt <= 0.0:
			dt = 1.0 / 60.0
		elapsed += dt

		var p := player.global_position
		var cur_cell: Vector2i = terrain.get_cell_coords(p.x, p.z)
		max_tier = maxi(max_tier, int(terrain.get_cell_height_at_grid(cur_cell.x, cur_cell.y)))

		if p.y < sea_level:
			return {"reached": false, "fell": true, "reason": "fell_below_sea", "max_tier": max_tier}

		var cur_xz := Vector2(p.x, p.z)
		var to_target := target_xz - cur_xz
		if to_target.length() <= arrive_radius:
			return {"reached": true, "fell": false, "reason": "ok", "max_tier": max_tier}

		var dir := to_target.normalized()
		if not player.is_on_floor():
			player.velocity += player.get_gravity() * dt
		player.velocity.x = dir.x * move_speed
		player.velocity.z = dir.y * move_speed
		if player.has_method("_update_animation"):
			player.call("_update_animation", dir)
		player.move_and_slide()

		# Stuck detection window (1.1 s)
		stall_timer += dt
		if stall_timer >= 1.1:
			var moved := Vector2(player.global_position.x, player.global_position.z).distance_to(last_anchor)
			if moved < 0.14:
				return {"reached": false, "fell": false, "reason": "stuck (moved %.3fm in %.1fs)" % [moved, stall_timer], "max_tier": max_tier}
			last_anchor = Vector2(player.global_position.x, player.global_position.z)
			stall_timer = 0.0

	return {"reached": false, "fell": false, "reason": "timeout (%.1fs)" % timeout_s, "max_tier": max_tier}


func _find_max_map_tier(terrain: Node, gw: int, gh: int) -> int:
	var sea_type: int = int(terrain.get("CELL_SEA")) if terrain.get("CELL_SEA") != null else 0
	var max_t := -1
	for r in range(gh):
		for c in range(gw):
			if terrain.has_method("get_cell_type_at_grid"):
				if int(terrain.get_cell_type_at_grid(c, r)) == sea_type:
					continue
			var h := int(terrain.get_cell_height_at_grid(c, r))
			if h > max_t:
				max_t = h
	return max_t


func _bfs_grid_reachable(terrain: Node, start: Vector2i) -> Dictionary:
	var reached := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in DIRS_4:
			var nxt := cur + d
			if reached.has(nxt):
				continue
			if terrain.is_edge_passable(cur.x, cur.y, nxt.x, nxt.y):
				reached[nxt] = true
				queue.append(nxt)
	return reached


func _bfs_physics_reachable(
	terrain: Node,
	space: PhysicsDirectSpaceState3D,
	capsule: CapsuleShape3D,
	exclude: Array[RID],
	origin_x: float,
	origin_z: float,
	cell_size: float,
	start: Vector2i,
	phys_clear: Dictionary
) -> Dictionary:
	var reached := {start: true}
	var adj := {}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var p_cur := _cell_world_center(origin_x, origin_z, cell_size, cur)
		var y_cur: float = terrain.get_ground_height(p_cur.x, p_cur.y)
		if y_cur <= -100.0:
			continue
		for d in DIRS_4:
			var nxt := cur + d
			if not phys_clear.has(nxt):
				continue
			if not terrain.is_edge_passable(cur.x, cur.y, nxt.x, nxt.y):
				continue
			var p_nxt := _cell_world_center(origin_x, origin_z, cell_size, nxt)
			var y_nxt: float = terrain.get_ground_height(p_nxt.x, p_nxt.y)
			if y_nxt <= -100.0:
				continue
			if not _can_capsule_move(terrain, space, capsule, exclude, p_cur, y_cur, p_nxt, y_nxt):
				continue
			if not adj.has(cur):
				adj[cur] = []
			adj[cur].append(nxt)
			if not reached.has(nxt):
				reached[nxt] = true
				queue.append(nxt)
	return {"cells": reached, "adj": adj}


func _is_cell_clear(
	space: PhysicsDirectSpaceState3D,
	capsule: CapsuleShape3D,
	exclude: Array[RID],
	p: Vector2,
	y: float
) -> bool:
	var half_h := PLAYER_HEIGHT * 0.5 + 0.14
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.transform = Transform3D(Basis.IDENTITY, Vector3(p.x, y + half_h, p.y))
	q.exclude = exclude
	return space.intersect_shape(q, 1).is_empty()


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
	var dy := y_to - y_from
	if dy > horiz_dist * MAX_CLIMB_SLOPE_TAN + 0.08:
		return false

	var p_mid := (p_from + p_to) * 0.5
	var y_mid := (y_from + y_to) * 0.5
	var sampled_mid: float = terrain.get_ground_height(p_mid.x, p_mid.y)
	if sampled_mid > -100.0 and sampled_mid >= minf(y_from, y_to) - 0.05 and sampled_mid <= maxf(y_from, y_to) + 0.05:
		y_mid = sampled_mid

	var half_h := PLAYER_HEIGHT * 0.5 + 0.14
	var a := Vector3(p_from.x, y_from + half_h, p_from.y)
	var m := Vector3(p_mid.x, y_mid + half_h, p_mid.y)
	var b := Vector3(p_to.x, y_to + half_h, p_to.y)

	return _sweep_segment(space, capsule, exclude, a, m) and _sweep_segment(space, capsule, exclude, m, b)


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


func _cell_world_center(origin_x: float, origin_z: float, cell_size: float, cell: Vector2i) -> Vector2:
	return Vector2(
		origin_x + (float(cell.x) + 0.5) * cell_size,
		origin_z + (float(cell.y) + 0.5) * cell_size
	)


func _pick_lowest_leftmost_path(terrain: Node, cells: Dictionary, fallback: Vector2i) -> Vector2i:
	var path_type: int = int(terrain.get("CELL_PATH")) if terrain.get("CELL_PATH") != null else 2
	var has_type_api := terrain.has_method("get_cell_type_at_grid")
	var best_path := fallback
	var found_path := false
	var best_path_h := 9999
	var best_path_x := 9999
	var best_path_y := -9999

	var best_any := fallback
	var best_any_h := 9999
	var best_any_x := 9999
	var best_any_y := -9999

	for cell in cells.keys():
		var h: int = int(terrain.get_cell_height_at_grid(cell.x, cell.y))
		var is_path := has_type_api and int(terrain.get_cell_type_at_grid(cell.x, cell.y)) == path_type
		if is_path:
			if (not found_path) or h < best_path_h or (h == best_path_h and (cell.x < best_path_x or (cell.x == best_path_x and cell.y > best_path_y))):
				found_path = true
				best_path = cell
				best_path_h = h
				best_path_x = cell.x
				best_path_y = cell.y
		if h < best_any_h or (h == best_any_h and (cell.x < best_any_x or (cell.x == best_any_x and cell.y > best_any_y))):
			best_any = cell
			best_any_h = h
			best_any_x = cell.x
			best_any_y = cell.y

	return best_path if found_path else best_any


func _pick_nearest_cell(origin_x: float, origin_z: float, cell_size: float, cells: Dictionary, target_xz: Vector2) -> Vector2i:
	var best := Vector2i.ZERO
	var best_d := 1e18
	for cell in cells.keys():
		var p := _cell_world_center(origin_x, origin_z, cell_size, cell)
		var d := p.distance_squared_to(target_xz)
		if d < best_d:
			best_d = d
			best = cell
	return best


func _pick_farthest_cell(cells: Dictionary, from_cell: Vector2i) -> Vector2i:
	var best := from_cell
	var best_d := -1
	for cell in cells.keys():
		var d := absi(cell.x - from_cell.x) + absi(cell.y - from_cell.y)
		if d > best_d:
			best_d = d
			best = cell
	return best


func _pick_highest_tier_cell(terrain: Node, cells: Dictionary, tier: int, spawn_cell: Vector2i) -> Vector2i:
	var sum_x := 0.0
	var sum_y := 0.0
	var tier_cells: Array[Vector2i] = []
	for cell in cells.keys():
		if int(terrain.get_cell_height_at_grid(cell.x, cell.y)) == tier:
			tier_cells.append(cell)
			sum_x += float(cell.x)
			sum_y += float(cell.y)
	if tier_cells.is_empty():
		return spawn_cell
	# Pick cell nearest the centroid of the highest reachable plateau
	var cx := sum_x / float(tier_cells.size())
	var cy := sum_y / float(tier_cells.size())
	var best := tier_cells[0]
	var best_d := 1e18
	for cell in tier_cells:
		var dx := float(cell.x) - cx
		var dy := float(cell.y) - cy
		var d := dx * dx + dy * dy
		if d < best_d:
			best_d = d
			best = cell
	return best


func _astar_path(adj: Dictionary, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var open: Array[Vector2i] = [start]
	var in_open := {start: true}
	var came_from := {}
	var g_score := {start: 0}
	var f_score := {start: absi(goal.x - start.x) + absi(goal.y - start.y)}

	while not open.is_empty():
		var best_idx := 0
		var best_f: int = f_score.get(open[0], 99999999)
		for i in range(1, open.size()):
			var f: int = f_score.get(open[i], 99999999)
			if f < best_f:
				best_f = f
				best_idx = i
		var cur: Vector2i = open[best_idx]
		if cur == goal:
			var rev: Array[Vector2i] = []
			var node: Vector2i = cur
			while node != start:
				rev.append(node)
				node = came_from[node]
			rev.append(start)
			rev.reverse()
			return rev
		open.remove_at(best_idx)
		in_open.erase(cur)
		if not adj.has(cur):
			continue
		for nxt in adj[cur]:
			var tentative_g: int = g_score[cur] + 1
			if tentative_g < int(g_score.get(nxt, 99999999)):
				came_from[nxt] = cur
				g_score[nxt] = tentative_g
				f_score[nxt] = tentative_g + absi(goal.x - nxt.x) + absi(goal.y - nxt.y)
				if not in_open.has(nxt):
					open.append(nxt)
					in_open[nxt] = true
	return []


# ------------------------------------------------------------------------------
# 2. 1920x1080 FPS & FRAME-TIME BENCHMARK
# ------------------------------------------------------------------------------
func _run_fps_benchmark() -> bool:
	print("[QA] --- FPS Benchmark (%dx%d SubViewport, warmup=%d, sample=%d frames) ---" % [
		TARGET_SIZE.x, TARGET_SIZE.y, WARMUP_FRAMES, _fps_frames
	])
	var prev_vsync := DisplayServer.window_get_vsync_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	for _i in range(WARMUP_FRAMES):
		await process_frame

	var frame_ms: Array[float] = []
	frame_ms.resize(_fps_frames)
	var prev_us := Time.get_ticks_usec()
	for i in range(_fps_frames):
		await process_frame
		var now_us := Time.get_ticks_usec()
		frame_ms[i] = float(now_us - prev_us) / 1000.0
		prev_us = now_us

	DisplayServer.window_set_vsync_mode(prev_vsync)

	var total_ms := 0.0
	for ms in frame_ms:
		total_ms += ms
	var avg_ms := total_ms / float(_fps_frames)
	var avg_fps := 1000.0 / avg_ms if avg_ms > 0.0001 else 0.0

	var sorted := frame_ms.duplicate()
	sorted.sort()
	var mid := sorted.size() / 2
	var median_ms: float = sorted[mid] if (sorted.size() % 2 == 1) else (sorted[mid - 1] + sorted[mid]) * 0.5
	var worst_count := maxi(1, int(ceil(float(sorted.size()) * 0.01)))
	var worst_sum := 0.0
	for i in range(sorted.size() - worst_count, sorted.size()):
		worst_sum += sorted[i]
	var worst_1pct_ms := worst_sum / float(worst_count)
	var one_pct_low_fps := 1000.0 / worst_1pct_ms if worst_1pct_ms > 0.0001 else 0.0
	var max_ms: float = sorted[sorted.size() - 1]
	var min_ms: float = sorted[0]

	var fps_pass := avg_fps >= MIN_TARGET_FPS
	print("[QA] avg_fps=%.2f (target >= %.0f) | avg_ms=%.2f | median_ms=%.2f | 1%%_low_fps=%.2f (worst_1%%_ms=%.2f) | min_ms=%.2f | max_ms=%.2f | status=%s" % [
		avg_fps, MIN_TARGET_FPS, avg_ms, median_ms, one_pct_low_fps, worst_1pct_ms, min_ms, max_ms,
		"PASS" if fps_pass else "FAIL"
	])
	return fps_pass


# ------------------------------------------------------------------------------
# 3. ANTI-SHIMMER FRAME PAIR CAPTURE
# ------------------------------------------------------------------------------
func _run_shimmer_capture(player: CharacterBody3D, cam: Camera3D) -> bool:
	print("[QA] --- Anti-Shimmer Capture ---")
	if not _capture_viewport:
		printerr("[QA] FAIL: No SubViewport for shimmer capture")
		return false

	var base_player_pos := player.global_position
	var base_cam_pos := cam.global_position if cam else Vector3.ZERO

	# Frame A (settle briefly)
	for _i in range(4):
		await process_frame
	if not await _save_viewport_png(_shimmer_a_path):
		return false

	# Shift player slightly (+0.18m X) and wait 15 rendered frames
	player.global_position = base_player_pos + Vector3(SHIMMER_SHIFT_X, 0.0, 0.0)
	for _i in range(SHIMMER_SETTLE_FRAMES):
		await process_frame
	var actual_cam_dx := (cam.global_position.x - base_cam_pos.x) if cam else 0.0

	if not await _save_viewport_png(_shimmer_b_path):
		player.global_position = base_player_pos
		return false

	print("[QA] Shimmer pair captured | player_dx=+%.3fm | cam_dx=%+.3fm | frames=%d | a=%s | b=%s" % [
		SHIMMER_SHIFT_X, actual_cam_dx, SHIMMER_SETTLE_FRAMES, _shimmer_a_path, _shimmer_b_path
	])
	player.global_position = base_player_pos
	return true


func _save_viewport_png(rel_path: String) -> bool:
	await RenderingServer.frame_post_draw
	var img := _capture_viewport.get_texture().get_image()
	if not img or img.is_empty():
		printerr("[QA] FAIL: Captured image is empty for ", rel_path)
		return false
	if img.get_size() != TARGET_SIZE:
		img.resize(TARGET_SIZE.x, TARGET_SIZE.y, Image.INTERPOLATE_LANCZOS)

	var abs_out := rel_path
	if abs_out.begins_with("res://") or abs_out.begins_with("user://"):
		abs_out = ProjectSettings.globalize_path(abs_out)
	elif not abs_out.is_absolute_path():
		abs_out = ProjectSettings.globalize_path("res://" + abs_out)

	var parent_dir := abs_out.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		printerr("[QA] FAIL: Could not create dir ", parent_dir, " err=", mk_err)
		return false

	var err := img.save_png(abs_out)
	if err != OK:
		printerr("[QA] FAIL: Could not save PNG ", abs_out, " err=", err)
		return false
	print("[QA] Saved %dx%d -> %s" % [img.get_width(), img.get_height(), abs_out])
	return true
