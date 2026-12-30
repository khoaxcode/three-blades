@tool
class_name VillageHouseBuilder
extends Node3D

# Trình dựng nhà làng tham số hóa từ module Quaternius & vật liệu pixel art đã restyle ở corner_test.
# Tỷ lệ mặc định 0.89 cho chiều cao cửa ~2.10 m (khoảng 1.25x chiều cao hiệp sĩ 1.69 m).

enum RoofType {
	GABLE = 0,
	GABLE_DORMER = 1,
	DOUBLE_DORMER = 2,
	CROSS_GABLE = 3,
	AWNING_GABLE = 4,
}

enum DoorStyle {
	ROUND_WOOD = 0,
	ROUND_WINDOW_WOOD = 1,
	ROUND_STONE_ARCH = 2,
}

enum WindowStyle {
	FLAT = 0,
	ARCHED = 1,
}

const MESH_DIR := "res://assets/meshes/village/"
const MAT_DIR := "res://scenes/village/"

@export_range(2, 4, 1) var width_bays: int = 3:
	set(value):
		width_bays = value
		_request_rebuild()

@export_range(2, 3, 1) var depth_bays: int = 2:
	set(value):
		depth_bays = value
		_request_rebuild()

@export_range(1, 2, 1) var floors: int = 2:
	set(value):
		floors = value
		_request_rebuild()

@export var roof_type: RoofType = RoofType.GABLE_DORMER:
	set(value):
		roof_type = value
		_request_rebuild()

@export_range(0, 3, 1) var door_position: int = 1:
	set(value):
		door_position = value
		_request_rebuild()

@export var door_style: DoorStyle = DoorStyle.ROUND_WOOD:
	set(value):
		door_style = value
		_request_rebuild()

@export var window_style: WindowStyle = WindowStyle.FLAT:
	set(value):
		window_style = value
		_request_rebuild()

# 2.36 m (chiều cao cánh cửa gốc) * 0.89 = 2.10 m (~1.25x chiều cao hiển thị 1.69 m của hiệp sĩ)
@export_range(0.55, 1.15, 0.01) var module_scale: float = 0.89:
	set(value):
		module_scale = value
		_request_rebuild()

@export var upper_shutters: bool = true:
	set(value):
		upper_shutters = value
		_request_rebuild()

@export var add_vine: bool = false:
	set(value):
		add_vine = value
		_request_rebuild()

@export var add_lantern: bool = true:
	set(value):
		add_lantern = value
		_request_rebuild()

@export var roof_tint: Color = Color(1.0, 1.0, 1.0, 1.0):
	set(value):
		roof_tint = value
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(value):
		if value:
			rebuild_now = false
			_request_rebuild()

var _scene_cache: Dictionary = {}
var _mat_table: Dictionary = {}
var _mat_wood: Material
var _mat_wood_door: Material
var _mat_plaster: Material
var _mat_roof_runtime: Material
var _mat_lantern_iron: StandardMaterial3D
var _mat_lantern_glow: StandardMaterial3D
var _flicker_script: Script
var _built_root: Node3D


func _ready() -> void:
	rebuild_house()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_house()


