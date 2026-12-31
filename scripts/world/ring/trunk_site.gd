extends RefCounted
## The trunks crossing one planning window, in plan-local metres. Piers keep
## clear of the roads and works below. Everything on a deck asks here first.
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const Links := preload("res://scripts/world/ring/trunk_links.gd")
const Exits := preload("res://scripts/world/ring/ground_exits.gd")
const Ways := preload("res://scripts/world/ring/station_ways.gd")
const LEG := 13.
const REACH := 900.
const SLACK := 38. # Columns keep this far from the edge of a carriageway.
const SHIFTS := [0.,6.,-6.,12.,-12.,18.,-18.,24.,-24.]


class Post:
	var section: Section
	var span: Plan.Span
	var s: float
	var p: Vector2
	var way: Vector2
	var road: float # Height of the carriageway.
	var foot: float
	var deck := -1 # Level it stands on, or -1 for the ground.
	var wide := 0. # Legs this far out, on both sides of something that passes below.

	# Where it stands across the line, for whatever shares the ground.
	func legs() -> Array:
		if wide: return [-wide,wide]
		if section.line.link: return [0.]
		if span.kind==Plan.HALT: return [-8.,8.]
		if section.line.road: return [-LEG-1.5,0.,LEG+1.5]
		return [-9.,9.] if span.kind==Plan.STREET else [0.]

	func side(offset: float) -> Vector2: return p+Vector2(-way.y,way.x)*offset


# A station, on a viaduct or between two storeys.
class Stand:
	var section: Section
	var line: Plan.Line
	var s: float
	var hall: bool
	var level := -1 # Street of a hall.
	var frame: Transform3D # On the rails in the middle of the platforms, looking along the line with -Z.
	var slide := 0. # From there to the lifts, along Z.
	var foot: float # Ground at the lifts, or the street.

	# Where the lifts meet the ground.
	func lifts() -> Vector2:
		var p := frame*Vector3(0,0,slide)
		return Vector2(p.x,p.z)


class Section:
	var line: Plan.Line
	var shift: Vector3
	var first: int # Surveyed points inside the window and its surroundings.
	var last: int

	func at(s: float,side := 0.) -> Vector3:
		var p := line.at(s)+shift
		if side==0.: return p
		var d := line.along(s)
		return p+Vector3(-d.z,0,d.x).normalized()*side

	func lost(s: float) -> bool:
		for r in line.breaks: if s>r.x and s<r.y: return true
		return false


var sections: Array[Section] = []
var _owner: WeakRef # The volume holds its trunks. A strong reference back would keep both forever.
var _volume: get = _whose
var _posts: Array[Post] = []
var _settled := false
var _steps: Dictionary[Vector2i,Array] = {} # Section and point, by bays they touch.
var _piers: Dictionary[Vector2i,Array] = {}
var _carried: Dictionary[Vector3i,bool] = {}
var _halls := [] # Ground and level of the central stations.
var streets := PackedVector4Array() # From the ends of branches to a highway.
var _drums := [] # Middle of each spiral, with its foot and top.
var paths := PackedVector4Array() # On foot from the stations to a road and to a lift, see station_ways.gd.
var _places: Dictionary[Vector4i,Ways.Place] = {} # The ground at the stations on viaducts, by line.
var _stands: Array[Stand] = []


func _whose(): return _owner.get_ref()


# A window that the stations themselves are planned in is `bare`.
func _init(volume,x: int,z: int,span: int,bare := false) -> void:
	_owner = weakref(volume)
	var plan := Plan.new(volume.routes.region)
	var area := Rect2(0,0,span,span).grow(REACH)
	var origin := Vector2i(x,z)
	var lines := plan.near(x,z,Vector2(span,span),REACH)
	for line in lines: _enter(line,origin,area)
	var links := Links.new(plan)
	for line in links.near(x,z,Vector2(span,span),REACH,lines):
		_enter(line,origin,area)
		if line.street.is_empty(): continue
		var shift := Vector2(Plan.Ring.along(line.x-x),line.z-z)
		var a := line.street[0]+shift
		var b := line.street[1]+shift
		if area.intersects(Rect2(a,Vector2.ZERO).expand(b)): streets.append(Vector4(a.x,a.y,b.x,b.y))
	for line in Exits.new(plan).around(x,z,Vector2(span,span),REACH): _enter(line,origin,area)
	if not bare: _settle(plan,origin,area)


# The stations of the window, and the paths that reach into it from others.
func _settle(plan: Plan,origin: Vector2i,area: Rect2) -> void:
	var wide := area.grow(Ways.FAR-REACH)
	for line in plan.near(origin.x,origin.y,area.size-Vector2.ONE*REACH*2.,Ways.FAR):
		if line.halt<0.: continue
		var p := line.at(line.halt)
		if not wide.has_point(Vector2(Plan.Ring.along(line.x-origin.x)+p.x,line.z-origin.y+p.z)): continue
		var place := Ways.around(plan,line,_volume)
		_places[line.key] = place
		var shift := Vector4(Plan.Ring.along(place.x-origin.x),place.z-origin.y,Plan.Ring.along(place.x-origin.x),place.z-origin.y)
		for way in place.paths:
			way += shift
			if area.intersects(Rect2(way.x,way.y,0,0).expand(Vector2(way.z,way.w)).grow(1.)): paths.append(way)
	for section in sections:
		var line := section.line
		if line.link: continue
		if line.halt>=0.: _found(section,line.halt,-1)
		for run in line.passes: if run.station>=0.: _found(section,run.station,run.level)


func _found(section: Section,s: float,level: int) -> void:
	if s<section.first*section.line.step or s>section.last*section.line.step: return
	var stand := Stand.new()
	stand.section = section
	stand.line = section.line
	stand.s = s
	stand.hall = level>=0
	stand.level = level
	stand.foot = level
	var way := section.line.along(s)*Vector3(1,0,1)
	if stand.hall: way = Vector3(roundf(way.x),0,roundf(way.z))
	stand.frame = Transform3D(Basis.looking_at(way,Vector3.UP),section.at(s)-Vector3.UP*section.line.drop())
	if not stand.hall:
		var place := _places[section.line.key]
		stand.slide = 0.-place.moves[1]
		stand.foot = place.foot
	_stands.append(stand)


## The stations whose middle lies in this window or its surroundings, the same from every window.
func stands() -> Array[Stand]: return _stands


## Height of the ground at some place where it would otherwise be `h`. Around the lifts of a station it lies level.
func level(p: Vector2,h: float) -> float:
	for stand in _stands:
		if stand.hall: continue
		var away := stand.lifts().distance_to(p)
		if away<Ways.BLEND: h = lerpf(stand.foot,h,smoothstep(Ways.FLAT,Ways.BLEND,away))
	return h


# Where it does.
func level_spots() -> Array[Rect2]:
	var found: Array[Rect2] = []
	for stand in _stands: if not stand.hall: found.append(Rect2(stand.lifts(),Vector2.ZERO).grow(Ways.BLEND))
	return found


# Lines under the platforms, for levelling the bumps of the ground.
func aprons() -> PackedVector4Array:
	var found := PackedVector4Array()
	for stand in _stands:
		if stand.hall: continue
		var a := stand.section.at(stand.s-120.)
		var b := stand.section.at(stand.s+120.)
		found.append(Vector4(a.x,a.z,b.x,b.z))
	return found


## Must a place on the ground be left free for a station or a path to it?
func treads(p: Vector2,room: float) -> bool:
	for stand in _stands: if not stand.hall:
		var q := (stand.frame.affine_inverse()*Vector3(p.x,0,p.y)-Vector3(0,0,stand.slide)).abs()
		if q.x<Ways.HALL.x+room and q.z<Ways.HALL.y+room: return true
	return near_path(p,room)


