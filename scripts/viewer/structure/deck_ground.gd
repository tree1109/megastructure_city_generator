extends MeshInstance3D
## Clip the parent terrain's triangles to the deck window. Ruler endpoints
## sample the same triangulation, including the fine relief at bay edges.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const RoadSurface := preload("res://scripts/world/view/road_surface.gd")
const Compass := preload("res://scripts/viewer/ring_compass.gd")
const INK: Color = Compass.INK[Vector3.AXIS_Y]
const INSET := Color("#0a2031f5")
var terrain: Terrain
var scarred := false # Ground of an old front, with a mesh of its own.
var region := Rect2()
var faces := PackedVector3Array() # Of such ground, to walk on.
var low := INF
var high := -INF
var anchors := PackedVector3Array()
var measured_top := Vector3.INF
var measured_base := Vector3.INF


# `every` leaves out points of broken ground for bays farther away.
func update_patch(source: Terrain, bounds: Rect2, every := 1) -> void:
	if terrain==source and region==bounds: return
	terrain = source
	region = bounds
	var start := Vector2i(bounds.position)/Terrain.STEP
	var steps := int(bounds.size.x)/Terrain.STEP
	var positions := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	low = INF
	high = -INF
	position = Vector3(bounds.position.x,0,bounds.position.y)
	scarred = bounds.size==Vector2.ONE*Volume.BAY and _broken(source,every)
	if scarred: return
	for z in steps+1:
		for x in steps+1:
			var i := source.index(start.x+x,start.y+z)
			var p := source.points[i]
			low = minf(low,p.y)
			high = maxf(high,p.y)
			var t := smoothstep(-18.,18.,source.offsets[i])
			colors.append(Color("#284b48").lerp(Color("#a7af86"),t) if p.y>=0. else Color("#174363"))
			var a := positions.size()
			positions.append(p-position)
			if x==steps or z==steps: continue
			var b := a+steps+1
			indices.append_array(PackedInt32Array([a,a+1,b,a+1,b+1,b]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh = patch
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/viewer/site_ground.gdshader")
	mat.set_shader_parameter("span",bounds.size.x)
	mat.set_shader_parameter("bay",float(Volume.BAY))
	if bounds.size.x>Volume.BAY:
		mat.set_shader_parameter("plan_offset",bounds.position)
		RoadSurface.overview(mat,source.routes,bounds)
	material_override = mat


# Colours tell ring_ground.gdshader about open soil, heat and silt.
func _broken(source: Terrain, every: int) -> bool:
	const LAP := 14. # A hem hides the seam to coarser ground.
	var fine := source.broken(Vector2i(region.position)/Volume.BAY)
	if fine.heights.is_empty(): return false
	var wide := Terrain.ACROSS/every+1
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for j in wide:
		for i in wide:
			var n := (j*(Terrain.ACROSS+1)+i)*every
			var h := fine.heights[n]
			low = minf(low,h)
			high = maxf(high,h)
			positions.append(Vector3(i*every*Terrain.Field.STEP,h,j*every*Terrain.Field.STEP))
			normals.append(fine.normals[n])
			colors.append(fine.tones[n])
			if i==wide-1 or j==wide-1: continue
			var a := j*wide+i
			indices.append_array(PackedInt32Array([a,a+1,a+wide,a+1,a+wide+1,a+wide]))
	faces = PackedVector3Array()
	if every==1: for n in indices: faces.append(positions[n])
	for side in 4:
		var first := positions.size()
		for i in wide:
			var n: int = [i,(wide-1)*wide+i,i*wide,i*wide+wide-1][side]
			for drop: float in [0.,LAP]:
				positions.append(positions[n]-Vector3.UP*drop)
				normals.append(normals[n])
				colors.append(colors[n])
			if i==0: continue
			var a := first+i*2-2
			indices.append_array(PackedInt32Array([a,a+1,a+2,a+2,a+1,a+3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh = patch
	return true


func edges(level: int) -> void:
	anchors.clear()
	for d in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
		var point := region.position+region.size*Vector2(d)
		anchors.append(Vector3(point.x,level,point.y))


func measure(canvas: Control, camera: Camera3D, area: Rect2, occupied: Array[Rect2]) -> void:
	measured_top = Vector3.INF
	measured_base = Vector3.INF
	if not visible or anchors.is_empty(): return
	# Prefer the left silhouette of the same 4 × 4 plane as both rulers.
	var best := INF
	var label := Rect2()
	var line_x := 0.
	for p in anchors:
		var foot := Vector3(p.x,terrain.height(p.x,p.z),p.z)
		var a := camera.unproject_position(p)
		var b := camera.unproject_position(foot)
		if not area.has_point(a) and not area.has_point(b): continue
		var side := -1. if a.x<area.get_center().x else 1.
		var x := a.x+side*12.
		if x<area.position.x or x>area.end.x: x = a.x
		for sign_x in [side,-side]:
			var middle := clampf((a.y+b.y)*.5,area.position.y+17.,area.end.y-17.)
			var box := Rect2(Vector2(x+sign_x*60.,middle)-Vector2(55,14),Vector2(110,28))
			if not area.encloses(box): continue
			var score := a.x
			if sign_x!=side: score += 10.
			if not area.has_point(a) or not area.has_point(b): score += canvas.size.x
			for other in occupied:
				if other.intersects(box): score += canvas.size.x*2.
			if score>=best: continue
			best = score
			measured_top = p
			measured_base = foot
			label = box
			line_x = x
	if not measured_top.is_finite() or best>=canvas.size.x*2.: return
	var top := camera.unproject_position(measured_top)
	var base := camera.unproject_position(measured_base)
	var start := Vector2(line_x,top.y)
	var end := Vector2(line_x,base.y)
	canvas.draw_line(start,end,INSET,3.,true)
	canvas.draw_line(start,end,INK,1.5,true)
	for point in [top,base]:
		var tick := Vector2(line_x+signf(line_x-point.x)*5.,point.y)
		canvas.draw_line(point,tick,INSET,3.,true)
		canvas.draw_line(point,tick,INK,1.5,true)
		canvas.draw_circle(point,3.,INK)
	occupied.append(label.grow(4.))
	occupied.append(Rect2(start,end-start).abs().grow(3.))
	canvas.draw_rect(label,INSET)
	canvas.draw_rect(label,Color(INK,.7),false,1.)
	var caption := "離地 %.1f m"%(measured_top.y-measured_base.y)
	canvas.draw_string(canvas.get_theme_default_font(),label.position+Vector2(0,19),caption,HORIZONTAL_ALIGNMENT_CENTER,label.size.x,14,INK)