func _load_materials() -> void:
	var mat_stone := load(MAT_DIR + "mat_village_stone.tres") as Material
	var mat_brick := load(MAT_DIR + "mat_village_brick.tres") as Material
	var mat_rock_trim := load(MAT_DIR + "mat_village_rock_trim.tres") as Material
	_mat_plaster = load(MAT_DIR + "mat_village_plaster.tres") as Material
	_mat_wood = load(MAT_DIR + "mat_village_wood.tres") as Material
	_mat_wood_door = load(MAT_DIR + "mat_village_wood_door.tres") as Material
	var mat_roof_base := load(MAT_DIR + "mat_village_roof.tres") as Material
	var mat_metal := load(MAT_DIR + "mat_village_metal.tres") as Material
	var mat_vine := load(MAT_DIR + "mat_village_vine.tres") as Material
	var mat_window := load(MAT_DIR + "mat_village_window.tres") as Material
	_flicker_script = load("res://scripts/campfire_flicker.gd") as Script

	if mat_roof_base and roof_tint != Color(1.0, 1.0, 1.0, 1.0):
		var dup := mat_roof_base.duplicate() as ShaderMaterial
		if dup:
			dup.set_shader_parameter("tint", roof_tint)
			_mat_roof_runtime = dup
		else:
			_mat_roof_runtime = mat_roof_base
	else:
		_mat_roof_runtime = mat_roof_base

	_mat_table = {
		"MI_UnevenBrick": mat_stone,
		"MI_Brick": mat_brick,
		"MI_RockTrim": mat_rock_trim,
		"MI_Plaster": _mat_plaster,
		"MI_WoodTrim": _mat_wood,
		"MI_WoodTrim_Wear": _mat_wood_door,
		"MI_RoundTiles": _mat_roof_runtime,
		"MI_MetalOrnaments": mat_metal,
		"MI_Vine": mat_vine,
		"MI_WindowGlass": mat_window,
	}

	if not _mat_lantern_iron:
		_mat_lantern_iron = StandardMaterial3D.new()
		_mat_lantern_iron.albedo_color = Color(0.16, 0.15, 0.17, 1.0)
		_mat_lantern_iron.metallic = 0.0
		_mat_lantern_iron.metallic_specular = 0.0
		_mat_lantern_iron.roughness = 1.0

	if not _mat_lantern_glow:
		_mat_lantern_glow = StandardMaterial3D.new()
		_mat_lantern_glow.albedo_color = Color(0.95, 0.78, 0.44, 1.0)
		_mat_lantern_glow.metallic_specular = 0.0
		_mat_lantern_glow.roughness = 1.0
		_mat_lantern_glow.emission_enabled = true
		_mat_lantern_glow.emission = Color(1.0, 0.68, 0.26, 1.0)
		_mat_lantern_glow.emission_energy_multiplier = 1.45


func _get_packed(filename: String) -> PackedScene:
	if not _scene_cache.has(filename):
		_scene_cache[filename] = load(MESH_DIR + filename) as PackedScene
	return _scene_cache[filename] as PackedScene


func _spawn_part(parent: Node, filename: String, pos: Vector3, rot_y: float = 0.0, scl: Vector3 = Vector3.ONE) -> Node3D:
	var packed := _get_packed(filename)
	if not packed:
		push_warning("VillageHouseBuilder: Không tìm thấy module %s" % filename)
		return null
	var inst := packed.instantiate() as Node3D
	inst.position = pos
	inst.rotation.y = rot_y
	inst.scale = scl
	parent.add_child(inst)
	return inst


func _apply_materials_recursive(node: Node, force_wood_door: bool = false) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var orig := mi.mesh.surface_get_material(s)
				if orig and _mat_table.has(orig.resource_name):
					var m: Material = _mat_table[orig.resource_name]
					if force_wood_door and orig.resource_name == "MI_WoodTrim" and _mat_wood_door:
						m = _mat_wood_door
					if m:
						mi.set_surface_override_material(s, m)
	for child in node.get_children():
		_apply_materials_recursive(child, force_wood_door)