func near_path(p: Vector2,room: float) -> bool:
	return _volume.Routes.distance_sq(p,paths)<pow(Ways.WIDE+room,2.)


func _enter(line: Plan.Line,origin: Vector2i,area: Rect2) -> void:
	var from := -1
	var shift := Vector3(Plan.Ring.along(line.x-origin.x),0,line.z-origin.y)
	for n in line.points.size()+1:
		var p := line.points[n]+shift if n<line.points.size() else Vector3.INF
		var here := n<line.points.size() and area.has_point(Vector2(p.x,p.z))
		if here and from<0: from = n
		elif not here and from>=0:
			var s := Section.new()
			s.line = line
			s.shift = shift
			s.first = from
			s.last = n-1
			sections.append(s)
			from = -1
			_index(s)


func _index(s: Section) -> void:
	for n in range(s.first,s.last):
		var a := s.line.points[n]+s.shift
		var b := s.line.points[n+1]+s.shift
		for bay in _bays(Rect2(a.x,a.z,0,0).expand(Vector2(b.x,b.z)).grow(s.line.half_at(n*s.line.step)+SLACK)):
			if not _steps.has(bay): _steps[bay] = []
			_steps[bay].append([s,n])
		var level := s.line.level_at(n*s.line.step)
		if level>=0: _carried[Vector3i(floori(a.x/256.),level,floori(a.z/256.))] = true
	for run in s.line.passes:
		if run.station<0.: continue
		var a := s.at(run.station-Plan.HALL)
		var b := s.at(run.station+Plan.HALL)
		_halls.append([Rect2(a.x,a.z,0,0).expand(Vector2(b.x,b.z)).grow(Plan.VAULT),run.level])
	if s.line.link and s.line.hub!=Vector2.INF: _drums.append([Rect2(s.line.hub+Vector2(s.shift.x,s.shift.z),Vector2.ZERO).grow(8.5),s.line.base,s.line.at(s.line.held.x).y+6.])
	if s.line.link and s.line.passes.size()>0: _halls.append([Rect2(s.shift.x-72.,s.shift.z-72.,144.,144.),s.line.passes[0].level])


static func _bays(r: Rect2) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for k in range(floori(r.position.y/256.),floori(r.end.y/256.)+1):
		for i in range(floori(r.position.x/256.),floori(r.end.x/256.)+1): found.append(Vector2i(i,k))
	return found


# Ends of the slip roads that lie on the ground: both ends and the height of the first.
func feet() -> Array:
	var found := []
	for section in sections:
		if not section.line.link or section.line.foot<0.: continue
		var a := section.at(section.line.foot)
		var b := section.at(section.line.length)
		found.append([Vector2(a.x,a.z),Vector2(b.x,b.z),a.y])
	return found


# The last stretch of every slip road that reaches the ground, down from a few
# metres above it. Local bumps are levelled there.
func beds() -> PackedVector4Array:
	var found := PackedVector4Array()
	for section in sections:
		if not section.line.link or section.line.foot<0.: continue
		for n in range(section.first,section.last):
			var a := section.line.points[n]+section.shift
			if a.y>section.line.ground[n]+18.: continue
			var b := section.line.points[n+1]+section.shift
			found.append(Vector4(a.x,a.z,b.x,b.z))
	return found


# The course of every elevated line, with its piers, in stretches of some 200 m.
func courses() -> PackedVector4Array:
	var found := PackedVector4Array()
	for section in sections:
		var step := maxi(1,int(200./section.line.step))
		for n in range(section.first,section.last,step):
			var a := section.line.points[n]+section.shift
			var b := section.line.points[mini(n+step,section.last)]+section.shift
			found.append(Vector4(a.x,a.z,b.x,b.z))
	return found


# Where slip roads run too low for a tree below them: place and room.
func low() -> PackedVector3Array:
	var found := PackedVector3Array()
	for section in sections:
		if not section.line.link: continue
		for n in range(section.first,section.last+1):
			var p := section.line.points[n]+section.shift
			if p.y<section.line.ground[n]+14.: found.append(Vector3(p.x,p.z,section.line.half+3.))
	return found


# Pier positions. Neighbouring windows move each one alike, since only roads
# within some metres of it count.
func posts() -> Array[Post]:
	if _settled: return _posts
	_settled = true
	for section in sections:
		var low := section.first*section.line.step
		var high := section.last*section.line.step
		for span in section.line.spans:
			for s in span.posts:
				if s<low or s>high: continue
				var place: Ways.Place = _places.get(section.line.key) if span.kind==Plan.HALT else null
				var post := _place(section,span,s+place.moves[roundi((s-section.line.halt)/120.)+1] if place else s)
				if not place: post = _stand(post)
				if not post: continue
				_posts.append(post)
				for bay in _bays(Rect2(post.p,Vector2.ZERO).grow(maxf(LEG,post.wide)+6.)):
					if not _piers.has(bay): _piers[bay] = []
					_piers[bay].append(post)
	return _posts


# The nearest free place, with legs astride of a road or deck if need be. Where
# even a tight fit leaves none, the girder goes on to the next pier: nothing may
# stand in the way of a train.
func _stand(post: Post) -> Post:
	if post.span.kind in [Plan.CABLE,Plan.DEEP]: return _tower(post)
	if post.deck>=0: return null if post.legs().any(func(offset: float) -> bool: return _under(post,post.side(offset))) else post
	for tight: bool in [false,true]:
		for wide: float in [0.,18.,25.,33.,42.]:
			if wide and (post.span.kind==Plan.HALT or post.span.kind==Plan.SLIP and not tight): break
			for move: float in SHIFTS:
				var other := _place(post.section,post.span,post.s+move)
				other.wide = wide
				if _free(other,tight): return other
	return post if post.span.kind==Plan.HALT else null


# Cables need every tower. It moves along the line until its legs stand beside
# whatever passes between them.
func _tower(post: Post) -> Post:
	var out := post.section.line.half+(3.4 if post.span.kind==Plan.CABLE else 5.)
	for n in 41:
		var other := _place(post.section,post.span,post.s+(n+1)/2*12.*(1. if n&1 else -1.))
		if not _under(other,other.side(-out)) and not _under(other,other.side(out)): return other
	return post


func _place(section: Section,span: Plan.Span,s: float) -> Post:
	var post := Post.new()
	post.section = section
	post.span = span
	post.s = s
	var p := section.at(s)
	var d := section.line.along(s)
	post.p = Vector2(p.x,p.z)
	post.way = Vector2(d.x,d.z).normalized()
	post.road = p.y
	var u := clampf(s/section.line.step,0.,section.line.ground.size()-1.001)
	post.foot = lerpf(section.line.ground[int(u)],section.line.ground[int(u)+1],u-int(u))
	if span.kind==Plan.STREET or section.line.link:
		post.deck = section.line.level_at(s)
		if post.deck>=0: post.foot = post.deck
	return post


func _free(post: Post,tight := false) -> bool:
	var works = _volume.routes.works
	var legs: Array = post.legs() if post.wide or post.span.kind==Plan.HALT else ([-LEG,LEG] if post.section.line.road and (post.section.line.rail or post.span.kind==Plan.TALL) else [0.])
	for offset: float in legs:
		var p := post.side(offset)
		if _under(post,p): return false
		if _volume.routes.distance_sq(p,_volume.routes.highways)<pow(17. if tight else 24.,2.): return false
		if _volume.routes.distance_sq(p,_volume.routes.lanes)<pow(11. if tight else 16.,2.): return false
		if not works: continue
		if _volume.routes.distance_sq(p,works.lines)<pow(13. if tight else 17.,2.): return false
		if works.sewage:
			for plant in works.sewage.plants:
				for run in plant.conduits:
					if Geometry2D.get_closest_point_to_segment(p,Vector2(run.a.x,run.a.z),Vector2(run.b.x,run.b.z)).distance_to(p)<9.: return false
	return true


