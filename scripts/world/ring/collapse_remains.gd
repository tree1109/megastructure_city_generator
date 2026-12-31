extends "res://scripts/world/ring/solid_loft.gd"
## What a fallen deck leaves behind: torn slab still gripped by its column,
## and rubble on whatever stopped the fall. Shared by streaming, skyline and
## collision. Everything is a closed solid. Rubble never covers a route.
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const City := Terrace.City
const V := Terrace.V
const Section := preload("res://scripts/world/ring/deck_section.gd")
const TornFrame := preload("res://scripts/world/ring/torn_frame.gd")
const Loft := preload("res://scripts/world/ring/solid_loft.gd")
const Damage := preload("res://scripts/world/ring/column_damage.gd")
const UP := Vector3.UP
const RUST := "643f2b"
const SLAB := Color("6f7a79")
const DUST := Color("73736b")
const SEGMENTS := 6 # Per quadrant of a remnant.
const SIDES := 16 # Of a rubble mound.
const QUARTERS := [Vector2i(1,1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(-1,-1)]
var inks := PackedColorArray()
var bars: Array[Transform3D] = []
var frames: Array[TornFrame.Frame] = []
var webs: Array[Transform3D] = []
var mains: Array[Array] = [] # Round pipes with their ink.
var piles: Array[Pile] = []
var _v: V


class Pile:
	var center: Vector3
	var radius: float
	var height: float
	var salt: int
	var quarter := Vector2i.ZERO # Corner of a built deck, zero in the open.
	var rim := PackedFloat32Array() # Reach on each side.


func _init(volume: V,far := false) -> void:
	_v = volume
	lean = far
	close = not far


func tint(i: int) -> Color:
	return inks[i].darkened(.3) if raw[i] else inks[i]


func _ink(color: Color) -> void:
	var first := inks.size()
	inks.resize(vertices.size())
	for i in range(first,inks.size()): inks[i] = color


func _salt(i: int,y: int,k: int,stream: int) -> int:
	return roundi(_v.sampler._corner((_v.x>>8)+i-(V.SIDE>>1),y,(_v.z>>8)+k-(V.SIDE>>1),V.PERIOD,stream)*65535.)


# Broken floor around a post. The sector in each lost quadrant keeps its full
# depth at the column and tears off along a sloping, uneven face.
func around(post: V.Member,corner: Vector2i,damage: Damage) -> void:
	# Reach of the capital at its corners, by column family.
	var hold: float = Terrace.Column.bearing_radius(post)*[1.,1.25,1.085,1.25][post.style]+2.5
	for y in post.stops:
		var gone := damage.lost_at(y)
		if gone: _collar(corner,y,gone,int(post.loads.get(y,0)),hold,0.)


func around_core(post: V.Core,fallen: Dictionary,cut := INF) -> void:
	for y in post.stops:
		if y>cut-30.: break
		var gone := 0
		var held := 0
		for bit in 4:
			var key := Damage.deck_of(post.cell,y,bit)
			if not post.seats.has(key): continue
			held |= 1<<bit
			if fallen.has(key): gone |= 1<<bit
		if gone: _collar(post.cell,y,gone,held,V.Core.RADIUS+3.,V.Core.RADIUS-1.)


func _collar(corner: Vector2i,y: int,gone: int,held: int,hold: float,bore: float) -> void:
	var salt := _salt(corner.x,y,corner.y,4421)
	var size := hold+lerpf(7.,44.,pow(grain(salt,0),1.6))
	var axis := Vector3(corner.x*V.BAY,y,corner.y*V.BAY)
	for bit in 4:
		if not gone&(1<<bit): continue
		var turn: int = [0,1,3,2][bit] # Quadrants in order of angle.
		var key := Damage.deck_of(corner,y,bit)
		var bay := _v.surrounding_cell(key.x,key.z)
		if not bay.floors.has(y): continue
		var shape: PackedVector2Array = bay.shapes.get(y,PackedVector2Array(V.Plate.FULL))
		var origin := Vector2(bit&1,bit>>1)*V.BAY
		var top := PackedVector2Array()
		var widest := 0.
		for j in SEGMENTS+1:
			var step := posmod(turn*SEGMENTS+j,SEGMENTS*4)
			var angle := step*TAU/(SEGMENTS*4)
			var way := Vector2.from_angle(angle)
			var r := size*(.74+.5*grain(salt,step+3))
			# A floor still standing next door shares its side of the tear.
			if j in [0,SEGMENTS]:
				var next: int = [0,1,3,2][(turn+(1 if j else 3))%4]
				if held&(1<<next) and not gone&(1<<next): r = maxf(r*1.3,hold+20.)
			var middle := Vector2.from_angle((turn+.5)*PI*.5)
			r = minf(r,_reach(shape,origin,way,middle))
			widest = maxf(widest,r)
			r = maxf(r,hold)
			top.append(way*r)
		if widest<hold+2.: continue
		var first := vertices.size()
		# Lines as (level, share of the reach) from the bottom up.
		# The tear runs through the rooms of the box: skins, floors, webs. From
		# afar one floor has to do, a little thicker to stay visible.
		var plates: Array[Vector4] = [Vector4(-V.UNDERSIDE,-Section.SOLE,.58,.66),Vector4(-Section.FLOORS[1]-Section.THICK,-Section.FLOORS[1],.74,.74),Vector4(-Section.FLOORS[0]-Section.THICK,-Section.FLOORS[0],.86,.86),Vector4(-Section.SKIN,0.,.94,1.)]
		if lean: plates = [plates[0],Vector4(-22.5,-20.,.8,.8),plates[3]]
		for plate in plates:
			_layer(PackedVector2Array([Vector2(plate.x,plate.z),Vector2(plate.y,plate.w)]),top,hold,bore,turn,axis,salt+roundi(plate.x)*53)
		_layer(PackedVector2Array([Vector2(-Section.SOLE-.4,.1),Vector2(-Section.SKIN+.4,.1)]),top,hold,bore,turn,axis,salt)
		if not lean: _cells(top,hold,turn,axis,salt)
		for i in range(first,vertices.size()):
			if (vertices[i].y>y-.01 if lean else normals[i].y>.99): raw[i] = 0
		# Bars once ran on into the lost floor. The trusses at a column follow the
		# grid, see torn_frame.gd.
		for j in range(1,SEGMENTS):
			var far := top[j].length()
			if far<hold+3.: continue
			var way := Vector3(top[j].x,0,top[j].y)/far
			var side := way.cross(UP)
			if lean: continue # Bars are thinner than a pixel out there.
			for m in 3:
				var root := axis+way*far*.88+side*(m-1)*2.4-UP*lerpf(3.,34.,grain(salt,m*7+j+turn*40+160))
				var tip := root+way*lerpf(7.,15.,grain(salt,m*5+j+turn*40+190))-UP*lerpf(0.,5.,grain(salt,m+j+220))
				bars.append(rod(root,tip,.55))
				bars.append(rod(tip,tip+way*3.-UP*lerpf(2.,9.,grain(salt,m*3+j+250)),.55))


func _layer(levels: PackedVector2Array,top: PackedVector2Array,hold: float,bore: float,turn: int,axis: Vector3,salt: int) -> void:
	var rings: Array[PackedVector3Array] = []
	var marks := PackedByteArray()
	for entry in levels:
		var ring := PackedVector3Array()
		if bore==0.: ring.append(Vector3(0,entry.x,0))
		else:
			for m in range(V.Core.QUARTER,-1,-1):
				var p := Vector2.from_angle((turn+float(m)/V.Core.QUARTER)*PI*.5)*bore
				ring.append(Vector3(p.x,entry.x,p.y))
		for j in range(0,top.size(),2 if lean else 1):
			var far := top[j].length()
			var inner := minf(far,hold)
			var k := entry.y
			if k<1. and k>.2 and j%SEGMENTS: k = clampf(k+lerpf(-.12,.1,grain(salt,rings.size()*31+turn*SEGMENTS+j)),.4,1.)
			var p := top[j].normalized()*lerpf(inner,far,k)
			ring.append(Vector3(p.x,entry.x,p.y))
		rings.append(ring)
		marks.append(1)
	loft(rings,Transform3D(Basis.IDENTITY,axis),marks)
	_ink(SLAB if levels[0].y>.2 else SLAB.darkened(.45))


# Webs between the floors, and the mains that ran round the capital.
func _cells(top: PackedVector2Array,hold: float,turn: int,axis: Vector3,salt: int) -> void:
	for j in top.size():
		var far := top[j].length()
		if far<hold+5.: continue
		var way := Vector3(top[j].x,0,top[j].y)/far
		for s: Vector3 in [Vector3(Section.SKIN,Section.FLOORS[0],.86),Vector3(Section.FLOORS[0]+Section.THICK,Section.FLOORS[1],.74),Vector3(Section.FLOORS[1]+Section.THICK,Section.SOLE,.62)]:
			var long := (far-hold)*(s.z-lerpf(.08,.3,grain(salt,j*3+roundi(s.x)+turn*17)))
			var from := axis+way*(hold-.5)-UP*(s.x+s.y)*.5
			webs.append(rod(from,from+way*(long+.5),1.2,s.y-s.x))
		if j==0: continue
		var last := top[j-1].length()
		if last<hold+5.: continue
		var back := Vector3(top[j-1].x,0,top[j-1].y)/last
		for m: Array in [[8.4,2.2,.3,Section.WATER],[17.2,1.4,.36,Section.RUST],[29.6,2.2,.22,Section.WATER],[31.8,.9,.44,Section.PALE]]:
			if grain(salt,j*11+roundi(m[0])+turn*29)<.25: continue
			var a: Vector3 = axis+back*lerpf(hold,last,m[2])-UP*m[0]
			var b: Vector3 = axis+way*lerpf(hold,far,m[2])-UP*m[0]
			mains.append([rod(a,b,m[1]),m[3]])


# How far the lost floor used to reach from one corner of its bay.
static func _reach(shape: PackedVector2Array,origin: Vector2,way: Vector2,inward: Vector2) -> float:
	var from := origin+inward*.5+way*8.
	if not Geometry2D.is_point_in_polygon(from,shape): return 0.
	return _exit(shape,from,way)+8.


static func _exit(shape: PackedVector2Array,from: Vector2,way: Vector2) -> float:
	var best := 400.
	var far := from+way*400.
	for i in shape.size():
		var hit = Geometry2D.segment_intersects_segment(from,far,shape[i-1],shape[i])
		if hit!=null: best = minf(best,from.distance_to(hit))
	return best


static func _strip(a: Vector2,b: Vector2,half: float) -> PackedVector2Array:
	var d := (b-a).normalized() if a!=b else Vector2.RIGHT
	var s := d.orthogonal()*half
	a -= d*half
	b += d*half
	return PackedVector2Array([a-s,b-s,b+s,a+s])


static func _rect(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


# Rubble of the storeys above on a surviving deck. Streets, yards, stairs and
# standing buildings stay clear. A corner taken by rubble is not rebuilt.
func on_deck(city: City,history: Terrace.History,key: Vector3i,form: Terrace) -> void:
	survey(city,history,key,form)
	for pile in piles: _heap(pile,history.decks[key].debris,pile.salt,Callable())


# Where rubble lies on a deck, without building it.
func survey(city: City,history: Terrace.History,key: Vector3i,form: Terrace) -> void:
	var storeys := history.decks[key].debris
	if not storeys or form.plan.size()<3: return
	var salt := _salt(key.x,key.y,key.z,4433)
	var center := Vector2(key.x,key.z)*V.BAY+Vector2.ONE*128.
	var dirs: Array = city.street_arms.get(key,[])
	var blocked: Array[PackedVector2Array] = []
	for s in city.edge_roads.near(key): blocked.append(_strip(Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z),s.half+5.))
	for way in city.viaducts.list:
		for end: float in [0.,way.length]:
			if way.level_of(end)!=key.y: continue
			var a: Vector3 = way.at(end)
			var b: Vector3 = way.at(end+(-city.viaducts.LANDING if end==0. else city.viaducts.LANDING))
			if absf(a.x-center.x)<260. and absf(a.z-center.y)<260.: blocked.append(_strip(Vector2(a.x,a.z),Vector2(b.x,b.z),city.viaducts.HALF+5.))
	for hole in form.openings:
		var quad := PackedVector2Array()
		for q: Vector2 in [Vector2(-5,-5),Vector2(hole.width+5.,-5),Vector2(hole.width+5.,hole.depth+5.),Vector2(-5,hole.depth+5.)]:
			var p := hole.at(q.x,q.y)
			quad.append(Vector2(p.x,p.z))
		blocked.append(quad)
	for post in _v.cores.values():
		var at := Vector2(post.cell)*V.BAY
		if absf(at.x-center.x)<300. and absf(at.y-center.y)<300.: blocked.append(_rect(Rect2(at,Vector2.ZERO).grow(V.Core.RADIUS+9.)))
	# So do the houses, stalls and yards along a cut edge.
	if _v.is_partial(key):
		for house in preload("res://scripts/world/ring/edge_quarter.gd").new(city,key,form).lots:
			var foot := PackedVector2Array()
			for q: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				var p: Vector3 = house.frame*Vector3(q.x*(house.size.x*.5+2.),0,q.y*(house.size.z*.5+2.))
				foot.append(Vector2(p.x,p.z))
			blocked.append(foot)
	blocked.append_array(city.viaducts.parts(Rect2(center,Vector2.ZERO).grow(150.),key.y,key.y+45.,4.))
	var lot := city.plan.parcels[key]
	var bays: Array[Vector2i] = []
	var works: Array = city.special.get(key,[])
	if dirs.is_empty() and not city.sites_at.has(key):
		# No street of the plan is left where an old quarter has its lanes.
		if works.is_empty() and city.grown.around(key).is_empty(): bays.append(Vector2i.ZERO)
	else:
		for q: Vector2i in QUARTERS:
			var at := Vector2i(key.x+int(q.x>0),key.z+int(q.y>0))
			if _v.cores.has(at) or city.plazas.get(key,Vector3i.ZERO)==Vector3i(q.x,0,q.y): continue
			if lot.core and _v.has_riser(at.x,at.y): continue
			# Yards, basins and machine halls of a special bay are standing too.
			if works.any(func(yard): return Vector2i(yard.corner)==q) or city.grown.field_at(key,q): continue
			var taken := false
			for site in city.sites_at.get(key,[]):
				var off: Vector2 = Vector2(site.bounds.get_center().x,site.bounds.get_center().z)-center
				if signf(off.x)==q.x and signf(off.y)==q.y: taken = true
			if not taken: bays.append(q)
	var found := 0
	var limit := 1+mini(3,storeys)
	# Below a hole most of it lies in one place.
	var under := history.decks[key].under
	if under!=Vector2i.ZERO:
		var near := center+Vector2(under)*20.
		if _pile(center+Vector2(under)*64.,key.y,storeys+1,salt+977,_rect(Rect2(near,Vector2(under)*92.).abs()),form.plan,blocked,under): found += 1
		bays.erase(under)
	for n in bays.size():
		if found>=limit: break
		var q := bays[(n+salt)%bays.size()]
		var room := form.plan
		if q!=Vector2i.ZERO:
			var near := center+Vector2(q)*24.
			var far := center+Vector2(q)*110.
			room = _rect(Rect2(near,far-near).abs())
		for attempt in 3 if q==Vector2i.ZERO else 1:
			var jitter := Vector2(grain(salt,attempt*2+n*7+1)-.5,grain(salt,attempt*2+n*7+2)-.5)
			var at := center+(Vector2(q)*67. if q else Vector2.ZERO)+jitter*(22. if q else 150.)
			if _pile(at,key.y,storeys,salt+n*31+attempt,room,form.plan,blocked,q): found += 1


# Rubble below a stack that fell all the way to the terrain. One field runs
# through all the bays of a collapse, so neighbours meet without a seam.
func on_ground(cell: Vector2i,rubble: Dictionary,altitude: Callable) -> void:
	var near: Dictionary[Vector2i,int] = {}
	for k in range(-1,2):
		for i in range(-1,2):
			var q := cell+Vector2i(i,k)
			if rubble.has(q): near[q] = rubble[q]
	if near.is_empty(): return
	var storeys: int = rubble.get(cell,0)
	var salt := _salt(cell.x,0,cell.y,4441)
	var home := Rect2(Vector2(cell)*V.BAY,Vector2.ONE*V.BAY)
	_obstacles(cell,home)
	var n := 32 if close else (8 if lean else 16)
	var step := float(V.BAY)/n
	var rows: Array[PackedVector3Array] = []
	var most := 0.
	var world := Vector2(posmod(_v.x>>8,4096)-(V.SIDE>>1),posmod(_v.z>>8,4096)-(V.SIDE>>1))*V.BAY
	for k in n+1:
		var row := PackedVector3Array()
		for i in n+1:
			var p := home.position+Vector2(i,k)*step
			# Uneven facets inside the bay. Its border has to meet the next one.
			if i>0 and i<n and k>0 and k<n: p += Vector2(grain(salt,i*67+k),grain(salt+1,i*67+k))*step*.6-Vector2.ONE*step*.3
			var h := _depth(p,p+world,near)
			var ground: float = altitude.call(p)
			if ground<3.: h = minf(h,0.)
			most = maxf(most,h)
			row.append(Vector3(p.x,ground+(h if h>.05 else -2.5),p.y))
			_raised.append(int(h>.05))
		rows.append(row)
	if most<1.: return
	var pile := Pile.new()
	pile.center = Vector3(home.get_center().x,altitude.call(home.get_center()),home.get_center().y)
	pile.radius = 128.
	pile.height = most
	pile.salt = salt
	piles.append(pile)
	_field(rows,salt)
	_scatter(cell,home,world,near,maxi(storeys,1),salt,altitude,1. if storeys else .3)


var close := true # Full grain. Farther bays keep the shape and the large plates.
var snapped_posts := {} # Corners whose shaft broke.
var _raised := PackedByteArray()
var _strips: Array[Vector4] = [] # Carriageways, with their clear half widths.
var _clear := PackedFloat32Array()
var _yards: Array[Rect2] = []
var _feet: Array[Vector3] = [] # Columns that gather rubble, and their size.


func _obstacles(cell: Vector2i,home: Rect2) -> void:
	var routes := _v.routes
	var wide := home.grow(70.)
	for entry: Array in [[routes.highways,29.],[routes.lanes,13.],[routes.works.lines,14.],[routes.paths,7.]]:
		for line: Vector4 in entry[0]:
			var a := Vector2(line.x,line.y)
			var b := Vector2(line.z,line.w)
			if not wide.grow(entry[1]).intersects(Rect2(a,b-a).abs().grow(1.)): continue
			_strips.append(line)
			_clear.append(entry[1])
	for yard in routes.works.yards:
		if absi(yard.cell.x-cell.x)<2 and absi(yard.cell.y-cell.y)<2: _yards.append(Rect2(Vector2(yard.cell)*V.BAY+Vector2.ONE*152.,Vector2.ZERO).grow(82.))
	for stand in _v.trunks.stands(): if not stand.hall and wide.has_point(stand.lifts()): _yards.append(Rect2(stand.lifts(),Vector2.ZERO).grow(30.))
	for house in routes.houses: if wide.has_point(house.point): _yards.append(Rect2(house.point,Vector2.ZERO).grow(15.))
	for k in range(-1,3):
		for i in range(-1,3):
			var c := cell+Vector2i(i,k)
			if _v.cores.has(c): _yards.append(Rect2(Vector2(c)*V.BAY,Vector2.ZERO).grow(V.Core.RADIUS+16.))
			elif _v.posts.has(c): _feet.append(Vector3(c.x*V.BAY,c.y*V.BAY,_v.posts[c].box.size.x*.5))


# Room left beside every carriageway, yard and house.
func _room(p: Vector2) -> float:
	var best := 400.
	for i in _strips.size():
		var line := _strips[i]
		var a := Vector2(line.x,line.y)
		best = minf(best,Geometry2D.get_closest_point_to_segment(p,a,Vector2(line.z,line.w)).distance_to(p)-_clear[i])
	for r in _yards: best = minf(best,p.distance_to(p.clamp(r.position,r.end))-1.)
	return best


# Loose fill over the footprint of the lost floors. A storey of box deck
# bulks up to about four metres, a part of which spills over the borders.
func _depth(p: Vector2,world: Vector2,near: Dictionary[Vector2i,int]) -> float:
	var full := 0.
	for q in near:
		var r := Rect2(Vector2(q)*V.BAY,Vector2.ONE*V.BAY)
		var out := p.distance_to(p.clamp(r.position,r.end))
		# Ragged toe instead of the outline of the bay.
		var reach := 26.+52.*_noise(world.x,world.y,37.,9)
		full = maxf(full,minf(30.,5.+4.4*near[q])*(1.-smoothstep(0.,reach,out)))
	if full<=0.: return 0.
	var room := _room(p)
	if room<=0.: return 0.
	var foot := 0.
	for post in _feet:
		var away := maxf(0.,p.distance_to(Vector2(post.x,post.y))-post.z)
		foot = maxf(foot,exp(-away/24.))
	var h := full*(.2+1.35*_noise(world.x,world.y,58.,1)*_noise(world.x,world.y,25.,2)+1.15*foot)
	h += minf(full,11.)*(.8*_noise(world.x,world.y,12.,3)-.3)
	return h*smoothstep(0.,34.,room)


static func _noise(x: float,y: float,size: float,stream: int) -> float:
	x /= size
	y /= size
	var i := floori(x)
	var j := floori(y)
	var u := smoothstep(0.,1.,x-i)
	var v := smoothstep(0.,1.,y-j)
	var salt := stream*7919+911
	var a := lerpf(grain(salt+j,i),grain(salt+j,i+1),u)
	return lerpf(a,lerpf(grain(salt+j+1,i),grain(salt+j+1,i+1),u),v)


# Closed slab with the rubble as its top. Hidden quads below the terrain are
# left out, together with the floor under them.
func _field(rows: Array[PackedVector3Array],salt: int) -> void:
	var n := rows.size()-1
	var drop := Vector3.UP*7.
	var used := {}
	for k in n:
		for i in n:
			var high := false
			for q: Vector2i in [Vector2i(i,k),Vector2i(i+1,k),Vector2i(i+1,k+1),Vector2i(i,k+1)]:
				if _raised[q.y*(n+1)+q.x]: high = true
			if high: used[Vector2i(i,k)] = true
	var start := vertices.size()
	if lean:
		var ids := {}
		for q: Vector2i in used:
			for d: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),Vector2i(0,1)]:
				if ids.has(q+d): continue
				ids[q+d] = vertices.size()-start
				vertices.append(rows[q.y+d.y][q.x+d.x])
				vertices.append(rows[q.y+d.y][q.x+d.x]-drop)
		raw.resize(vertices.size())
		for q: Vector2i in used:
			var c := [ids[q],ids[q+Vector2i(1,0)],ids[q+Vector2i(1,1)],ids[q+Vector2i(0,1)]]
			_quad(c[0],c[1],c[2],c[3],start)
			_quad(c[3]+1,c[2]+1,c[1]+1,c[0]+1,start)
			for side in 4:
				if used.has(q+[Vector2i(0,-1),Vector2i(1,0),Vector2i(0,1),Vector2i(-1,0)][side]): continue
				var a: int = c[side]
				var b: int = c[(side+1)%4]
				_quad(a,a+1,b+1,b,start)
		_ink(SLAB.lerp(DUST,.38).darkened(.1))
		return
	for q: Vector2i in used:
		var c: Array[Vector3] = [rows[q.y][q.x],rows[q.y][q.x+1],rows[q.y+1][q.x+1],rows[q.y+1][q.x]]
		var tone := SLAB.lerp(DUST,.75*grain(salt,q.y*64+q.x)).darkened(.2*grain(salt,q.y*64+q.x+9000))
		_face(c[0],c[1],c[2],tone)
		_face(c[0],c[2],c[3],tone.darkened(.06*grain(salt,q.y*64+q.x+5000)))
		_face(c[2]-drop,c[1]-drop,c[0]-drop,DUST)
		_face(c[3]-drop,c[2]-drop,c[0]-drop,DUST)
		for side in 4:
			if used.has(q+[Vector2i(0,-1),Vector2i(1,0),Vector2i(0,1),Vector2i(-1,0)][side]): continue
			var a := c[side]
			var b := c[(side+1)%4]
			_face(a,a-drop,b-drop,DUST)
			_face(a,b-drop,b,DUST)