func rebuild_house() -> void:
	_load_materials()

	# Xóa phần dựng cũ (chỉ xóa node GeneratedHouse do script tạo)
	var old := get_node_or_null("GeneratedHouse")
	if old:
		remove_child(old)
		old.queue_free()

	_built_root = Node3D.new()
	_built_root.name = "GeneratedHouse"
	_built_root.scale = Vector3.ONE * module_scale
	add_child(_built_root)

	var w := clampi(width_bays, 2, 4)
	var d := clampi(depth_bays, 2, 3)
	var fl := clampi(floors, 1, 2)
	var door_idx := clampi(door_position, 0, w - 1)
	var hw := float(w)
	var hd := float(d)

	_build_collision(w, d, fl)
	_build_floor1_stone(w, d, door_idx, hw, hd)
	if fl >= 2:
		_build_floor2_plaster(w, d, door_idx, hw, hd)
	_build_roof(w, d, fl, hw, hd)
	if add_lantern:
		_build_door_lantern(-hw + 1.0 + float(door_idx) * 2.0, hd)

	_apply_materials_recursive(_built_root, false)
	# Đảm bảo cánh cửa luôn dùng vật liệu gỗ cửa ấm hơn so với khung gỗ (kể cả Door_1_Round)
	var door_node := _built_root.get_node_or_null("Floor1/DoorLeaf")
	if door_node:
		_apply_materials_recursive(door_node, true)


func _build_collision(w: int, d: int, fl: int) -> void:
	var body := StaticBody3D.new()
	body.name = "HouseCollision"
	_built_root.add_child(body)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var h_col := float(fl) * 3.0 + 1.8
	box.size = Vector3(float(w) * 2.0 + 0.16, h_col, float(d) * 2.0 + 0.16)
	col.shape = box
	col.position = Vector3(0.0, h_col * 0.5, 0.0)
	body.add_child(col)


func _build_floor1_stone(w: int, d: int, door_idx: int, hw: float, hd: float) -> void:
	var f1 := Node3D.new()
	f1.name = "Floor1"
	_built_root.add_child(f1)

	var win_wall := "Wall_UnevenBrick_Window_Wide_Round.gltf" if window_style == WindowStyle.ARCHED else "Wall_UnevenBrick_Window_Wide_Flat.gltf"
	var win_mesh := "Window_Wide_Round1.gltf" if window_style == WindowStyle.ARCHED else "Window_Wide_Flat1.gltf"

	# Mặt tiền (+Z): cửa chính tại door_idx, các ô còn lại đặt cửa sổ trên nền đá
	for i in range(w):
		var bx := -hw + 1.0 + float(i) * 2.0
		var pos := Vector3(bx, 0.0, hd)
		if i == door_idx:
			_spawn_part(f1, "Wall_UnevenBrick_Door_Round.gltf", pos, 0.0)
			var frame_fn := "DoorFrame_Round_Brick.gltf" if door_style == DoorStyle.ROUND_STONE_ARCH else "DoorFrame_Round_WoodDark.gltf"
			_spawn_part(f1, frame_fn, pos, 0.0)
			var door_fn := "Door_1_Round.gltf" if door_style == DoorStyle.ROUND_WINDOW_WOOD else "Door_2_Round.gltf"
			var door := _spawn_part(f1, door_fn, Vector3(bx - 0.515, 0.0, hd + 0.02), 0.0)
			if door:
				door.name = "DoorLeaf"
		else:
			_spawn_part(f1, win_wall, pos, 0.0)
			_spawn_part(f1, win_mesh, pos, 0.0)

	# Mặt sau (-Z): tường đá kín
	for i in range(w):
		var bx := -hw + 1.0 + float(i) * 2.0
		_spawn_part(f1, "Wall_UnevenBrick_Straight.gltf", Vector3(bx, 0.0, -hd), PI)

	# Hai mặt hông (-X và +X): ô phía trước đặt cửa sổ, các ô sau là tường đá
	for j in range(d):
		var bz := -hd + 1.0 + float(j) * 2.0
		var has_win := (j == d - 1)
		if has_win:
			_spawn_part(f1, win_wall, Vector3(-hw, 0.0, bz), -PI * 0.5)
			_spawn_part(f1, win_mesh, Vector3(-hw, 0.0, bz), -PI * 0.5)
			_spawn_part(f1, win_wall, Vector3(hw, 0.0, bz), PI * 0.5)
			_spawn_part(f1, win_mesh, Vector3(hw, 0.0, bz), PI * 0.5)
		else:
			_spawn_part(f1, "Wall_UnevenBrick_Straight.gltf", Vector3(-hw, 0.0, bz), -PI * 0.5)
			_spawn_part(f1, "Wall_UnevenBrick_Straight.gltf", Vector3(hw, 0.0, bz), PI * 0.5)

	# 4 góc đá
	_spawn_part(f1, "Corner_Exterior_Brick.gltf", Vector3(-hw, 0.0, hd), 0.0)
	_spawn_part(f1, "Corner_Exterior_Brick.gltf", Vector3(hw, 0.0, hd), PI * 0.5)
	_spawn_part(f1, "Corner_Exterior_Brick.gltf", Vector3(hw, 0.0, -hd), PI)
	_spawn_part(f1, "Corner_Exterior_Brick.gltf", Vector3(-hw, 0.0, -hd), -PI * 0.5)


