extends RefCounted
## Draws a park for every group of planted bays on a storey, once the history
## of a plan has settled which of them still stand. The drawing has the form
## of park_site.gd. All plans start on the same grid of 4,096 m, so everyone
## who opens this one finds the same parks. No water leaves it.
const Site := preload("res://scripts/world/ring/park_site.gd")
const Zones := preload("res://scripts/world/ring/district_plan.gd")
const Access := preload("res://scripts/world/ring/core_access.gd")
const Flora := preload("res://scripts/world/ring/flora.gd")
const Wounds := preload("res://scripts/world/ring/park_wounds.gd")
const BAY := 256.
const SIDE := 16
const COLLAR := 76. # Paved ring around a core.
const VERGE := 8. # From the road along the outer edge to the soil.
const DIRS := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
const POND := 30. # Smallest radius.
const NAMES := ["長青","迎曦","映月","聽雨","松濤","晚風","望雲","臨江","半山","安和","永樂","景明","芳洲","石徑","朝陽","秋水","歸雁","拾光","柳岸","靜思","觀瀾","百草","雲梯","青苔"]
var history
var city
var volume
var parks: Array[Dictionary] = []
var _cuts := {} # Bays that a road along the outer edge crosses, by storey and bay.


## Finds the parks of a plan and tells its volume about them.
static func open(past) -> void:
	var survey := new(past)
	var found: Dictionary[Vector3i,int] = {}
	for site in survey.parks:
		var index := Site.register(site)
		for c: Vector2i in site.bays: found[Vector3i(c.x,site.level,c.y)] = index
	past.city.plan.volume.parks = found


func _init(past) -> void:
	history = past
	city = past.city
	volume = city.plan.volume
	var free: Dictionary[Vector3i,bool] = {}
	for key: Vector3i in city.plan.parcels: if _suits(key): free[key] = true
	# A few bays on the edge of a park keep their open frame.
	for key: Vector3i in free.keys():
		if city.plan.parcels[key].frame!=Zones.Frame.WHOLE or key.x in [0,SIDE-1] or key.z in [0,SIDE-1]: continue
		var beside := 0
		for d: Vector2i in DIRS: beside += int(free.has(key+Vector3i(d.x,0,d.y)))
		if beside<2 and _chance(key,1)<.5: free.erase(key)
	var done := {}
	for key: Vector3i in free:
		if done.has(key): continue
		done[key] = true
		var bays: Array[Vector2i] = [Vector2i(key.x,key.z)]
		var i := 0
		while i<bays.size():
			for d: Vector2i in DIRS:
				var q := Vector3i(bays[i].x+d.x,key.y,bays[i].y+d.y)
				if not free.has(q) or done.has(q): continue
				done[q] = true
				bays.append(Vector2i(q.x,q.z))
			i += 1
		bays.sort()
		parks.append(Drawing.new(self,bays,key.y).site)


# A number between 0 and 1 that belongs to a bay of the world.
func _chance(key: Vector3i, n: int) -> float:
	var low := Site.low(volume)
	return volume.sampler._corner(low.x+key.x,key.y,low.y+key.z,volume.PERIOD,5100+n)


# Whole bays without anything that would stand in the soil or hang into it.
func _suits(key: Vector3i) -> bool:
	if city.plan.parcels[key].kind!=Zones.NATURE or history.fallen.has(key) or volume.is_partial(key): return false
	if history.holes.has(key) or history.pits.has(key): return false
	if history.decks[key].debris or volume.factories.holds(key) or volume.trunks.carried(key): return false
	if not city.special.get(key,[]).is_empty() or city.street_arms.has(key) or Site.listed(volume,key)>=0: return false
	var box := Rect2(Vector2(key.x,key.z)*BAY,Vector2.ONE*BAY)
	if city.viaducts.on_pier(box,key.y) or city.viaducts.fills(box,key.y-Site.DEPTH-6.,key.y+4.): return false
	for road in city.viaducts.list: if key in road.ends: return false
	# The road along the outer edge may cut off a corner, but not a side.
	var cuts: Variant = _corners(key)
	if cuts==null: return false
	_cuts[key] = cuts
	return true


