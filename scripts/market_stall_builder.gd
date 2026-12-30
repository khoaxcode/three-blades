@tool
class_name MarketStallBuilder
extends Node3D

# Sạp chợ 3D low-poly dùng texture pixel art: khung gỗ, quầy ván, mái vải sọc rung nấc pixel và hàng hóa bày đầy trên/quanh sạp.

enum AwningColor {
	RED = 0,
	GREEN = 1,
	YELLOW = 2,
}

enum GoodsPreset {
	PRODUCE = 0,
	BAKERY = 1,
	FISHMONGER = 2,
	FRUIT_POTTERY = 3,
}

const GOODS_DIR := "res://assets/sprites/market/"
const NATURE_DIR := "res://assets/sprites/nature/"
const MAT_DIR := "res://scenes/village/"

@export_range(2.0, 3.6, 0.1) var stall_width: float = 2.7:
	set(v):
		stall_width = v
		_request_rebuild()

@export_range(1.2, 2.0, 0.05) var stall_depth: float = 1.45:
	set(v):
		stall_depth = v
		_request_rebuild()

@export var awning_color: AwningColor = AwningColor.RED:
	set(v):
		awning_color = v
		_request_rebuild()

@export var goods_preset: GoodsPreset = GoodsPreset.PRODUCE:
	set(v):
		goods_preset = v
		_request_rebuild()

@export var add_side_clutter: bool = true:
	set(v):
		add_side_clutter = v
		_request_rebuild()

@export var add_lantern: bool = false:
	set(v):
		add_lantern = v
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(v):
		if v:
			rebuild_now = false
			_request_rebuild()


func _ready() -> void:
	rebuild_stall()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_stall()


func rebuild_stall() -> void:
	var old := get_node_or_null("GeneratedStall")
	if old:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = "GeneratedStall"
	add_child(root)

	var mat_frame := load(MAT_DIR + "mat_village_wood.tres") as Material
	var mat_counter := load(MAT_DIR + "mat_village_wood_prop.tres") as Material
	var cloth_path := MAT_DIR + "mat_cloth_red.tres"
	if awning_color == AwningColor.GREEN:
		cloth_path = MAT_DIR + "mat_cloth_green.tres"
	elif awning_color == AwningColor.YELLOW:
		cloth_path = MAT_DIR + "mat_cloth_yellow.tres"
	var mat_cloth := load(cloth_path) as Material

	var hw := stall_width * 0.5
	var hd := stall_depth * 0.5
	var post_h_back := 3.04
	var post_h_front := 2.70
	var counter_h := 0.88

	# 1. Va chạm hộp đặc gọn quanh thân quầy (nhân vật đi sát sạp không kẹt)
	var body := StaticBody3D.new()
	body.name = "StallCollision"
	root.add_child(body)
	var col := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(stall_width + 0.16, 2.2, stall_depth + 0.18)
	col.shape = cbox
	col.position = Vector3(0.0, 1.1, 0.0)
	body.add_child(col)

	# 2. Khung cột gỗ 4 góc + xà ngang + giằng chéo
	_add_box(root, Vector3(0.12, post_h_back, 0.12), Vector3(-hw + 0.08, post_h_back * 0.5, -hd + 0.08), mat_frame)
	_add_box(root, Vector3(0.12, post_h_back, 0.12), Vector3(hw - 0.08, post_h_back * 0.5, -hd + 0.08), mat_frame)
	_add_box(root, Vector3(0.12, post_h_front, 0.12), Vector3(-hw + 0.08, post_h_front * 0.5, hd - 0.08), mat_frame)
	_add_box(root, Vector3(0.12, post_h_front, 0.12), Vector3(hw - 0.08, post_h_front * 0.5, hd - 0.08), mat_frame)

	# Xà đỡ mái trước/sau và thanh mái nghiêng hai bên
	_add_box(root, Vector3(stall_width + 0.22, 0.10, 0.10), Vector3(0.0, post_h_back - 0.04, -hd + 0.08), mat_frame)
	_add_box(root, Vector3(stall_width + 0.22, 0.10, 0.10), Vector3(0.0, post_h_front - 0.04, hd - 0.08), mat_frame)
	var slope_angle := atan2(post_h_back - post_h_front, stall_depth)
	var rafter_len := sqrt((post_h_back - post_h_front) * (post_h_back - post_h_front) + stall_depth * stall_depth) + 0.45
	var rafter_y := (post_h_back + post_h_front) * 0.5
	for sx in [-hw + 0.08, hw - 0.08]:
		var rafter := _add_box(root, Vector3(0.09, 0.09, rafter_len), Vector3(sx, rafter_y, 0.04), mat_frame)
		rafter.rotation.x = slope_angle

	# Thanh trang trí mặt trước và khung quầy gỗ
	_add_box(root, Vector3(stall_width + 0.10, 0.10, stall_depth * 0.72), Vector3(0.0, counter_h, 0.12), mat_counter)
	_add_box(root, Vector3(stall_width - 0.12, counter_h - 0.06, 0.12), Vector3(0.0, (counter_h - 0.06) * 0.5, hd - 0.14), mat_counter)
	# Mặt ván gỗ hông quầy & kệ dưới
	_add_box(root, Vector3(0.10, counter_h - 0.06, stall_depth * 0.64), Vector3(-hw + 0.10, (counter_h - 0.06) * 0.5, 0.12), mat_frame)
	_add_box(root, Vector3(0.10, counter_h - 0.06, stall_depth * 0.64), Vector3(hw - 0.10, (counter_h - 0.06) * 0.5, 0.12), mat_frame)
	_add_box(root, Vector3(stall_width - 0.18, 0.07, stall_depth * 0.58), Vector3(0.0, 0.34, 0.08), mat_frame)

	# 3. Mái vải sọc chia lưới để phấp phới giật từng nấc pixel (gồm mặt dốc + diềm rũ phía trước)
	_build_striped_awning(root, stall_width + 0.30, stall_depth + 0.28, post_h_back + 0.04, post_h_front - 0.04, mat_cloth)

	# 4. Bày hàng hóa trên mặt quầy và xung quanh sạp theo preset
	_populate_goods(root, hw, hd, counter_h)

	if add_lantern:
		_add_stall_lantern(root, hw - 0.25, post_h_front - 0.26, hd - 0.04)