func _build_floor2_plaster(w: int, d: int, door_idx: int, hw: float, hd: float) -> void:
	var f2 := Node3D.new()
	f2.name = "Floor2"
	_built_root.add_child(f2)

	var win_wall := "Wall_Plaster_Window_Wide_Round.gltf" if window_style == WindowStyle.ARCHED else "Wall_Plaster_Window_Wide_Flat2.gltf"
	var win_mesh := "Window_Wide_Round1.gltf" if window_style == WindowStyle.ARCHED else "Window_Wide_Flat1.gltf"
	var can_shutter := upper_shutters and window_style == WindowStyle.FLAT

	# Mặt tiền tầng 2 (+Z): đặt cửa sổ ở các ô ngoài cửa chính, ô trên cửa chính làm tường khung gỗ Tudor kín
	var vine_bay := -1
	for i in range(w):
		var bx := -hw + 1.0 + float(i) * 2.0
		var pos := Vector3(bx, 3.0, hd)
		var is_solid_bay := (w >= 3 and i == door_idx)
		if is_solid_bay:
			_spawn_part(f2, "Wall_Plaster_Straight.gltf", pos, 0.0)
			_add_tudor_upper_fill(f2, bx, hd)
			vine_bay = i
		else:
			_spawn_part(f2, win_wall, pos, 0.0)
			_spawn_part(f2, win_mesh, pos, 0.0)
			if can_shutter:
				_spawn_part(f2, "WindowShutters_Wide_Flat_Open.gltf", Vector3(bx, 3.0, hd + 0.02), 0.0, Vector3(1.0, 1.0, 0.42))

	if add_vine:
		var v_idx := vine_bay if vine_bay >= 0 else 0
		var vx := -hw + 1.0 + float(v_idx) * 2.0 - 0.32
		_spawn_part(f2, "Prop_Vine1.gltf", Vector3(vx, 5.15, hd + 0.13), 0.0)

	# Mặt sau tầng 2 (-Z)
	for i in range(w):
		var bx := -hw + 1.0 + float(i) * 2.0
		_spawn_part(f2, "Wall_Plaster_Straight.gltf", Vector3(bx, 3.0, -hd), PI)

	# Hai mặt hông tầng 2 (-X, +X)
	for j in range(d):
		var bz := -hd + 1.0 + float(j) * 2.0
		_spawn_part(f2, "Wall_Plaster_Straight.gltf", Vector3(-hw, 3.0, bz), -PI * 0.5)
		_spawn_part(f2, "Wall_Plaster_Straight.gltf", Vector3(hw, 3.0, bz), PI * 0.5)

	# 4 góc gỗ tầng 2
	_spawn_part(f2, "Corner_Exterior_Wood.gltf", Vector3(-hw, 3.0, hd), 0.0)
	_spawn_part(f2, "Corner_Exterior_Wood.gltf", Vector3(hw, 3.0, hd), PI * 0.5)
	_spawn_part(f2, "Corner_Exterior_Wood.gltf", Vector3(hw, 3.0, -hd), PI)
	_spawn_part(f2, "Corner_Exterior_Wood.gltf", Vector3(-hw, 3.0, -hd), -PI * 0.5)