# Does another line pass here, below the deck and above the foot of a post?
func _under(post: Post,p: Vector2) -> bool:
	for step in _steps.get(Vector2i((p/256.).floor()),[]):
		var s: Section = step[0]
		var n: int = step[1]
		# A slip road may pass over itself.
		if s.line==post.section.line and (not s.line.link or absf(n*s.line.step-post.s)<90.): continue
		var a := s.line.points[n]+s.shift
		if a.y+6.<post.foot: continue
		var room := s.line.half_at(n*s.line.step)+4.5
		if a.y>post.road-3.: # As high as this road, but its tracks run below.
			if not s.line.rail or s.line.link or a.y-s.line.drop()>post.road-3.: continue
			room = 9.5
		var b := s.line.points[n+1]+s.shift
		if Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(p)<room: return true
	return false


# Ordinary columns give way to the carriageway, the neighbours take the load.
func displaces(corner: Vector2i) -> bool:
	var p := Vector2(corner)*256.
	for step in _steps.get(corner,[]):
		var a: Vector3 = step[0].line.points[step[1]]+step[0].shift
		var b: Vector3 = step[0].line.points[step[1]+1]+step[0].shift
		if Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(p)<step[0].line.half_at(step[1]*step[0].line.step)+SLACK: return true
	return false


# Lowest part of a trunk above a level over some area, or INF.
func ceiling(area: Rect2,level: float,own := true) -> float:
	var limit := INF
	if sections.is_empty(): return limit
	for bay in _bays(area):
		for step in _steps.get(bay,[]):
			var s: Section = step[0]
			var n: int = step[1]
			var a := s.line.points[n]+s.shift
			var depth := s.line.depth()
			if a.y<=level or a.y-depth-level>=limit: continue
			if not own and s.line.level_at(n*s.line.step)==int(level): continue
			var b := s.line.points[n+1]+s.shift
			if _meets(area,Vector2(a.x,a.z),Vector2(b.x,b.z),s.line.half_at(n*s.line.step)+1.5): limit = a.y-depth-level
	return limit


static func _strip(a: Vector2,b: Vector2,half: float) -> PackedVector2Array:
	var side := (b-a).normalized().orthogonal()*half
	return PackedVector2Array([a-side,b-side,b+side,a+side])


