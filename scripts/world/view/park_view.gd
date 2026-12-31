extends RefCounted
## One bay of a park in its soil trough: ground, water, ways, rim, furniture
## and trees. Boxes and concrete go through the bay that hosts it, so they
## share its material, its batches and its collision.
const Plan := preload("res://scripts/world/ring/park_plan.gd")
const Site := Plan.Site
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
const Near := preload("res://scripts/world/view/forest_near.gd")
const Grass := preload("res://scripts/world/view/park_grass.gd")
const Flow := preload("res://scripts/world/view/park_flow.gd")
const Batch := preload("res://scripts/world/view/deck_surface_batch.gd")
const Wounds := Plan.Wounds
const WoundView := preload("res://scripts/world/view/park_wound_view.gd")
const BAY := 256.
const UP := Vector3.UP
const MOUTH := 28. # Metres that a low lake reaches down its outlet.
const WADE := 1.15 # Deepest place to stand, below the water.
const LEDGE := .7 # Width of the coping of a retaining wall.
const RAILED := 1.2 # A higher drop gets a rail.
const TUCK := .6 # Metres that the soil stays behind the face of the deck.
const SIDES := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
const CONCRETE := "8f938f"
const RUST := "604d40"
const DARK := "414449"
const WOOD := "8a6a4c"
const TIMBER := "5c4837"
static var _ground_shader: Shader = preload("res://shaders/world/park_ground.gdshader")
static var _water: ShaderMaterial
var host # The bay it belongs to.
var plan: Plan
var cell: Vector2i
var ground: Plan.Ground
var level: float
var shift: Vector2 # From the site to the plan the bay lies in.
var near: bool
var flow: Flow
var far: bool
var plates: Batch
var tint: Color
var _tubes: Array[Transform3D] = []
var _inks := PackedColorArray()


## `slabs` is the surface batch of the bay, before it is built.
var hurt: Array = [] # Wounds of this bay, see park_wounds.gd.
var _torn := PackedByteArray() # Vertices of the ground past a torn edge.
var _potted: Array[PackedFloat32Array] = [] # Trees in the planters of a plaza.


func _init(bay, site: int, key: Vector3i, volume, slabs: Batch) -> void:
	host = bay
	plan = Plan.of(site) if bay.present else Plan.whole(site)
	cell = Site.cell(volume,key,site)
	ground = plan.finished(cell)
	hurt = plan.wounds.get(cell,[])
	level = key.y
	shift = (Vector2(key.x,key.z)-Vector2(cell))*BAY
	near = host.detail==host.Detail.NEAR
	far = host.detail==host.Detail.FAR
	plates = slabs
	tint = Color(Color("747a78"),host.weather.a)
	flow = Flow.new(plan)
	flow.position = at(Vector2.ZERO,0.)
	host.add_child(flow)
	_soil()
	_lake()
	for i in plan.streams.size(): _stream(plan.streams[i],i)
	for way in plan.ways: _bridges(way)
	_rim()
	_collars()
	for pump in plan.pumps: _pump(pump)
	for place in plan.places: if _mine(place.at): _place(place)
	for gate in plan.gates: _gate(gate)
	if near: _lamps()
	_plant()
	if not far: _posts()
	for w: Dictionary in hurt: WoundView.draw(self,w)
	if not _tubes.is_empty(): host._tubes(_tubes,_inks)
	if host.present:
		host.flows.append(flow)
		flow.refresh(Flow.Pumps.new())


func _mine(p: Vector2) -> bool: return plan.bay_at(p)==cell


func at(p: Vector2, y: float) -> Vector3: return Vector3(p.x+shift.x,level+y,p.y+shift.y)


func place_at(p: Vector3) -> Vector2: return Vector2(p.x-shift.x,p.z-shift.y)


# --- Shapes ----------------------------------------------------------------

func box(p: Vector3, size: Vector3, ink: String, turn := Basis.IDENTITY, solid := true, finish := 0) -> void:
	host._box(p,size,ink,solid,false,turn,finish)


func beam(a: Vector3, b: Vector3, wide: float, high: float, ink: String, solid := false, finish := 0) -> void:
	var run := b-a
	if run.length()<.01: return
	var turn := Basis.looking_at(-run,UP if absf(run.normalized().y)<.99 else Vector3.RIGHT)
	box((a+b)*.5,Vector3(wide,high,run.length()),ink,turn,solid,finish)


func tube(a: Vector3, b: Vector3, r: float, ink: String) -> void:
	var y := b-a
	var x := y.cross(Vector3.RIGHT if absf(y.normalized().x)<.9 else UP).normalized()
	_tubes.append(Transform3D(Basis(x*r*2.,y,x.cross(y.normalized())*r*2.),(a+b)*.5))
	_inks.append(Color(ink))


func disc(middle: Vector3, r: float, high: float, ink: String, sides := 48) -> void:
	var shape := PackedVector2Array()
	for i in sides: shape.append(Vector2.from_angle(i*TAU/sides)*r)
	plates.append_plate(shape,AABB(middle-UP*high,UP*high),Color(Color(ink),host.weather.a),host.weather)


## A floor that anyone can walk onto: a sloping kerb runs all around it.
func floor_disc(middle: Vector3, r: float, high: float, ink: String, sides := 48, slope := 1.6) -> void:
	disc(middle,r,high,ink,sides)
	var tone := Color(Color(ink).darkened(.12),host.weather.a)
	for i in sides:
		var u := Vector3(cos(i*TAU/sides),0,sin(i*TAU/sides))
		var w := Vector3(cos((i+1)*TAU/sides),0,sin((i+1)*TAU/sides))
		var fall := UP*(high+.12)*1.1
		quad(middle+u*r,middle+u*(r+slope*1.1)-fall,middle+w*(r+slope*1.1)-fall,middle+w*r,tone)
		if not near: continue
		var d := (u+w).normalized()
		var from := middle+d*r*cos(PI/sides)
		var run := d*slope*1.1-fall
		var b := Basis.looking_at(run,UP)
		host._collider(from+run*.5-b.y*.1,Vector3(2.*(r+slope)*tan(PI/sides),.2,run.length()),b)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ink: Color) -> void:
	plates._triangle(a,b,c,ink)
	plates._triangle(a,c,d,ink)