func _quad(a: int,b: int,c: int,d: int,start: int) -> void:
	for i: int in [a,b,c,a,c,d]: indices.append(base+start+i)


func _face(a: Vector3,b: Vector3,c: Vector3,tone: Color) -> void:
	var normal := (c-a).cross(b-a).normalized()
	for p: Vector3 in [a,b,c]:
		indices.append(vertices.size())
		vertices.append(p)
		normals.append(normal)
		uv.append(Vector2(.5,.5))
		raw.append(0)
		inks.append(tone)


# Broken floor plates, beams, shaft sections and blocks lie across the field.
func _scatter(cell: Vector2i,home: Rect2,world: Vector2,near: Dictionary[Vector2i,int],storeys: int,salt: int,altitude: Callable,share: float) -> void:
	var large := roundi(minf(44.+storeys*13.,130.)*share*(.25 if lean else 1.))
	for i in large:
		var p := home.position+Vector2(grain(salt,i*9+1),grain(salt,i*9+2))*V.BAY
		if i%4==0 and not _feet.is_empty():
			# Slabs slid down the shafts and lean on their feet.
			var post := _feet[hash(Vector2i(salt,i))%_feet.size()]
			var q := Vector2(post.x,post.y)+Vector2.from_angle(grain(salt,i*9+3)*TAU)*(post.z+lerpf(4.,26.,grain(salt,i*9+4)))
			if home.has_point(q): p = q
		var h := _depth(p,p+world,near)
		var span := lerpf(18. if lean else 8.,42.,pow(grain(salt,i*9+5),2.))
		if h<2.5 or _room(p)<span*.9: continue
		var level: float = altitude.call(p)
		if level<3.: continue
		var at := Vector3(p.x,level+h+span*lerpf(-.05,.14,grain(salt,i*9+6)),p.y)
		var spin := grain(salt,i*9+7)*TAU
		var tilt := lerpf(.12,1.,pow(grain(salt,i*9+8),1.2))
		if i%7==3:
			var long := lerpf(16.,46.,grain(salt,i+700))
			if _room(p)<long*.5: continue
			var d := Vector3.RIGHT.rotated(UP,spin)*long*.5*cos(tilt*.5)+UP*long*.5*sin(tilt*.5)
			frames.append(_lattice(at-d,at+d,1.6,2.6,salt+i))
			continue
		var turn := Basis(Vector3.RIGHT.rotated(UP,spin*3.),tilt)*Basis(UP,spin)
		_plate(Transform3D(turn,at),span,clampf(span*lerpf(.16,.4,grain(salt,i*9)),2.,7.),hash(Vector2i(salt,i+900)))
	# Lengths of the shafts that snapped lie beside their stumps.
	for post in _feet:
		var c := Vector2i(roundi(post.x/V.BAY),roundi(post.y/V.BAY))
		var seed_id := _salt(c.x,1,c.y,4447)
		var spin := grain(seed_id,1)*TAU
		var long := post.z*lerpf(1.6,3.,grain(seed_id,2))
		var way := Vector2.from_angle(spin)
		var p := Vector2(post.x,post.y)+way*(post.z+9.+long*.5)
		if not snapped_posts.has(c) or not home.has_point(p) or _room(p)<long*.62: continue
		_drum(Vector3(p.x,altitude.call(p)+_depth(p,p+world,near)+post.z*.45,p.y),way,post.z,long,seed_id)