# Ends and inward normal of every cut, or null where the road takes more.
func _corners(key: Vector3i) -> Variant:
	var box := Rect2(Vector2(key.x,key.z)*BAY,Vector2.ONE*BAY)
	var runs := {}
	for d: Vector3i in [Vector3i.ZERO,Vector3i.RIGHT,Vector3i.LEFT,Vector3i.BACK,Vector3i.FORWARD]:
		for s in city.edge_roads.pieces.get(key+d,[]):
			var a := Vector2(s.a.x,s.a.z)
			var b := Vector2(s.b.x,s.b.z)
			if not Geometry2D.is_point_in_polygon((a+b)*.5,_square(box.grow(s.half))) and not box.grow(s.half).has_point(a) and not box.grow(s.half).has_point(b): continue
			if s.out==Vector3.ZERO: return null # A spur into the bay.
			if not runs.has(s.run): runs[s.run] = []
			runs[s.run].append([a,b,s.half,Vector2(s.out.x,s.out.z)])
	var cuts := []
	for run in runs:
		var out := Vector2.ZERO
		for s: Array in runs[run]: out += s[3]*s[0].distance_to(s[1])
		if out.length()<.1: return null
		out = out.normalized()
		if minf(absf(out.x),absf(out.y))<.3: return null
		var near := INF
		for s: Array in runs[run]: near = minf(near,minf(s[0].dot(out),s[1].dot(out))-s[2]-VERGE)
		# Where the line meets the two sides at its corner.
		var corner := box.position+Vector2(BAY if out.x>0. else 0.,BAY if out.y>0. else 0.)
		var deep := corner.dot(out)-near
		if deep<=1.: continue
		var a := corner-Vector2(deep/out.x,0.)
		var b := corner-Vector2(0.,deep/out.y)
		if absf(a.x-corner.x)>BAY*.72 or absf(b.y-corner.y)>BAY*.72: return null
		cuts.append([key.x,key.z,a,b,-out])
	return cuts