func rail(a: Vector3, b: Vector3) -> void:
	if far: return
	for h: float in [.5,1.05]: beam(a+UP*h,b+UP*h,.07,.07,RUST,false,host.Finish.STEEL)
	var n := maxi(1,roundi(a.distance_to(b)/2.5))
	if near:
		for i in n: box(a.lerp(b,float(i)/n)+UP*.52,Vector3(.09,1.06,.09),DARK,Basis.IDENTITY,false,host.Finish.STEEL)
		# One thin wall stops whoever leans on it.
		var run := b-a
		host._collider((a+b)*.5+UP*.55,Vector3(.12,1.1,run.length()),Basis.looking_at(-run,UP))


func surface(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, ink: PackedColorArray, index: PackedInt32Array, mat: Material, bed := PackedVector2Array()) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	if not ink.is_empty(): arrays[Mesh.ARRAY_COLOR] = ink
	if not bed.is_empty(): arrays[Mesh.ARRAY_TEX_UV2] = bed
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	host.add_child(node)
	return node


# --- Soil ------------------------------------------------------------------

func _soil() -> void:
	const N := Plan.Ground.N
	var step := 1 if near else (2 if not far else 4)
	var side := 128/step+1
	var origin := at(Vector2(cell)*BAY,0.)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var index := PackedInt32Array()
	v.resize(side*side)
	n.resize(side*side)
	uv.resize(side*side)
	index.resize((side-1)*(side-1)*6)
	var h := ground.h
	var q := 0
	for j in side:
		for i in side:
			var k := j*side+i
			var g := (j*step+1)*N+i*step+1
			v[k] = origin+Vector3(i*step*2.,h[g],j*step*2.)
			n[k] = Vector3(h[g-1]-h[g+1],4.,h[g-N]-h[g+N]).normalized()
			uv[k] = Vector2((i*step*2+.5)/257.,(j*step*2+.5)/257.)
			if i==side-1 or j==side-1: continue
			index[q] = k
			index[q+1] = k+1
			index[q+2] = k+side+1
			index[q+3] = k
			index[q+4] = k+side+1
			index[q+5] = k+side
			q += 6
	var free := _free_sides()
	# The soil ends inside the wall of the deck, not flush with its face.
	for e in 4: if free[e]: for i in side: v[[i,i*side+side-1,(side-1)*side+i,i*side][e]] += Vector3(-SIDES[e].x,0,-SIDES[e].y)*TUCK
	if hurt.any(func(w: Dictionary) -> bool: return w.kind!=Wounds.SINK): index = _tear(v,n,uv,index,side,step)
	var bed := _beds(step,side,v)
	if near:
		var faces := PackedVector3Array()
		faces.resize(index.size())
		# Nobody drowns: the bed that carries a traveller stays within wading depth.
		var low := level+plan.level-WADE
		for i in index.size():
			var p := v[index[i]]
			var c := index[i]
			if p.y<low and ground.lake[((c/side)+1)*N+c%side+1]<1.: p.y = low
			faces[i] = p
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var solid := CollisionShape3D.new()
		solid.shape = shape
		host.solids.add_child(solid)
	# A skirt closes the joint to a neighbour drawn in another detail.
	for e in 4:
		if free[e]: continue
		var way := [Vector2i(1,0),Vector2i(0,1),Vector2i(-1,0),Vector2i(0,-1)][e] as Vector2i
		var from := [Vector2i.ZERO,Vector2i(side-1,0),Vector2i(side-1,side-1),Vector2i(0,side-1)][e] as Vector2i
		var first := v.size()
		for i in side:
			var c := from+way*i
			var k := c.y*side+c.x
			v.append(v[k]-UP*1.5)
			n.append(n[k])
			uv.append(uv[k])
			if not bed.is_empty(): bed.append(bed[k])
			if i==0: continue
			var last := k-way.y*side-way.x
			if not _torn.is_empty() and _torn[k] and _torn[last]: continue
			index.append_array(PackedInt32Array([last,first+i-1,k,k,first+i-1,first+i]))
	var mat := ShaderMaterial.new()
	mat.shader = _ground_shader
	mat.set_shader_parameter("arid",plan.site.get("arid",0.))
	mat.set_shader_parameter("cold",plan.site.get("cold",0.))
	mat.set_shader_parameter("mask",ImageTexture.create_from_image(ground.mask))
	if not bed.is_empty(): flow.bed = mat
	surface(v,n,uv,PackedColorArray(),index,mat,bed)


# Sides of the bay, in the order of SIDES, where no soil goes on: a strip of
# pavement covers the ground there.
func _free_sides() -> Array[bool]:
	var free: Array[bool] = [false,false,false,false]
	for s in plan.sides:
		var e := SIDES.find(-Vector2i(s.inward))
		if s.cell==cell and e>=0 and s.kind!=Site.LAWN: free[e] = true
	return free


# The stream over every point that can fall dry, counted from 1, and how far down.
func _beds(step: int, side: int, v: PackedVector3Array) -> PackedVector2Array:
	const N := Plan.Ground.N
	var found := PackedVector2Array()
	if not host.present or not range(plan.pumps.size()).any(func(n: int) -> bool: return Flow.Pumps.faults(plan,n)!=0): return found
	var rect := Rect2(Vector2(cell)*BAY,Vector2.ONE*BAY)
	var here := range(plan.streams.size()).filter(func(i: int) -> bool: return plan.streams[i].bounds.intersects(rect))
	if here.is_empty(): return found
	found.resize(side*side)
	for j in side:
		for i in side:
			var g := (j*step+1)*N+i*step+1
			if ground.wet[g]>3. or ground.lake[g]<.5: continue
			var k := j*side+i
			var under: bool = plan.site.has("lake") and v[k].y-level<plan.level-Flow.Pumps.EBB
			var p := rect.position+Vector2(i,j)*step*2.
			var least := 14.
			for n: int in here:
				var s: Plan.Stream = plan.streams[n]
				if not s.bounds.grow(12.-Plan.BANK).has_point(p): continue
				var run := s.curve.get_closest_offset(p)
				var away := s.curve.sample_baked(run).distance_to(p)
				if away>=least: continue
				least = away
				# Not where a lake still stands in the mouth.
				found[k] = Vector2.ZERO if under and (not s.outlet or run<MOUTH-8.) else Vector2(n+1,run)
	return found


