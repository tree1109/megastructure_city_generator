extends RefCounted
## Elevated roads between the town centres, as far as one planning window sees
## them, in plan-local metres. Roads that share a stretch are one road there,
## and part where their ways do. At every gate a ramp comes down on the
## arterial. Whoever builds on a deck asks through Viaducts.
const Plan := preload("res://scripts/world/ring/expressway_plan.gd")
const V := Plan.Volume
const BAY := V.BAY
const RISE := Plan.RISE
const HALF := Plan.HALF
const RAMP := 5.5 # Half width of a ramp,
const SLIP := 5. # and of a bend between two roads.
const GRADE := .08
const DEEP := 3.6 # Carriageway to the lowest girder.
const MERGE := 48. # Metres of street ahead of a ramp without a median.
const APRON := 40. # The ramp starts this far from the crossing.
const RADIUS := 180.
const CORNER := 70.
const STEP := 32.
const PLACES := [20.,62.,104.,152.,194.,236.] # Of piers in a bay, clear of the crossing.
const STAY := 34. # Between the cables of a mast.
const DIRS := Plan.DIRS

class Way:
	var level: int
	var half: float
	var ramp := false
	var lift := 0. # Millimetres that keep two surfaces apart where roads meet.
	var points := PackedVector3Array()
	var run := PackedFloat32Array() # Metres to each point.
	var piers := PackedFloat32Array()

	func length() -> float: return run[-1]

	func at(s: float,side := 0.) -> Vector3:
		var n := clampi(run.bsearch(s)-1,0,points.size()-2)
		var a := points[n]
		var b := points[n+1]
		var way := Vector2(b.x-a.x,b.z-a.z).normalized()
		return a.lerp(b,(s-run[n])/maxf(run[n+1]-run[n],.001))+Vector3(-way.y,0.,way.x)*side

	func _close() -> void:
		run.append(0.)
		for i in range(1,points.size()): run.append(run[-1]+points[i-1].distance_to(points[i]))


var list: Array[Way] = []
var fallen: Dictionary[Vector3i,bool] = {} # Decks lost since. Known to a finished history only.
var masts := {} # Piers beside an opening, by road and metre.
var closed := 0 # Gates without room for a ramp.
var _volume: V
var _origin: Vector2i
var _pieces: Dictionary[Vector2i,Array] = {} # Way and point, by bays they touch.
var _posts: Dictionary[Vector2i,Array] = {}
var _plan: Plan


static func window(origin: Vector2i) -> Rect2i: return Rect2i(origin,Vector2i.ONE*V.SIDE).grow(4)


func _init(volume: V) -> void:
	_volume = volume
	_origin = Vector2i((volume.x>>8)-(V.SIDE>>1),(volume.z>>8)-(V.SIDE>>1))
	_plan = Plan.shared(volume.data)
	var by_level := {}
	for l in _plan.lines(window(_origin)): by_level.get_or_add(l.level,[]).append(l)
	var levels := by_level.keys()
	levels.sort()
	for level: int in levels: _join(level,by_level[level])
	for i in list.size(): list[i].lift = i%7*.008
	for way in list: _index(way)
	_stand()


# --- From bays to roads -----------------------------------------------------

func _join(level: int,lines: Array) -> void:
	var arms := {} # Directions in use, by bay.
	var gates := {}
	for l: Plan.Line in lines:
		var at: Vector2i = l.bays[0]
		at = _origin+Plan._step(_origin,at)
		gates[at] = true
		for i in range(1,l.bays.size()):
			var d := Plan._step(l.bays[i-1],l.bays[i])
			var n := DIRS.find(d)
			arms.get_or_add(at,{})[n] = true
			at += d
			arms.get_or_add(at,{})[posmod(n+4,8)] = true
		gates[at] = true
	var knots := {}
	for p: Vector2i in arms:
		var dirs: Array = arms[p].keys()
		if gates.has(p) or dirs.size()!=2: knots[p] = true
	var names := knots.keys()
	names.sort()
	var done := {}
	for p: Vector2i in names:
		var dirs: Array = arms[p].keys()
		dirs.sort()
		for n: int in dirs:
			if done.has([p,n]): continue
			var bays: Array[Vector2i] = [p]
			var d: int = n
			while true:
				var q: Vector2i = bays[-1]+DIRS[d]
				done[[bays[-1],d]] = true
				done[[q,posmod(d+4,8)]] = true
				bays.append(q)
				if knots.has(q): break
				for next: int in arms[q]: if next!=posmod(d+4,8): d = next if not done.has([q,next]) else d
			_road(level,bays)
		var out: Array[Vector2] = []
		for n: int in dirs: if not out.has(_heading(DIRS[n])): out.append(_heading(DIRS[n]))
		if gates.has(p):
			var down := _descent(level,p,arms)
			if down>=0:
				_ramp(level,p,DIRS[down])
				out.append(Vector2(DIRS[down]))
			else: closed += 1
		for i in out.size():
			for j in range(i+1,out.size()):
				if absf(out[i].dot(out[j]))<.1: _bend(level,_middle(p),out[i],out[j])


