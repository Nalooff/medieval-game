class_name Water
extends MeshInstance3D
## Grand plan d'eau à WorldGen.WATER_LEVEL couvrant tout le monde. Le terrain le recouvre là où il est
## plus haut : lacs, mares et rivière apparaissent naturellement dans les creux.
## Pas de collision : le joueur "marche" dans l'eau (ralenti dans PlayerController / Horse).


func _ready() -> void:
	name = "Water"
	var plane := PlaneMesh.new()
	var size := float(WorldGen.WORLD_SIZE) + 400.0
	plane.size = Vector2(size, size)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position = Vector3(WorldGen.WORLD_CENTER, WorldGen.WATER_LEVEL, WorldGen.WORLD_CENTER)
	extra_cull_margin = 100.0