# Ends the ground at the torn edges: rows that lie past one move onto it.
func _tear(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, index: PackedInt32Array, side: int, step: int) -> PackedInt32Array:
	_torn.resize(v.size())
	var low := Vector2(cell)*BAY
	for w: Dictionary in hurt:
		if w.kind==Wounds.SINK: continue
		var from: Vector2 = ((w.box.position-low)/(step*2.)).floor().clampf(0.,side-1.)
		var to: Vector2 = ((w.box.end-low)/(step*2.)).ceil().clampf(0.,side-1.)
		for j in range(int(from.y),int(to.y)+1):
			for i in range(int(from.x),int(to.x)+1):
				var p := low+Vector2(i,j)*step*2.
				if not Wounds.gone(w,p): continue
				_torn[j*side+i] = 1
				var out := p
				p = Wounds.edge(w,p)
				out = (out-p).normalized()
				# Nothing grows on the last of the slope, however flat it is.
				n[j*side+i] = Vector3(out.x*.8,1.,out.y*.8).normalized()
				v[j*side+i] = at(p,Wounds.FLOOR+.5)
				uv[j*side+i] = (p-low+Vector2.ONE*.5)/257.
	var kept := PackedInt32Array()
	for i in range(0,index.size(),3): if not (_torn[index[i]] and _torn[index[i+1]] and _torn[index[i+2]]): kept.append_array(index.slice(i,i+3))
	return kept


# --- Water -----------------------------------------------------------------

static func water() -> ShaderMaterial:
	if not _water:
		var made := ShaderMaterial.new()
		made.shader = preload("res://shaders/world/park_water.gdshader")
		# Before the clouds, which only know the opaque ground below.
		made.render_priority = -105
		_water = made
	return _water


func _sheet(v: PackedVector3Array, uv: PackedVector2Array, ink: PackedColorArray, index: PackedInt32Array, n := PackedVector3Array()) -> MeshInstance3D:
	if index.is_empty(): return null
	if n.is_empty():
		n.resize(v.size())
		n.fill(UP)
	var node := surface(v,n,uv,ink,index,water())
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _lake() -> void:
	const N := Plan.Ground.N
	var step := 4 if far else 2
	var ids := {}
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ink := PackedColorArray()
	var index := PackedInt32Array()
	for j in range(0,128,step):
		for i in range(0,128,step):
			var lowest := INF
			for c: Vector2i in [Vector2i(0,0),Vector2i(step,0),Vector2i(step,step),Vector2i(0,step)]:
				lowest = minf(lowest,ground.lake[(j+c.y+1)*N+i+c.x+1])
			if lowest>2.: continue
			var corners := PackedInt32Array()
			for c: Vector2i in [Vector2i(i,j),Vector2i(i+step,j),Vector2i(i+step,j+step),Vector2i(i,j+step)]:
				if not ids.has(c):
					ids[c] = v.size()
					v.append(at(Vector2(cell)*BAY+Vector2(c)*2.,plan.level))
					uv.append(Vector2.ZERO)
					ink.append(Color(clampf((plan.level-ground.h[(c.y+1)*N+c.x+1])/5.,0.,1.),0.,0.,1.))
				corners.append(ids[c])
			index.append_array(PackedInt32Array([corners[0],corners[1],corners[2],corners[0],corners[2],corners[3]]))
	var node := _sheet(v,uv,ink,index)
	if node: flow.lakes.append(node)


func _stream(s: Plan.Stream, number: int) -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ink := PackedColorArray()
	var index := PackedInt32Array()
	var last := s.p.size()-1
	var step := 4 if far else (2 if not near else 1)
	var rows := {}
	for i in range(step,last+1,step):
		if not _mine((s.p[i]+s.p[i-step])*.5): continue
		for r: int in [i-step,i]:
			if rows.has(r): continue
			rows[r] = v.size()
			var t := (s.p[mini(r+1,last)]-s.p[maxi(r-1,0)]).normalized()
			var o := Vector2(-t.y,t.x)
			var fall := (s.level[maxi(r-1,0)]-s.level[mini(r+1,last)])/(2.*Plan.RUN)
			var fade := clampf(minf(r if s.outlet else 6,last-r if s.arrives else 6)/6.,0.,1.)
			for k in 5:
				var u := k*.5-1.
				v.append(at(s.p[r]+o*u*(s.width[r]+2.2),s.level[r]))
				uv.append(Vector2(u*s.width[r],r*Plan.RUN))
				ink.append(Color(.22*(1.-u*u)*minf(1.5,s.width[r]*.2),1.,clampf((fall-.012)*16.,0.,1.),fade))
		for k in 4:
			var a: int = rows[i-step]+k
			var b: int = rows[i]+k
			index.append_array(PackedInt32Array([a,a+1,b+1,a,b+1,b]))
	var node := _sheet(v,uv,ink,index)
	if node:
		node.set_meta(&"stream",number)
		if s.outlet and s.arrives: flow.lakes.append(node)
		else: flow.streams.append(node)
	if plan.site.has("lake") and not (s.outlet and s.arrives) and host.present: _pool(s,number,step)
	# Concrete sills hold every reach.
	for w in s.weirs:
		var i := int(w/Plan.RUN)
		if not _mine(s.p[i]): continue
		var t := (s.p[i+2]-s.p[i-2]).normalized()
		var turn := Basis(Vector3(t.y,0,-t.x),UP,Vector3(t.x,0,t.y))
		var sill := at(s.p[i]-t*2.2,s.level[i-2])
		box(sill-UP*1.55,Vector3(s.width[i]*2.+5.,3.,.8),"8b8f8c",turn)
		for k: float in [-1.,1.]: box(sill+turn.z*1.+turn.x*k*(s.width[i]+1.9)-UP*.5,Vector3(1.1,3.2,3.2),"979a95",turn)


