extends RefCounted
## The skeleton of the box decks, wherever a collapse laid it bare. It is made
## of something far stronger than the slabs, so that it stays when they fall.
## Giant beams run along the grid from one column to the next: a main truss cast
## into concrete, 32 m wide and as deep as the deck. Secondary ones cross them
## 64 m to either side, between the streets and the sewers, and joists hang on
## both. Where the concrete broke off, the truss inside runs on. Every frame here
## is a stretch of one of those lines. Nothing is placed along a break by itself.
## Plan-local metres.
const Section := preload("res://scripts/world/ring/deck_section.gd")
const Terrace := Section.Terrace
const City := Section.City
const V := Section.V
const UP := Vector3.UP
const ALLOY := "4b555a" # Graphite-coloured members
const COLLAR := "8f9893" # and the pale collars of their joints.
const AFAR := "566165" # From a distance.
const STONE := "7a817d" # The concrete round them
const HAZE := "566160" # and from a distance.
const RUST := "6b4a38" # Common steel of the joists.
const MAIN := Vector2(12.,15.) # Half sizes of a main truss, between the skins.
const COAT := [Vector2(4.,1.5),Vector2(3.,2.1),Vector2(4.4,1.6),Vector2.ZERO] # Concrete round each form.
const BEAM := 16. # Half width of a giant beam.
const CELL := 16. # Concrete parts at the joists.
const MIDDLE := 21.25 # Depth of its axis below the pavement.
const HIGH := 4.75 # Top and bottom of the beams.
const DEEP := 37.75
const FORK := 3.5 # Half width of either arm in front of a core.
const SECOND := Vector2(6.,8.6)
const LOW := 26.8 # The same of a secondary one, which stays under any soil.
const PIECE := 64. # Two panels of a main truss
const BAY := 32. # and of a secondary one.
const LINES: Array[float] = [64.,192.] # Secondary trusses across a side of a bay.
const SHELL := 68. # A core takes the trusses in its wall,
const CORBEL := 21. # on the two girders that it holds out on each side.
const SPAN := float(V.BAY)
const WHOLE := .34 # Share of the spans between two lost decks that held.
const LOWEST := 47. # Of a cable end. Towers may end at 50.
enum Form { MAIN, SECOND, HUB, LATTICE } # Drawn by torn_frame_view.gd.

class Frame:
	var form := Form.MAIN
	var root: Vector3 # On the axis.
	var out: Vector3
	var length := 0.
	var edge := 0. # Where it comes out of its deck.
	var wide := 4. # Half sizes.
	var high := 4.
	var salt := 0
	var ragged := false # Its far end broke off.
	var level := 0. # Of the pavement above.
	var tunnel := -1. # Where trains pass through it.
	var wear := Color(0,0,0,0) # Weather of its deck, for whoever draws it.

	func side() -> Vector3: return out.cross(UP).normalized()
	func at(s: float,across := 0.,up := 0.) -> Vector3: return root+out*s+side()*across+UP*up
	func piece() -> float: return [PIECE,BAY,length,maxf(9.,maxf(wide,high)*3.4)][form]
	func count() -> int: return maxi(1,ceili(length/piece()-.01))
	func chord() -> float: return [2.2,1.7,2.6,.29*minf(wide,high)][form]
	func block() -> Vector2: return Vector2(wide,high)+(COAT[form] if wide!=FORK else Vector2(2.5,COAT[form].y))

	# The stretches that still have their concrete. It held on best at columns.
	func coats() -> Array[Vector2]:
		match form:
			Form.LATTICE: return []
			Form.HUB: return [Vector2(-COAT[form].x,length+COAT[form].x)]
			Form.SECOND when wide==SECOND.x: return [Vector2(0.,minf(length-28.,edge+CELL*(.5+posmod(salt>>3,3))))]
		var n := floori(length/CELL+.2)
		# Its last chords part a quarter into the last piece.
		if ragged: return [Vector2(0.,maxf(CELL*.75,minf(CELL*(1+posmod(salt>>3,n)),length-52.)))]
		if wide==FORK: return [Vector2(0.,length)]
		if n<7: return _split([Vector2(0.,length)])
		var from := 3+posmod(salt>>3,n-7)
		var to := mini(n-2,from+2+posmod(salt>>6,4))
		return _split([Vector2(0.,from*CELL),Vector2(to*CELL,length)])

	# Trains need a gap.
	func _split(runs: Array[Vector2]) -> Array[Vector2]:
		if tunnel<0.: return runs
		var found: Array[Vector2] = []
		for run in runs: for part: Vector2 in [Vector2(run.x,minf(run.y,tunnel-CELL)),Vector2(maxf(run.x,tunnel+CELL),run.y)]: if part.y-part.x>=CELL: found.append(part)
		return found


# --- Which lines are bare -----------------------------------------------------

# What one deck that still stands shows towards its lost neighbours: the main
# truss they shared, whole, and the ends of the secondary ones that crossed it.
static func plan(city: City,key: Vector3i,form: Terrace) -> Array[Frame]:
	var found: Array[Frame] = []
	for crater in form.craters: _over(city,key,form,crater,found)
	if form.lost.is_empty(): return found
	for face in 4:
		var next := key+Vector3i(V.SIDES[face])
		if not form.lost.has(next): continue
		var line := Line.new(city,key,face)
		var open := func(s: float) -> bool: return form.openings.any(func(hole): return hole.contains(line.point(s,4.,0.),1.))
		line.block(open)
		found.append_array(line.frames(true,true,false,form.basin>=0))
		for u in LINES: _second(city,line,next,form,u,found)
	return found


# What stands between lost decks on the lines that belong to one bay: spans and
# stubs on its north and west side, and the joint at its corner.
static func between(city: City,history: Section.Terrace.History,cell: Vector2i) -> Array[Frame]:
	var found: Array[Frame] = []
	var v := city.plan.volume
	var levels := {}
	for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.UP,-Vector2i.ONE]:
		for y in v.surrounding_cell(cell.x+d.x,cell.y+d.y).floors:
			if history.fallen.has(Vector3i(cell.x+d.x,y,cell.y+d.y)): levels[y] = true
	for y: int in levels:
		var state := State.new(city,history,y)
		for axis: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			if not state.bare(cell,axis): continue
			var line := Line.new(city,Vector3i(cell.x,y,cell.y),0 if axis.x else 3)
			var a := state.holds(cell)
			var b := state.holds(cell+axis)
			var whole := state.whole(cell,axis)
			found.append_array(line.frames(a or whole,b or whole,not whole,false))
		if not state.column(cell) and state.holds(cell): _joint(city,state,cell,found)
	return found


# What the lines and joints ask about their surroundings.
class Site:
	# The same in every planning window.
	static func salt(v: V,p: Vector2,more: int) -> int:
		return hash([posmod(roundi(p.x)+v.x-V.HALF,V.Ring.LENGTH),roundi(p.y)+v.z-V.HALF,more])

	# Does a road or a pipe trunk pass here? Tunnels are asked for by the lines.
	static func taken(city: City,box: Rect2,y: int,low: float,high: float) -> bool:
		return not city.plan.volume.trunks.parts(box,y-low,y-high,1.).is_empty() or not city.viaducts.ways.parts(box,y-low,y-high,1.).is_empty()


# How the decks and columns round the joints of one level are now.
class State:
	var city: City
	var history: Section.Terrace.History
	var y: int
	var v: V

	func _init(c: City,h: Section.Terrace.History,level: int) -> void:
		city = c
		history = h
		y = level
		v = c.plan.volume

	func built(bay: Vector2i) -> bool: return v.surrounding_cell(bay.x,bay.y).floors.has(y)
	func fell(bay: Vector2i) -> bool: return history.fallen.has(Vector3i(bay.x,y,bay.y))
	func stands(bay: Vector2i) -> bool: return built(bay) and not fell(bay)

	func column(c: Vector2i) -> bool:
		if v.cores.has(c): return v.cores[c].stops.has(y) and y<history.cores.get(c,INF)
		if not v.posts.has(c) or not v.posts[c].stops.has(y): return false
		var damage = history.columns.get(c)
		return damage==null or damage.cut>y

	# A joint without a column hangs on the decks that are left round it.
	func holds(c: Vector2i) -> bool:
		if column(c): return true
		for d: Vector2i in V.CORNERS: if stands(c-d) and _meets(c-d,d): return true
		return brace(c)!=Vector2i.ZERO

	# A bay along the edge of the city may end before it gets to this corner.
	func _meets(bay: Vector2i,corner: Vector2i) -> bool:
		var shape: PackedVector2Array = v.surrounding_cell(bay.x,bay.y).shapes.get(y,PackedVector2Array())
		if shape.is_empty(): return true
		for i in shape.size(): if Geometry2D.get_closest_point_to_segment(Vector2(corner)*SPAN,shape[i-1],shape[i]).distance_to(Vector2(corner)*SPAN)<BEAM: return true
		return false

	# Few joints have no columns on both sides along either line. There a third
	# truss runs across a bay to the nearest one.
	func brace(c: Vector2i) -> Vector2i:
		if column(c) or history.strikes and history.strikes.blast(Vector2(c))>1.: return Vector2i.ZERO
		for axis: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]: if _planned(c+axis) and _planned(c-axis): return Vector2i.ZERO
		for d: Vector2i in [Vector2i.ONE,Vector2i(-1,1),-Vector2i.ONE,Vector2i(1,-1)]:
			var bay := c+Vector2i(mini(d.x,0),mini(d.y,0))
			if v.cores.has(c+d) or not column(c+d) or not built(bay) or v.surrounding_cell(bay.x,bay.y).shapes.has(y): continue
			if _across(Vector2(c)*SPAN,Vector2(d)*SPAN): return d
		return Vector2i.ZERO

	func _planned(c: Vector2i) -> bool: return v.posts.has(c) or v.cores.has(c)

	func _across(from: Vector2,way: Vector2) -> bool:
		for i in 16:
			var box := Rect2(from+way*i/16.,Vector2.ZERO).expand(from+way*(i+1)/16.).grow(BEAM*.7)
			if Site.taken(city,box,y,DEEP,HIGH) or not city.viaducts.metro.parts(box,y-37.,y-6.,0.).is_empty(): return false
		return true

	# Did both decks along a line go?
	func bare(c: Vector2i,axis: Vector2i) -> bool:
		var other := c-Vector2i(axis.y,axis.x)
		return not stands(c) and not stands(other) and (fell(c) or fell(other))

	func whole(c: Vector2i,axis: Vector2i) -> bool:
		if history.strikes and _roll(c*2+axis,axis)<history.strikes.blast(Vector2(c)+Vector2(axis)*.5): return false
		var a := holds(c)
		var b := holds(c+axis)
		if a and b: return _roll(c*2+axis,axis)<WHOLE
		if not a and not b: return false
		# A double span across a joint that nothing holds stays or falls as one.
		var joint := c if b else c+axis
		var far := c-axis if b else c+axis*2
		var rest := c-axis if b else c+axis
		return holds(far) and bare(rest,axis) and _roll(joint*2,axis)<WHOLE*.8

	func _roll(twice: Vector2i,axis: Vector2i) -> float:
		return posmod(Site.salt(v,Vector2(twice)*SPAN*.5,y+axis.x*3),1009)/1009.


# One side of a bay, from the joint with the lower coordinate to the other.
class Line:
	var city: City
	var key: Vector3i
	var a: Vector2
	var along: Vector2
	var inward: Vector2 # Into the bay it was asked for.
	var free: Array[bool] = [] # Of each piece.
	var cut: Array[bool] = [] # Left out for something else, not broken.
	var ends: Array[float] = [0.,SPAN]
	var tunnel := false # Across the middle.

	func _init(c: City,k: Vector3i,face: int) -> void:
		city = c
		key = k
		var v := city.plan.volume
		var d := Vector2(V.SIDES[face].x,V.SIDES[face].z)
		inward = -d
		along = d.orthogonal().abs()
		a = Vector2(key.x,key.z)*SPAN+(d*SPAN).max(Vector2.ZERO)
		var one := v.face_span(key,face) if v.perimeters.has(key) else _span(v,key,face)
		var two := _span(v,key+Vector3i(V.SIDES[face]),(face+2)%4)
		for i in 4:
			var low := i*PIECE
			free.append(one.x<=low and one.y>=low+PIECE or two.x<=low and two.y>=low+PIECE)
			cut.append(false)
		for n in 2:
			var corner := Vector2i(((a+along*SPAN*n)/SPAN).round())
			if v.cores.has(corner): ends[n] = absf(SPAN*n-SHELL)
		_clear()

	static func _span(v: V,k: Vector3i,face: int) -> Vector2:
		var cell := v.surrounding_cell(k.x,k.z)
		if not cell.floors.has(k.y): return Vector2.ZERO
		if not cell.shapes.has(k.y): return Vector2(0.,SPAN)
		var axis := face&1
		var level := SPAN if face in [1,2] else 0.
		var span := Vector2(INF,-INF)
		for p: Vector2 in cell.shapes[k.y]:
			if p[1-axis]==level: span = Vector2(minf(span.x,p[axis]),maxf(span.y,p[axis]))
		return span if span.y>span.x else Vector2.ZERO

	func point(s: float,deep: float,down: float) -> Vector3:
		var p := a+along*s+inward*deep
		return Vector3(p.x,key.y-down,p.y)

	func area(from: float,to: float,half: float) -> Rect2:
		var p := a+along*from
		return Rect2(p,Vector2.ZERO).expand(a+along*to).grow_individual(half*along.y,half*along.x,half*along.y,half*along.x)

	# Roads keep their way. A tunnel fits between the diagonals in the middle.
	func _clear() -> void:
		for i in 4:
			if not free[i]: continue
			var box := area(i*PIECE,(i+1)*PIECE,BEAM)
			if Site.taken(city,box,key.y,DEEP,HIGH): cut[i] = true
		if not city.viaducts.metro.parts(area(0.,112.,BEAM),key.y-37.,key.y-6.,0.).is_empty(): for i: int in [0,1]: cut[i] = true
		if not city.viaducts.metro.parts(area(144.,SPAN,BEAM),key.y-37.,key.y-6.,0.).is_empty(): for i: int in [2,3]: cut[i] = true
		tunnel = not city.viaducts.metro.parts(area(112.,144.,BEAM),key.y-37.,key.y-6.,0.).is_empty()

	func block(busy: Callable) -> void:
		for i in 4: if free[i] and (busy.call((i+.25)*PIECE) or busy.call((i+.75)*PIECE)): cut[i] = true

	# The stretches that are there, given which of its ends hold.
	func frames(first: bool,last: bool,broken: bool,low: bool) -> Array[Frame]:
		var found: Array[Frame] = []
		var salt := Site.salt(city.plan.volume,a,key.y*4+int(along.x))
		var on: Array[bool] = []
		for i in 4: on.append(free[i] and not cut[i])
		if broken:
			# From each end that holds, as far as it withstood its own weight.
			var reach := [1+posmod(salt,2) if first else 0,1+posmod(salt>>4,2) if last else 0]
			if ends[0]>0. and first: reach[0] = 2
			if ends[1]<SPAN and last: reach[1] = 2
			if reach[0]+reach[1]>3: reach[posmod(salt>>7,2)] = 1
			var n := 0
			while n<reach[0] and on[n]: n += 1
			_run(0.,n*PIECE,n==reach[0],salt,low,found)
			n = 0
			while n<reach[1] and on[3-n]: n += 1
			_run(SPAN,SPAN-n*PIECE,n==reach[1],salt+1,low,found)
		else:
			var from := -1
			for i in 5:
				var here: bool = i<4 and on[i]
				if here and from<0: from = i
				if here or from<0: continue
				_run(from*PIECE,i*PIECE,false,salt+from,low,found)
				from = -1
		return found

	# One straight stretch. In front of a core it forks to the two girders that
	# stick out of the wall there.
	func _run(from: float,to: float,ragged: bool,salt: int,low: bool,found: Array[Frame]) -> void:
		for n in 2:
			var wall := ends[n]
			if wall==SPAN*n: continue
			var node := SPAN*.5
			if minf(from,to)>=maxf(wall,node) or maxf(from,to)<=minf(wall,node): continue
			for side: float in [-1.,1.]:
				var fork := _piece(wall,node,ragged and (from==node or to==node),salt+int(side)+7,low)
				var a := fork.root+fork.side()*side*CORBEL
				var b := fork.at(fork.length)+fork.side()*side*(MAIN.x-FORK)
				fork.root = a
				fork.out = (b-a).normalized()
				fork.length = a.distance_to(b)
				fork.wide = FORK
				found.append(fork)
			from = clampf(from,node if n==0 else 0.,SPAN if n==0 else node)
			to = clampf(to,node if n==0 else 0.,SPAN if n==0 else node)
		if absf(to-from)>=PIECE: found.append(_piece(from,to,ragged,salt,low))

	func _piece(from: float,to: float,ragged: bool,salt: int,low: bool) -> Frame:
		var frame := Frame.new()
		var d := along if to>from else -along
		frame.form = Form.SECOND if low else Form.MAIN
		frame.wide = MAIN.x
		frame.high = SECOND.y if low else MAIN.y
		frame.root = point(from,0.,LOW if low else MIDDLE)
		frame.out = Vector3(d.x,0.,d.y)
		frame.length = absf(to-from)
		frame.ragged = ragged
		if tunnel and minf(from,to)<144. and maxf(from,to)>112.: frame.tunnel = absf(SPAN*.5-from)
		frame.salt = salt
		frame.level = key.y
		return frame


static func _second(city: City,line: Line,next: Vector3i,form: Terrace,u: float,found: Array[Frame]) -> void:
	var v := city.plan.volume
	# Next to a core the wall takes their place.
	if u<SPAN*.5 and line.ends[0]>0. or u>SPAN*.5 and line.ends[1]<SPAN: return
	var salt := Site.salt(v,line.a+line.along*u,line.key.y*4+3)
	var roll := posmod(salt,100)
	if roll<14: return # Broke off right at the main truss.
	if form.openings.any(func(hole): return hole.contains(line.point(u,4.,0.),2.)): return
	var into := _depth(form,line,u)
	if into>90.: return
	var back := 16.*ceilf((into+9.)/16.)
	var root := line.point(u,back,0.)
	if not Geometry2D.is_point_in_polygon(Vector2(root.x,root.z),form.plan): return
	var long := 32. if roll<58 else 64.
	if posmod(int(back),32): long = 16. if roll<40 else 48.
	var shape: PackedVector2Array = v.deck_outline(next) if v.perimeters.has(next) else v.surrounding_cell(next.x,next.z).shapes.get(next.y,PackedVector2Array(V.Plate.FULL))
	var tip := line.a+line.along*u-line.inward*long-Vector2(next.x,next.z)*SPAN
	if not Geometry2D.is_point_in_polygon(tip,shape): return
	var from := line.a+line.along*u
	var box := Rect2(from,Vector2.ZERO).expand(from-line.inward*long).grow(SECOND.x+3.)
	if Site.taken(city,box,line.key.y,DEEP,LOW-SECOND.y-2.): return
	if not city.viaducts.metro.parts(box,line.key.y-37.,line.key.y-16.,0.).is_empty(): return
	var frame := Frame.new()
	frame.form = Form.SECOND
	frame.wide = SECOND.x
	frame.high = SECOND.y
	frame.root = line.point(u,back,LOW)
	frame.out = -Vector3(line.inward.x,0.,line.inward.y)
	frame.length = back+long
	frame.edge = maxf(0.,back-into)
	frame.ragged = true
	frame.salt = salt
	frame.level = line.key.y
	found.append(frame)


# The secondary beams that crossed a hole from one giant beam to the next. The
# largest holes keep most of them, bare and rusty. Smaller bombs cut them.
static func _over(city: City,key: Vector3i,form: Terrace,crater: Terrace.Crater,found: Array[Frame]) -> void:
	var low := (crater.center/(SPAN*.5)).floor()*SPAN*.5
	for axis in 2:
		var d := Vector2.RIGHT if axis==0 else Vector2.DOWN
		var a := low+d.orthogonal().abs()*SPAN*.25
		var hits: Array[float] = []
		for i in crater.ring.size():
			var hit = Geometry2D.segment_intersects_segment(a,a+d*SPAN*.5,crater.ring[i-1],crater.ring[i])
			if hit!=null: hits.append((hit-a).dot(d))
		if hits.size()<2: continue
		hits.sort()
		var salt := Site.salt(city.plan.volume,a,key.y*4+axis+11)
		if crater.hit.radius>30. and posmod(salt,100)<78:
			_beam_over(key,a,d,SPAN*.5,hits[0],false,salt,found)
			continue
		for end in 2:
			if posmod(salt>>(4+end*3),8)<(2 if crater.hit.radius>30. else 3): continue
			var edge: float = hits[0] if end==0 else SPAN*.5-hits[-1]
			var gap := hits[-1]-hits[0]
			var back := 16.*floorf((edge-6.)/16.)
			if back<0.: continue
			var long := 32. if edge-back<20. or gap<60. else 48.
			_beam_over(key,a+d*(back if end==0 else SPAN*.5-back),d if end==0 else -d,long,edge-back,true,salt+end,found)


static func _beam_over(key: Vector3i,a: Vector2,d: Vector2,long: float,edge: float,ragged: bool,salt: int,found: Array[Frame]) -> void:
	var frame := Frame.new()
	frame.form = Form.SECOND
	frame.wide = SECOND.x
	frame.high = SECOND.y
	frame.root = Vector3(a.x,key.y-LOW,a.y)
	frame.out = Vector3(d.x,0.,d.y)
	frame.length = long
	frame.edge = edge
	frame.ragged = ragged
	frame.salt = salt
	frame.level = key.y
	found.append(frame)


# How far behind the line the deck begins there now.
static func _depth(form: Terrace,line: Line,u: float) -> float:
	var a := line.a+line.along*u-line.inward*2.
	var b := line.a+line.along*u+line.inward*120.
	var best := -INF
	var n := form.plan.size()
	for i in n:
		var hit = Geometry2D.segment_intersects_segment(a,b,form.plan[i],form.plan[(i+1)%n])
		if hit!=null: best = maxf(best,line.inward.dot(hit-line.a))
	return best if best>-INF else INF


# Where main trusses cross without a column, four posts tie them together.
static func _joint(city: City,state: State,c: Vector2i,found: Array[Frame]) -> void:
	var open := false
	var low := false
	for d: Vector2i in V.CORNERS:
		if state.fell(c-d): open = true
		elif state.stands(c-d) and Terrace.Parks.at(state.v,Vector3i(c.x-d.x,state.y,c.y-d.y))>=0: low = true
	if not open: return
	var p := Vector2(c)*SPAN
	if Site.taken(city,Rect2(p,Vector2.ZERO).grow(BEAM),state.y,DEEP,HIGH): return
	var frame := Frame.new()
	frame.form = Form.HUB
	frame.wide = MAIN.x
	frame.high = SECOND.y if low else MAIN.y
	frame.out = Vector3.RIGHT
	frame.length = MAIN.x*2.
	frame.level = state.y
	frame.root = Vector3(p.x-MAIN.x,state.y-(LOW if low else MIDDLE),p.y)
	found.append(frame)
	var d := state.brace(c)
	if d==Vector2i.ZERO or not state.fell(c+Vector2i(mini(d.x,0),mini(d.y,0))): return
	var way := Vector2(d).normalized()
	var brace := Frame.new()
	brace.wide = MAIN.x
	brace.high = MAIN.y
	brace.root = Vector3(p.x,state.y-MIDDLE,p.y)
	brace.out = Vector3(way.x,0.,way.y)
	brace.length = SPAN*sqrt(2.)
	brace.salt = Site.salt(state.v,p,state.y)
	brace.level = state.y
	found.append(brace)


# --- What still hangs on them -------------------------------------------------

static func _rod(into: Array[Section.Piece],a: Vector3,b: Vector3,size: Vector2,ink: String,close := false) -> Section.Piece:
	var part := Section.Piece.new()
	var d := (b-a).normalized()
	part.t = Transform3D(Basis.looking_at(d,Vector3.RIGHT if absf(d.y)>.99 else UP)*Basis.from_scale(Vector3(size.x,size.y,a.distance_to(b))),(a+b)*.5)
	part.ink = ink
	part.finish = Section.Finish.STEEL
	part.close = close
	into.append(part)
	return part


# Joists come every 16 m, on the levels of the floors that they carried. They
# are common steel and bent where the floor tore off, with some of it on them.
static func litter(frame: Frame,into: Array[Section.Piece],near: bool) -> void:
	if frame.form in [Form.HUB,Form.LATTICE]: return
	var rng := RandomNumberGenerator.new()
	rng.seed = frame.salt+7
	var coats: Array[Vector2] = frame.coats()
	var levels: Array[float] = [15.6,27.6]
	if frame.high>12.: levels.push_front(5.7)
	var last := frame.length-(frame.piece()*.74 if frame.ragged else 4.)
	var s := maxf(16.,16.*ceilf((frame.edge+3.)/16.))-16.
	while s+16.<last:
		s += 16.
		# There the other trusses cross.
		if frame.form==Form.MAIN and posmod(roundi(s),int(PIECE))==0: continue
		for side: float in [-1.,1.]:
			for y in levels:
				var roll := rng.randf()
				var long := rng.randf_range(4.,10.)
				var drop := maxf(0.,rng.randf_range(-3.,2.6)) # Most are straight.
				var plate := rng.randf()
				var wide := rng.randf_range(4.,11.)
				if roll>.55: continue
				var up := frame.level-y-frame.root.y
				var face := frame.block().x-1.2 if coats.any(func(run): return s>run.x and s<run.y) else frame.wide-1.
				var root := frame.at(s,side*face,up)
				var knee := frame.at(s,side*(face+long*.55),up)
				var tip := knee+frame.side()*side*long*.45-UP*drop
				_rod(into,root,knee if drop else tip,Vector2(.9,1.5),RUST)
				if drop: _rod(into,knee,tip,Vector2(.85,1.4),RUST)
				if plate<.42:
					var slab := _rod(into,frame.at(s-wide*.4,side*(face+long*.25),up+1.1),frame.at(s+wide*.6,side*(face+long*.25),up+1.1),Vector2(long*.62,.8),Section.CONCRETE)
					slab.finish = Section.Finish.STONE
					if near:
						for j in 3:
							var p := frame.at(s+wide*(.3*j-.25),side*(face+long*.52),up+1.1)
							_rod(into,p,p+frame.side()*side*rng.randf_range(1.,2.8)-UP*rng.randf_range(.1,1.6),Vector2.ONE*.16,"643f2b",true)
				elif plate>.9:
					# A cable that ran under the floor.
					var fall := minf(rng.randf_range(5.,20.),LOWEST-y-1.)
					var from := knee
					for t in range(1,4):
						var p := knee-UP*fall*t/3.+frame.out*sin(t*1.05)*1.3
						var part := _rod(into,from,p,Vector2.ONE*.42,"262b2d",true)
						part.round_body = true
						from = p


# Flat strips for the tiers without small parts. Each comes as the corners of a
# quad. They stand on edge or lean, so that they show from below as well.
static func coarse(frame: Frame) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	if frame.length-frame.edge<14. or frame.form==Form.HUB: return found
	var coats := frame.coats()
	var bare := func(a: float,b: float) -> bool: return not coats.any(func(run): return run.x<=a+.1 and run.y>=b-.1)
	var side := frame.side()
	var thick := maxf(.6,frame.chord()*.62)
	var panel := frame.piece()*.5
	var n := maxi(1,roundi(frame.length/panel))
	var step := frame.length/n
	var from := maxf(0.,frame.edge-2.)
	var both := frame.form==Form.MAIN
	for turn: float in [-1.,1.] if both else [1. if frame.salt%2 else -1.]:
		var over := (UP+side*turn).normalized()*thick
		var top := frame.wide*turn
		var low := frame.wide*(turn if both else -turn)
		for up: float in [1.,-1.]:
			var end := frame.length-(step*(.35 if up*turn>0. else .9) if frame.ragged else 0.)
			var start := from
			var ends := coats.duplicate()
			ends.append(Vector2(end,end))
			for run: Vector2 in ends:
				var stop := minf(end,run.x)
				if stop>start+1.:
					var a := frame.at(start,top if up>0. else low,frame.high*up)
					var b := frame.at(stop,top if up>0. else low,frame.high*up)
					found.append(PackedVector3Array([a+over,b+over,b-over,a-over]))
				start = maxf(start,run.y)
		var along := frame.out*thick*.75
		for i in n:
			if (i+1)*step<=from+1. or frame.ragged and i==n-1 or not bare.call(i*step,(i+1)*step): continue
			var falls := i%2==1
			var a := frame.at(i*step,top if falls else low,frame.high*(1. if falls else -1.))
			var b := frame.at((i+1)*step,low if falls else top,frame.high*(-1. if falls else 1.))
			found.append(PackedVector3Array([a+along,b+along,b-along,a-along]))
	return found


# The concrete for the same tiers, with its faces turned outwards.
static func shell(frame: Frame) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	var half := frame.block()
	for run in frame.coats():
		if run.y<=frame.edge: continue
		var p: Array[Vector3] = []
		for s: float in [run.x,run.y]:
			for q: Vector2 in [Vector2(-1.,1.),Vector2(1.,1.),Vector2(1.,-1.),Vector2(-1.,-1.)]: p.append(frame.at(s,q.x*half.x,q.y*half.y))
		for i in 4: found.append(PackedVector3Array([p[i],p[i+4],p[(i+1)%4+4],p[(i+1)%4]]))
		found.append(PackedVector3Array([p[0],p[1],p[2],p[3]]))
		found.append(PackedVector3Array([p[7],p[6],p[5],p[4]]))
	return found