# A length of broken shaft on its side.
func _drum(at: Vector3,way: Vector2,radius: float,long: float,salt: int) -> void:
	var sides := 24 if close else 12
	var rings: Array[PackedVector3Array] = []
	var marks := PackedByteArray()
	for k in 6:
		var out: float = [.45,.97,1.,1.,.97,.45][k]
		var ring := PackedVector3Array()
		for i in sides:
			var p := Vector2.from_angle(i*TAU/sides)*radius*.93*out
			var y := long*(-.5 if k<3 else .5)
			if k in [1,4]: y += lerpf(-3.5,3.5,grain(salt,i+k*40))
			elif k in [0,5]: y += lerpf(-2.,2.,grain(salt,i+k*40))*1.2
			else: y += 5. if k==2 else -5.
			ring.append(Vector3(p.x,y,p.y))
		rings.append(ring)
		marks.append(int(k!=2 and k!=3))
	var lie := Vector3(way.x,lerpf(-.16,.1,grain(salt,3)),way.y).normalized()
	var turn := Basis(Quaternion(UP,lie))
	loft(rings,Transform3D(turn,at),marks)
	_ink(SLAB.lightened(.06))
	for i in 9:
		for end: float in [-1.,1.]:
			var p := Vector2.from_angle((i+grain(salt,i+300))*TAU/9.)*radius*.8
			var root := turn*Vector3(p.x,end*(long*.5-2.),p.y)+at
			bars.append(rod(root,root+turn*Vector3(lerpf(-3.,3.,grain(salt,i+320)),end*lerpf(5.,11.,grain(salt,i+340)),lerpf(-3.,3.,grain(salt,i+360))),.6))


