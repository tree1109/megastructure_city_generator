extends Node3D
## The two walls that hold the atmosphere on the ring, outside |Z| = Ring.HALF.
## Drawn from a few kilometres to thousands, far beyond the camera's far plane.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const R := Ring.LENGTH/TAU
## Inner profile as [height, metres behind Ring.HALF]. Vertical faces joined by
## 45 degree shoulders, the only surfaces lit directly by a star at the zenith.
const PROFILE: Array[Vector2] = [
	Vector2(-4096,0),Vector2(16384,0),
	Vector2(20480,4096),Vector2(65536,4096),
	Vector2(73728,12288),Vector2(253952,12288),
	Vector2(262144,20480)]
const HEIGHT := 262144.
const THICKNESS := 32768.
const PERIOD := 65536
const RIB := 16384.
const RECESS := 4096.
# Individual ribs reach past the opposite side of the ring.
const BAYS := 64
const COLLIDER := Vector3(32768,24576,256)
enum Face { FRONT, PANEL, SIDE, SOFFIT, SHOULDER, SHADE }
var stage
var sides: Array[MeshInstance3D] = []
var bodies: Array[CollisionShape3D] = []
var material := ShaderMaterial.new()


static func build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bay in range(-BAYS,BAYS): _bay(st,bay*float(PERIOD))
	# Beyond the ribs the average surface follows the curve of the ring.
	for way: float in [-1.,1.]:
		var near := BAYS*float(PERIOD)
		for i in 6:
			_strips(st,way*near,way*near*2.,true)
			near *= 2.
	return st.commit()


static func _strips(st: SurfaceTool, a: float, b: float, far: bool) -> void:
	for i in PROFILE.size()-1:
		var p := PROFILE[i]
		var q := PROFILE[i+1]
		var shoulder := p.x!=q.x and p.y!=q.y
		if not far and i in [2,4]: continue
		_quad(st,[Vector3(a,p.x,p.y),Vector3(b,p.x,p.y),Vector3(b,q.x,q.y),Vector3(a,q.x,q.y)],
			Vector3(0,1,-1).normalized() if shoulder else Vector3.FORWARD,Face.SHOULDER if shoulder else Face.FRONT)


static func _bay(st: SurfaceTool, x: float) -> void:
	_strips(st,x,x+PERIOD,false)
	for i in [2,4]:
		var lo := PROFILE[i].x
		var hi := PROFILE[i+1].x
		var out := PROFILE[i].y
		var back := out+RECESS
		var a := x+RIB
		var b := x+PERIOD
		var mid := (a+b)*.5
		_quad(st,[Vector3(x,lo,out),Vector3(a,lo,out),Vector3(a,hi,out),Vector3(x,hi,out)],Vector3.FORWARD,Face.FRONT)
		_quad(st,[Vector3(a,lo+RECESS,back),Vector3(b,lo+RECESS,back),Vector3(b,hi,back),Vector3(a,hi,back)],Vector3.FORWARD,Face.PANEL)
		_quad(st,[Vector3(a,lo,out),Vector3(b,lo,out),Vector3(b,lo+RECESS,back),Vector3(a,lo+RECESS,back)],Vector3(0,1,-1).normalized(),Face.SHADE)
		_quad(st,[Vector3(a,hi,out),Vector3(b,hi,out),Vector3(b,hi,back),Vector3(a,hi,back)],Vector3.DOWN,Face.SOFFIT)
		_quad(st,[Vector3(a,lo,out),Vector3(a,lo+RECESS,back),Vector3(a,hi,back),Vector3(a,hi,out)],Vector3.RIGHT,Face.SIDE,mid)
		_quad(st,[Vector3(b,lo,out),Vector3(b,lo+RECESS,back),Vector3(b,hi,back),Vector3(b,hi,out)],Vector3.LEFT,Face.SIDE,mid)


static func _quad(st: SurfaceTool, points: Array[Vector3], normal: Vector3, face: Face, middle := INF) -> void:
	if middle==INF: middle = (points[0].x+points[1].x)*.5
	for i: int in [0,1,2,0,2,3]:
		var p := points[i]
		st.set_normal(normal)
		# Distance from the middle of a panel gives the shade beside its ribs.
		st.set_uv(Vector2(p.x-middle,face))
		st.set_uv2(Vector2(middle,0.))
		st.add_vertex(p+Vector3.UP*(p.x*p.x/(2.*R)))


func setup(source) -> void:
	stage = source
	material.shader = preload("res://shaders/world/rim_wall.gdshader")
	# Behind the cloud pass (-100), which draws over the wall.
	material.render_priority = -110
	var mesh := build()
	for way: float in [-1.,1.]:
		var wall := MeshInstance3D.new()
		wall.mesh = mesh
		wall.material_override = material
		wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wall.scale.z = way
		wall.custom_aabb = AABB(Vector3.ONE*-3.e8,Vector3.ONE*6.e8)
		add_child(wall)
		sides.append(wall)
		var body := StaticBody3D.new()
		var solid := CollisionShape3D.new()
		solid.shape = BoxShape3D.new()
		solid.shape.size = COLLIDER
		solid.disabled = true
		body.add_child(solid)
		add_child(body)
		bodies.append(solid)
	relocate()


## Local Z of the inner faces, lower side first.
func faces() -> Vector2:
	var z: int = stage.grid.world_z(Vector3.ZERO)
	return Vector2(-Ring.HALF-z,Ring.HALF-z)


# The solid part follows the local frame, not the walker.
func relocate() -> void:
	var face := faces()
	for i in 2:
		var way := i*2.-1.
		var solid := bodies[i]
		solid.disabled = absf(face[i])>COLLIDER.x*.5
		solid.position = Vector3(stage.Grid.Volume.HALF,PROFILE[0].x+COLLIDER.y*.5,face[i]+way*COLLIDER.z*.5) if not solid.disabled else Vector3.ZERO


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	var face := faces()
	var origin: int = stage.grid.world_x(Vector3.ZERO)
	# Slide by whole bays so every rib and joint keeps its world position.
	var x: int = origin+floori(camera.global_position.x)
	var anchor := float(x-posmod(x,PERIOD)-origin)
	for i in 2: sides[i].position = Vector3(anchor,0,face[i])
	material.set_shader_parameter("daylight",stage.skyline.daylight)
	if camera.environment: material.set_shader_parameter("extinction",camera.environment.fog_density/stage.skyline.thin)
	if stage.skyline.sea_surface:
		stage.skyline.sea_surface.material_override.set_shader_parameter("rim",face)
