extends RefCounted
## Perimeter road of every storey. It follows the outline of the construction
## drawing a fixed distance inside the slab edge, swings round columns and is
## left out where a building or a core stands in its way. Spurs join it to the
## ends of the street grid. Plan-local metres, independent of the window.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const Graph := preload("res://scripts/world/ring/deck_graph.gd")
const INSET := 26.
const HALF := 5.5
const STEP := 16.
const BEND := 46. # Tangent length of a rounded corner.
const REACH := 360. # Longest spur, measured from the bay centre.
const SWING := 46. # Room a spur takes to turn towards its junction.
const SHORTEST := 160.

class Segment:
	var key: Vector3i # Bay below its middle.
	var a: Vector3
	var b: Vector3
	var out: Vector3 # Towards the slab edge, zero on a spur.
	var half: float
	var run: int
	var from := 0. # Metres along its run or spur.
	var strips: Array[Strip] = [] # What the junctions leave of it.
	var walls: Array[Vector2] = [] # Shares of its length with a parapet.

class Strip:
	var a: Vector2
	var b: Vector2
	var na: Vector2 # Unit across the road at both ends, mitred in a bend.
	var nb: Vector2
	var closed := Vector2.ZERO # Off the road at an end nobody continues.

class Run:
	var level: int
	var segments: Array[Segment] = []
	var open := false # Continues in the next window.
	var ends: Array[Vector3i] = [] # Street junctions joined to it.
	var length := 0.
	var joined: Array[Meeting] = []

	func at(s: float) -> Vector2:
		for piece in segments:
			var d := piece.a.distance_to(piece.b)
			if s<=piece.from+d:
				var p := piece.a.lerp(piece.b,maxf(0.,s-piece.from)/d)
				return Vector2(p.x,p.z)
		return Vector2(segments[-1].b.x,segments[-1].b.z)

	func key_at(s: float) -> Vector3i:
		for piece in segments: if s<=piece.from+piece.a.distance_to(piece.b): return piece.key
		return segments[-1].key

class Spur:
	var key: Vector3i
	var direction: Vector3i
	var run: int
	var length := 0.
	var stop := 0. # Metres along where the perimeter junction begins.
	var at := 0. # Metres along the run.
	var segments: Array[Segment] = []
	var fork: Meeting # Another spur ends here, or this one does.
	var fork_at := 0. # Metres along where both meet.
	var ends := false # In a fork instead of the perimeter road.
	var meeting: Meeting

# A street or a viaduct joins the perimeter road.
class Meeting:
	var key: Vector3i
	var graph: Graph
	var side: Graph.Edge # What comes in.
	var bays: Array[Vector3i] = [] # Beyond each mouth, in the order of the edges.
	var bridge := false
	var fork := false # Of two spurs, away from the perimeter road.
	var cut: Vector2 # Taken from the run, from and to.
	var gate: Vector2 # Without a parapet, if this is a bridge.
	var start: Strip # Mouths on the perimeter road, none at its end.
	var finish: Strip
	var twin: Meeting # A viaduct that lands across from this street.

var runs: Array[Run] = []
var spurs_at: Dictionary[Vector3i,Array] = {}
var meetings: Dictionary[Vector3i,Array] = {}
var spurs: Array[Spur] = []
var pieces: Dictionary[Vector3i,Array] = {}
var _touch: Dictionary[Vector3i,Array] = {}
var _sites := {}
var _volume: V
var _viaducts: Viaducts


func _init(city) -> void:
	_volume = city.plan.volume
	_viaducts = city.viaducts
	for site in city.sites:
		if not _sites.has(site.key): _sites[site.key] = []
		var b: AABB = site.bounds
		_sites[site.key].append(Rect2(b.position.x,b.position.z,b.size.x,b.size.z).grow(HALF+1.))
	for key in city.special:
		_sites[key] = city.special[key].map(func(lot): return lot.area.grow(HALF+1.))
	var ix := (_volume.x>>8)-(V.SIDE>>1)
	var iz := (_volume.z>>8)-(V.SIDE>>1)
	var seen := {}
	for k: int in [0,7,15]:
		for i: int in [0,7,15]:
			var column := posmod(ix+i+(V.PERIOD>>1),V.PERIOD)-(V.PERIOD>>1)
			for entry in _volume.routes.region.block(column,iz+k):
				var plan: V.Plate.Structure = entry.plan
				if seen.has(plan): continue
				seen[plan] = true
				var offset := Vector2i(posmod(plan.anchor.x-ix+(V.PERIOD>>1),V.PERIOD)-(V.PERIOD>>1),plan.anchor.y-iz)
				for storey in plan.storeys:
					for loop in storey.loops: _loop(loop,Vector2(offset),storey.y)
	_spurs(city)
	for run in runs:
		for s in run.segments:
			s.from = run.length
			run.length += s.a.distance_to(s.b)
	_join_spurs()
	for spur in spurs: if not spur.ends: _meet_street(spur)
	for road in _viaducts.list: for end in 2: _meet_viaduct(road,end)
	for run in runs: _clip(run)
	for spur in spurs: _clip_spur(spur)
	for index in runs.size():
		var run := runs[index]
		# A road nobody can turn into was never built.
		if run.ends.is_empty() and not run.open: continue
		for s in run.segments: _add(s)
	for spur in spurs:
		for s in spur.segments: _add(s)