# Fill the free ground around a point, side by side, up to the wanted size.
func _pile(at: Vector2,y: float,storeys: int,salt: int,room: PackedVector2Array,floor_shape: PackedVector2Array,blocked: Array[PackedVector2Array],quarter: Vector2i) -> bool:
	if not Geometry2D.is_point_in_polygon(at,room): return false
	if not floor_shape.is_empty() and not Geometry2D.is_point_in_polygon(at,floor_shape): return false
	for shape in blocked:
		if Geometry2D.is_point_in_polygon(at,shape): return false
	var pile := Pile.new()
	var wanted := minf(124.,32.+27.*sqrt(storeys))*lerpf(.75,1.1,grain(salt,60))
	var mean := 0.
	for i in SIDES:
		var way := Vector2.from_angle(i*TAU/SIDES)
		var r := minf(wanted*(.78+.4*grain(salt,i+70)),_exit(room,at,way)-2.)
		if not floor_shape.is_empty(): r = minf(r,_exit(floor_shape,at,way)-4.)
		for shape in blocked: r = minf(r,_exit(shape,at,way))
		pile.rim.append(r)
	# Between two sides the outline is straight, so level out narrow slots.
	for i in SIDES:
		var way := Vector2.from_angle((i+.5)*TAU/SIDES)
		var r := _exit(room,at,way)-2.
		if not floor_shape.is_empty(): r = minf(r,_exit(floor_shape,at,way)-4.)
		for shape in blocked: r = minf(r,_exit(shape,at,way))
		pile.rim[i] = minf(pile.rim[i],r)
		pile.rim[(i+1)%SIDES] = minf(pile.rim[(i+1)%SIDES],r)
	for i in SIDES: pile.rim[i] = minf(pile.rim[i],maxf(6.,minf(pile.rim[i-1],pile.rim[(i+1)%SIDES])*1.7))
	for r in pile.rim: mean += r/SIDES
	if mean<17.: return false
	for i in SIDES:
		if pile.rim[i]<5.: return false
	for other in piles:
		if Vector2(other.center.x,other.center.z).distance_to(at)<(other.radius+mean)*.7: return false
	pile.center = Vector3(at.x,y,at.y)
	pile.radius = mean
	pile.quarter = quarter
	pile.salt = salt
	pile.height = minf(mean*.64,(6.+17.*sqrt(storeys))*lerpf(.8,1.15,grain(salt,61)))
	piles.append(pile)
	return true


