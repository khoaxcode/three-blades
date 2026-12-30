@tool
class_name MarketLandmark
extends Node3D

# Các công trình điểm nhấn low-poly 3D của khu chợ dùng chung vật liệu pixel art:
# Giếng đá có mái che, góc lò rèn có than hồng phát sáng + đe, và cột đèn đường ấm.

enum LandmarkType {
	STONE_WELL = 0,
	BLACKSMITH_FORGE = 1,
	LAMP_POST = 2,
}

const MAT_DIR := "res://scenes/village/"

@export var landmark_type: LandmarkType = LandmarkType.STONE_WELL:
	set(v):
		landmark_type = v
		_request_rebuild()

@export var rebuild_now: bool = false:
	set(v):
		if v:
			rebuild_now = false
			_request_rebuild()


func _ready() -> void:
	rebuild_landmark()


func _request_rebuild() -> void:
	if is_node_ready():
		rebuild_landmark()


func rebuild_landmark() -> void:
	var old := get_node_or_null("GeneratedLandmark")
	if old:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = "GeneratedLandmark"
	add_child(root)

	match landmark_type:
		LandmarkType.STONE_WELL:
			_build_stone_well(root)
		LandmarkType.BLACKSMITH_FORGE:
			_build_blacksmith_forge(root)
		LandmarkType.LAMP_POST:
			_build_lamp_post(root)


func _build_stone_well(root: Node3D) -> void:
	var mat_stone := load(MAT_DIR + "mat_village_stone.tres") as Material
	var mat_wood := load(MAT_DIR + "mat_village_wood.tres") as Material
	var mat_door := load(MAT_DIR + "mat_village_wood_door.tres") as Material
	var mat_roof := load(MAT_DIR + "mat_village_roof.tres") as Material

	var mat_water := StandardMaterial3D.new()
	mat_water.albedo_color = Color(0.14, 0.28, 0.36, 1.0)
	mat_water.roughness = 0.25

	# Va chạm hình trụ gọn quanh thành giếng
	var body := StaticBody3D.new()
	body.name = "WellCollision"
	root.add_child(body)
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.92
	cyl.height = 2.0
	col.shape = cyl
	col.position = Vector3(0.0, 1.0, 0.0)
	body.add_child(col)

	# Thành giếng bát giác xây bằng đá (stonewall.png) + gờ đá miệng giếng
	var rim := MeshInstance3D.new()
	var rim_m := CylinderMesh.new()
	rim_m.top_radius = 0.86
	rim_m.bottom_radius = 0.92
	rim_m.height = 0.82
	rim_m.radial_segments = 8
	rim_m.material = mat_stone
	rim.mesh = rim_m
	rim.position = Vector3(0.0, 0.41, 0.0)
	root.add_child(rim)

	# Mặt nước tối bên trong miệng giếng
	var water := MeshInstance3D.new()
	var water_m := CylinderMesh.new()
	water_m.top_radius = 0.64
	water_m.bottom_radius = 0.64
	water_m.height = 0.08
	water_m.radial_segments = 8
	water_m.material = mat_water
	water.mesh = water_m
	water.position = Vector3(0.0, 0.80, 0.0)
	root.add_child(water)

	# Gờ đá 8 khối quanh miệng giếng tạo lòng rỗng chân thực
	for i in range(8):
		var ang := float(i) * TAU / 8.0
		var b := _add_box(root, Vector3(0.66, 0.16, 0.24), Vector3(sin(ang) * 0.76, 0.86, cos(ang) * 0.76), mat_stone)
		b.rotation.y = ang

	# 2 trụ gỗ đỡ mái giếng + trục quay gầu nước + xô gỗ
	_add_box(root, Vector3(0.13, 1.95, 0.13), Vector3(-0.76, 1.48, 0.0), mat_wood)
	_add_box(root, Vector3(0.13, 1.95, 0.13), Vector3(0.76, 1.48, 0.0), mat_wood)

	var axle := MeshInstance3D.new()
	var axle_m := CylinderMesh.new()
	axle_m.top_radius = 0.055
	axle_m.bottom_radius = 0.055
	axle_m.height = 1.72
	axle_m.radial_segments = 6
	axle_m.material = mat_door
	axle.mesh = axle_m
	axle.position = Vector3(0.0, 1.62, 0.0)
	axle.rotation.z = PI * 0.5
	root.add_child(axle)

	# Xô gỗ treo trên miệng giếng
	var bucket := MeshInstance3D.new()
	var bucket_m := CylinderMesh.new()
	bucket_m.top_radius = 0.17
	bucket_m.bottom_radius = 0.13
	bucket_m.height = 0.30
	bucket_m.radial_segments = 7
	bucket_m.material = mat_door
	bucket.mesh = bucket_m
	bucket.position = Vector3(0.0, 1.18, 0.0)
	root.add_child(bucket)
	_add_box(root, Vector3(0.03, 0.38, 0.03), Vector3(0.0, 1.45, 0.0), mat_wood)

	# Mái ngói nhỏ hai dốc che giếng (roof.png)
	for side in [-1.0, 1.0]:
		var slope := _add_box(root, Vector3(1.96, 0.10, 1.12), Vector3(0.0, 2.52, side * 0.42), mat_roof)
		slope.rotation.x = side * deg_to_rad(32.0)
	_add_box(root, Vector3(2.02, 0.12, 0.14), Vector3(0.0, 2.82, 0.0), mat_wood)