# The lake reaches up the mouth of a stream as far as the bed is lower.
func _pool(s: Plan.Stream, number: int, step: int) -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ink := PackedColorArray()
	var index := PackedInt32Array()
	var last := s.p.size()-1
	var sill := int(MOUTH/Plan.RUN) if s.outlet else last
	for i in range(step,last+1,step):
		if not _mine((s.p[i]+s.p[i-step])*.5): continue
		if i>sill or (not s.outlet and s.level[i]>plan.level+1.5): continue
		var first := v.size()
		for r: int in [i-step,i]:
			var t := (s.p[mini(r+1,last)]-s.p[maxi(r-1,0)]).normalized()
			var o := Vector2(-t.y,t.x)
			# Some way into the lake, whose bed may be flatter than the channel.
			var over := t*(-14. if s.outlet and r==0 else (14. if not s.outlet and r==last else 0.))
			for u: float in [-1.,1.]:
				v.append(at(s.p[r]+o*u*(s.width[r]+2.2)+over,plan.level))
				uv.append(Vector2.ZERO)
				ink.append(Color(.12,0.,0.,clampf((sill-r)*.005,0.,1.) if s.outlet else 1.))
		index.append_array(PackedInt32Array([first,first+1,first+3,first,first+3,first+2]))
	var node := _sheet(v,uv,ink,index)
	if not node: return
	node.set_meta(&"stream",number)
	flow.pools.append(node)


# --- Ways ------------------------------------------------------------------

func _bridges(way: Plan.Way) -> void:
	var road := way.kind==Plan.ROAD
	for span in way.spans:
		for i in range(span.x,span.y,2):
			var j := mini(i+2,span.y)
			if not _mine((way.p[i]+way.p[j])*.5): continue
			var a := at(way.p[i],way.y[i])
			var b := at(way.p[j],way.y[j])
			if a.distance_to(b)<.05: continue
			beam(a-UP*.15,b-UP*.15,way.half*2.+(.9 if road else .3),.34,"8e918d" if road else WOOD,true)
			beam(a-UP*.62,b-UP*.62,way.half*1.3,.7,"6f7470" if road else TIMBER)
			var o := UP.cross((b-a).normalized())*(way.half+(.25 if road else 0.))
			for k: float in [-1.,1.]:
				# Where two decks meet there is no rail between them.
				var middle := (a+b)*.5+o*k
				var spot := Vector2(middle.x-shift.x,middle.z-shift.y)
				if plan.ways.any(func(w: Plan.Way) -> bool: return w!=way and _passes(w,spot,w.half+.9)): continue
				if near: rail(a+o*k,b+o*k)
				elif not far: beam(a+o*k+UP*.9,b+o*k+UP*.9,.1,.3,RUST)
		for e: int in [span.x,span.y]:
			if not _mine(way.p[e]): continue
			var t := (way.p[mini(e+1,way.p.size()-1)]-way.p[maxi(e-1,0)]).normalized()
			box(at(way.p[e],way.y[e]-1.6),Vector3(way.half*2.+1.6,2.9,1.6),"878a86",Basis(Vector3(t.y,0,-t.x),UP,Vector3(t.x,0,t.y)))
			# A sloping sill, because the soil settles away from the deck.
			var out := Vector3(t.x,0,t.y)*(-1. if e==span.x else 1.)
			var edge := at(way.p[e],way.y[e])
			var foot := edge+out*2.6
			foot.y = minf(edge.y-.35,at(way.p[e],ground.height(way.p[e]+Vector2(out.x,out.z)*2.6)).y-.12)
			beam(edge-UP*.1,foot-UP*.1,way.half*2.+.3,.24,"8e918d",near)


# --- Rim -------------------------------------------------------------------

# What stays of the deck, and the kerb or wall between it and the soil.
func _rim() -> void:
	var found := ground.paving
	var slab := Color(Color("687474"),host.weather.a)
	for shape: PackedVector2Array in found.plates:
		# Just under the ring around a core.
		for i in range(1,shape.size()-1): plates._triangle(at(shape[0],-.02),at(shape[i],-.02),at(shape[i+1],-.02),slab)
	var edge: PackedVector2Array = found.edge
	for i in range(0,edge.size(),2): _wall(edge[i],edge[i+1])
	for thing in ground.stands: _stand(thing)


# The city goes on where the deck is whole.
func _stand(thing: Vector4) -> void:
	var spot := Vector2(thing.x,thing.y)
	var p := at(spot,-.02)
	var b := Basis(UP,thing.z)
	var kind := int(thing.w)
	if kind==0:
		box(p+UP*.35,Vector3(3.2,.7,3.2),CONCRETE,b)
		box(p+UP*.62,Vector3(2.7,.24,2.7),"4a3324",b,false)
		_potted.append(PackedFloat32Array([spot.x,spot.y,.68,4.+2.4*plan.unit(126,int(spot.x),int(spot.y)),plan.site.flora.open.keys()[0]]))
	elif kind==1:
		if far: return
		box(p+UP*2.6,Vector3(.14,5.2,.14),"2f4149",Basis.IDENTITY,near)
		box(p+UP*5.2,Vector3(.42,.34,.42),"c9c2a4",Basis.IDENTITY,false)
	else:
		var roll := plan.unit(127,int(spot.x),int(spot.y))
		var size := Vector3(lerpf(6.,10.,roll),3.1 if kind<5 else 6.2,lerpf(5.4,8.4,plan.unit(128,int(spot.x),int(spot.y))))
		box(p+UP*size.y*.5,size,["a39c89","8f938f","a08a6c","8b8174"][kind-2],b)
		box(p+UP*(size.y+.12),Vector3(size.x+.7,.24,size.z+.7),["59635f","5f3a2c","626b70","50656a"][kind-2],b)
		if far: return
		var front := b.z*(size.z*.5+.04)
		box(p+front+UP*1.1-b.x*size.x*.22,Vector3(1.1,2.2,.1),"2a3236",b,false)
		for y: float in [1.7,4.7]:
			if y<size.y: for k: float in [.2,-.22]: if y>2. or k>0.: box(p+front+UP*y+b.x*size.x*k,Vector3(1.5,1.1,.1),"273238",b,false)
		if roll>.5: box(p+UP*(size.y+.7)+b.x*size.x*.22,Vector3(1.3,1.,1.3),"7f8a90",b,near)


