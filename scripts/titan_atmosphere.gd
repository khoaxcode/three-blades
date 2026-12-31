@tool
extends Node

# Controller for Titan's Rest Pass 1 visual pipeline:
# - Loads custom 32x32x32 3D color-grading LUT PNG into an ImageTexture3D and binds it to WorldEnvironment
# - Exposes @export tuning knobs for LUT, tilt-shift post-process, cloud shadows, and knight rim light

@export_file("*.png") var lut_strip_path: String = "res://assets/luts/titan_lut.png":
	set(value):
		lut_strip_path = value
		if is_node_ready():
			_apply_lut()

@export var lut_size: int = 32
@export var lut_enabled: bool = true:
	set(value):
		lut_enabled = value
		if is_node_ready():
			_apply_lut()

@export var world_environment_path: NodePath = NodePath("../WorldEnvironment")
@export var post_rect_path: NodePath = NodePath("../VignetteLayer/VignetteRect")

@export_group("Tilt-Shift & Vignette")
@export_range(0.2, 0.85, 0.01) var focus_center_y: float = 0.55:
	set(v):
		focus_center_y = v
		_sync_post_shader()
@export_range(0.05, 0.35, 0.01) var focus_band_half: float = 0.19:
	set(v):
		focus_band_half = v
		_sync_post_shader()
@export_range(0.0, 2.0, 0.05) var far_blur_strength: float = 0.18:
	set(v):
		far_blur_strength = v
		_sync_post_shader()
@export_range(0.0, 2.0, 0.05) var near_blur_strength: float = 1.05:
	set(v):
		near_blur_strength = v
		_sync_post_shader()
@export_range(0.0, 16.0, 0.25) var max_blur_px: float = 3.8:
	set(v):
		max_blur_px = v
		_sync_post_shader()
@export_range(0.0, 0.45, 0.01) var sun_ray_strength: float = 0.065:
	set(v):
		sun_ray_strength = v
		_sync_post_shader()
@export_range(0.0, 1.0, 0.02) var vignette_intensity: float = 0.62:
	set(v):
		vignette_intensity = v
		_sync_post_shader()

var _lut_tex3d: ImageTexture3D = null


func _ready() -> void:
	_apply_lut()
	_sync_post_shader()


func _apply_lut() -> void:
	var we := get_node_or_null(world_environment_path) as WorldEnvironment
	if not we or not we.environment:
		return
	var env := we.environment
	if not lut_enabled or lut_strip_path.is_empty():
		env.adjustment_enabled = false
		return

	var img := _load_lut_image(lut_strip_path)
	if not img or img.is_empty():
		push_warning("TitanAtmosphere: Could not load 3D LUT image from %s" % lut_strip_path)
		return

	var expected_w := lut_size * lut_size
	if img.get_width() != expected_w or img.get_height() != lut_size:
		push_warning("TitanAtmosphere: LUT size mismatch (%dx%d), expected %dx%d" % [
			img.get_width(), img.get_height(), expected_w, lut_size
		])
		return

	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)

	var slices: Array[Image] = []
	slices.resize(lut_size)
	for z in range(lut_size):
		var slice := Image.create(lut_size, lut_size, false, Image.FORMAT_RGB8)
		slice.blit_rect(img, Rect2i(z * lut_size, 0, lut_size, lut_size), Vector2i.ZERO)
		slices[z] = slice

	_lut_tex3d = ImageTexture3D.new()
	var err := _lut_tex3d.create(Image.FORMAT_RGB8, lut_size, lut_size, lut_size, false, slices)
	if err != OK:
		push_warning("TitanAtmosphere: Failed creating ImageTexture3D (err=%d)" % err)
		return

	env.adjustment_enabled = true
	env.adjustment_color_correction = _lut_tex3d


func _load_lut_image(path: String) -> Image:
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var raw := Image.new()
		if raw.load(abs_path) == OK:
			return raw
	var tex := load(path) as Texture2D
	if tex:
		return tex.get_image()
	return null


func _sync_post_shader() -> void:
	if not is_node_ready():
		return
	var rect := get_node_or_null(post_rect_path) as ColorRect
	if not rect:
		return
	var mat := rect.material as ShaderMaterial
	if not mat:
		return
	mat.set_shader_parameter("focus_center_y", focus_center_y)
	mat.set_shader_parameter("focus_band_half", focus_band_half)
	mat.set_shader_parameter("far_blur_strength", far_blur_strength)
	mat.set_shader_parameter("near_blur_strength", near_blur_strength)
	mat.set_shader_parameter("max_blur_px", max_blur_px)
	mat.set_shader_parameter("sun_ray_strength", sun_ray_strength)
	mat.set_shader_parameter("vignette_intensity", vignette_intensity)