func _surface(p: Vector2,altitude: Callable,base: float) -> float:
	return altitude.call(p) if altitude.is_valid() else base


func _heap(pile: Pile,storeys: int,salt: int,altitude: Callable) -> void:
	var c := Vector2(pile.center.x,pile.center.z)
	var rings: Array[PackedVector3Array] = []
	var marks := PackedByteArray()
	for entry: Vector2 in [Vector2(1.,-5.),Vector2(1.,.0),Vector2(.80,.30),Vector2(.52,.66),Vector2(.22,.94)]:
		var ring := PackedVector3Array()
		var line := rings.size()
		for i in SIDES:
			var way := Vector2.from_angle(i*TAU/SIDES)
			var k := entry.x*(1. if line<2 else lerpf(.86,1.12,grain(salt,line*41+i)))
			var p := way*pile.rim[i]*minf(k,1.)
			var base := _surface(c+p,altitude,pile.center.y)-pile.center.y
			var h := entry.y if line<2 else pile.height*clampf(entry.y+lerpf(-.17,.17,grain(salt,line*53+i)),.05,1.1)
			if line==0 and not altitude.is_valid(): h = -1.
			ring.append(Vector3(p.x,base*(1.-(0. if line<2 else entry.y))+h,p.y))
		rings.append(ring)
		marks.append(0)
	loft(rings,Transform3D(Basis.IDENTITY,pile.center),marks)
	_ink(DUST)
	# Broken floor plates lie across the heap.
	for n in 7+mini(18,storeys*3)+int(pile.radius/14.):
		var i := hash(Vector2i(salt,n))%SIDES
		var span := lerpf(8.,minf(22.+storeys*2.5,pile.rim[i]*.46),pow(grain(salt,n*7+300),1.7))
		var along := grain(salt,n*7+301)
		var room := pile.rim[i]-span
		if room<0.: continue
		var way := Vector2.from_angle(i*TAU/SIDES)
		var p := way*room*sqrt(along)
		var share := p.length()/pile.rim[i]
		var base := _surface(c+p,altitude,pile.center.y)
		var y := base+pile.height*clampf(1.05-share*share*1.15,.1,1.)*lerpf(.75,1.02,grain(salt,n*7+302))
		var spin := grain(salt,n*7+303)*TAU
		var tilt := lerpf(.12,.75,grain(salt,n*7+304))
		var outward := Vector3(way.x,0,way.y).cross(UP)
		var b := Basis(outward,-tilt)*Basis(UP,spin)
		_plate(Transform3D(b,Vector3(c.x+p.x,y,c.y+p.y)),span,span*lerpf(.22,.42,grain(salt,n*7+305)),hash(Vector2i(salt,n+900)))
	for n in 3+mini(8,storeys*2):
		var i := hash(Vector2i(salt,n+50))%SIDES
		var way := Vector2.from_angle(i*TAU/SIDES)
		var long := lerpf(14.,34.,grain(salt,n+500))
		if long*.5>pile.rim[i]*.6: continue
		var p := c+way*(pile.rim[i]-long*.5)*grain(salt,n+520)*.7
		var y := _surface(p,altitude,pile.center.y)+pile.height*lerpf(.45,.9,grain(salt,n+540))
		var d := Vector3.RIGHT.rotated(UP,grain(salt,n+560)*TAU)*long*.5+UP*lerpf(-6.,9.,grain(salt,n+580))
		var at := Vector3(p.x,y,p.y)
		frames.append(_lattice(at-d,at+d,1.6,2.3,salt+n))


