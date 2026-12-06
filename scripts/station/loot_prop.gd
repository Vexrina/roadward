extends Node3D

const Catalog := preload("res://scripts/station/loot_catalog.gd")
const CREAM := Color("#ede3c4")
const STEEL := Color("#647575")
const RED := Color("#b04e38")
const INK := Color("#2f3937")
static var meshes := {}
static var materials := {}

func box(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _part("box", at, size, color)

func round_part(at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	return _part("round", at, size, color)

func _part(shape: String, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	if not meshes.has(shape):
		if shape == "round":
			var cylinder := CylinderMesh.new()
			cylinder.radial_segments = 20
			cylinder.rings = 0
			cylinder.height = 1.0
			meshes[shape] = cylinder
		else: meshes[shape] = BoxMesh.new()
	if not materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		materials[color] = material
	var piece := MeshInstance3D.new()
	piece.mesh = meshes[shape]
	piece.material_override = materials[color]
	piece.position = at
	piece.scale = size
	add_child(piece)
	return piece

func build(id: String) -> void:
	if id.is_empty(): return
	var group: String = Catalog.ITEMS[Catalog.base(id)][1]
	var ink: Color = [STEEL, RED, Color("#6a895a"), Color("#bc9255")][id.hash() % 4]
	match group:
		"music":
			if Catalog.base(id) == "disc":
				box(Vector3.ZERO, Vector3(0.31,0.026,0.29), INK)
				round_part(Vector3.UP*0.017, Vector3(0.24,0.009,0.24), Color("#b1c9c4"))
				round_part(Vector3.UP*0.023, Vector3(0.065,0.005,0.065), ink)
				box(Vector3(-0.141,0.017,0), Vector3(0.015,0.008,0.28), ink)
			else:
				box(Vector3.ZERO, Vector3(0.25,0.035,0.156), INK)
				box(Vector3.UP*0.021, Vector3(0.208,0.011,0.1), CREAM)
				for side in [-1,1]:
					round_part(Vector3(side*0.054,0.03,0), Vector3(0.043,0.01,0.043), STEEL)
					round_part(Vector3(side*0.054,0.037,0), Vector3(0.018,0.007,0.018), INK)
				box(Vector3(0,0.03,-0.038), Vector3(0.196,0.008,0.014), ink)
		"drink":
			round_part(Vector3.ZERO, Vector3(0.17,0.26,0.17), Color("#76aeb9"))
			round_part(Vector3.UP*0.16, Vector3(0.086,0.07,0.086), STEEL)
			round_part(Vector3.ZERO, Vector3(0.172,0.085,0.172), CREAM)
		"food","forage":
			round_part(Vector3.ZERO, Vector3(0.21,0.22,0.21), ink)
			round_part(Vector3.UP*0.113, Vector3(0.217,0.014,0.217), CREAM)
			box(Vector3(0,0,0.1),Vector3(0.09,0.05,0.009),CREAM)
		"tool","material":
			box(Vector3.ZERO,Vector3(0.072,0.056,0.32),STEEL).rotation.y = -0.5
			box(Vector3(0.065,0,-0.12),Vector3(0.12,0.064,0.09),ink).rotation.y = -0.5
		"clothes":
			for y in 3:
				box(Vector3.UP*y*0.033,Vector3(0.3,0.041,0.235),ink.lightened(0.06*y))
			box(Vector3(0.08,0.092,0),Vector3(0.031,0.012,0.235),CREAM)
		"part":
			box(Vector3.ZERO,Vector3(0.24,0.14,0.19),ink)
			box(Vector3.UP*0.072,Vector3(0.105,0.008,0.055),CREAM)
		"keepsake":
			box(Vector3.ZERO,Vector3(0.192,0.035,0.14),CREAM)
			box(Vector3.UP*0.02,Vector3(0.146,0.008,0.101),ink)
