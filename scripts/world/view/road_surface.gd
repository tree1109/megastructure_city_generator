extends RefCounted
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Graph := preload("res://scripts/world/ring/road_graph.gd")
const LINES := 64 # As in ground_routes.gdshaderinc.
const Palette := preload("res://scripts/world/view/flora_palette.gd")


# Roads painted on distant ground follow the same bends as the surface that
# replaces them nearby. Slip roads on the ground are given apart.
static func overview(mat: ShaderMaterial, network: Routes, bounds: Rect2, feet := []) -> void:
	var graph := Graph.new(network.highways,network.lanes,feet)
	var lines: PackedVector4Array
	var lanes: PackedVector4Array
	for slack: float in [2.,4.,8.,16.,32.]:
		lines = Routes.within(graph.outlines(slack,true),bounds,22.)
		lanes = Routes.within(graph.outlines(slack,false),bounds,12.)
		if lines.size()+lanes.size()<=LINES: break
	mat.set_shader_parameter("trunk_count",lines.size())
	mat.set_shader_parameter("link_count",lanes.size())
	lines.append_array(lanes)
	lines.resize(LINES)
	mat.set_shader_parameter("routes",lines)
	var front: Routes.Field = network.front(bounds)
	if front:
		mat.set_shader_parameter("war_origin",front.shift(network.start().x,network.start().y))
		mat.set_shader_parameter("war_salt",front.salt)
		mat.set_shader_parameter("war_great",front.great[0] if front.great.size() else front.NEVER)
		mat.set_shader_parameter("war_zero",Vector3(front.zero.x,front.zero.y,front.crater.radius) if front.crater else Vector3.ZERO)
	mat.set_shader_parameter("plan_temperature",network.climate[0])
	mat.set_shader_parameter("plan_moisture",network.climate[1])
	Palette.bind(mat)
	mat.set_shader_parameter("service_grid",network.works.strips)
	mat.set_shader_parameter("works_grid",network.works.paved)


static func patch(land: MeshInstance3D, network: Routes, bounds: Rect2) -> void:
	# Individual instances share the stream's weather material.
	Palette.bind(land.material_override)
	var p := bounds.position
	var cell := Vector2i(p)/256
	land.set_instance_shader_parameter("plan_temperature",network.climate[0])
	land.set_instance_shader_parameter("plan_moisture",network.climate[1])
	land.set_instance_shader_parameter("industrial",network.works.paved[cell.y*16+cell.x])
