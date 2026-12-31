extends Node3D
## One unit is R / 100 metres. +X along the inhabited ring advances about +Y.
const Model := preload("res://scripts/world/climate/ring_daylight.gd")
const R := 100.
const PANELS := 32
var model := Model.new()
var orbit := R*model.radius/Model.R
var rim := Node3D.new()
var shades := Node3D.new()
var star := MeshInstance3D.new()
var plates := MultiMesh.new()
var belt := MeshInstance3D.new()
var surface := ShaderMaterial.new()
var beams := MeshInstance3D.new()
var probe := MeshInstance3D.new()
var edges := Vector2.ZERO
var exaggerated := true
var selected_x := 0
var relative_frame := false


static func radial(angle: float) -> Vector3:
	return Vector3(cos(angle),0.,-sin(angle))


static func solid(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	return mat


func _ready() -> void:
	add_child(rim)
	add_child(shades)
	add_child(star)
	star.mesh = SphereMesh.new()
	var fire := ShaderMaterial.new()
	fire.shader = preload("res://shaders/viewer/orbit_star.gdshader")
	star.material_override = fire
	rim.add_child(probe)
	probe.mesh = SphereMesh.new()
	probe.scale = Vector3.ONE*3.3
	probe.material_override = solid(Color("#f4ffff"))
	rim.add_child(belt)
	surface.shader = preload("res://shaders/viewer/orbit_light.gdshader")
	surface.set_shader_parameter("count",float(model.sectors))
	surface.set_shader_parameter("half_transit",model.transit/(2.*Model.DAY))
	surface.set_shader_parameter("year",float(Model.YEAR_DAYS))
	surface.set_shader_parameter("midwinter",Model.WINTER_MID)
	surface.set_shader_parameter("limits",Vector2(model.winter,model.summer))
	belt.material_override = surface
	var group := MultiMeshInstance3D.new()
	shades.add_child(group)
	plates.transform_format = MultiMesh.TRANSFORM_3D
	plates.use_colors = true
	plates.mesh = BoxMesh.new()
	plates.instance_count = model.sectors*PANELS
	group.multimesh = plates
	var panel := ShaderMaterial.new()
	panel.shader = preload("res://shaders/viewer/orbit_plate.gdshader")
	group.material_override = panel
	shades.add_child(beams)
	var rays := solid(Color("#ffce83",.21))
	rays.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rays.cull_mode = BaseMaterial3D.CULL_DISABLED
	beams.material_override = rays
	set_scale_mode(true)


func set_scale_mode(enlarge: bool) -> void:
	exaggerated = enlarge
	star.scale = Vector3.ONE*(10. if enlarge else R*Model.STAR/Model.R*2.)
	var half_width := 3.6 if enlarge else R*Model.Ring.WIDTH/Model.R*.5
	var depth := 1.6 if enlarge else .001
	var section := [Vector2(R,half_width),Vector2(R+depth,half_width),Vector2(R+depth,-half_width),Vector2(R,-half_width)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 1024:
		for side in 4:
			for k in [0,1,2,2,1,3]:
				var t: float = (i+(k&1))/1024.
				var point: Vector2 = section[(side+(k>>1))%4]
				st.set_uv(Vector2(t,float(k>>1)))
				st.set_uv2(Vector2(side,0))
				st.add_vertex(radial(t*TAU)*point.x+Vector3.UP*point.y)
	belt.mesh = st.commit()
	edges = Vector2.ZERO


func sync(seconds: float) -> void:
	var spin := fposmod(model.spin*seconds,TAU)
	rim.rotation.y = 0. if relative_frame else spin
	shades.rotation.y = fposmod(model.omega*seconds-(spin if relative_frame else 0.),TAU)
	probe.position = radial(TAU*selected_x/Model.Ring.LENGTH)*R+Vector3.UP*(4. if exaggerated else .1)
	surface.set_shader_parameter("days",fposmod(seconds/Model.DAY,Model.YEAR_DAYS))
	var next := model.aperture(seconds)
	if next==edges: return
	edges = next
	var pitch := TAU/model.sectors
	var step := pitch*(1.+edges.x-edges.y)/PANELS
	var height := 5.5 if exaggerated else R*model.width/Model.R
	var thickness := 1.25 if exaggerated else .001
	var fan := SurfaceTool.new()
	fan.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in model.sectors:
		for j in PANELS:
			var angle := pitch*(i+edges.y)+(j+.5)*step
			var size := Vector3(thickness,height,2.*orbit*tan(step*.5))
			var pose := Transform3D(Basis(Vector3.UP,angle).scaled_local(size),radial(angle)*orbit)
			var index := i*PANELS+j
			plates.set_instance_transform(index,pose)
			plates.set_instance_color(index,Color(1. if j%4 else .72,1. if j in [0,PANELS-1] else 0.,0.))
		for j in 24:
			fan.add_vertex(Vector3.ZERO)
			for k in 2:
				fan.add_vertex(radial(pitch*(i+lerpf(edges.x,edges.y,(j+k)/24.)))*R)
	beams.mesh = fan.commit()