static func _square(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


# Whether a source that still runs is close: a works that tends itself, or
# the net that survived.
func powered(bays: Array[Vector2i], level: int) -> bool:
	var power = history.networks[3]
	for c in bays:
		for z in range(-2,3):
			for x in range(-2,3):
				if volume.factories.tends(Vector3i(c.x+x,level,c.y+z)): return true
		for d: Vector2i in DIRS:
			if power.toward.has(Vector3i(c.x+d.x,level,c.y+d.y)): return true
	return false


## Kinds of flora.gd with their shares, for the climate of a site.
static func plants(temp: float, wet: float) -> Dictionary:
	match Flora.zone(temp,wet):
		Flora.RAINFOREST: return {"wood":{2:.34,3:.52,6:.14},"open":{3:.6,6:.25,0:.15},"shore":{6:.5,3:.5},"tall":{2:24.,3:13.,6:11.,0:14.},"woods":.12}
		Flora.MONSOON: return Site.MONSOON.merged({"woods":.02})
		Flora.SAVANNA: return {"wood":{4:.62,5:.38},"open":{4:.85,5:.15},"shore":{5:.5,6:.3,4:.2},"tall":{4:10.,5:12.,6:9.},"woods":-.16}
		Flora.DESERT: return {"wood":{4:1.},"open":{4:1.},"shore":{4:.7,6:.3},"tall":{4:8.,6:7.},"woods":-.42}
		Flora.TEMPERATE: return {"wood":{0:.78,1:.22},"open":{0:.9,1:.1},"shore":{0:1.},"tall":{0:15.,1:18.},"woods":.04}
		Flora.GRASSLAND: return {"wood":{0:.9,1:.1},"open":{0:1.},"shore":{0:1.},"tall":{0:12.,1:14.},"woods":-.12}
		Flora.TAIGA: return {"wood":{1:.9,0:.1},"open":{1:.7,0:.3},"shore":{1:.6,0:.4},"tall":{1:18.,0:11.},"woods":.06}
		Flora.COLD_STEPPE: return {"wood":{1:.7,0:.3},"open":{0:.5,1:.5},"shore":{0:1.},"tall":{1:12.,0:9.},"woods":-.2}
	return {"wood":{1:1.},"open":{1:1.},"shore":{1:1.},"tall":{1:7.},"woods":-.6}


# One park, from its outline to its furniture.
class Drawing:
	var site := {}
	var survey
	var cells: Dictionary[Vector2i,bool] = {}
	var bays: Array[Vector2i]
	var level: int
	var grain := 16. # Metres between two places that are weighed up.
	var salt: int
	var walls: Array[Vector4] = [] # Every side of the rim.
	var room: Dictionary[Vector2i,float] = {} # Metres to the rim, by places.
	var ponds: Array[Vector3] = []
	var paths: Array = [] # Bays of every stream.
	var used := {}

	func _init(owner, group: Array[Vector2i], y: int) -> void:
		survey = owner
		bays = group
		level = y
		for c in bays: cells[c] = true
		if bays.size()>16: grain = 32.
		var volume = survey.volume
		var low: Vector2i = Site.low(volume)
		salt = hash([volume.data.world_seed,low+bays[0],y,5107])
		var lot: Zones.Parcel = survey.city.plan.parcels[Vector3i(bays[0].x,y,bays[0].y)]
		var flora: Dictionary = survey.plants(lot.temperature,lot.moisture)
		site = {"seed":volume.data.world_seed,"level":y,"corner":low,"bays":bays,"salt":salt,
			"cells":bays.map(func(c: Vector2i) -> Array: return [c.x,c.y,c.y]),
			"rim":{},"shelves":[],"cores":[],"doors":[],"flora":flora,"flows":[],"roads":[],"places":[],
			"hills":lerpf(.3,.8,roll(1)),"woods":flora.woods+lerpf(-.08,.10,roll(2)),
			"arid":smoothstep(46.,20.,lot.moisture),"cold":smoothstep(4.,-6.,lot.temperature)}
		_rim()
		_cores()
		_measure()
		if lot.temperature>-2. and lot.moisture>24.: _lakes(lot.moisture)
		if lot.temperature>-2. and survey.powered(bays,y): _streams()
		_road()
		_furnish()
		var wounds := Wounds.survey(self)
		if not wounds.is_empty(): site["wounds"] = wounds
		_baptize()

	func roll(a: int, b := 0, c := 0) -> float:
		return (hash(Vector4i(salt,a,b,c))&0xffffff)/16777216.

	func _rim() -> void:
		var v = survey.volume
		var plan = survey.city.plan
		for c in bays:
			site.shelves.append_array(survey._cuts[Vector3i(c.x,level,c.y)])
			for d: Vector2i in DIRS:
				if cells.has(c+d): continue
				var a := Vector2(c+d.max(Vector2i.ZERO))*BAY
				var b := a+Vector2(absi(d.y),absi(d.x))*BAY
				walls.append(Vector4(a.x,a.y,b.x,b.y))
				var q := Vector3i(c.x+d.x,level,c.y+d.y)
				var lot: Zones.Parcel = plan.parcels.get(q,plan.rim.get(q))
				var kind := Site.CUT
				if lot and not survey.history.fallen.has(q) and not v.is_partial(q) and not v.crosses_wall(c.x,q.x):
					if v.factories.holds(q): kind = Site.WORKS
					elif lot.kind==Zones.NATURE:
						# A plan further on decides about its own frames in the same way.
						var hollow: bool = lot.frame==Zones.Frame.WHOLE and (plan.parcels.has(q) or survey.history.decks[q].debris)
						if not hollow: kind = Site.LAWN
					elif lot.kind!=Zones.RESERVE:
						kind = Site.CITY if survey.city.street_arms.has(q) or (not plan.parcels.has(q) and lot.links>1) else Site.LAWN
				if kind!=Site.CUT: site.rim.get_or_add(kind,[]).append([c.x,c.y,d])
		for cut: Array in site.shelves:
			walls.append(Vector4(cut[2].x,cut[2].y,cut[3].x,cut[3].y))

	func _cores() -> void:
		var seen := {}
		for c in bays:
			for d: Vector2i in survey.volume.CORNERS:
				var post = survey.volume.cores.get(c+d)
				if not post or seen.has(c+d) or post.stops[-1]<level: continue
				seen[c+d] = true
				var at := Vector2(c+d)*BAY
				site.cores.append(at)
				var ramp = survey.city.ramps.get(post.cell)
				var stops: Array[Vector3i] = []
				if ramp: stops = ramp.active(survey.city,survey.history.fallen)
				var out: Vector3 = Access.new(post,survey.history.fallen,ramp,stops).portals.get(level,Vector3.ZERO)
				if out==Vector3.ZERO or not cells.has(Vector2i(((at+Vector2(out.x,out.z)*20.)/BAY).floor())): continue
				site.doors.append([at,Vector2(out.x,out.z)])

	func _measure() -> void:
		var n := int(BAY/grain)
		for c in bays:
			var middle := (Vector2(c)+Vector2.ONE*.5)*BAY
			var close := walls.filter(func(w: Vector4) -> bool: return Geometry2D.get_closest_point_to_segment(middle,Vector2(w.x,w.y),Vector2(w.z,w.w)).distance_to(middle)<640.)
			for z in n:
				for x in n:
					var p := (Vector2(c*n+Vector2i(x,z))+Vector2.ONE*.5)*grain
					var free := 460.
					for w: Vector4 in close: free = minf(free,p.distance_to(Geometry2D.get_closest_point_to_segment(p,Vector2(w.x,w.y),Vector2(w.z,w.w))))
					for core: Vector2 in site.cores: free = minf(free,p.distance_to(core)-COLLAR)
					room[c*n+Vector2i(x,z)] = free

	func space(p: Vector2) -> float: return room.get(Vector2i((p/grain).floor()),0.)

	func middle_of(k: Vector2i) -> Vector2: return (Vector2(k)+Vector2.ONE*.5)*grain

	# The widest places take the water. Small parks may do without.
	func _lakes(moist: float) -> void:
		if bays.size()<6 and roll(11)<.45-moist*.004: return
		var want := 1+mini(3,bays.size()/16)
		var deep := -6.+.6*roll(12)
		var lobes: Array[Vector3] = []
		for n in want:
			var best := Vector2.ZERO
			var score := -INF
			for k: Vector2i in room:
				var p := middle_of(k)
				var free: float = room[k]
				if free<POND+44.: continue
				var s := minf(free,210.)+40.*roll(13,k.x,k.y)
				if ponds.any(func(q: Vector3) -> bool: return Vector2(q.x,q.y).distance_to(p)<560.): continue
				if s>score:
					score = s
					best = p
			if score==-INF: break
			var r := clampf((space(best)-44.)*lerpf(.36,.72,roll(14,n)),POND,104.)
			ponds.append(Vector3(best.x,best.y,r))
			var turn := roll(15,n)*TAU
			for i in 2 if r>40. else 1:
				var small := r*lerpf(.55,.82,roll(16,n,i))
				var q := best+Vector2.from_angle(turn+i*lerpf(1.6,2.7,roll(17,n,i)))*r*lerpf(.9,1.25,roll(18,n,i))
				small = minf(small,space(q)-42.)
				if small>18.: lobes.append(Vector3(q.x,q.y,small))
			if n: lobes.append(ponds[-1])
		if ponds.is_empty(): return
		var isle := Vector3.ZERO
		if ponds[0].z>74.: isle = Vector3(ponds[0].x,ponds[0].y,ponds[0].z*.18)+Vector3(roll(19)-.5,roll(20)-.5,0.)*ponds[0].z*.7
		site["lake"] = {"at":Vector2(ponds[0].x,ponds[0].y),"r":ponds[0].z,"level":deep,"depth":minf(5.5,ponds[0].z*.09),"lobes":lobes,"isle":isle}
		site["ponds"] = ponds

	static func bay_at(p: Vector2) -> Vector2i: return Vector2i((p/BAY).floor())

	# A joint that a stream may cross: its port keeps clear of any core.
	func _open(a: Vector2i, b: Vector2i) -> bool:
		var p := Site.port(salt,a,b)
		for core: Vector2 in site.cores: if core.distance_to(p)<COLLAR+30.: return false
		return space(p-Vector2(b-a)*2.)>34.

	# Fewest bays between two places, away from the other streams.
	func _path(from: Vector2i, ends: Dictionary) -> Array:
		var before := {from:from}
		var queue := [from]
		var i := 0
		while i<queue.size():
			var c: Vector2i = queue[i]
			i += 1
			if ends.has(c):
				var way := [c]
				while before[c]!=c:
					c = before[c]
					way.push_front(c)
				return way
			for n in 4:
				var q: Vector2i = c+DIRS[(n+int(roll(21,c.x,c.y)*4.))%4]
				if before.has(q) or not cells.has(q) or (used.has(q) and not ends.has(q)) or not _open(c,q): continue
				before[q] = c
				queue.append(q)
		return []

	func _streams() -> void:
		var lake := {}
		for p in ponds: lake[bay_at(Vector2(p.x,p.y))] = p
		for c: Vector2i in lake: used[c] = true
		# Broad canals between the lakes of a large park.
		var have: bool = site.has("lake")
		for i in range(1,ponds.size()):
			var a := bay_at(Vector2(ponds[i-1].x,ponds[i-1].y))
			var b := bay_at(Vector2(ponds[i].x,ponds[i].y))
			used.erase(a)
			var way := _path(a,{b:true})
			used[a] = true
			if way.size()<2: continue
			_flow({"name":"運河","from":Vector2(ponds[i-1].x,ponds[i-1].y),"to":Vector2(ponds[i].x,ponds[i].y),"via":way,"half":6.5+1.5*roll(22,i),"levels":Vector2(site.lake.level-.01,site.lake.level-.04),"weirs":0})
		var drain := _outlet(lake)
		var count := 0
		var out := have and bays.size()>3 and drain!=Vector2i.MAX
		if out: used[drain] = true # Kept for what runs over.
		var sources := _sources()
		var order: Array = range(sources.size())
		order.sort_custom(func(a: int, b: int) -> bool: return sources[a][3]<sources[b][3])
		for i: int in order:
			if count>=1+bays.size()/12: break
			var core: Vector2 = sources[i][0]
			var starts: Array = sources[i][1].filter(func(c: Vector2i) -> bool: return not used.has(c))
			var best := []
			for c: Vector2i in starts:
				var way := _path(c,lake if have else ({drain:true} if drain!=Vector2i.MAX else {}))
				if way.is_empty() or (have and way.size()<2): continue
				if way.size()>best.size(): best = way
			if best.is_empty(): continue
			count += 1
			var half := lerpf(1.8,3.2,roll(24,i))+minf(1.8,bays.size()*.07)
			var end: Vector2
			var last := Vector2(0,0)
			if have:
				var pond: Vector3 = lake[best[-1]]
				end = Vector2(pond.x,pond.y)
				last = Vector2(-2.3-.5*roll(25,i),site.lake.level+.05)
			else:
				end = _mouth(best[-1])
				last = Vector2(-2.4,-2.4-minf(4.,best.size()*1.1))
			_flow({"name":"溪","pump":core,"head":sources[i][2] if sources[i][2]!=Vector2.ZERO else ((Vector2(best[0])+Vector2.ONE*.5)*BAY-core).normalized(),"to":end,"via":best,"half":half,"levels":last,"weirs":clampi(best.size()-1,1,4)})
			if not have:
				_drain(end)
				return
		if out and count:
			used.erase(drain)
			var first := {}
			for c: Vector2i in lake: first[c] = true
			var way := _path(drain,first)
			way.reverse()
			if way.size()>1:
				var pond: Vector3 = lake[way[0]]
				var end := _mouth(drain)
				_flow({"name":"出水溪","from":Vector2(pond.x,pond.y),"to":end,"via":way,"half":3.2,"levels":Vector2(site.lake.level-.05,site.lake.level-1.5),"weirs":1})
				_drain(end)

	# Pumps stand at a core, or at the rim over a main in the slab: the middle
	# of the collar it seems to have, the bays it can fill, its direction, rank.
	func _sources() -> Array:
		var found := []
		for i in site.cores.size():
			var core: Vector2 = site.cores[i]
			var starts := []
			for d: Vector2i in survey.volume.CORNERS:
				var c := Vector2i((core/BAY).round())-d
				if not cells.has(c): continue
				var out := ((Vector2(c)+Vector2.ONE*.5)*BAY-core).normalized()
				# Not through the door, nor out of the ground of the next bay.
				if site.doors.any(func(e: Array) -> bool: return e[0]==core and e[1].dot(out)>.8): continue
				if space(core+out*150.)<40.: continue
				starts.append(c)
			if not starts.is_empty(): found.append([core,starts,Vector2.ZERO,roll(23,i)])
		for i in bays.size():
			for n in 4:
				var d: Vector2i = DIRS[n]
				var c := bays[i]
				# Gates keep the middle of their side.
				if cells.has(c+d): continue
				var out := -Vector2(d)
				var foot := (Vector2(c)+Vector2.ONE*.5+Vector2(d)*.5)*BAY+out.orthogonal()*(64. if roll(27,i,n)<.5 else -64.)
				if space(foot+out*30.)<24. or space(foot+out*66.)<52.: continue
				found.append([foot-out*(COLLAR-12.),[c],out,.6+roll(28,i,n)])
		return found

	func _flow(flow: Dictionary) -> void:
		for c: Vector2i in flow.via: used[c] = true
		flow.via = flow.via.map(func(c: Vector2i) -> Array: return [c.x,c.y])
		site.flows.append(flow)

	func _drain(at: Vector2) -> void:
		site.places.append({"kind":"drain","at":at,"way":at+Vector2(18.,-14.),"clear":20.})

	# A bay beside a cut plate, two or three joints from the water.
	func _outlet(lake: Dictionary) -> Vector2i:
		var best := Vector2i.MAX
		var score := -INF
		for c in bays:
			if used.has(c) or lake.has(c) or space((Vector2(c)+Vector2.ONE*.5)*BAY)<50.: continue
			var near := INF
			for q: Vector2i in lake: near = minf(near,absi(c.x-q.x)+absi(c.y-q.y))
			var outer := DIRS.any(func(d: Vector2i) -> bool: return not cells.has(c+d))
			var s := (0. if lake.is_empty() else -absf(near-2.5))+float(outer)*2.+roll(26,c.x,c.y)
			if s>score:
				score = s
				best = c
		return best

	# Halfway to the rim behind the last bay.
	func _mouth(c: Vector2i) -> Vector2:
		var p := (Vector2(c)+Vector2.ONE*.5)*BAY
		for d: Vector2i in DIRS:
			if cells.has(c+d): continue
			var q := p+Vector2(d)*36.
			if space(q)>44.: return q
		return p

	# The longest way across from one street to another.
	func _road() -> void:
		if bays.size()<5 or not site.rim.has(Site.CITY) or roll(31)<.2: return
		var ends := []
		for entry: Array in site.rim[Site.CITY]: ends.append([(Vector2(entry[0],entry[1])+Vector2.ONE*.5+Vector2(entry[2])*.5)*BAY,entry[2]])
		var best := []
		var score := 500.
		for a: Array in ends:
			for b: Array in ends:
				if a[1]==b[1]: continue
				var s: float = a[0].distance_to(b[0])
				if s>score:
					score = s
					best = [a[0],b[0]]
		if not best.is_empty(): site.roads.append(best)

	func _wet(p: Vector2) -> float:
		var d := 400.
		if site.has("lake"):
			for q: Vector3 in [ponds[0]]+site.lake.lobes: d = minf(d,Vector2(q.x,q.y).distance_to(p)-q.z)
		return d

	func _furnish() -> void:
		var n := bays.size()
		var gates: Array[Vector2] = []
		for entry: Array in site.rim.get(Site.CITY,[]): gates.append((Vector2(entry[0],entry[1])+Vector2.ONE*.5+Vector2(entry[2])*.5)*BAY)
		if gates.is_empty(): for door: Array in site.doors: gates.append(door[0]+door[1]*COLLAR)
		if site.has("lake") and ponds[0].z>46.:
			site.places.append({"kind":"dock","at":Vector2(ponds[0].x,ponds[0].y)+Vector2.from_angle(roll(41)*TAU)*ponds[0].z,"clear":14.})
		for flow: Dictionary in site.flows:
			if not flow.has("pump"): continue
			var core: Vector2 = flow.pump
			var out: Vector2 = flow.head
			site.places.append({"kind":"pump","at":core+out*92.,"way":core+out*118.+out.orthogonal()*22.,"clear":20.})
		var list := []
		if n>2 or roll(42)<.5: list.append(["plaza",48.,42.])
		list.append(["pavilion",14.,16.])
		if n>2: list.append_array([["toilet",16.,20.],["play",26.,26.]])
		if n>5: list.append_array([["garden",26.,28.],["lookout",12.,18.]])
		if n>9: list.append(["stage",30.,34.])
		for i in n/7: list.append([["pavilion","lookout","garden","play"][int(roll(43,i)*4.)],14. if roll(43,i)<.5 else 26.,28.])
		for i in list.size():
			var kind: String = list[i][0]
			var best := Vector2.ZERO
			var cost := INF
			for k: Vector2i in room:
				var p := middle_of(k)
				if room[k]<list[i][2]: continue
				var wet := _wet(p)
				if wet<list[i][2]*.8+8.: continue
				var close := INF
				for place: Dictionary in site.places: close = minf(close,place.at.distance_to(p)-place.clear)
				if close<list[i][1]+16.: continue
				var gate := 300.
				for g in gates: gate = minf(gate,g.distance_to(p))
				var c := 70.*roll(44+i,k.x,k.y)
				match kind:
					"plaza": c += gate*.5
					"toilet","play": c += gate*.3-minf(close,120.)*.2
					"pavilion": c += minf(wet,200.)*.5-minf(close,250.)*.3
					"lookout": c -= minf(close,400.)*.4
					_: c -= minf(close,300.)*.3
				if c<cost:
					cost = c
					best = p
			if cost<INF: site.places.append({"kind":kind,"at":best,"clear":list[i][1]})

	func _baptize() -> void:
		var end := "公園"
		if bays.size()<3: end = "綠地"
		elif site.has("lake") and ponds[0].z>60.: end = "湖公園"
		elif bays.size()>30: end = "森林公園"
		site["name"] = NAMES[int(roll(51)*NAMES.size())%NAMES.size()]+end
