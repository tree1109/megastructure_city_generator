extends RefCounted
## What the fall of the decks around it did to a park. Towards a bay that came
## down the trough tore open and its soil slid out (BITE). On tired decks the
## floor of the trough gave way (HOLE), and where it only cracked the soil
## drained away and the lawn sank in steps (SINK). park_survey.gd writes them
## into the drawing of a site, so slab, soil, trees and map all read the same
## ones. A wound with its slope stays inside one bay. Metres of the site,
## heights from the pavement.
const Site := preload("res://scripts/world/ring/park_site.gd")
enum { BITE, HOLE, SINK }
const BAY := 256.
const FLOOR := -float(Site.DEPTH)
const WORN := .48 # Stress from which cracks drain the soil.
const TIRED := .6 # Stress from which a floor may give way.
const LAST := .77 # Stress of the last decks that stand.
const SCARP := 2.2 # Height of the fresh edge at the top of a slope.
const BEND := 90. # How far a stream may wander from the line between its joints.
const CROWN := .42 # Widest reach of a crown, by the height of the tree.
const FAR := 1000.
const GONE := -19. # Instead of a wood, where there is no ground.


## A slope down to `line`, the torn edge of the floor. `ring` holds the ground
## that is gone, which for a BITE goes on past the rim.
static func _torn(kind: int, cell: Vector2i, at: Vector2, line: PackedVector2Array, ring: PackedVector2Array, reach: float, salt: int) -> Dictionary:
	var box := Rect2(at,Vector2.ZERO)
	for p in ring: box = box.expand(p)
	return {"kind":kind,"cell":cell,"at":at,"line":line,"ring":ring,"reach":reach,"box":box.grow(reach*1.25+2.),"salt":salt}


static func roll(salt: int, n: int) -> float: return (hash(Vector2i(salt,n))&0xffffff)/16777216.


## `a` is the start of the side, `along` and `inward` its directions.
static func bite(cell: Vector2i, a: Vector2, along: Vector2, inward: Vector2, from: float, to: float, deep: float, reach: float, salt: int) -> Dictionary:
	var line := PackedVector2Array([a+along*from])
	var n := maxi(5,roundi((to-from)/11.))
	for i in range(1,n):
		var t := (i+lerpf(-.3,.3,roll(salt,i)))/n
		line.append(a+along*lerpf(from,to,t)+inward*deep*lerpf(.45,1.,roll(salt,i+40))*minf(1.,sin(PI*t)*2.1))
	line.append(a+along*to)
	var ring := line.duplicate()
	ring.append(a+along*to-inward*30.)
	ring.append(a+along*from-inward*30.)
	return _torn(BITE,cell,a+along*(from+to)*.5+inward*deep*.5,line,ring,reach,salt)


static func hole(cell: Vector2i, at: Vector2, r: float, reach: float, salt: int) -> Dictionary:
	var line := PackedVector2Array()
	var turn := roll(salt,1)*TAU
	var squeeze := lerpf(.66,1.,roll(salt,2))
	for i in 13:
		var a := (i+lerpf(-.28,.28,roll(salt,i+3)))*TAU/13.
		line.append(at+(Vector2(cos(a),sin(a)*squeeze)*r*lerpf(.78,1.12,roll(salt,i+20))).rotated(turn))
	return _torn(HOLE,cell,at,line,line,reach,salt)


static func sink(cell: Vector2i, at: Vector2, r: float, salt: int) -> Dictionary:
	return {"kind":SINK,"cell":cell,"at":at,"reach":r,"box":Rect2(at,Vector2.ZERO).grow(r*1.25+2.),"salt":salt}


## Those of a bay, in the numbering of the site.
static func of(site: Dictionary, cell: Vector2i) -> Array:
	return site.get("wounds",[]).filter(func(w: Dictionary) -> bool: return w.cell==cell)


## Metres to the torn edge, negative where the ground is gone. For a SINK it is
## the distance from the middle.
static func away(w: Dictionary, p: Vector2) -> float:
	if w.kind==SINK: return p.distance_to(w.at)
	var line: PackedVector2Array = w.line
	var d := INF
	for i in line.size() if w.kind==HOLE else line.size()-1: d = minf(d,p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,line[i],line[(i+1)%line.size()])))
	return -sqrt(d) if Geometry2D.is_point_in_polygon(p,w.ring) else sqrt(d)


## How far a slope goes at a place.
static func reach_at(w: Dictionary, p: Vector2) -> float:
	var v: Vector2 = p-w.at
	var a := v.angle()
	return w.reach*(1.+.13*sin(a*3.+w.salt%7)+.09*sin(a*7.+w.salt%11))


## 0 at the torn edge or in the middle, 1 where nothing happened any more.
static func share(w: Dictionary, p: Vector2) -> float:
	if not w.box.has_point(p): return FAR
	return away(w,p)/reach_at(w,p)


static func gone(w: Dictionary, p: Vector2) -> bool:
	return w.kind!=SINK and w.box.has_point(p) and Geometry2D.is_point_in_polygon(p,w.ring)


## The nearest place on the torn edge.
static func edge(w: Dictionary, p: Vector2) -> Vector2:
	var line: PackedVector2Array = w.line
	var best := p
	var d := INF
	for i in line.size() if w.kind==HOLE else line.size()-1:
		var q := Geometry2D.get_closest_point_to_segment(p,line[i],line[(i+1)%line.size()])
		if q.distance_squared_to(p)>=d: continue
		d = q.distance_squared_to(p)
		best = q
	return best


## Height of a slope between the torn edge and the ground `h` around it.
static func slope(w: Dictionary, p: Vector2, k: float, h: float) -> float:
	var rough := .55*sin(p.x*.61+1.7*sin(p.y*.37))+.45*sin(p.y*.83+1.3*sin(p.x*.29))
	if w.kind==SINK:
		# It went down in turfs, one step after the other.
		var fall := smoothstep(1.,.93,k)*.36+smoothstep(.72,.65,k)*.3+smoothstep(.62,.1,k)*.34
		return maxf(FLOOR+1.2,h-lerpf(5.6,8.4,roll(w.salt,8))*fall+rough*.22*smoothstep(1.,.8,k))
	return minf(h,lerpf(FLOOR+.5,h-SCARP*smoothstep(1.,.86,k),pow(clampf(k,0.,1.),.82))+rough*.8*k*(1.-k)*2.)


## Lowers the finished ground of a bay, and takes away what lay on it. `fine`
## holds the paths and roads by the metre.
static func carve(list: Array, g, fine: Array[PackedFloat32Array]) -> void:
	const N := 131
	const M := 257
	var low := Vector2(g.cell)*BAY
	for w: Dictionary in list:
		var from: Vector2 = (((w.box.position-low)*.5).floor()+Vector2.ONE).clampf(0.,N-1.)
		var to: Vector2 = (((w.box.end-low)*.5).ceil()+Vector2.ONE).clampf(0.,N-1.)
		for j in range(int(from.y),int(to.y)+1):
			for i in range(int(from.x),int(to.x)+1):
				var p := low+Vector2(i-1,j-1)*2.
				var k := share(w,p)
				if k>=1.: continue
				var n := j*N+i
				if w.kind==SINK:
					g.h[n] = lerpf(g.h[n],slope(w,p,k,g.h[n]),smoothstep(1.5,5.,g.d[n])*smoothstep(1.,4.,g.wet[n]))
					# Rain stays in the middle, and it is mud there.
					g.wet[n] = minf(g.wet[n],lerpf(1.3,6.,smoothstep(.16,.55,k)))
				else:
					g.h[n] = FLOOR+.5 if k<=0. else slope(w,p,k,g.h[n] if g.d[n]>0. else 0.)
					g.d[n] = maxf(g.d[n],(1.-k)*w.reach)
				g.path[n] = FAR
				g.road[n] = FAR
		from = (w.box.position-low).floor().clampf(0.,M-1.)
		to = (w.box.end-low).ceil().clampf(0.,M-1.)
		for j in range(int(from.y),int(to.y)+1):
			for i in range(int(from.x),int(to.x)+1):
				var n := j*M+i
				if minf(fine[0][n],fine[1][n])<20. and share(w,low+Vector2(i,j))<1.:
					fine[0][n] = FAR
					fine[1][n] = FAR


## Whether something of radius `r` would stand in a wound or on its slope.
static func hurt(list: Array, p: Vector2, r := 0.) -> bool:
	for w: Dictionary in list:
		if not w.box.grow(r).has_point(p): continue
		if away(w,p)<reach_at(w,p)+r: return true
	return false


# --- The survey -------------------------------------------------------------

## Finds the wounds of a park. `d` is its drawing, with water and furniture.
static func survey(d) -> Array:
	var found := []
	var history = d.survey.history
	for c: Vector2i in d.bays:
		var record = history.decks[Vector3i(c.x,d.level,c.y)]
		var salt := hash([d.salt,c,"wound"])
		var torn := _side(d,c,salt,record.stress)
		if not torn.is_empty():
			found.append(torn)
			continue
		var hole_at := _hollow(d,c,salt,record.stress)
		if not hole_at.is_empty():
			found.append(hole_at)
			continue
		if roll(salt,90)>=lerpf(.12,.5,smoothstep(WORN,LAST,record.stress)) or record.stress<WORN: continue
		var wide := lerpf(19.,34.,roll(salt,91))
		var hit := _place(d,c,salt,wide*1.25,0.,12)
		if hit!=Vector2.INF: found.append(sink(c,hit,wide,salt))
	return found


# The floor of the trough broke, and the soil ran through to the storey below.
static func _hollow(d, c: Vector2i, salt: int, stress: float) -> Dictionary:
	if stress<TIRED or roll(salt,80)>=lerpf(.1,.6,smoothstep(TIRED,LAST,stress)): return {}
	var r := lerpf(9.,19.,roll(salt,81))
	var reach := lerpf(13.,18.,roll(salt,82))
	var at := _place(d,c,salt,r*1.12+reach*1.25,26.,16)
	if at==Vector2.INF or d.survey.city.viaducts.fills(Rect2(at,Vector2.ZERO).grow(r*1.2+12.),d.level-50.,d.level+4.): return {}
	return hole(c,at,r,reach,salt)


# A free place for a circle in the middle of a bay.
static func _place(d, c: Vector2i, salt: int, room: float, rim: float, tries: int) -> Vector2:
	var middle := (Vector2(c)+Vector2.ONE*.5)*BAY
	for n in tries:
		var p := middle+Vector2(roll(salt,100+n)-.5,roll(salt,140+n)-.5)*2.*(BAY*.5-room-3.)
		if d.space(p)>=maxf(room*.8,rim+room*.5) and _free(d,p,room): return p
	return Vector2.INF


# Off the water, the furniture and the doors.
static func _free(d, p: Vector2, room: float) -> bool:
	if d._wet(p)<room+10.: return false
	for core: Vector2 in d.site.cores: if core.distance_to(p)<76.+room+14.: return false
	for place: Dictionary in d.site.places:
		if place.at.distance_to(p)<room+place.clear+6. or place.get("way",place.at).distance_to(p)<room+8.: return false
	for entry: Array in d.site.rim.get(Site.CITY,[]):
		var gate := (Vector2(entry[0],entry[1])+Vector2.ONE*.5+Vector2(entry[2])*.5)*BAY
		if Geometry2D.get_closest_point_to_segment(p,gate,gate-Vector2(entry[2])*70.).distance_to(p)<room+16.: return false
	for ends: Array in d.site.roads: if Geometry2D.get_closest_point_to_segment(p,ends[0],ends[1]).distance_to(p)<room+30.: return false
	for flow: Dictionary in d.site.flows:
		var line := course(d.salt,flow)
		for i in range(1,line.size()): if Geometry2D.get_closest_point_to_segment(p,line[i-1],line[i]).distance_to(p)<room+flow.half+BEND: return false
	return true


# About where a stream will run: from joint to joint.
static func course(salt: int, flow: Dictionary) -> PackedVector2Array:
	var line := PackedVector2Array()
	if flow.has("from"): line.append(flow.from)
	elif flow.has("pump"): line.append(flow.pump+flow.head*90.)
	for i in range(1,flow.via.size()):
		var a := Vector2i(flow.via[i-1][0],flow.via[i-1][1])
		var b := Vector2i(flow.via[i][0],flow.via[i][1])
		line.append(Site.port(salt,a,b))
	if flow.has("to"): line.append(flow.to)
	return line


# The rim broke where the next bay fell.
static func _side(d, c: Vector2i, salt: int, stress: float) -> Dictionary:
	var key := Vector3i(c.x,d.level,c.y)
	var city = d.survey.city
	if d.site.shelves.any(func(s: Array) -> bool: return s[0]==c.x and s[1]==c.y) or city.edge_roads.pieces.has(key): return {}
	var first := int(roll(salt,60)*4.)
	for n in 4:
		var out: Vector2i = [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP][(first+n)%4]
		if d.cells.has(c+out) or not d.survey.history.fallen.has(key+Vector3i(out.x,0,out.y)): continue
		var inward := -Vector2(out)
		var a := Vector2(c+out.max(Vector2i.ZERO))*BAY
		var along := Vector2(absi(out.y),absi(out.x))
		var wide := lerpf(26.,56.,roll(salt,61+n))*lerpf(.8,1.1,smoothstep(.5,LAST,stress))
		var deep := lerpf(14.,40.,roll(salt,66+n))*lerpf(.7,1.1,smoothstep(.5,LAST,stress))
		var reach := lerpf(14.,19.,roll(salt,71+n))
		var low := 34.+reach*1.25
		var high := BAY-low
		for core: Vector2 in d.site.cores:
			# The deck keeps its bearing on a core.
			if core.distance_to(a)<1.: low = maxf(low,112.)
			if core.distance_to(a+along*BAY)<1.: high = minf(high,BAY-112.)
		wide = minf(wide,(high-low)*.5)
		if wide<18.: continue
		for turn in 5:
			var s := lerpf(low+wide,high-wide,roll(salt,76+turn*4+n))
			var found := bite(c,a,along,inward,s-wide,s+wide,deep,reach,salt)
			var free := true
			for v: float in [0.,.5,1.]:
				for u: float in [-1.,-.5,0.,.5,1.]: free = free and _free(d,a+along*(s+u*wide)+inward*deep*v,reach*1.25)
			if free: return found
	return {}


# --- What stands around it --------------------------------------------------

## A tree on a slope: its height, how far it leans and which way, or nothing.
static func tree(list: Array, p: Vector2, y: float, luck: float, tall: float) -> Array:
	for w: Dictionary in list:
		var k := share(w,p)
		if k>=1.: continue
		if w.kind==SINK:
			# They lean towards the middle, and those in the mud died.
			if k<.2 or luck>.85: return []
			return [y-.2,lerpf(.62,.08,k)*lerpf(.5,1.3,luck),(w.at-p).angle()+(luck-.4)*.8]
		if k<.22 or luck>.62: return []
		var lean := lerpf(.95,.12,k)*lerpf(.6,1.25,luck)
		if w.kind==BITE and _walled(w,p,tall,lean): return []
		return [y-.3,lean,(edge(w,p)-p).angle()]
	return []


# Whether the crown would reach the wall that still stands beside a torn rim.
static func _walled(w: Dictionary, p: Vector2, tall: float, lean: float) -> bool:
	var a: Vector2 = w.line[0]
	var b: Vector2 = w.line[-1]
	var crown := tall*CROWN
	if (p-a).dot((a-w.ring[-1]).normalized())>crown+tall*sin(lean): return false
	var s := (p-a).dot((b-a).normalized())
	return s<crown or s>a.distance_to(b)-crown