# The soil meets the pavement, or a wall holds it.
func _wall(a: Vector2, b: Vector2) -> void:
	if a.distance_to(b)<.05: return
	for c: Vector2 in plan.site.cores:
		if c.distance_to(a)<Plan.COLLAR-.5 and c.distance_to(b)<Plan.COLLAR-.5: return
	var inward := (b-a).normalized().orthogonal()
	if ground.read(ground.d,(a+b)*.5+inward)<ground.read(ground.d,(a+b)*.5-inward): inward = -inward
	var pa := a+inward*LEDGE
	var pb := b+inward*LEDGE
	var ha := ground.height(pa)
	var hb := ground.height(pb)
	var drop := maxf(-ha,-hb)
	var middle := (a+b)*.5
	if drop<.35:
		if far or plan.gates.any(func(g: Plan.Gate) -> bool: return g.at.distance_to(middle)<13.): return
		beam(at(a+inward*.2,-.12),at(b+inward*.2,-.12),.4,.3,"9a9d98")
		return
	var ta := at(pa,0.)
	var tb := at(pb,0.)
	var fa := at(pa,minf(ha,0.)-1.)
	var fb := at(pb,minf(hb,0.)-1.)
	var normal := (tb-ta).cross(fa-ta)
	if normal.dot(Vector3(inward.x,0,inward.y))>0.: quad(ta,fa,fb,tb,tint)
	else: quad(ta,tb,fb,fa,tint)
	# Coping up to the pavement.
	beam(at((a+pa)*.5,-.17),at((b+pb)*.5,-.17),LEDGE+.1,.4,CONCRETE,near)
	if drop>RAILED:
		beam(at((a+pa)*.5,.12),at((b+pb)*.5,.12),.32,.24,CONCRETE,near)
		rail(at((a+pa)*.5,.24),at((b+pb)*.5,.24))


# A paved ring around a core, with the soil below it.
func _collars() -> void:
	for core: Vector2 in plan.site.cores:
		var rect := Rect2(Vector2(cell)*BAY,Vector2.ONE*BAY)
		if core.clamp(rect.position,rect.end).distance_to(core)>1.: continue
		var first := (rect.get_center()-core).angle()-PI*.25
		var n := 12 if far else 32
		for i in n:
			var u := Vector2.from_angle(first+PI*.5*i/n)
			var w := Vector2.from_angle(first+PI*.5*(i+1.)/n)
			var a := core+u*Plan.COLLAR
			var b := core+w*Plan.COLLAR
			var ta := at(a,0.)
			var tb := at(b,0.)
			quad(at(core+u*66.,0.),ta,tb,at(core+w*66.,0.),tint.lightened(.08))
			if ground.read(ground.d,core+(u+w).normalized()*(Plan.COLLAR+.5))<.5: continue
			var low := minf(ground.height(core+u*(Plan.COLLAR+.5)),ground.height(core+w*(Plan.COLLAR+.5)))
			if low>-.2: continue
			var fa := ta+UP*(low-1.5)
			var fb := tb+UP*(low-1.5)
			quad(ta,fa,fb,tb,tint)
			var middle := (u+w).normalized()
			if plan.site.doors.any(func(d: Array) -> bool: return d[0]==core and middle.dot(d[1])>cos(.11)): continue
			beam(at(core+u*(Plan.COLLAR-.4),.12),at(core+w*(Plan.COLLAR-.4),.12),.8,.24,CONCRETE,near)
			rail(at(core+u*(Plan.COLLAR-.4),.24),at(core+w*(Plan.COLLAR-.4),.24))


func _gate(gate: Plan.Gate) -> void:
	if gate.plain or not _mine(gate.at+gate.dir*3.): return
	var side := Vector2(gate.dir.y,-gate.dir.x)
	var b := Basis(Vector3(side.x,0,side.y),UP,Vector3(gate.dir.x,0,gate.dir.y))
	var road: bool = plan.ways.any(func(w) -> bool: return w.kind==Plan.ROAD and minf(w.p[0].distance_to(gate.at),w.p[-1].distance_to(gate.at))<20.)
	if not road:
		box(at(gate.at+gate.dir*4.4,-.13),Vector3(24,.3,8.6),"a39d8f",b)
		if near: for k in 7: if k!=3: tube(at(gate.at+gate.dir*.9+side*(k-3)*1.6,0.),at(gate.at+gate.dir*.9+side*(k-3)*1.6,.9),.12,"4a4f52")
	for k: float in [-1.,1.]:
		var p := gate.at+gate.dir*2.4+side*k*9.5
		box(at(p,.45),Vector3(3.2,.9,3.2),CONCRETE,b)
		box(at(p,2.6),Vector3(.9,4.2,.9),"8b4a33",b)
	box(at(gate.at+gate.dir*2.95+side*9.5,2.6),Vector3(2.2,2.6,.12),"355a63",b,false)


# --- Furniture -------------------------------------------------------------

func _posts() -> void:
	for n in plan.posts.size():
		var post := plan.posts[n]
		var spot := Vector2(post.x,post.y)
		if not _mine(spot): continue
		var b := Basis(UP,post.w)
		var f := at(spot,ground.height(spot))
		box(f-UP*.15,Vector3(1.7,.5,1.1),CONCRETE,b)
		box(f+UP*1.02,Vector3(1.3,1.85,.7),"41595f",b)
		box(f+UP*2.,Vector3(1.5,.1,.95),RUST,b)
		if near:
			box(f+UP*1.5+b.z*.355,Vector3(1.05,.5,.02),"101b20",b,false)
			for k: float in [-.3,.3]: box(f+UP*.8+b.z*.36+b.x*k,Vector3(.5,.72,.03),"35484d",b,false)
			box(f+UP*.85+b.z*.39,Vector3(.05,.16,.05),"b97b32",b,false)
		tube(f+b.x*.5+UP*1.9,f+b.x*.5+UP*3.05,.05,DARK)
		flow.add_box(n,Transform3D(b,f-flow.position),near)