func _lattice(a: Vector3,b: Vector3,wide: float,high: float,salt: int) -> TornFrame.Frame:
	var frame := TornFrame.Frame.new()
	frame.form = TornFrame.Form.LATTICE
	frame.root = a
	frame.out = (b-a).normalized()
	frame.length = a.distance_to(b)
	frame.wide = wide
	frame.high = high
	frame.salt = salt
	return frame


func _plate(at: Transform3D,span: float,thick: float,salt: int) -> void:
	var sides := 6+salt%3
	var rings: Array[PackedVector3Array] = [PackedVector3Array(),PackedVector3Array()]
	for i in sides:
		var p := Vector2.from_angle((i+lerpf(-.3,.3,grain(salt,i)))*TAU/sides)*span*lerpf(.62,1.,grain(salt,i+20))
		var q := p*lerpf(.8,1.,grain(salt,i+40))
		rings[0].append(Vector3(q.x,-thick*.5,q.y))
		rings[1].append(Vector3(p.x,thick*.5,p.y))
	var first := vertices.size()
	loft(rings,at,PackedByteArray([1,1]))
	_ink(SLAB)
	for i in range(first,vertices.size()):
		if ((i-first)>=sides if lean else normals[i].dot(at.basis.y)>.98): raw[i] = 0
	if not close or span<12.: return
	for i in range(0,sides,2):
		var root := (rings[0][i]+rings[1][i])*.5
		var way := (root*Vector3(1,0,1)).normalized()
		for m in 2:
			var from := root*.92+way.cross(UP)*(m*1.8-.9)
			var tip := from+way*lerpf(3.,8.,grain(salt,i+m+60))+UP*lerpf(-1.,3.,grain(salt,i+m+70))
			bars.append(rod(at*from,at*tip,.4))