func _build_blacksmith_forge(root: Node3D) -> void:
	var mat_stone := load(MAT_DIR + "mat_village_stone.tres") as Material
	var mat_wood := load(MAT_DIR + "mat_village_wood.tres") as Material
	var mat_door := load(MAT_DIR + "mat_village_wood_door.tres") as Material
	var mat_barrel := load("res://scenes/mat_barrel.tres") as Material
	var barrel_mesh := load("res://assets/meshes/barrel.obj") as Mesh
	var flicker := load("res://scripts/campfire_flicker.gd") as Script

	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.18, 0.19, 0.22, 1.0)
	mat_iron.roughness = 0.85
	mat_iron.metallic = 0.25

	var mat_coal := StandardMaterial3D.new()
	mat_coal.albedo_color = Color(0.68, 0.16, 0.04, 1.0)
	mat_coal.emission_enabled = true
	mat_coal.emission = Color(1.0, 0.28, 0.05, 1.0)
	mat_coal.emission_energy_multiplier = 1.75
	mat_coal.roughness = 1.0

	# Va chạm khối lò rèn + khối đe/thùng nước tôi
	var body := StaticBody3D.new()
	body.name = "ForgeCollision"
	root.add_child(body)
	var c1 := CollisionShape3D.new()
	var b1 := BoxShape3D.new()
	b1.size = Vector3(1.85, 2.4, 1.35)
	c1.shape = b1
	c1.position = Vector3(-0.35, 1.2, -0.15)
	body.add_child(c1)

	var c2 := CollisionShape3D.new()
	var b2 := BoxShape3D.new()
	b2.size = Vector3(1.35, 1.2, 1.15)
	c2.shape = b2
	c2.position = Vector3(1.15, 0.6, 0.32)
	body.add_child(c2)

	# Bệ lò đá xây vuông + ống khói chụp lò + hốc than hồng
	_add_box(root, Vector3(1.65, 0.92, 1.20), Vector3(-0.35, 0.46, -0.15), mat_stone)
	_add_box(root, Vector3(1.65, 1.45, 0.32), Vector3(-0.35, 1.62, -0.58), mat_stone)
	_add_box(root, Vector3(0.28, 1.05, 0.90), Vector3(-1.04, 1.42, -0.18), mat_stone)
	_add_box(root, Vector3(0.28, 1.05, 0.90), Vector3(0.34, 1.42, -0.18), mat_stone)
	# Chụp ống khói đá nhỏ dần lên trên
	_add_box(root, Vector3(1.52, 0.48, 1.04), Vector3(-0.35, 2.15, -0.22), mat_stone)
	_add_box(root, Vector3(0.92, 0.90, 0.72), Vector3(-0.35, 2.75, -0.35), mat_stone)

	# Đống than hồng phát sáng rực trong lòng lò
	var coals := _add_box(root, Vector3(0.92, 0.22, 0.68), Vector3(-0.35, 0.96, -0.05), mat_coal)
	coals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Ánh lửa lò rèn chập chờn ấm rực
	var fire_light := OmniLight3D.new()
	fire_light.position = Vector3(-0.35, 1.38, 0.26)
	fire_light.light_color = Color(1.0, 0.48, 0.14, 1.0)
	fire_light.light_energy = 2.4
	fire_light.shadow_enabled = true
	fire_light.shadow_blur = 2.0
	fire_light.omni_range = 6.2
	fire_light.omni_attenuation = 1.6
	if flicker:
		fire_light.set_script(flicker)
		fire_light.set("base_energy", 2.4)
		fire_light.set("flicker_amount", 0.32)
		fire_light.set("flicker_speed", 7.2)
	root.add_child(fire_light)

	# Tia lửa + ngọn lửa nhỏ bốc lên từ lò than
	var flame := GPUParticles3D.new()
	flame.position = Vector3(-0.35, 1.12, -0.02)
	flame.amount = 18
	flame.lifetime = 0.75
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.32, 0.06, 0.20)
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 20.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 1.35
	pm.gravity = Vector3(0.0, 0.9, 0.0)
	pm.scale_min = 0.65
	pm.scale_max = 1.15
	pm.color = Color(1.0, 0.52, 0.12, 1.0)
	flame.process_material = pm
	var pq := QuadMesh.new()
	pq.size = Vector2(0.10, 0.10)
	var pq_mat := StandardMaterial3D.new()
	pq_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pq_mat.albedo_color = Color(1.15, 0.48, 0.12, 1.0)
	pq_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pq.material = pq_mat
	flame.draw_pass_1 = pq
	root.add_child(flame)

	# Đe sắt đặt trên khúc gỗ lớn kế bên lò
	var stump := MeshInstance3D.new()
	var stump_m := CylinderMesh.new()
	stump_m.top_radius = 0.30
	stump_m.bottom_radius = 0.34
	stump_m.height = 0.56
	stump_m.radial_segments = 8
	stump_m.material = mat_wood
	stump.mesh = stump_m
	stump.position = Vector3(0.88, 0.28, 0.34)
	root.add_child(stump)

	# Thân đe sắt (đế + eo + mặt đe + mũi sừng đe)
	_add_box(root, Vector3(0.46, 0.10, 0.30), Vector3(0.88, 0.61, 0.34), mat_iron)
	_add_box(root, Vector3(0.28, 0.14, 0.20), Vector3(0.88, 0.72, 0.34), mat_iron)
	_add_box(root, Vector3(0.64, 0.14, 0.28), Vector3(0.88, 0.85, 0.34), mat_iron)
	_add_box(root, Vector3(0.24, 0.10, 0.16), Vector3(1.26, 0.87, 0.34), mat_iron)

	# Thùng gỗ đựng nước tôi kiếm + giá treo dụng cụ nhỏ
	if barrel_mesh:
		var barrel := MeshInstance3D.new()
		barrel.mesh = barrel_mesh
		barrel.position = Vector3(1.58, 0.0, 0.05)
		barrel.scale = Vector3(0.92, 0.92, 0.92)
		if mat_barrel:
			barrel.set_surface_override_material(0, mat_barrel)
		root.add_child(barrel)

	# Thanh bễ gỗ & thanh sắt đỏ đặt cạnh lò
	_add_box(root, Vector3(0.10, 0.95, 0.10), Vector3(-1.35, 0.48, 0.35), mat_door)
	var sword_bar := _add_box(root, Vector3(0.06, 0.06, 0.78), Vector3(-0.22, 1.08, 0.18), mat_coal)
	sword_bar.rotation.y = deg_to_rad(18.0)


