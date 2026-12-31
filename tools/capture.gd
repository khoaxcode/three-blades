extends SceneTree

# Captures a 1920x1080 screenshot of main.tscn (or another scene) from the start position.
# Run non-headless so Forward+ rendering, volumetric fog, shadows, glow, and shaders execute fully:
#   Godot_v4.8-stable_win64_console.exe --path "." --windowed --resolution 1920x1080 --script res://tools/capture.gd -- --out=docs/progress/round_00_baseline.png

const TARGET_SIZE := Vector2i(1920, 1080)

var _out_path: String = "docs/progress/capture.png"
var _scene_path: String = "res://scenes/main.tscn"
var _wait_frames: int = 36
var _camera_mode: String = "default"
var _capture_viewport: SubViewport = null
var _root_scene: Node = null


func _initialize() -> void:
	_parse_args()
	_setup_scene()
	call_deferred("_run_capture")


func _parse_args() -> void:
	var uargs := OS.get_cmdline_user_args()
	for arg in uargs:
		if arg.begins_with("--out="):
			_out_path = arg.substr(6)
		elif arg.begins_with("--scene="):
			_scene_path = arg.substr(8)
		elif arg.begins_with("--frames="):
			_wait_frames = maxi(4, int(arg.substr(9)))
		elif arg.begins_with("--camera="):
			_camera_mode = arg.substr(9)
		elif not arg.begins_with("--") and _out_path == "docs/progress/capture.png":
			_out_path = arg


func _setup_scene() -> void:
	var packed := load(_scene_path) as PackedScene
	if not packed:
		printerr("[CAPTURE] Failed to load scene: ", _scene_path)
		quit(1)
		return

	# Ensure the main window is non-headless and alive, and render the scene inside
	# a dedicated 1920x1080 SubViewport so the output is ALWAYS exact 1920x1080
	# regardless of Windows display resolution or DPI scaling.
	var win_size := DisplayServer.window_get_size()
	if win_size.x < 640 or win_size.y < 360:
		DisplayServer.window_set_size(Vector2i(1280, 720))

	_capture_viewport = SubViewport.new()
	_capture_viewport.name = "CaptureViewport"
	_capture_viewport.size = TARGET_SIZE
	_capture_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_capture_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_capture_viewport.handle_input_locally = true
	_capture_viewport.own_world_3d = true

	# Mirror project rendering settings onto the SubViewport so anti-aliasing and shadows match the live game.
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
	container.name = "CaptureContainer"
	container.stretch = false
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.add_child(_capture_viewport)
	root.add_child(container)

	_root_scene = packed.instantiate()
	_capture_viewport.add_child(_root_scene)


func _run_capture() -> void:
	# Optionally toggle camera mode if requested (for verifying C-key legacy camera)
	if _camera_mode == "legacy":
		var cam := _root_scene.get_node_or_null("Camera3D")
		if cam and cam.has_method("set_camera_mode"):
			cam.call("set_camera_mode", true)

	# Wait enough rendered frames for terrain build, shaders, volumetric fog, SSAO/SSIL/SDFGI, and particles to settle.
	for _i in range(_wait_frames):
		await process_frame

	await RenderingServer.frame_post_draw

	var img := _capture_viewport.get_texture().get_image()
	if not img or img.is_empty():
		printerr("[CAPTURE] Captured image is empty.")
		quit(2)
		return

	if img.get_size() != TARGET_SIZE:
		img.resize(TARGET_SIZE.x, TARGET_SIZE.y, Image.INTERPOLATE_LANCZOS)

	var abs_out := _out_path
	if abs_out.begins_with("res://") or abs_out.begins_with("user://"):
		abs_out = ProjectSettings.globalize_path(abs_out)
	elif not abs_out.is_absolute_path():
		abs_out = ProjectSettings.globalize_path("res://" + abs_out)

	var parent_dir := abs_out.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(parent_dir)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		printerr("[CAPTURE] Could not create output directory: ", parent_dir, " err=", mk_err)
		quit(3)
		return

	var save_err := img.save_png(abs_out)
	if save_err != OK:
		printerr("[CAPTURE] Failed to save PNG: ", abs_out, " err=", save_err)
		quit(4)
		return

	print("[CAPTURE] Saved %dx%d -> %s (frames=%d, camera=%s)" % [
		img.get_width(), img.get_height(), abs_out, _wait_frames, _camera_mode
	])
	quit(0)