func _build_striped_awning(parent: Node, w: float, d: float, y_back: float, y_front: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var nx := 10
	var nz := 4
	var x0 := -w * 0.5
	var z_back := -d * 0.46
	var z_front := d * 0.54

	# Phần mái dốc chính
	for iz in range(nz):
		var v0 := float(iz) / float(nz)
		var v1 := float(iz + 1) / float(nz)
		var zb := lerpf(z_back, z_front, v0)
		var zf := lerpf(z_back, z_front, v1)
		# Độ võng nhẹ giữa bạt vải cho dáng tự nhiên
		var sag0 := sin(v0 * PI) * 0.06
		var sag1 := sin(v1 * PI) * 0.06
		var yb := lerpf(y_back, y_front, v0) - sag0
		var yf := lerpf(y_back, y_front, v1) - sag1
		# Trọng số rung: 0 tại 2 xà đỡ, rung vừa ở giữa bạt và rung rõ ở mép đua ra trước
		var fw0 := clampf(sin(v0 * PI) * 0.45 + maxf(0.0, v0 - 0.75) * 1.4, 0.0, 0.65)
		var fw1 := clampf(sin(v1 * PI) * 0.45 + maxf(0.0, v1 - 0.75) * 1.4, 0.0, 0.65)

		for ix in range(nx):
			var u0 := float(ix) / float(nx)
			var u1 := float(ix + 1) / float(nx)
			var xl := x0 + u0 * w
			var xr := x0 + u1 * w
			var p00 := Vector3(xl, yb, zb)
			var p10 := Vector3(xr, yb, zb)
			var p11 := Vector3(xr, yf, zf)
			var p01 := Vector3(xl, yf, zf)
			var n := (p01 - p00).cross(p10 - p00).normalized()
			if n.y < 0.0:
				n = -n
			_emit_cloth_quad(st, p00, p10, p11, p01, Vector2(u0, v0 * 0.82), Vector2(u1, v0 * 0.82), Vector2(u1, v1 * 0.82), Vector2(u0, v1 * 0.82), n, fw0, fw1)

	# Diềm vải rũ phía trước mặt sạp (phấp phới rõ nhất, gọn để lộ đầy hàng hóa và người bán hàng)
	var val_drop := 0.15
	for ix in range(nx):
		var u0 := float(ix) / float(nx)
		var u1 := float(ix + 1) / float(nx)
		var xl := x0 + u0 * w
		var xr := x0 + u1 * w
		# Lượn sóng nhẹ chân diềm theo từng ô sọc
		var dip0 := 0.04 if (ix % 2 == 0) else 0.0
		var dip1 := 0.04 if ((ix + 1) % 2 == 0) else 0.0
		var p00 := Vector3(xl, y_front, z_front)
		var p10 := Vector3(xr, y_front, z_front)
		var p11 := Vector3(xr, y_front - val_drop - dip1, z_front + 0.02)
		var p01 := Vector3(xl, y_front - val_drop - dip0, z_front + 0.02)
		_emit_cloth_quad(st, p00, p10, p11, p01, Vector2(u0, 0.82), Vector2(u1, 0.82), Vector2(u1, 1.0), Vector2(u0, 1.0), Vector3(0.0, 0.0, 1.0), 0.35, 1.0)

	var mi := MeshInstance3D.new()
	mi.name = "AwningCloth"
	var mesh := st.commit()
	if mat:
		mesh.surface_set_material(0, mat)
	mi.mesh = mesh
	parent.add_child(mi)


func _emit_cloth_quad(
	st: SurfaceTool,
	p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3,
	uv00: Vector2, uv10: Vector2, uv11: Vector2, uv01: Vector2,
	n: Vector3, fw_top: float, fw_bot: float
) -> void:
	var ct := Color(fw_top, 0.0, 0.0, 1.0)
	var cb := Color(fw_bot, 0.0, 0.0, 1.0)
	var verts := [p00, p10, p11, p00, p11, p01]
	var uvs := [uv00, uv10, uv11, uv00, uv11, uv01]
	var cols := [ct, ct, cb, ct, cb, cb]
	for i in range(6):
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.set_color(cols[i])
		st.add_vertex(verts[i])


func _populate_goods(parent: Node, hw: float, hd: float, counter_h: float) -> void:
	var y_top := counter_h + 0.04
	var z_cnt := 0.26

	match goods_preset:
		GoodsPreset.PRODUCE:
			_add_good(parent, GOODS_DIR + "goods_veggies.png", Vector3(-hw * 0.56, y_top, z_cnt - 0.05), 0.92)
			_add_good(parent, GOODS_DIR + "goods_fruit.png", Vector3(0.0, y_top, z_cnt + 0.06), 0.90)
			_add_good(parent, GOODS_DIR + "goods_veggies.png", Vector3(hw * 0.56, y_top, z_cnt - 0.03), 0.86)
			if add_side_clutter:
				_add_good(parent, GOODS_DIR + "goods_sacks.png", Vector3(-hw - 0.34, 0.0, hd * 0.15), 0.96)
				_add_good(parent, GOODS_DIR + "goods_veggies.png", Vector3(hw - 0.35, 0.0, hd + 0.36), 0.82)
				_add_good(parent, NATURE_DIR + "flower_yellow.png", Vector3(-hw + 0.35, 0.0, hd + 0.34), 0.88)
		GoodsPreset.BAKERY:
			_add_good(parent, GOODS_DIR + "goods_bread.png", Vector3(-hw * 0.52, y_top, z_cnt), 0.96)
			_add_good(parent, GOODS_DIR + "goods_bread.png", Vector3(0.12, y_top, z_cnt + 0.06), 0.88)
			_add_good(parent, GOODS_DIR + "goods_pots.png", Vector3(hw * 0.58, y_top, z_cnt - 0.06), 0.78)
			if add_side_clutter:
				_add_good(parent, GOODS_DIR + "goods_sacks.png", Vector3(hw + 0.36, 0.0, hd * 0.1), 1.0)
				_add_good(parent, GOODS_DIR + "goods_sacks.png", Vector3(-hw + 0.32, 0.0, hd + 0.34), 0.82)
		GoodsPreset.FISHMONGER:
			_add_good(parent, GOODS_DIR + "goods_fish.png", Vector3(-hw * 0.48, y_top, z_cnt + 0.04), 0.96)
			_add_good(parent, GOODS_DIR + "goods_fish.png", Vector3(hw * 0.38, y_top, z_cnt - 0.02), 0.92)
			if add_side_clutter:
				_add_good(parent, GOODS_DIR + "goods_pots.png", Vector3(-hw - 0.32, 0.0, hd * 0.25), 0.92)
				_add_good(parent, GOODS_DIR + "goods_fish.png", Vector3(0.1, 0.0, hd + 0.34), 0.88)
				_add_good(parent, GOODS_DIR + "goods_sacks.png", Vector3(hw + 0.34, 0.0, hd * 0.15), 0.88)
		GoodsPreset.FRUIT_POTTERY:
			_add_good(parent, GOODS_DIR + "goods_fruit.png", Vector3(-hw * 0.54, y_top, z_cnt + 0.04), 0.94)
			_add_good(parent, GOODS_DIR + "goods_pots.png", Vector3(0.06, y_top, z_cnt - 0.04), 0.84)
			_add_good(parent, GOODS_DIR + "goods_fruit.png", Vector3(hw * 0.56, y_top, z_cnt + 0.06), 0.86)
			if add_side_clutter:
				_add_good(parent, GOODS_DIR + "goods_pots.png", Vector3(-hw - 0.32, 0.0, hd * 0.22), 0.96)
				_add_good(parent, NATURE_DIR + "flower_red.png", Vector3(-hw + 0.42, 0.0, hd + 0.32), 0.95)
				_add_good(parent, NATURE_DIR + "flower_daisies.png", Vector3(hw - 0.38, 0.0, hd + 0.34), 0.92)


func _add_good(parent: Node, tex_path: String, pos: Vector3, scale_mult: float = 1.0) -> void:
	var tex := load(tex_path) as Texture2D
	if not tex:
		return
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.pixel_size = 0.03125 * scale_mult
	spr.offset = Vector2(0.0, float(tex.get_height()) * 0.5)
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = true
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	spr.modulate = Color(1.06, 1.06, 1.06, 1.0)
	spr.position = pos
	parent.add_child(spr)


func _add_stall_lantern(parent: Node, x: float, y: float, z: float) -> void:
	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.16, 0.15, 0.17, 1.0)
	mat_iron.roughness = 1.0
	mat_iron.metallic_specular = 0.0

	var mat_glow := StandardMaterial3D.new()
	mat_glow.albedo_color = Color(0.98, 0.82, 0.48, 1.0)
	mat_glow.emission_enabled = true
	mat_glow.emission = Color(1.0, 0.70, 0.28, 1.0)
	mat_glow.emission_energy_multiplier = 1.5
	mat_glow.roughness = 1.0

	_add_box(parent, Vector3(0.18, 0.04, 0.18), Vector3(x, y + 0.12, z), mat_iron)
	_add_box(parent, Vector3(0.18, 0.04, 0.18), Vector3(x, y - 0.12, z), mat_iron)
	var g := _add_box(parent, Vector3(0.13, 0.20, 0.13), Vector3(x, y, z), mat_glow)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var light := OmniLight3D.new()
	light.position = Vector3(x, y - 0.04, z + 0.18)
	light.light_color = Color(1.0, 0.70, 0.32, 1.0)
	light.light_energy = 1.15
	light.omni_range = 3.8
	light.omni_attenuation = 1.8
	parent.add_child(light)


func _add_box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi
