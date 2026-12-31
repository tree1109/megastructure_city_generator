extends RefCounted
## Fine terrain in local metres. The planning grid and foundation heights stay fixed.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Graph := preload("res://scripts/world/ring/road_graph.gd")
const STEP := 32
const DIV := Volume.BAY/STEP
const BORDER := Volume.MARGIN*DIV
const WIDTH := Volume.SIDE*DIV
const STRIDE := WIDTH+2*BORDER+1
var points := PackedVector3Array()
var beds := PackedFloat32Array() # Heights below the roads where rivers are left out, in the trial land.
var offsets := PackedFloat32Array()
var indices := PackedInt32Array()
var first_row: int
var last_row: int
var routes: Volume.Routes
var _world: Ring
var _corner: Vector2i # World metres of the plan.
var graph: Graph # Filled by roads().
const Field := preload("res://scripts/world/ring/battlefield.gd")
const Ruins := preload("res://scripts/world/ring/war_ruins.gd")
const Ponds := preload("res://scripts/world/ring/war_pond.gd")
const FINE := STEP/Field.STEP # Points of broken ground along a cell,
const ACROSS := Volume.BAY/Field.STEP # and along a bay.
var field: Field # Old front that reaches this plan, or null.
var _origin: Vector2i # Corner of the plan in metres of the field.
var _site: Field.Site
var _plain := PackedFloat32Array() # Heights before the largest craters.
var _loose := PackedFloat32Array() # Share of the relief kept beside roads and yards.
var _broken: Dictionary[Vector2i,Broken] = {}
var _ponds := {} # Water by bay.
var _lake: Ponds.Pond # Of a hydrogen crater.
var _guard := Mutex.new()


# Heights of one bay on a front, every Field.STEP metres.
class Broken:
	var heights := PackedFloat32Array()
	var normals := PackedVector3Array()
	var tones := PackedColorArray() # Open soil, heat of the fighting, silt, and how far it stands out.


static func sample_corners(volume: Volume) -> Dictionary[Vector2i,float]:
	# A 1 km margin of the same height field gives the structure a visible
	# footprint. Only the outlined 16x16 bays are part of the planning window.
	var margin: Dictionary[Vector2i,float] = {}
	for k in range(-Volume.MARGIN,Volume.SIDE+Volume.MARGIN+1):
		for i in range(-Volume.MARGIN,Volume.SIDE+Volume.MARGIN+1):
			if i>=0 and k>=0 and i<=Volume.SIDE and k<=Volume.SIDE:
				margin[Vector2i(i,k)] = volume.height_at(i,k)
				continue
			var x := volume.x-Volume.HALF+i*Volume.BAY
			var z := volume.z-Volume.HALF+k*Volume.BAY
			if absi(z)<=Ring.HALF: margin[Vector2i(i,k)] = volume.data.ground_at(x,z)
	return margin


func _init(volume: Volume, corners: Dictionary[Vector2i,float]) -> void:
	routes = volume.routes
	var x0 := volume.x-Volume.HALF
	var z0 := volume.z-Volume.HALF
	first_row = maxi(-BORDER,(-Ring.HALF-z0)/STEP)
	last_row = mini(WIDTH+BORDER,(Ring.HALF-z0)/STEP)
	var world := volume.data
	_world = world
	_corner = Vector2i(x0,z0)
	var levelled := lots(volume,Vector2i(-BORDER,first_row),Vector2i(WIDTH+BORDER,last_row)) if world.land else PackedFloat32Array()
	var key := relief_key(world)
	var grading := grades(volume,Vector2i(-BORDER,first_row),Vector2i(WIDTH+BORDER,last_row))
	for j in range(first_row,last_row+1):
		var k := mini(floori(float(j)/DIV),last_row/DIV-1)
		var v := float(j-k*DIV)/DIV
		var z := z0+j*STEP+Ring.HALF
		for i in range(-BORDER,WIDTH+BORDER+1):
			var a := mini(floori(float(i)/DIV),Volume.SIDE+Volume.MARGIN-1)
			var u := float(i-a*DIV)/DIV
			var cell := Vector2i(a,k)
			var north := lerpf(corners[cell],corners[cell+Vector2i.RIGHT],u)
			var south := lerpf(corners[cell+Vector2i.DOWN],corners[cell+Vector2i.ONE],u)
			var base := lerpf(north,south,v)
			# Periodic gradient noise vanishes at every 256 m pier, including across X=0.
			var x := Ring.along(x0+i*STEP)
			var h := base+grading[points.size()]*bumps(world,x,z,key)
			if world.land:
				beds.append(h)
				h = dig(world,x,z0+j*STEP,h,levelled[points.size()])
			var corner := Vector2i(roundi(float(i)/DIV),roundi(float(j)/DIV))
			if volume.pads.has(corner):
				var r := Vector2(i-corner.x*DIV,j-corner.y*DIV).length()*STEP
				h = lerpf(volume.pads[corner],h,smoothstep(100.,128.,r))
				if world.land: beds[-1] = lerpf(volume.pads[corner],beds[-1],smoothstep(100.,128.,r))
			points.append(Vector3(i*STEP,h,j*STEP))
			offsets.append(h-base)
			if i==WIDTH+BORDER or j==last_row: continue
			var n := points.size()-1
			indices.append_array(PackedInt32Array([n,n+1,n+STRIDE,n+1,n+STRIDE+1,n+STRIDE]))
	for spot in volume.trunks.level_spots(): _settle(volume,spot)
	field = Field.reaching(world,x0-Volume.MARGIN*Volume.BAY,z0-Volume.MARGIN*Volume.BAY,Volume.SPAN+2*Volume.MARGIN*Volume.BAY)
	if field: _shell(volume,grading)


# The ground lies level around the lifts of a station.
func _settle(volume: Volume, spot: Rect2) -> void:
	for j in range(maxi(first_row,ceili(spot.position.y/STEP)),mini(last_row,floori(spot.end.y/STEP))+1):
		for i in range(maxi(-BORDER,ceili(spot.position.x/STEP)),mini(WIDTH+BORDER,floori(spot.end.x/STEP))+1):
			var n := index(i,j)
			var p := Vector2(i,j)*STEP
			var h := points[n].y
			points[n].y = volume.trunks.level(p,h)
			offsets[n] += points[n].y-h
			if not beds.is_empty(): beds[n] = volume.trunks.level(p,beds[n])


# Only the largest craters show on this grid. The rest waits for broken().
func _shell(volume: Volume, grading: PackedFloat32Array) -> void:
	_origin = field.shift(_corner.x,_corner.y)
	_site = volume.standing(field)
	_loose = grading
	_plain.resize(points.size())
	for n in points.size(): _plain[n] = points[n].y
	var low := large(field,_site,_origin,Vector2i(-BORDER,first_row)*STEP,STEP,STRIDE,points.size())
	for n in low.size(): if low[n]!=0.: points[n].y += low[n]


# Depth of the largest craters on any grid of the plan.
static func large(front: Field, site: Field.Site, origin: Vector2i, start: Vector2i, step: int, wide: int, count: int) -> PackedFloat32Array:
	var low := PackedFloat32Array()
	low.resize(count)
	var bare := low.duplicate()
	var silt := low.duplicate()
	var at := origin+start
	Field.press(front.craters(Rect2(at,Vector2(wide-1,count/wide-1)*step),origin,site,Field.FROM_AFAR),at,step,wide,low,bare,silt)
	return low


# Heat of the fighting at the corners of a bay, ordered by Z, X.
func warmth(bay: Vector2i) -> Vector4:
	var p := _origin+bay*Volume.BAY
	return Vector4(field.heat(p.x,p.y),field.heat(p.x+Volume.BAY,p.y),field.heat(p.x,p.y+Volume.BAY),field.heat(p.x+Volume.BAY,p.y+Volume.BAY))


# Did the front cross this bay?
func scarred(bay: Vector2i) -> bool:
	if not field: return false
	var p := Vector2(_origin+bay*Volume.BAY)
	for k in 3: for i in 3: if field.heat(p.x+i*128.,p.y+k*128.)>0.: return true
	return false


## The ground of a bay on the front. Its corners rest on the 32 m triangles, so the
## bays around it fit. Any thread may ask first.
func broken(bay: Vector2i) -> Broken:
	_guard.lock()
	var known: Broken = _broken.get(bay)
	if not known:
		known = _dig_in(bay) if scarred(bay) else Broken.new()
		_broken[bay] = known
	_guard.unlock()
	return known


func _dig_in(bay: Vector2i) -> Broken:
	# Rows around the bay give both sides of an edge the same light.
	const HEM := 6
	const WIDE := ACROSS+1+2*HEM
	var start := bay*DIV
	var at := _origin+bay*Volume.BAY-Vector2i.ONE*HEM*Field.STEP
	var low := PackedFloat32Array()
	low.resize(WIDE*WIDE)
	var bare := low.duplicate()
	var silt := low.duplicate()
	Field.press(field.craters(Rect2(at,Vector2.ONE*(WIDE-1)*Field.STEP),_origin,_site),at,Field.STEP,WIDE,low,bare,silt)
	var rough := field.furrows(at,Field.STEP,WIDE)
	var warm := PackedFloat32Array() # Every 32 m.
	for k in range(-1,DIV+2): for i in range(-1,DIV+2): warm.append(field.heat(_origin.x+(start.x+i)*STEP,_origin.y+(start.y+k)*STEP))
	var heights := PackedFloat32Array()
	heights.resize(WIDE*WIDE)
	var hot := PackedFloat32Array()
	hot.resize(WIDE*WIDE)
	for j in WIDE:
		var cj := clampi(floori(float(j-HEM)/FINE),-1,DIV)
		var row := clampi(start.y+cj,first_row,last_row-1)
		var v := clampf(float(j-HEM)/FINE-(row-start.y),0.,1.)
		for i in WIDE:
			var ci := clampi(floori(float(i-HEM)/FINE),-1,DIV)
			var col := clampi(start.x+ci,-BORDER,WIDTH+BORDER-1)
			var u := clampf(float(i-HEM)/FINE-(col-start.x),0.,1.)
			var n := index(col,row)
			var w := (cj+1)*(DIV+3)+ci+1
			var a: float
			var loose: float
			var heat: float
			if u+v<=1.:
				var t := 1.-u-v
				a = _plain[n]*t+_plain[n+1]*u+_plain[n+STRIDE]*v
				loose = _loose[n]*t+_loose[n+1]*u+_loose[n+STRIDE]*v
				heat = warm[w]*t+warm[w+1]*u+warm[w+DIV+3]*v
			else:
				var t := u+v-1.
				a = _plain[n+STRIDE+1]*t+_plain[n+1]*(1.-v)+_plain[n+STRIDE]*(1.-u)
				loose = _loose[n+STRIDE+1]*t+_loose[n+1]*(1.-v)+_loose[n+STRIDE]*(1.-u)
				heat = warm[w+DIV+4]*t+warm[w+1]*(1.-v)+warm[w+DIV+3]*(1.-u)
			var m := j*WIDE+i
			hot[m] = heat
			heights[m] = a+low[m]
			if heat>0. and loose>0.: heights[m] += heat*loose*rough[m]
	var made := Broken.new()
	for j in range(HEM,WIDE-HEM):
		for i in range(HEM,WIDE-HEM):
			var m := j*WIDE+i
			made.heights.append(heights[m])
			made.normals.append(Vector3(heights[m-1]-heights[m+1],2.*Field.STEP,heights[m-WIDE]-heights[m+WIDE]).normalized())
			# Hollows see less of the sky, rims more. The sun stands overhead all day.
			var close := heights[m]-.25*(heights[m-3]+heights[m+3]+heights[m-3*WIDE]+heights[m+3*WIDE])
			var around := heights[m]-.25*(heights[m-HEM]+heights[m+HEM]+heights[m-HEM*WIDE]+heights[m+HEM*WIDE])
			made.tones.append(Color(minf(1.,bare[m]),hot[m],silt[m],clampf(.5+.42*close+.17*around,0.,1.)))
	return made


static func relief_key(world: Ring) -> int:
	return world.sub_seed(333,STEP)


# Local relief in metres. `z` counts from the lower wall. Distant pages draw the
# waterline with it as well, so near and far always share one coast.
static func bumps(world: Ring, x: int, z: int, key: int) -> float:
	var ridges := world._noise(x,z,256,key)
	var detail := world._noise(x,z,128,key+1)+.4*world._noise(x,z,64,key+2)
	var strength := .76+.48*world._noise(x,z,2048,key+3)
	var h := clampf((ridges*41.+detail*15.)*strength,-Volume.RELIEF,Volume.RELIEF)
	# Beaches, river banks and plains of the trial land lie flatter.
	if world.land: h *= world.land.rolling(x,z-Ring.HALF)
	return h


# River beds of the trial land, except on levelled ground.
static func dig(world: Ring, x: int, z: int, h: float, levelled: float) -> float:
	return h if levelled<=0. or not world.land.flows(x,z) else lerpf(h,world.land.dig(h,x,z),levelled)


# Share of the local relief left at every STEP between two lattice points.
# Feather local bumps into the roadbed. Keep the coarse grade and every
# pier datum. The same triangles remain authoritative for walking.
static func grades(volume: Volume, low: Vector2i, high: Vector2i) -> PackedFloat32Array:
	var wide := high.x-low.x+1
	var grading := PackedFloat32Array()
	grading.resize(wide*(high.y-low.y+1))
	grading.fill(1.)
	_grade(grading,low,high,volume.routes.highways,42.,115.)
	_grade(grading,low,high,volume.routes.lanes,48.,91.)
	_grade(grading,low,high,volume.trunks.beds(),24.,70.)
	_grade(grading,low,high,volume.routes.works.lines,42.,90.)
	_grade(grading,low,high,volume.trunks.aprons(),60.,150.)
	_grade(grading,low,high,volume.trunks.paths,42.,90.)
	# Remove only local bumps inside the pad. All shared bay edges retain
	# their original grade, so even a neighbouring plan can build them alone.
	_level(grading,volume,low,high)
	_smooth(grading,volume,low,high)
	return grading


# The largest craters wiped out every bump of the land they fell on.
static func _smooth(grading: PackedFloat32Array, volume: Volume, low: Vector2i, high: Vector2i) -> void:
	var start := Vector2i(volume.x-Volume.HALF,volume.z-Volume.HALF)+low*STEP
	var front := Field.reaching(volume.data,start.x,start.y,maxi(high.x-low.x,high.y-low.y)*STEP) as Field
	if not front or not front.crater: return
	var at := front.shift(start.x,start.y)
	var wide := high.x-low.x+1
	for n in grading.size():
		var t := front.blown(at.x+n%wide*STEP,at.y+n/wide*STEP)/front.crater.radius
		if t<1.6: grading[n] *= smoothstep(1.,1.6,t)


static func _level(grading: PackedFloat32Array, volume: Volume, low: Vector2i, high: Vector2i) -> void:
	for yard in volume.routes.works.yards: _flatten(grading,low,high,yard.cell,Vector2i.ONE)
	for lot in volume.factories.lots: if not lot.deck: _flatten(grading,low,high,lot.cell,lot.blocks)


# The same for yards and factories alone.
static func lots(volume: Volume, low: Vector2i, high: Vector2i) -> PackedFloat32Array:
	var grading := PackedFloat32Array()
	grading.resize((high.x-low.x+1)*(high.y-low.y+1))
	grading.fill(1.)
	_level(grading,volume,low,high)
	return grading


static func _flatten(grading: PackedFloat32Array, low: Vector2i, high: Vector2i, cell: Vector2i, blocks: Vector2i) -> void:
	for j in range(maxi(low.y,cell.y*DIV+1),mini(high.y,(cell.y+blocks.y)*DIV-1)+1):
		for i in range(maxi(low.x,cell.x*DIV+1),mini(high.x,(cell.x+blocks.x)*DIV-1)+1):
			grading[(j-low.y)*(high.x-low.x+1)+i-low.x] = 0.


static func _grade(grading: PackedFloat32Array, low: Vector2i, high: Vector2i, lines: PackedVector4Array, width: float, verge: float) -> void:
	for line in lines:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		var d := b-a
		var r := Rect2(a,Vector2.ZERO).expand(b).grow(verge)
		for j in range(maxi(low.y,ceili(r.position.y/STEP)),mini(high.y,floori(r.end.y/STEP))+1):
			for i in range(maxi(low.x,ceili(r.position.x/STEP)),mini(high.x,floori(r.end.x/STEP))+1):
				var p := Vector2(i*STEP,j*STEP)-a
				var dist := (p-d*clampf(p.dot(d)/d.length_squared(),0.,1.)).length()
				var n := (j-low.y)*(high.x-low.x+1)+i-low.x
				grading[n] = minf(grading[n],smoothstep(width,verge,dist))


# Highways, lanes and the slip roads that land on them, joined up.
func roads(volume: Volume) -> Graph:
	if graph: return graph
	var doors := PackedVector2Array() # Cores with a spiral that starts on the ground.
	for post in volume.cores.values(): if post.access: doors.append(Vector2(post.cell*Volume.BAY))
	graph = Graph.new(routes.highways,routes.lanes,volume.trunks.feet(),routes.works.lines,doors)
	return graph


func index(i: int, j: int) -> int:
	return (j-first_row)*STRIDE+i+BORDER


# Match the diagonal used by the rendered triangles. On an old front these are the
# fine ones, for walking, planting and building alike.
func height(x: float, z: float) -> float:
	if field:
		var bay := Vector2i(floori(x/Volume.BAY),floori(z/Volume.BAY)).clamp(Vector2i.ZERO,Vector2i.ONE*(Volume.SIDE-1))
		var fine := broken(bay).heights
		if not fine.is_empty():
			var px := (x-bay.x*Volume.BAY)/Field.STEP
			var pz := (z-bay.y*Volume.BAY)/Field.STEP
			var ci := clampi(floori(px),0,ACROSS-1)
			var cj := clampi(floori(pz),0,ACROSS-1)
			var fu := clampf(px-ci,0.,1.)
			var fv := clampf(pz-cj,0.,1.)
			var m := cj*(ACROSS+1)+ci
			if fu+fv<=1.: return fine[m]*(1.-fu-fv)+fine[m+1]*fu+fine[m+ACROSS+1]*fv
			return fine[m+ACROSS+2]*(fu+fv-1.)+fine[m+1]*(1.-fv)+fine[m+ACROSS+1]*(1.-fu)
	return broad(x,z)


# Open soil, heat and silt of the nearest point on a front.
func tone(x: float, z: float) -> Color:
	var bay := Vector2i(floori(x/Volume.BAY),floori(z/Volume.BAY))
	var p := ((Vector2(x,z)-Vector2(bay*Volume.BAY))/Field.STEP).round()
	return broken(bay).tones[int(p.y)*(ACROSS+1)+int(p.x)]


# Ruined houses with their middle in one bay.
func ruins(bay: Vector2i) -> Array:
	return Ruins.find(field,Rect2(_origin+bay*Volume.BAY,Vector2.ONE*Volume.BAY),_origin,_site) if field else []


func paving(bay: Vector2i) -> Array:
	return Ruins.paving(field,Rect2(_origin+bay*Volume.BAY,Vector2.ONE*Volume.BAY),_origin,_site) if field else []


# Bushes of one bay: plan X, plan Z, height, kind.
func scrub(bay: Vector2i) -> PackedVector4Array:
	if not scarred(bay): return PackedVector4Array()
	return field.regrowth(Rect2(_origin+bay*Volume.BAY,Vector2.ONE*Volume.BAY),_origin,_site,false)


# Water in the craters of one bay.
func ponds(bay: Vector2i) -> Array[Ponds.Pond]:
	if not field or not field.wet: return []
	if field.crater and _basin(bay): return [_lake]
	_guard.lock()
	var known = _ponds.get(bay)
	_guard.unlock()
	if known!=null: return known
	var found := Ponds.find(self,bay)
	_guard.lock()
	_ponds[bay] = found
	_guard.unlock()
	return found


# Does the lake of a hydrogen crater reach this bay?
func _basin(bay: Vector2i) -> bool:
	var middle := field.zero-Vector2(_origin)
	if middle.distance_to(middle.clamp(Vector2(bay*Volume.BAY),Vector2(bay*Volume.BAY)+Vector2.ONE*Volume.BAY))>field.crater.radius*.7: return false
	_guard.lock()
	if not _lake: _lake = Ponds.basin(field,middle)
	_guard.unlock()
	return not _lake.within(bay).is_empty()


# Water deep enough to lift the bed of, also from the bays around this one.
func lakes(bay: Vector2i) -> Array[Ponds.Pond]:
	var found: Array[Ponds.Pond] = []
	if not field or not field.wet: return found
	if field.crater and _basin(bay): return [_lake]
	var area := Rect2(_origin+bay*Volume.BAY,Vector2.ONE*Volume.BAY)
	for c in field.craters(area,_origin,_site,Field.NUKE):
		var home := Vector2i(((Vector2(c.x,c.z)-Vector2(_origin))/Volume.BAY).floor())
		if home!=home.clamp(Vector2i.ZERO,Vector2i.ONE*(Volume.SIDE-1)): continue
		for pond in ponds(home): if pond.kind==c.kind and pond not in found: found.append(pond)
	return found


# Height, mean temperature and moisture of the land around a bay.
func climate(bay: Vector2i) -> PackedFloat32Array:
	return _world.sample_at(_corner.x+bay.x*Volume.BAY+Volume.BAY/2,_corner.y+bay.y*Volume.BAY+Volume.BAY/2)


# Dead trunks of one bay, in the metres of the plan.
func snags(bay: Vector2i) -> PackedVector3Array:
	var found := PackedVector3Array()
	if not scarred(bay): return found
	for tree in field.snags(Rect2(_origin+bay*Volume.BAY,Vector2.ONE*Volume.BAY)):
		var p := Vector2(tree.x-_origin.x,tree.z-_origin.y)
		if not _site.blocked(p,1.,true) and not _site.housed(p,1.): found.append(Vector3(p.x,tree.y,p.y))
	return found


# The 32 m triangles, all that distant pages draw.
func broad(x: float, z: float) -> float:
	var i := clampi(floori(x/STEP),-BORDER,WIDTH+BORDER-1)
	var j := clampi(floori(z/STEP),first_row,last_row-1)
	var u := clampf(x/STEP-i,0.,1.)
	var v := clampf(z/STEP-j,0.,1.)
	var n := index(i,j)
	var b := points[n+1].y
	var c := points[n+STRIDE].y
	if u+v<=1.: return points[n].y*(1.-u-v)+b*u+c*v
	return points[n+STRIDE+1].y*(u+v-1.)+b*(1.-v)+c*(1.-u)


# Under a river or a lake of the trial land?
func drowned(x: float, z: float) -> bool:
	return _world.land!=null and _world.land.drowned(Ring.along(_corner.x+roundi(x)),_corner.y+roundi(z),1.)


# The same for a road. It keeps its course over the rivers of the trial land.
func road_height(x: float, z: float) -> float:
	if beds.is_empty(): return height(x,z)
	var land := _world.land
	var wx := Ring.along(_corner.x+floori(x))
	var wz := _corner.y+floori(z)
	if not land.flows(wx,wz): return height(x,z)
	var i := clampi(floori(x/STEP),-BORDER,WIDTH+BORDER-1)
	var j := clampi(floori(z/STEP),first_row,last_row-1)
	var u := clampf(x/STEP-i,0.,1.)
	var v := clampf(z/STEP-j,0.,1.)
	var n := index(i,j)
	var h := beds[n]*(1.-u-v)+beds[n+1]*u+beds[n+STRIDE]*v if u+v<=1. \
		else beds[n+STRIDE+1]*(u+v-1.)+beds[n+1]*(1.-v)+beds[n+STRIDE]*(1.-u)
	return maxf(h,land.deck(wx,wz,Vector2(x-floorf(x),z-floorf(z))))


func pick_bay(origin: Vector3, ray: Vector3, cell: Vector2i, nearest: float) -> float:
	var start := cell*DIV
	for j in range(start.y,start.y+DIV):
		for i in range(start.x,start.x+DIV):
			var n := index(i,j)
			var a = Geometry3D.ray_intersects_triangle(origin,ray,points[n],points[n+1],points[n+STRIDE])
			var b = Geometry3D.ray_intersects_triangle(origin,ray,points[n+1],points[n+STRIDE+1],points[n+STRIDE])
			if a!=null: nearest = minf(nearest,origin.distance_squared_to(a))
			if b!=null: nearest = minf(nearest,origin.distance_squared_to(b))
	return nearest