func _pump(pump: Plan.Pump) -> void:
	# A head wall off the collar, three mouths and the valve house behind it.
	var foot := pump.core+pump.dir*(Plan.COLLAR+Plan.FALL+3.)
	if not _mine(foot+pump.dir*4.): return
	var d := Vector3(pump.dir.x,0,pump.dir.y)
	var side := UP.cross(d)
	var b := Basis(side,UP,d)
	var f := at(foot,0.)
	box(f-UP*1.6-d*.6,Vector3(26,7.4,2.4),"8c908d",b)
	box(f+UP*2.25-d*.6,Vector3(27,.4,3.),"a0a39d",b)
	for k: float in [-7.,0.,7.]:
		var mouth := f+side*k-UP*.35
		tube(mouth-d*3.,mouth+d*2.2,1.05,"9a4e30")
		tube(mouth+d*2.2,mouth+d*2.5,1.25,"6f3a26")
		tube(mouth+d*2.2,mouth+d*2.56,.86,"0f1416")
		if k<=0.: _jet(mouth+d*2.5,d,side,plan.pumps.find(pump))
	box(f-d*7.+UP*1.5,Vector3(20,10.,9.),"7f8a90",b)
	box(f-d*7.+UP*6.6,Vector3(21,.5,10.),"626b70",b)
	if far: return
	for k: float in [-6.,-2.,2.,6.]: box(f-d*2.46+side*k+UP*4.1,Vector3(2.4,1.5,.12),"273238",b,false)
	for k: Vector2 in [Vector2(11.,8.5),Vector2(5.,7.)]: tube(f-d*k.x+side*13-UP*4.,f-d*k.x+side*13+UP*k.y,.9,"3f6b80")
	tube(f-d*11+side*13+UP*1.6,f+side*13+UP*1.6-d*.5,.45,"a8492c")


func _jet(from: Vector3, d: Vector3, side: Vector3, n_pump: int) -> void:
	if far: return
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var ink := PackedColorArray()
	var index := PackedInt32Array()
	for i in 9:
		var t := i/8.
		var p := from+d*t*2.1-UP*(2.1*t*t+.35)
		for k: float in [-1.,0.,1.]:
			v.append(p+side*k*.8*(1.-.15*t)+d*(.35 if k==0. else 0.))
			n.append((d+UP*.6+side*k*.5).normalized())
			uv.append(Vector2(k*1.6,i*.6))
			ink.append(Color(.05,1,.55+.45*t,1))
		if i:
			for k in 2:
				var q := i*3+k
				index.append_array(PackedInt32Array([q,q+1,q-3,q+1,q-2,q-3]))
	var node := _sheet(v,uv,ink,index,n)
	node.set_meta(&"pump",n_pump)
	flow.jets.append(node)


func _place(place: Plan.Place) -> void:
	var p := at(place.at,place.y)
	match place.kind:
		"plaza": _plaza(p)
		"pavilion","lookout": _pavilion(place,place.kind=="lookout")
		"dock": _dock(place)
		"play": _play(p)
		"stage": _stage(p,place.at)
		"toilet": _toilet(p)
		"garden": _garden(place.at)
		"drain": _drain(place)


func _plaza(p: Vector3) -> void:
	p.y += .16
	floor_disc(p,30.,.3,"a59f91",64)
	disc(p-UP*.3,30.,3.7,"a59f91",64)
	disc(p+UP*.02,23.,.3,"8f8a7e",64)
	disc(p+UP*.04,21.6,.3,"aaa496",64)
	disc(p+UP*.5,6.4,.9,"8d918d")
	disc(p+UP*.56,5.6,.2,"24484d")
	tube(p,p+UP*3.4,.35,"8b4a33")
	disc(p+UP*3.6,1.7,.25,"8d918d",24)
	for i in 10:
		var a := i*TAU/10.+.3
		var d := Vector3(cos(a),0,sin(a))
		var b := Basis(d.cross(UP),UP,-d)
		# No planter in front of whoever comes in.
		var spot := Vector2(p.x-shift.x+d.x*25.6,p.z-shift.y+d.z*25.6)
		if plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,spot,w.half+3.4)): continue
		box(p+UP*.35+d*25.6,Vector3(5.4,.7,2.),CONCRETE,b)
		box(p+UP*.6+d*25.6,Vector3(4.9,.24,1.5),"4a3324",b,false)
		for k: float in [-1.5,1.5]:
			var stem := spot+Vector2(b.x.x,b.x.z)*k
			if _mine(stem): _potted.append(PackedFloat32Array([stem.x,stem.y,p.y-level+.7,3.4+k*.4,0]))
		if i%2 and not far and not plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,place_at(p+d*18.),1.3)):
			box(p+UP*2.1+d*18,Vector3(.14,4.2,.14),"2f4149",Basis.IDENTITY,near)
			box(p+UP*4.2+d*18,Vector3(.42,.34,.42),"c9c2a4",Basis.IDENTITY,false)
	# Two shuttered stalls.
	var stalls := 0
	for i in 12:
		var a := 2.4+i*.55
		var spot := Vector2(p.x-shift.x+cos(a)*15.,p.z-shift.y+sin(a)*15.)
		if stalls==2 or plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,spot,w.half+3.2)): continue
		stalls += 1
		var q := p+Vector3(cos(a),0,sin(a))*15.
		var b := Basis(UP,-a)
		box(q+UP*1.3,Vector3(3.,2.6,4.4),"8a5a44" if stalls==2 else "4f6d74",b)
		box(q+UP*2.75,Vector3(4.2,.18,5.2),"b8b09a",b)
		box(q-b.x*1.55+UP*1.5,Vector3(.1,1.1,3.2),"232b2f",b,false)


static func _passes(way: Plan.Way, p: Vector2, near_by: float) -> bool:
	for q in way.p: if q.distance_to(p)<near_by: return true
	return false


func _pavilion(place: Plan.Place, deck: bool) -> void:
	var p := at(place.at,place.y)
	floor_disc(p+UP*.35,5.2,.4,CONCRETE,8)
	disc(p-UP*.05,5.2,2.,CONCRETE,8)
	for i in 6:
		var a := place.turn+(i+.5)*TAU/6.
		var post := Vector3(cos(a)*3.9,0,sin(a)*3.9)
		var next := Vector3(cos(a+TAU/6.)*3.9,0,sin(a+TAU/6.)*3.9)
		var stand := place.at+Vector2(post.x,post.z)
		if not plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,stand,1.1)): box(p+post+UP*2.,Vector3(.26,3.4,.26),"7a4a34",Basis.IDENTITY,near)
		var seat := place.at+Vector2.from_angle(a+TAU/12.)*3.4
		if (deck or i%2) and not plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,seat,2.1)): beam(p+post+UP*.85,p+next+UP*.85,.42,.1,WOOD,near)
		var eave := p+post*1.42+UP*3.65
		var other := p+next*1.42+UP*3.65
		var ink := Color("50656a" if deck else "5f3a2c")
		plates._triangle(eave,p+UP*5.5,other,ink)
		plates._triangle(eave,other,p+UP*3.5,ink.darkened(.4))


func _dock(place: Plan.Place) -> void:
	var t := Vector3(cos(place.turn),0,sin(place.turn))
	var side := UP.cross(t)
	var b := Basis(side,UP,t)
	var p := at(place.at,plan.level+.5)
	box(p+t*11,Vector3(3.2,.22,26),WOOD,b)
	box(p+t*24,Vector3(15,.22,4.),WOOD,b)
	if far: return
	for i in 7: for k: float in [-1.4,1.4]: box(p+t*(i*4.)+side*k-UP*1.2,Vector3(.24,3.,.24),TIMBER,b,false)
	for i in 3:
		var q := p+t*(19.-i*4.4)+side*(3.2+.2*i)-UP*.3
		box(q,Vector3(1.5,.45,3.4),["b9b19a","5f7e88","8a4836"][i],b,near)
		box(q+UP*.12,Vector3(1.1,.36,2.6),TIMBER,b,false)
		box(q+UP*.3,Vector3(1.2,.08,.4),WOOD,b,false)
	# Boat house up the bank.
	var back := Vector2.INF
	for k: Vector2 in [Vector2(9,9),Vector2(9,-9),Vector2(7,15),Vector2(7,-15),Vector2(5,22),Vector2(5,-22)]:
		var q := place.at-Vector2(t.x,t.z)*k.x+Vector2(side.x,side.z)*k.y
		if plan.ways.any(func(w: Plan.Way) -> bool: return _passes(w,q,w.half+6.4)): continue
		back = q
		break
	if back==Vector2.INF or not _mine(back): return
	var h := at(back,ground.height(back))
	box(h+UP*1.2,Vector3(9,4.2,5.5),"a08a6c",b)
	box(h+UP*3.5,Vector3(10.4,.3,7.),"5f3a2c",b)
	box(h+t*2.8+UP*1.7,Vector3(5,2.2,.1),"2a3236",b,false)


func _play(p: Vector3) -> void:
	floor_disc(p+UP*.12,12.,.2,"b09a74",32)
	disc(p-UP*.08,12.,1.4,"b09a74",32)
	p.y += .12
	if far: return
	box(p+Vector3(-4,1.1,0),Vector3(2.2,.15,2.2),"3f6b80")
	for x: float in [-5.,-3.]: for z: float in [-1.,1.]: box(p+Vector3(x,1.6,z),Vector3(.14,3.2,.14),"a8492c",Basis.IDENTITY,near)
	box(p+Vector3(-4,3.3,0),Vector3(2.8,.14,2.8),"ae8a3c")
	beam(p+Vector3(-2.9,1.2,0),p+Vector3(1.,.2,0),1.,.1,"ae8a3c",near)
	for x: float in [4.,9.]: for z: float in [-1.3,1.3]: beam(p+Vector3(x,0,z),p+Vector3(x,2.8,0),.13,.13,"3f6b80")
	beam(p+Vector3(4,2.8,0),p+Vector3(9,2.8,0),.13,.13,"3f6b80")
	for x: float in [5.6,7.4]:
		for z: float in [-.2,.2]: box(p+Vector3(x+z,1.7,0),Vector3(.03,2.2,.03),"4a4f52",Basis.IDENTITY,false)
		box(p+Vector3(x,.6,0),Vector3(.55,.07,.3),WOOD,Basis.IDENTITY,false)


func _stage(p: Vector3, spot: Vector2) -> void:
	disc(p+UP*.9,9.,2.6,CONCRETE)
	for i in 5:
		var a := PI+i*PI*.25
		box(p+Vector3(cos(a)*7.6,3.6,sin(a)*7.6),Vector3(.4,5.6,.4),"6d7478")
	box(p+Vector3(0,6.6,-3.4),Vector3(17,.5,10),"50656a")
	if far: return
	for r in 3:
		for i in 7:
			var a := PI*.5+(i-3)*.24
			var d := Vector3(cos(a),0,sin(a))
			var q := spot+Vector2(d.x,d.z)*(15.+r*4.)
			box(at(q,ground.height(q)+.2),Vector3(3.2,.7,.7),"9a9d98",Basis(d.cross(UP),UP,-d))


func _toilet(p: Vector3) -> void:
	box(p+UP*1.2,Vector3(11,4.1,6),"a39c89")
	box(p+UP*3.4,Vector3(12.2,.3,7.4),"59635f")
	if far: return
	box(p+Vector3(0,1.5,3.6),Vector3(3.2,2.6,.2),"8b4a33")
	for x: float in [-3.6,3.6]: box(p+Vector3(x,1.25,3.03),Vector3(1.2,2.3,.1),"2a3236",Basis.IDENTITY,false)
	for x: float in [-4.4,-1.5,1.5,4.4]: box(p+Vector3(x,2.7,-3.03),Vector3(1.4,.5,.1),"2a3236",Basis.IDENTITY,false)


func _garden(spot: Vector2) -> void:
	for r in 3:
		for i in 3:
			var q := spot+Vector2((i-1)*9.,(r-1)*5.5)
			var p := at(q,ground.height(q))
			box(p+UP*.1,Vector3(7.4,1.1,3.2),"7a5a42",Basis.IDENTITY,near)
			box(p+UP*.62,Vector3(6.9,.2,2.7),"4a3324",Basis.IDENTITY,false)
			box(p+UP*.85,Vector3(6.2,.36,1.9),["56692f","6b6b31","4b7034"][(r+i)%3],Basis.IDENTITY,false)


func _drain(place: Plan.Place) -> void:
	# The outlet falls through a grating into the main below the trough.
	var end := Vector2.UP
	var y := 0.
	for s in plan.streams:
		if s.p[-1].distance_to(place.at)>1.: continue
		y = s.level[-1]
		end = (s.p[-8]-s.p[-1]).normalized()
	var p := at(place.at,y)
	for i in 20:
		var a := i*TAU/20.
		var d := Vector3(cos(a),0,sin(a))
		if d.dot(Vector3(end.x,0,end.y))>.72: continue # Where the stream comes in.
		box(p+d*5.4+UP*.0,Vector3(1.8,1.6,1.3),CONCRETE,Basis(d.cross(UP),UP,-d))
	disc(p+UP*.05,4.9,.1,"070b0c")
	if far: return
	for i in 14:
		var a := i*TAU/14.
		beam(p+Vector3(cos(a)*4.9,.1,sin(a)*4.9),p+UP*2.4,.14,.14,"7a4a34",near)


func _lamps() -> void:
	var number := 0
	for way in plan.ways:
		var road := way.kind==Plan.ROAD
		var step := 11 if road else 13
		number += 1
		for i in range(6,way.p.size()-6,step):
			var t := (way.p[i+2]-way.p[i-2]).normalized()
			var p := way.p[i]+t.orthogonal()*(way.half+.8)*(1. if (i/step)%2 else -1.)
			if not _mine(p) or plan.unit(5,number,i)<.08: continue
			if plan.places.any(func(q: Plan.Place) -> bool: return q.at.distance_to(p)<Plan.size_of(q.kind)+3.): continue
			var bridge := way.spans.any(func(s: Vector2i) -> bool: return i>=s.x-2 and i<=s.y+2)
			if bridge or ground.read(ground.wet,p)<1. or ground.read(ground.road,p)<.3 or ground.read(ground.path,p)<.3: continue
			var foot := at(p,ground.height(p))
			var high := 6.5 if road else 4.2
			box(foot+UP*high*.5,Vector3(.14,high,.14),"2f4149")
			box(foot+UP*high,Vector3(.42,.34,.42),"56636a" if road else "c9c2a4",Basis.IDENTITY,false)
			if road or plan.unit(6,number,i)<.58: continue
			var q := p+t*2.2
			if not _mine(q): continue
			var out := t.orthogonal()*(1. if (i/step)%2 else -1.)
			var b := Basis(Vector3(t.x,0,t.y)*signf(Vector3(t.x,0,t.y).cross(UP).dot(Vector3(out.x,0,out.y))),UP,Vector3(out.x,0,out.y))
			var seat := at(q,ground.height(q))
			box(seat+UP*.46,Vector3(1.8,.09,.5),WOOD,b)
			box(seat+UP*.8+b.z*.24,Vector3(1.8,.42,.07),WOOD,b,false)
			for k: float in [-.7,.7]: box(seat+b.x*k+UP*.22,Vector3(.1,.46,.46),"4a4f52",b,false)


# --- Plants ----------------------------------------------------------------

func _plant() -> void:
	var buffers: Dictionary[int,PackedFloat32Array] = {}
	var faces := PackedVector3Array()
	var trees: Array[PackedFloat32Array] = ground.grove.duplicate()
	trees.append_array(_potted)
	for tree in trees:
		var x := tree[0]
		var z := tree[1]
		var h := tree[3]
		var kind := int(tree[4])
		var foot := at(Vector2(x,z),tree[2])
		var turn := fposmod(x*1.7+z*2.3,TAU)
		var wide := h*(.88+.24*fposmod(x*.37+z*.61,1.))
		var c := cos(turn)*wide
		var s := sin(turn)*wide
		var shade := .84+.3*fposmod(x*.53+z*.29,1.)
		if not buffers.has(kind): buffers[kind] = PackedFloat32Array()
		# The bay draws its trees at any distance, so they never hand over.
		if tree.size()>5:
			# It leans where the ground slid, or sank.
			var b := Basis(Vector3(sin(tree[6]),0.,-cos(tree[6])),tree[5])*Basis(Vector3(c,0,-s),UP*h,Vector3(s,0,c))
			foot.y += h*Trees.girth(kind)*.5*sin(tree[5])
			buffers[kind].append_array(PackedFloat32Array([b.x.x,b.y.x,b.z.x,foot.x,b.x.y,b.y.y,b.z.y,foot.y,b.x.z,b.y.z,b.z.z,foot.z,shade,shade,shade*.96,1.,0.,0.,1e6,0.]))
			continue
		buffers[kind].append_array(PackedFloat32Array([c,0,s,foot.x,0,h,0,foot.y,-s,0,c,foot.z,shade,shade,shade*.96,1.,0.,0.,1e6,0.]))
		if not near: continue
		var r := h*Trees.girth(kind)*.5
		for side: Vector3 in [Vector3(r,0,0),Vector3(0,0,r)]:
			var a := foot-side-UP
			var b := foot+side-UP
			faces.append_array(PackedVector3Array([a,b,a+UP*9.,b,b+UP*9.,a+UP*9.]))
	host.tree_count += trees.size()
	for kind in buffers:
		var node := _batch(buffers[kind],Trees.of(kind,near))
		if not near: continue
		# The simple mesh casts the shadow of the fine one.
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.material_override = Trees.swap_material()
		_batch(buffers[kind],Trees.of(kind,false)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	if not near: return
	host.add_child(Near.new(buffers))
	host.add_child(Grass.new(plan,cell,at(Vector2.ZERO,0.)))
	if faces.is_empty(): return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var solid := CollisionShape3D.new()
	solid.shape = shape
	host.solids.add_child(solid)


func _batch(buffer: PackedFloat32Array, mesh: Mesh) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = buffer.size()/20
	batch.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = Trees.material()
	host.add_child(node)
	return node