# Two spurs may cross in an unbuilt bay, just before the edge. One of them
# then ends in the other, which goes on alone.
func _join_spurs() -> void:
	var by_level := {}
	for spur in spurs:
		var level := spur.key.y
		if not by_level.has(level): by_level[level] = []
		by_level[level].append(spur)
	for row: Array in by_level.values():
		for i in row.size():
			for k in i: _join_spur(row[i],row[k])


func _join_spur(a: Spur,b: Spur) -> void:
	if a.fork or b.fork or a.direction.x*b.direction.x+a.direction.z*b.direction.z!=0: return
	var pa := _place(a,0.)
	var pb := _place(b,0.)
	var hit = Geometry2D.segment_intersects_segment(pa,_place(a,a.length),pb,_place(b,b.length))
	if hit==null: return
	var p: Vector2 = hit
	var tail_a := a.length-pa.distance_to(p)
	var tail_b := b.length-pb.distance_to(p)
	if minf(pa.distance_to(p),pb.distance_to(p))<40.: return
	# The shorter way is the squarer one, but both junctions need room.
	var first := tail_a<tail_b if minf(tail_a,tail_b)>=60. else tail_a>tail_b
	if absf(tail_a-tail_b)<.5: first = a.direction.x!=0
	var on := a if first else b
	var off := b if first else a
	var ahead := Vector2(on.direction.x,on.direction.z)
	var meeting := Meeting.new()
	meeting.fork = true
	meeting.graph = Graph.rim(p,[[-ahead,Graph.STREET],[ahead,Graph.STREET],[-Vector2(off.direction.x,off.direction.z),Graph.STREET]])
	meeting.side = meeting.graph.edges[-1]
	meeting.key = Vector3i(floori(p.x/V.BAY),on.key.y,floori(p.y/V.BAY))
	for i in 3: meeting.bays.append(meeting.key)
	if not meetings.has(meeting.key): meetings[meeting.key] = []
	meetings[meeting.key].append(meeting)
	on.fork = meeting
	on.fork_at = _place(on,0.).distance_to(p)
	off.fork = meeting
	off.fork_at = _place(off,0.).distance_to(p)
	off.ends = true
	off.length = off.fork_at
	off.stop = off.length-meeting.side.cuts.x
	while off.segments[-1].from>off.length-.1: off.segments.pop_back()
	off.segments[-1].b = Vector3(p.x,off.key.y,p.y)
	# The perimeter road knows which streets lead to it.
	if off.run!=on.run and not spurs.any(func(s): return s.run==off.run and s.key==off.key and not s.ends): runs[off.run].ends.erase(off.key)


static func _place(spur: Spur,s: float) -> Vector2:
	var a := spur.segments[0].a
	return Vector2(a.x,a.z)+Vector2(spur.direction.x,spur.direction.z)*s


func _meet_street(spur: Spur) -> void:
	var tip := spur.segments[-1].b
	var run := runs[spur.run]
	for s in run.segments:
		var near := Geometry3D.get_closest_point_to_segment(tip,s.a,s.b)
		if near.distance_to(tip)<.1: spur.at = s.from+near.distance_to(s.a)
	var meeting := _meet(run,spur.at,-Vector2(spur.direction.x,spur.direction.z),Graph.STREET)
	spur.meeting = meeting
	if meeting: spur.stop = spur.length-meeting.side.cuts.x


func _meet_viaduct(road: Viaducts.Viaduct,end: int) -> void:
	var edge := road.at(road.length*end)
	var out := road.along*(-1. if end else 1.)
	var a := Vector2(edge.x,edge.z)
	var b := a-out*(Viaducts.LANDING+20.)
	var level := road.level_of(road.length*end)
	for run in runs:
		if run.level!=level or (run.ends.is_empty() and not run.open): continue
		for s in run.segments:
			var hit = Geometry2D.segment_intersects_segment(a,b,Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z))
			if hit==null: continue
			var meeting := _meet(run,s.from+hit.distance_to(Vector2(s.a.x,s.a.z)),out,Graph.BRIDGE)
			if meeting: road.mouths[end] = a.distance_to(hit)-meeting.side.cuts.x
			return


# A new junction on a run. Near an end the road only turns the corner. Close
# to a street that comes in from the other side both make one crossing.
func _meet(run: Run,s: float,way: Vector2,kind: int) -> Meeting:
	var p := run.at(s)
	var meeting := Meeting.new()
	var room := 18.
	for turn in 2: # The perimeter road bends. Aim its arms at their mouths.
		var ways := []
		var back := s>room+4.
		var ahead := s<run.length-room-4.
		if not back and not ahead: return null
		if back: ways.append([(run.at(s-room)-p).normalized(),Graph.RIM])
		if ahead: ways.append([(run.at(s+room)-p).normalized(),Graph.RIM])
		ways.append([way,kind])
		var graph: Graph = Graph.rim(p,ways)
		meeting.graph = graph
		meeting.side = graph.edges[-1]
		meeting.cut = Vector2(s-graph.edges[0].cuts.x if back else 0.,s+graph.edges[-2].cuts.x if ahead else run.length)
		meeting.start = _mouth(graph,graph.edges[0],-1.) if back else null
		meeting.finish = _mouth(graph,graph.edges[-2],1.) if ahead else null
		room = maxf(graph.edges[0].cuts.x,graph.edges[-2].cuts.x)
	if meeting.side.cuts.x>40.: return null
	meeting.key = Vector3i(floori(p.x/V.BAY),run.level,floori(p.y/V.BAY))
	meeting.gate = meeting.cut
	meeting.bridge = kind==Graph.BRIDGE
	var beyond := p+way*meeting.side.cuts.x
	if meeting.start: meeting.bays.append(run.key_at(meeting.cut.x))
	if meeting.finish: meeting.bays.append(run.key_at(meeting.cut.y))
	meeting.bays.append(meeting.key if meeting.bridge else Vector3i(floori(beyond.x/V.BAY),run.level,floori(beyond.y/V.BAY)))
	var host: Meeting
	for other in run.joined:
		if meeting.cut.x>=other.cut.y+6. or meeting.cut.y<=other.cut.x-6.: continue
		if host or other.twin or other.bridge or not meeting.bridge: return null
		host = other
	if host:
		host.twin = meeting
		if meeting.cut.x<host.cut.x:
			host.cut.x = meeting.cut.x
			host.start = meeting.start
		if meeting.cut.y>host.cut.y:
			host.cut.y = meeting.cut.y
			host.finish = meeting.finish
	else:
		run.joined.append(meeting)
		if not meetings.has(meeting.key): meetings[meeting.key] = []
		meetings[meeting.key].append(meeting)
	# Nothing stands on the rounded corners.
	var apron := Segment.new()
	apron.a = Vector3(p.x,run.level,p.y)
	apron.b = Vector3(beyond.x,run.level,beyond.y)
	apron.half = meeting.side.half()+6.
	apron.key = meeting.key
	_reserve(apron)
	return meeting


# Where the perimeter road goes on, `side` is negative before the junction.
static func _mouth(graph: Graph,edge: Graph.Edge,side: float) -> Strip:
	var strip := Strip.new()
	for arm in graph.hub.arms:
		if arm.edge!=edge: continue
		strip.a = graph.hub.p+arm.way*edge.cuts.x
		strip.na = arm.way.orthogonal()*side
	return strip


func _clip(run: Run) -> void:
	var row := PackedVector2Array([run.at(0.)])
	for s in run.segments: row.append(Vector2(s.b.x,s.b.z))
	var across := Graph.sides(row)
	for i in run.segments.size():
		var s := run.segments[i]
		var length := s.a.distance_to(s.b)
		var whole := Strip.new()
		whole.a = row[i]
		whole.b = row[i+1]
		whole.na = across[i]
		whole.nb = across[i+1]
		if not run.open:
			var d := (row[i+1]-row[i]).normalized()
			if i==0: whole.closed = -d
			elif i==run.segments.size()-1: whole.closed = d
		s.strips = [whole]
		s.walls = [Vector2(0,1)]
		for meeting in run.joined:
			_open(s,meeting,length)
			var gate := meeting if meeting.bridge else meeting.twin
			if not gate: continue
			var u := (gate.gate.x-s.from)/length
			var v := (gate.gate.y-s.from)/length
			if v<=0. or u>=1.: continue
			var walls: Array[Vector2] = []
			for wall in s.walls:
				if u>wall.x: walls.append(Vector2(wall.x,minf(wall.y,u)))
				if v<wall.y: walls.append(Vector2(maxf(wall.x,v),wall.y))
			s.walls = walls