func _build_lamp_post(root: Node3D) -> void:
	var mat_wood := load(MAT_DIR + "mat_village_wood.tres") as Material
	var flicker := load("res://scripts/campfire_flicker.gd") as Script

	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.16, 0.16, 0.19, 1.0)
	mat_iron.roughness = 0.9
	mat_iron.metallic_specular = 0.0

	var mat_glow := StandardMaterial3D.new()
	mat_glow.albedo_color = Color(1.0, 0.84, 0.48, 1.0)
	mat_glow.emission_enabled = true
	mat_glow.emission = Color(1.0, 0.72, 0.30, 1.0)
	mat_glow.emission_energy_multiplier = 1.85
	mat_glow.roughness = 1.0

	# Va chạm cột đèn gọn
	var body := StaticBody3D.new()
	body.name = "LampCollision"
	root.add_child(body)
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.22
	cyl.height = 2.6
	col.shape = cyl
	col.position = Vector3(0.0, 1.3, 0.0)
	body.add_child(col)

	# Chân đế sắt, thân cột gỗ cao 3.1 m, tay vươn và đèn lồng phát sáng
	_add_box(root, Vector3(0.32, 0.24, 0.32), Vector3(0.0, 0.12, 0.0), mat_iron)
	_add_box(root, Vector3(0.15, 2.95, 0.15), Vector3(0.0, 1.62, 0.0), mat_wood)
	_add_box(root, Vector3(0.10, 0.10, 0.62), Vector3(0.0, 3.04, 0.26), mat_iron)
	var brace := _add_box(root, Vector3(0.08, 0.08, 0.42), Vector3(0.0, 2.86, 0.18), mat_iron)
	brace.rotation.x = deg_to_rad(-42.0)

	# Đèn lồng treo đầu tay vươn
	_add_box(root, Vector3(0.28, 0.06, 0.28), Vector3(0.0, 2.92, 0.50), mat_iron)
	_add_box(root, Vector3(0.24, 0.05, 0.24), Vector3(0.0, 2.58, 0.50), mat_iron)
	var glass := _add_box(root, Vector3(0.20, 0.30, 0.20), Vector3(0.0, 2.75, 0.50), mat_glow)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 2.65, 0.50)
	light.light_color = Color(1.0, 0.74, 0.36, 1.0)
	light.light_energy = 1.65
	light.shadow_enabled = false
	light.omni_range = 6.2
	light.omni_attenuation = 1.7
	if flicker:
		light.set_script(flicker)
		light.set("base_energy", 1.65)
		light.set("flicker_amount", 0.12)
		light.set("flicker_speed", 4.4)
	root.add_child(light)


func _add_box(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi
