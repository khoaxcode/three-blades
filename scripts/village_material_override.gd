@tool
extends Node3D

# Tự động áp dụng vật liệu pixel art (32 px/m, nearest, matte triplanar) lên nhà và props Quaternius
@export var mat_stone: Material
@export var mat_brick: Material
@export var mat_rock_trim: Material
@export var mat_plaster: Material
@export var mat_wood: Material
@export var mat_wood_door: Material
@export var mat_wood_prop: Material
@export var mat_roof: Material
@export var mat_metal: Material
@export var mat_vine: Material
@export var mat_window: Material


func _ready() -> void:
	apply_overrides()


func apply_overrides() -> void:
	var house_table := {
		"MI_UnevenBrick": mat_stone,
		"MI_Brick": mat_brick,
		"MI_RockTrim": mat_rock_trim,
		"MI_Plaster": mat_plaster,
		"MI_WoodTrim": mat_wood,
		"MI_WoodTrim_Wear": mat_wood_door if mat_wood_door else mat_wood,
		"MI_RoundTiles": mat_roof,
		"MI_MetalOrnaments": mat_metal,
		"MI_Vine": mat_vine,
		"MI_WindowGlass": mat_window,
	}
	var prop_table := house_table.duplicate()
	if mat_wood_prop:
		prop_table["MI_WoodTrim"] = mat_wood_prop
		prop_table["MI_WoodTrim_Wear"] = mat_wood_prop

	for child in get_children():
		var tbl := prop_table if child.name == "VillageProps" else house_table
		_apply_recursive(child, tbl)


func _apply_recursive(node: Node, table: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var orig := mi.mesh.surface_get_material(s)
				if orig and table.has(orig.resource_name) and table[orig.resource_name] != null:
					mi.set_surface_override_material(s, table[orig.resource_name])
	for child in node.get_children():
		_apply_recursive(child, table)