func _add_tudor_upper_fill(parent: Node, bx: float, hd: float) -> void:
	# Bịt kín mảng vữa trên và thêm khung thanh giằng gỗ Tudor để không bao giờ bị hổng bóng tối
	var fill := MeshInstance3D.new()
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(1.88, 2.1, 0.14)
	fill_mesh.material = _mat_plaster
	fill.mesh = fill_mesh
	fill.position = Vector3(bx, 4.9, hd - 0.08)
	parent.add_child(fill)

	var rail := MeshInstance3D.new()
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(1.98, 0.16, 0.18)
	rail_mesh.material = _mat_wood
	rail.mesh = rail_mesh
	rail.position = Vector3(bx, 4.86, hd + 0.02)
	parent.add_child(rail)

	for side in [-1.0, 1.0]:
		var brace := MeshInstance3D.new()
		var brace_mesh := BoxMesh.new()
		brace_mesh.size = Vector3(0.14, 1.38, 0.16)
		brace_mesh.material = _mat_wood
		brace.mesh = brace_mesh
		brace.position = Vector3(bx + side * 0.45, 4.35, hd + 0.01)
		brace.rotation.z = side * deg_to_rad(-40.0)
		parent.add_child(brace)


func _build_roof(w: int, d: int, fl: int, hw: float, hd: float) -> void:
	var roof := Node3D.new()
	roof.name = "Roof"
	_built_root.add_child(roof)

	var y_roof := float(fl) * 3.0
	var use_cross := (roof_type == RoofType.CROSS_GABLE and (w == 2 or (w == 3 and d == 3)))

	if use_cross:
		var roof_fn := "Roof_RoundTiles_4x4.gltf"
		var gable_fn := "Roof_Front_Brick4.gltf"
		if w == 2 and d == 3:
			roof_fn = "Roof_RoundTiles_4x6.gltf"
		elif w == 3 and d == 3:
			roof_fn = "Roof_RoundTiles_6x6.gltf"
			gable_fn = "Roof_Front_Brick6.gltf"
		_spawn_part(roof, roof_fn, Vector3(0.0, y_roof, 0.0), 0.0)
		_spawn_part(roof, gable_fn, Vector3(0.0, y_roof, hd), 0.0)
		_spawn_part(roof, gable_fn, Vector3(0.0, y_roof, -hd), PI)
		_spawn_part(roof, "Prop_Chimney.gltf", Vector3(hw - 0.85, y_roof + 0.35, -hd + 0.9), 0.0)
		return

	# Mái dốc chuẩn (nóc chạy ngang theo chiều rộng X)
	var roof_fn := "Roof_RoundTiles_4x6.gltf"
	if d == 3:
		roof_fn = "Roof_RoundTiles_6x6.gltf"
	elif w == 2:
		roof_fn = "Roof_RoundTiles_4x4.gltf"
	elif w == 3:
		roof_fn = "Roof_RoundTiles_4x6.gltf"
	else:
		roof_fn = "Roof_RoundTiles_4x8.gltf"

	var gable_fn := "Roof_Front_Brick6.gltf" if d == 3 else "Roof_Front_Brick4.gltf"
	_spawn_part(roof, roof_fn, Vector3(0.0, y_roof, 0.0), PI * 0.5)
	_spawn_part(roof, gable_fn, Vector3(-hw, y_roof, 0.0), -PI * 0.5)
	_spawn_part(roof, gable_fn, Vector3(hw, y_roof, 0.0), PI * 0.5)

	var dormer_z := 1.15 if d == 3 else 0.75
	if roof_type == RoofType.GABLE_DORMER:
		_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(0.0, y_roof + 0.2, dormer_z), -PI * 0.5)
	elif roof_type == RoofType.DOUBLE_DORMER:
		if w >= 4:
			_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(-1.95, y_roof + 0.2, dormer_z), -PI * 0.5)
			_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(1.95, y_roof + 0.2, dormer_z), -PI * 0.5)
		elif w == 3:
			_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(-1.35, y_roof + 0.2, dormer_z), -PI * 0.5)
			_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(1.35, y_roof + 0.2, dormer_z), -PI * 0.5)
		else:
			_spawn_part(roof, "Roof_Dormer_RoundTile.gltf", Vector3(0.0, y_roof + 0.2, dormer_z), -PI * 0.5)
	elif roof_type == RoofType.AWNING_GABLE:
		# Mái hiên gỗ đua gọn ra phía trước mặt tiền (đủ tạo dáng cửa tiệm mà vẫn để lộ rõ cửa sổ và đèn cửa từ góc camera -35°)
		for i in range(w):
			var bx := -hw + 1.0 + float(i) * 2.0
			var awn_fn := "Roof_Wooden_2x1.gltf"
			if w >= 2 and i == 0:
				awn_fn = "Roof_Wooden_2x1_L.gltf"
			elif w >= 2 and i == w - 1:
				awn_fn = "Roof_Wooden_2x1_R.gltf"
			_spawn_part(roof, awn_fn, Vector3(bx, 2.38, hd + 0.04), 0.0, Vector3(1.0, 0.66, 0.58))

	# Ống khói trên mái sau
	var chim_x := hw - 1.1
	_spawn_part(roof, "Prop_Chimney.gltf", Vector3(chim_x, y_roof + 0.25, -0.75), 0.0)


func _build_door_lantern(door_x: float, hd: float) -> void:
	var lantern := Node3D.new()
	lantern.name = "DoorLantern"
	var ly := 2.22 if roof_type == RoofType.AWNING_GABLE else 2.48
	var lz := (hd + 0.42) if roof_type == RoofType.AWNING_GABLE else (hd + 0.14)
	lantern.position = Vector3(door_x + 0.72, ly, lz)
	_built_root.add_child(lantern)

	var arm := MeshInstance3D.new()
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.06, 0.06, 0.34)
	arm_mesh.material = _mat_lantern_iron
	arm.mesh = arm_mesh
	arm.position = Vector3(0.0, 0.14, -0.05)
	lantern.add_child(arm)

	var cap := MeshInstance3D.new()
	var cap_mesh := BoxMesh.new()
	cap_mesh.size = Vector3(0.22, 0.05, 0.22)
	cap_mesh.material = _mat_lantern_iron
	cap.mesh = cap_mesh
	cap.position = Vector3(0.0, 0.12, 0.09)
	lantern.add_child(cap)

	var base := MeshInstance3D.new()
	base.mesh = cap_mesh
	base.position = Vector3(0.0, -0.14, 0.09)
	lantern.add_child(base)

	var glass := MeshInstance3D.new()
	var glass_mesh := BoxMesh.new()
	glass_mesh.size = Vector3(0.16, 0.24, 0.16)
	glass_mesh.material = _mat_lantern_glow
	glass.mesh = glass_mesh
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.position = Vector3(0.0, -0.01, 0.09)
	lantern.add_child(glass)

	var light := OmniLight3D.new()
	light.position = Vector3(0.0, -0.05, 0.30)
	light.light_color = Color(1.0, 0.68, 0.30, 1.0)
	light.light_energy = 1.45
	light.shadow_enabled = true
	light.shadow_blur = 2.0
	light.omni_range = 4.6
	light.omni_attenuation = 1.8
	if _flicker_script:
		light.set_script(_flicker_script)
		light.set("base_energy", 1.45)
		light.set("flicker_amount", 0.14)
		light.set("flicker_speed", 4.8)
	lantern.add_child(light)