# Straight roads follow the middle of the bays. A diagonal there would meet a
# column at every corner. Half a bay aside it keeps 90 m from all of them: it
# leaves the end with the lower z along x, and the other one along z.
static func _aside(d: Vector2i) -> Vector2: return Vector2(d.x*signi(d.y)*BAY*.5,0.) if d.x and d.y else Vector2.ZERO
static func _heading(d: Vector2i) -> Vector2:
	if not d.x or not d.y: return Vector2(d)
	return Vector2(d.x,0.) if d.y>0 else Vector2(0.,d.y)
func _middle(p: Vector2i) -> Vector2: return (Vector2(p-_origin)+Vector2.ONE*.5)*BAY


func _road(level: int,bays: Array[Vector2i]) -> void:
	var line := PackedVector2Array([_middle(bays[0])])
	var d := bays[1]-bays[0]
	if _aside(d): line.append(line[0]+_heading(d)*BAY*.5)
	for i in range(1,bays.size()-1):
		var e := bays[i+1]-bays[i]
		if e==d: continue
		var at := _middle(bays[i])
		line.append(Geometry2D.line_intersects_line(at+_aside(d),Vector2(d),at+_aside(e),Vector2(e)))
		d = e
	var end := _middle(bays[-1])
	if _aside(d): line.append(end+_heading(-d)*BAY*.5)
	line.append(end)
	# Square corners where roads meet.
	line[0] -= (line[1]-line[0]).normalized()*HALF
	line[-1] += (line[-1]-line[-2]).normalized()*HALF
	var smooth := PackedVector2Array([line[0]])
	for i in range(1,line.size()-1):
		var u := line[i]-line[i-1]
		var v := line[i+1]-line[i]
		var angle := absf(u.angle_to(v))
		if angle<.01: continue
		var t := minf(RADIUS*tan(angle*.5),minf(u.length()*(1. if i==1 else .5),v.length()*(1. if i==line.size()-2 else .5)))
		var from := line[i]-u.normalized()*t
		var to := line[i]+v.normalized()*t
		for s in 9: smooth.append(from.lerp(line[i],s/8.).lerp(line[i].lerp(to,s/8.),s/8.))
	smooth.append(line[-1])
	_lay(level,smooth,HALF)


func _bend(level: int,p: Vector2,a: Vector2,b: Vector2) -> void:
	var line := PackedVector2Array()
	var from := p+a*CORNER+b*(HALF-SLIP)
	var to := p+b*CORNER+a*(HALF-SLIP)
	var tip := p+(a+b)*(HALF-SLIP)
	for s in 9: line.append(from.lerp(tip,s/8.).lerp(tip.lerp(to,s/8.),s/8.))
	_lay(level,line,SLIP)


# Which way the ramp goes down: straight on for somebody who arrives, if the
# street there has the room.
func _descent(level: int,p: Vector2i,arms: Dictionary) -> int:
	var best := -1
	var score := -INF
	for n in range(0,8,2):
		if arms[p].has(n) or not _plan.descends(p,DIRS[n],level): continue
		# Diagonals leave along the street as well.
		if arms[p].keys().any(func(m: int) -> bool: return _heading(DIRS[m])==Vector2(DIRS[n])): continue
		var clear := true
		for step in range(1,Plan.RUN+1):
			var q: Vector2i = p+DIRS[n]*step
			if arms.has(q): clear = false
		if not clear: continue
		var s := float(arms[p].has(n+4 if n<4 else n-4))+_plan._roll(Plan.around(p).x^level,p.y,80+n)*.5
		if s>score:
			score = s
			best = n
	return best


func _ramp(level: int,p: Vector2i,d: Vector2i) -> void:
	var at := _middle(p)
	var way := Vector2(d)
	_lay(level,PackedVector2Array([at-way*HALF,at+way*APRON]),HALF)
	var r := Way.new()
	r.level = level
	r.half = RAMP
	r.ramp = true
	var length := RISE/GRADE
	var count := ceili(length/16.)
	for i in count+1:
		var u := i/float(count)
		var h := RISE*(1.-u)
		var q := at+way*(APRON+length*u)
		r.points.append(Vector3(q.x,level+h,q.y))
	r._close()
	list.append(r)


func _lay(level: int,line: PackedVector2Array,half: float) -> void:
	var r := Way.new()
	r.level = level
	r.half = half
	for i in line.size():
		var a := line[i]
		if i:
			var b := line[i-1]
			# Cut at the same places in every window.
			var axis := 0 if absf(a.x-b.x)>=absf(a.y-b.y)*.99 else 1
			var cuts := PackedFloat32Array()
			for n in range(ceili(minf(a[axis],b[axis])/STEP),floori(maxf(a[axis],b[axis])/STEP)+1):
				var u := (n*STEP-b[axis])/(a[axis]-b[axis])
				if minf(u,1.-u)*a.distance_to(b)>3.: cuts.append(u)
			cuts.sort()
			for u in cuts: r.points.append(_up(b.lerp(a,u),level))
			if a.distance_to(b)<.01: continue
		r.points.append(_up(a,level))
	if r.points.size()<2: return
	r._close()
	list.append(r)


static func _up(p: Vector2,level: int) -> Vector3: return Vector3(p.x,level+RISE,p.y)


static func bays(r: Rect2) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for k in range(floori(r.position.y/BAY),floori(r.end.y/BAY)+1):
		for i in range(floori(r.position.x/BAY),floori(r.end.x/BAY)+1): found.append(Vector2i(i,k))
	return found


func _index(way: Way) -> void:
	for n in way.points.size()-1:
		var a := way.points[n]
		var b := way.points[n+1]
		for bay in bays(Rect2(a.x,a.z,0.,0.).expand(Vector2(b.x,b.z)).grow(way.half+2.)): _pieces.get_or_add(bay,[]).append([way,n])


# Piers stand in the median of the arterial, never on a crossing, at the same
# places whatever stretch of the road a window sees. Those on either side of an
# opening are masts.
func _stand() -> void:
	var wishes := {}
	for way in list:
		if way.half==SLIP: continue
		var row := PackedFloat32Array()
		for n in way.points.size()-1:
			var a := way.points[n]
			var d := way.points[n+1]-a
			var axis := 0 if absf(d.x)>=absf(d.z)*.99 else 2
			for k in range(floori(minf(a[axis],a[axis]+d[axis])/BAY),floori(maxf(a[axis],a[axis]+d[axis])/BAY)+1):
				for place: float in PLACES:
					var u := (k*BAY+place-a[axis])/d[axis]
					if u<0. or u>=1.: continue
					var s := way.run[n]+u*(way.run[n+1]-way.run[n])
					if s<8. or s>way.length()-8. or not _room(way,s): continue
					row.append(s)
					_posts.get_or_add(_bay(way.at(s)),[]).append([way,s])
		row.sort()
		wishes[way] = row
	for way: Way in wishes:
		for s: float in wishes[way]: if not _crowded(way,way.at(s)): way.piers.append(s)
	_posts.clear()
	for way: Way in wishes:
		for i in way.piers.size():
			var s := way.piers[i]
			_posts.get_or_add(_bay(way.at(s)),[]).append([way,s])
			if i and s-way.piers[i-1]>110. and not _plan.whole(_bay(way.at((s+way.piers[i-1])*.5))+_origin,way.level):
				masts[[way,roundi(s)]] = true
				masts[[way,roundi(way.piers[i-1])]] = true


# A number that belongs to the place, whatever window asks.
func roll(p: Vector3) -> int: return absi(hash(Vector3i(posmod(_volume.x+roundi(p.x/4.)*4,V.Ring.LENGTH),roundi(p.y),_volume.z+roundi(p.z/4.)*4)))


static func _bay(p: Vector3) -> Vector2i: return Vector2i(floori(p.x/BAY),floori(p.z/BAY))


func _room(way: Way,s: float) -> bool:
	var p := way.at(s)
	if p.y-way.level<8.: return false
	var d := way.at(minf(s+1.,way.length()))-way.at(maxf(s-1.,0.))
	for axis: int in [0,2]:
		if absf(d[axis])>=.02*d.length() and absf(fposmod(p[axis],BAY)-BAY*.5)<24.: return false
	return _plan.whole(_bay(p)+_origin,way.level)


func _crowded(way: Way,p: Vector3) -> bool:
	for bay in bays(Rect2(p.x,p.z,0.,0.).grow(20.)):
		for post: Array in _posts.get(bay,[]):
			var other: Way = post[0]
			if other==way or other.level!=way.level: continue
			var q := other.at(post[1])
			var away := q.distance_to(p)
			# Of two the first by place stays, of two in one place either.
			if away<.5 and list.find(other)<list.find(way): return true
			if away>=.5 and away<20. and (q.x<p.x-.1 or absf(q.x-p.x)<=.1 and q.z<p.z): return true
	return false


# --- Questions of others ----------------------------------------------------

func pieces(bay: Vector2i) -> Array: return _pieces.get(bay,[])
func posts(bay: Vector2i) -> Array: return _posts.get(bay,[])


static func strip(way: Way,n: int,margin := 0.) -> PackedVector2Array:
	var a := Vector2(way.points[n].x,way.points[n].z)
	var b := Vector2(way.points[n+1].x,way.points[n+1].z)
	var side := (b-a).normalized().orthogonal()*(way.half+margin)
	return PackedVector2Array([a-side,b-side,b+side,a+side])


# Lowest underside above a storey over some area, or INF.
func ceiling(area: Rect2,level: int) -> float:
	var limit := INF
	if list.is_empty(): return limit
	var box := corners(area)
	for bay in bays(area):
		for piece: Array in _pieces.get(bay,[]):
			var way: Way = piece[0]
			if way.level!=level: continue
			var low := minf(way.points[piece[1]].y,way.points[piece[1]+1].y)-DEEP-level
			if low>=limit or Geometry2D.intersect_polygons(strip(way,piece[1],2.),box).is_empty(): continue
			limit = maxf(0.,low)
	return limit


func covers(area: Rect2,level: int) -> bool: return ceiling(area,level)<INF


# Piers, and the foot of a ramp where nothing fits below it.
func on_pier(area: Rect2,level: int) -> bool:
	if list.is_empty(): return false
	for bay in bays(area.grow(4.)):
		for post: Array in _posts.get(bay,[]):
			var way: Way = post[0]
			var p := way.at(post[1])
			if way.level==level and area.grow(2.6).has_point(Vector2(p.x,p.z)): return true
	return ceiling(area,level)<5.


# Where traffic of a ramp joins the street: its foot and some way ahead.
func merges(p: Vector2,level: int,radius := 0.) -> bool:
	for way in list:
		if not way.ramp or way.level!=level: continue
		var a := way.points[-1]
		var d := (a-way.points[-2])*Vector3(1.,0.,1.)
		var b := a+d.normalized()*MERGE
		if Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(p)<RAMP+radius: return true
	return false


# Outlines of everything that reaches between two heights of an area.
func parts(area: Rect2,low: float,high: float,margin := 1.) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	if list.is_empty(): return found
	var box := corners(area)
	for bay in bays(area.grow(margin+3.)):
		for post: Array in _posts.get(bay,[]):
			var p: Vector3 = post[0].at(post[1])
			if post[0].level>=high or p.y<=low: continue
			var foot := Rect2(p.x,p.z,0.,0.).grow(margin+1.8)
			if area.intersects(foot): found.append(corners(foot))
	for bay in bays(area):
		for piece: Array in _pieces.get(bay,[]):
			var way: Way = piece[0]
			var a := way.points[piece[1]].y
			var b := way.points[piece[1]+1].y
			# The foot of a ramp is solid.
			var under := minf(a,b)-DEEP
			if under-way.level<2.5: under = way.level
			if under>=high or maxf(a,b)+1.5<=low: continue
			var outline := strip(way,piece[1],margin)
			if not Geometry2D.intersect_polygons(outline,box).is_empty(): found.append(outline)
	return found


static func corners(r: Rect2) -> PackedVector2Array: return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


# Where the roads rest on one deck: piers, and the ramps as far as they are low.
func stands(key: Vector3i) -> PackedVector3Array:
	var found := PackedVector3Array()
	var bay := Vector2i(key.x,key.z)
	for post: Array in posts(bay): if post[0].level==key.y: found.append(Vector3(post[0].at(post[1]).x,key.y,post[0].at(post[1]).z))
	for piece: Array in pieces(bay):
		var way: Way = piece[0]
		if not way.ramp or way.level!=key.y: continue
		for u: float in [0.,.5,1.]:
			var p := way.points[piece[1]].lerp(way.points[piece[1]+1],u)
			if p.y-key.y<9.: found.append(Vector3(p.x,key.y,p.z))
	return found


# Does a road of this height go on beside another one here?
func inside(p: Vector3,own: Way) -> bool:
	for piece: Array in _pieces.get(Vector2i(floori(p.x/BAY),floori(p.z/BAY)),[]):
		var way: Way = piece[0]
		if way==own or way.level!=own.level: continue
		var a := way.points[piece[1]]
		var b := way.points[piece[1]+1]
		var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x,p.z),Vector2(a.x,a.z),Vector2(b.x,b.z))
		if q.distance_to(Vector2(p.x,p.z))>way.half-.2: continue
		if absf(lerpf(a.y,b.y,Vector2(a.x,a.z).distance_to(q)/maxf(.01,Vector2(a.x,a.z).distance_to(Vector2(b.x,b.z))))-p.y)<1.2: return true
	return false


# Nothing holds the road where the deck below it came down.
func lost(way: Way,s: float) -> bool:
	var p := way.at(s)
	return fallen.has(Vector3i(floori(p.x/BAY),way.level,floori(p.z/BAY)))