static func _corners(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


static func _meets(area: Rect2,a: Vector2,b: Vector2,half: float) -> bool:
	return not Geometry2D.intersect_polygons(_strip(a,b,half),_corners(area)).is_empty()


func on_post(area: Rect2,level: float,margin := 2.6) -> bool:
	if sections.is_empty(): return false
	posts()
	for bay in _bays(area):
		for post: Post in _piers.get(bay,[]):
			if post.road<=level or (post.deck>=0 and post.deck!=int(level)) or post.foot>level+1.: continue
			var wide := area.grow(margin+(0. if post.span.kind==Plan.STREET else 3.))
			for offset: float in post.legs(): if wide.has_point(post.side(offset)): return true
	return false


# Streets of this deck carry a trunk, so the slab was kept in repair.
func carried(key: Vector3i) -> bool: return _carried.has(key)


# Does a trunk along the streets of this deck pass within a radius of a point?
func along(key: Vector3i,p: Vector2,radius: float) -> bool:
	if sections.is_empty(): return false
	for bay in _bays(Rect2(p,Vector2.ZERO).grow(radius)):
		for step in _steps.get(bay,[]):
			var s: Section = step[0]
			var n: int = step[1]
			if s.line.level_at(n*s.line.step)!=key.y: continue
			var a := s.line.points[n]+s.shift
			var b := s.line.points[n+1]+s.shift
			if Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(p)<radius+s.line.half: return true
	return false


# Is a kerb open here, since another carriageway joins at this height?
func joins(p: Vector3,own: Section) -> bool:
	for step in _steps.get(Vector2i(floori(p.x/256.),floori(p.z/256.)),[]):
		var s: Section = step[0]
		if s.line==own.line or (s.line.link==own.line.link and (s.line.road or own.line.road)): continue
		var a := s.line.points[step[1]]+s.shift
		if absf(a.y-p.y)>4.: continue
		var b := s.line.points[step[1]+1]+s.shift
		if Geometry2D.get_closest_point_to_segment(Vector2(p.x,p.z),Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(Vector2(p.x,p.z))<s.line.half+2.2: return true
	return false


# Do the trains of another railway pass so close to a stretch at the height of its rails?
func tracks(a: Vector3,b: Vector3,own: Section,room := 5.) -> bool:
	for bay in _bays(Rect2(a.x,a.z,0.,0.).expand(Vector2(b.x,b.z))):
		for step in _steps.get(bay,[]):
			var s: Section = step[0]
			if s.line==own.line or not s.line.rail or s.line.link: continue
			var p := s.line.points[step[1]]+s.shift
			if absf(p.y-s.line.drop()-a.y)>5.: continue
			var q := s.line.points[step[1]+1]+s.shift
			var near := Geometry2D.get_closest_points_between_segments(Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(p.x,p.z),Vector2(q.x,q.z))
			if near[0].distance_to(near[1])<room: return true
	return false


# Whole blocks on both sides of the street belong to a central station.
func in_station(area: Rect2,level: int) -> bool:
	for hall in _halls: if hall[1]==level and hall[0].intersects(area): return true
	return false


# Outlines of every part of a trunk that reaches between two heights of an area.
func parts(area: Rect2,low: float,high: float,margin := 1.) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	if sections.is_empty(): return found
	posts()
	for bay in _bays(area):
		for post: Post in _piers.get(bay,[]):
			if post.foot>=high or post.road<=low: continue
			var size := margin+(2. if post.span.kind in [Plan.STREET,Plan.SLIP] else 5.)
			for offset: float in post.legs():
				var foot := Rect2(post.side(offset),Vector2.ZERO).grow(size)
				if area.intersects(foot): found.append(_corners(foot))
		for step in _steps.get(bay,[]):
			var s: Section = step[0]
			var a := s.line.points[step[1]]+s.shift
			var b := s.line.points[step[1]+1]+s.shift
			var depth := s.line.depth()
			var strip := _strip(Vector2(a.x,a.z),Vector2(b.x,b.z),s.line.half_at(step[1]*s.line.step)+margin)
			if s.line.link and s.line.hub!=Vector2.INF and step[1]*s.line.step>s.line.held.x and step[1]*s.line.step<s.line.held.y:
				strip.append(s.line.hub+Vector2(s.shift.x,s.shift.z)) # Brackets below the spiral.
				strip = Geometry2D.convex_hull(strip)
				strip.resize(strip.size()-1)
				depth = 9.
			if minf(a.y,b.y)-depth>=high or maxf(a.y,b.y)+2.<=low: continue
			if not Geometry2D.intersect_polygons(strip,_corners(area)).is_empty(): found.append(strip)
	for drum in _drums: if drum[1]<high and drum[2]>low and drum[0].intersects(area.grow(margin)): found.append(_corners(drum[0].grow(margin)))
	for hall in _halls:
		if hall[1]<high and hall[1]+96.>low and hall[0].intersects(area.grow(margin)): found.append(_corners(hall[0].grow(margin)))
	return found


func fills(area: Rect2,low: float,high: float,margin := 1.) -> bool: return not parts(area,low,high,margin).is_empty()


# Nothing on a deck may stand here.
func blocks(area: Rect2,level: int) -> bool:
	if sections.is_empty(): return false
	return on_post(area,level,.4) or ceiling(area,level)<40. or in_station(area,level)


func crosses(area: Rect2,margin: float) -> bool:
	for s in sections:
		for n in range(s.first,s.last,2):
			var p := s.line.points[n]+s.shift
			if area.grow(margin+s.line.half).has_point(Vector2(p.x,p.z)): return true
	return false