# Leave a junction out of a segment. Its strips then end at the mouths.
static func _open(s: Segment,meeting: Meeting,length: float) -> void:
	var cut := meeting.cut
	if cut.y<=s.from or cut.x>=s.from+length: return
	var rest: Array[Strip] = []
	for strip in s.strips:
		var from := s.from+strip.a.distance_to(Vector2(s.a.x,s.a.z))
		var to := s.from+strip.b.distance_to(Vector2(s.a.x,s.a.z))
		if cut.y<=from or cut.x>=to:
			rest.append(strip)
			continue
		if cut.x>from and meeting.start:
			var before := Strip.new()
			before.a = strip.a
			before.na = strip.na
			before.b = meeting.start.a
			before.nb = meeting.start.na
			rest.append(before)
		if cut.y<to and meeting.finish:
			var after := Strip.new()
			after.a = meeting.finish.a
			after.na = meeting.finish.na
			after.b = strip.b
			after.nb = strip.nb
			rest.append(after)
	s.strips = rest


func _clip_spur(spur: Spur) -> void:
	var from := 0.
	var ahead := Vector2(spur.direction.x,spur.direction.z)
	if spur.fork and not spur.ends:
		_pave(spur,PackedVector2Array([_place(spur,0.),_place(spur,spur.fork_at-spur.fork.graph.edges[0].cuts.x)]))
		from = spur.fork_at+spur.fork.graph.edges[1].cuts.x
	var row := PackedVector2Array([_place(spur,from)])
	var last := _place(spur,spur.stop)
	if spur.meeting:
		var graph := spur.meeting.graph
		for arm in graph.hub.arms:
			if arm.edge!=spur.meeting.side or absf(arm.way.angle_to(arm.line))<.01: continue
			# The junction turned it square. Swing over to its mouth.
			var mouth := graph.hub.p+arm.way*arm.mouth
			var room := minf(SWING,(spur.stop-from)*.8)
			var start := _place(spur,spur.stop-room)
			for i in 17: row.append(start.bezier_interpolate(start+ahead*room*.45,mouth+arm.way*room*.4,mouth,i/16.))
			last = mouth
	if row[-1].distance_to(last)>.01: row.append(last)
	_pave(spur,row)


# Share out one stretch among the pieces of the spur.
static func _pave(spur: Spur,row: PackedVector2Array) -> void:
	var ahead := Vector2(spur.direction.x,spur.direction.z)
	var origin := _place(spur,0.)
	var across := Graph.sides(row)
	for i in range(1,row.size()):
		var u := (row[i-1]-origin).dot(ahead)
		var v := (row[i]-origin).dot(ahead)
		for n in spur.segments.size():
			var s := spur.segments[n]
			var end := spur.segments[n+1].from if n<spur.segments.size()-1 else INF
			var a := maxf(0.,(s.from-u)/(v-u)) if n else 0.
			var b := minf(1.,(end-u)/(v-u))
			if b-a<.0001: continue
			var strip := Strip.new()
			strip.a = row[i-1].lerp(row[i],a)
			strip.b = row[i-1].lerp(row[i],b)
			strip.na = across[i-1].lerp(across[i],a)
			strip.nb = across[i-1].lerp(across[i],b)
			s.strips.append(strip)


func _add(s: Segment) -> void:
	if not pieces.has(s.key): pieces[s.key] = []
	pieces[s.key].append(s)
	_reserve(s)


func _reserve(s: Segment) -> void:
	var r := Rect2(s.a.x,s.a.z,0,0).expand(Vector2(s.b.x,s.b.z)).grow(s.half+10.)
	for k in range(floori(r.position.y/V.BAY),floori(r.end.y/V.BAY)+1):
		for i in range(floori(r.position.x/V.BAY),floori(r.end.x/V.BAY)+1):
			var key := Vector3i(i,s.key.y,k)
			if not _touch.has(key): _touch[key] = []
			_touch[key].append(s)


# Does the carriageway pass within this distance of a point on one deck?
func hits(key: Vector3i,p: Vector2,radius: float) -> bool:
	if _viaducts.landing(key,p,radius) or _viaducts.on_pier(Rect2(p,Vector2.ZERO).grow(radius),key.y): return true
	for s: Segment in _touch.get(key,[]):
		if Geometry2D.get_closest_point_to_segment(p,Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z)).distance_to(p)<radius+s.half: return true
	return false


func crosses(key: Vector3i,r: Rect2) -> bool:
	if _viaducts.on_pier(r,key.y) or _viaducts.landing(key,r.get_center(),r.size.length()*.5): return true
	for s: Segment in _touch.get(key,[]):
		var g := r.grow(s.half)
		var a := Vector2(s.a.x,s.a.z)
		var b := Vector2(s.b.x,s.b.z)
		if g.has_point(a) or g.has_point(b): return true
		var last := Vector2(g.position.x,g.end.y)
		for q: Vector2 in [g.position,Vector2(g.end.x,g.position.y),g.end,Vector2(g.position.x,g.end.y)]:
			if Geometry2D.segment_intersects_segment(a,b,last,q)!=null: return true
			last = q
	return false


func near(key: Vector3i) -> Array: return _touch.get(key,[])


func _covered(p: Vector2,y: int) -> bool:
	var cell := Vector2i((p/V.BAY).floor())
	if cell.x<-3 or cell.y<-3 or cell.x>V.SIDE+2 or cell.y>V.SIDE+2: return false
	var shape := _volume.outline_at(Vector3i(cell.x,y,cell.y))
	return not shape.is_empty() and Geometry2D.is_point_in_polygon(p-Vector2(cell)*V.BAY,shape)


# Extra distance from the edge beside a column that rises above this deck.
func _swing(p: Vector2,inward: Vector2,y: int) -> float:
	var along := Vector2(-inward.y,inward.x)
	var push := 0.
	var near_corner := Vector2i((p/V.BAY).round())
	for dz in range(-1,2):
		for dx in range(-1,2):
			var c := near_corner+Vector2i(dx,dz)
			var post: V.Member = _volume.posts.get(c)
			if not post or post.stops[-1]<=y: continue
			var d := Vector2(c*V.BAY)-p
			var u := absf(d.dot(along))
			var room := post.box.size.x*.62+HALF+3.
			var target := d.dot(inward)+room
			if target<=0. or d.dot(inward)<-INSET-4.: continue
			push = maxf(push,target*(1.-smoothstep(room*.7,room*.7+58.,u)))
	return push


func _loop(loop: PackedVector2Array,offset: Vector2,y: int) -> void:
	var n := loop.size()
	if n<3: return
	var corners := PackedVector2Array()
	var normals := PackedVector2Array()
	for i in n:
		corners.append((loop[i]+offset)*V.BAY)
		var d := (loop[(i+1)%n]-loop[i]).normalized()
		normals.append(Vector2(-d.y,d.x)) # Solid ground is on the right.
	var line := PackedVector2Array()
	var facing := PackedVector2Array()
	for i in n:
		var before := normals[i-1]
		var after := normals[i]
		var joint := corners[i]+(before+after)/maxf(.35,1.+before.dot(after))*INSET
		var arrive := Vector2(before.y,-before.x)
		var leave := Vector2(after.y,-after.x)
		# Each corner owns its bend and the straight run that follows.
		var a := joint-arrive*BEND
		var b := joint+leave*BEND
		if absf(before.cross(after))<.01:
			line.append(joint)
			facing.append(after)
		else:
			for j in 7:
				var t := j/6.
				line.append(a.lerp(joint,t).lerp(joint.lerp(b,t),t))
				facing.append(before.lerp(after,t).normalized())
		var next := normals[(i+1)%n]
		var goal := corners[(i+1)%n]+(after+next)/maxf(.35,1.+after.dot(next))*INSET-(leave*BEND if absf(after.cross(next))>=.01 else Vector2.ZERO)
		var start := line[-1]
		var count := maxi(1,roundi(start.distance_to(goal)/STEP))
		for j in range(1,count):
			line.append(start.lerp(goal,float(j)/count))
			facing.append(after)
	var size := line.size()
	var valid := PackedByteArray()
	valid.resize(size)
	var window := Rect2(0,0,V.SPAN,V.SPAN)
	for i in size:
		if not window.grow(STEP*2.).has_point(line[i]): continue
		line[i] += facing[i]*_swing(line[i],facing[i],y)
		valid[i] = int(_free(line[i],facing[i],y))
	var used := PackedByteArray()
	used.resize(size)
	var first := 0
	for i in size:
		if not valid[i]:
			first = i
			break
	var run: Run
	for m in size+1:
		var i := (first+m)%size
		var j := (i+1)%size
		if m<size and valid[i] and valid[j]:
			var middle := (line[i]+line[j])*.5
			if window.has_point(middle):
				if not run:
					run = Run.new()
					run.level = y
				var s := _segment(line[i],line[j],y,HALF)
				var inward := (facing[i]+facing[j]).normalized()
				s.out = Vector3(-inward.x,0,-inward.y)
				run.segments.append(s)
				if not window.grow(-STEP*2.).has_point(middle): run.open = true
				continue
		if not run: continue
		var length := 0.
		for s in run.segments: length += s.a.distance_to(s.b)
		if length>=SHORTEST or run.open:
			for s in run.segments: s.run = runs.size()
			runs.append(run)
		run = null


func _segment(a: Vector2,b: Vector2,y: int,half: float) -> Segment:
	var s := Segment.new()
	s.a = Vector3(a.x,y,a.y)
	s.b = Vector3(b.x,y,b.y)
	s.half = half
	s.key = Vector3i(floori((a.x+b.x)*.5/V.BAY),y,floori((a.y+b.y)*.5/V.BAY))
	return s


func _free(p: Vector2,inward: Vector2,y: int) -> bool:
	# Two plates on one datum may continue each other. Their joint is no edge.
	if _covered(p-inward*(INSET+14.),y): return false
	for side: float in [-HALF-3.,HALF+3.]:
		if not _covered(p+inward*side,y): return false
	if _viaducts.on_pier(Rect2(p,Vector2.ZERO).grow(HALF),y): return false
	var key := Vector3i(floori(p.x/V.BAY),y,floori(p.y/V.BAY))
	for r: Rect2 in _sites.get(key,[]):
		if r.has_point(p): return false
	for c in _volume.cores:
		if Vector2(c*V.BAY).distance_to(p)<V.Core.RADIUS+22. and _volume.cores[c].box.end.y>y: return false
	return true


func _spurs(city) -> void:
	var road: Net = city.built_networks[Net.ROAD]
	var by_level := {}
	for run in runs:
		if not by_level.has(run.level): by_level[run.level] = []
		by_level[run.level].append(run)
	for key in road.adjacency:
		if not by_level.has(key.y): continue
		var arms: Array = city.street_arms.get(key,[])
		if arms.is_empty(): continue
		var center := road.position(key)
		var from := Vector2(center.x,center.z)
		for d in Net.DIR:
			if d in arms or _volume.factories.closes(key,d): continue
			var to := from+Vector2(d.x,d.z)*REACH
			var best := INF
			var target := -1
			for run: Run in by_level[key.y]:
				for s in run.segments:
					var hit = Geometry2D.segment_intersects_segment(from,to,Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z))
					if hit==null or from.distance_to(hit)>=best: continue
					best = from.distance_to(hit)
					target = s.run
			if target<0 or best<40. or not _spur_free(key,d,from,best,road): continue
			var spur := Spur.new()
			spur.key = key
			spur.direction = d
			spur.run = target
			spur.length = best
			spur.stop = best
			var steps := maxi(1,roundi(best/STEP))
			for i in steps:
				var s := _segment(from.lerp(to,best/REACH*i/steps),from.lerp(to,best/REACH*(i+1)/steps),key.y,Net.LOCAL)
				s.run = target
				s.from = best*i/steps
				spur.segments.append(s)
			spurs.append(spur)
			if not spurs_at.has(key): spurs_at[key] = []
			spurs_at[key].append(spur)
			if not key in runs[target].ends: runs[target].ends.append(key)


func _spur_free(key: Vector3i,d: Vector3i,from: Vector2,length: float,road: Net) -> bool:
	var along := Vector2(d.x,d.z)
	var side := along.orthogonal()*(Net.LOCAL+1.5)
	for i in range(1,ceili(length/8.)+1):
		var p := from+along*minf(length,i*8.)
		var bay := Vector3i(floori(p.x/V.BAY),key.y,floori(p.y/V.BAY))
		# Beyond its own bay a spur only crosses unbuilt ground.
		if bay!=key and road.adjacency.has(bay): return false
		if _volume.crosses_wall(key.x,bay.x): return false
		if not _covered(p+side,key.y) or not _covered(p-side,key.y): return false
	return true
