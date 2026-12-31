extends RefCounted
## One block of a deck left open to its frame. Warren trusses grow out of the box
## behind it, carry the edge line and the mains crossing the gap, and a stair
## leads from the deck to the inspection walk. How much of the skins survives
## depends on the style stored with the parcel. Plan-local metres.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const UP := Vector3.UP
const DEPTH := float(V.UNDERSIDE)
const LIP := 5.
const SKIN := 4.
const TOP := 5.6 # Chord axes below the walking level.
const LOW := DEPTH-2.4
const HATCH := Vector2(16.,3.6) # Stair opening left in a complete skin.
const BORE := 2.6 # Radius of a sewer main over its collars.
const WALK := 26. # Level of the inspection walk below the deck.
const STEEL := "71675c"
const DARK := "4b5150"
const RAIL := "be733b"
const PIPE := -1
enum { FRAME, ROOFED, SKINS, GRATED, TORN }
const STYLES := ["只剩骨架","保留上層板","上下薄板","部分格柵","板面破損"]
enum { STONE, METAL, ROAD, WINDOW, PAINT, SHUTTER }
# Outlines of a block. All of them open along the whole edge.
enum Form { BLOCK, ELL, TEE, STEPS, CHAMFER, ARC, PATCH }
const FORMS := ["矩形","L 形","T 形","階梯","切角","圓弧","多塊拼接"]
const STAIR := 54. # Straight back wall needed by the stair.

class Part:
	var t: Transform3D
	var ink: String
	var finish: int # PIPE for a round section.
	var solid: bool
	var coarse: bool # Still drawn at city distance.

# A flat concrete sheet, drawn and walked on like the deck itself.
class Sheet:
	var shape: PackedVector2Array
	var top: float
	var depth: float

var edge: int
var road := false # The perimeter road crosses on a bridge.
var fenced := false # Solid deck across the open side.
const DEEP := 120. # Larger blocks repeat their cross frames and walks.
const LANE := Vector2(19.,33.)
var style: int
var form := Form.BLOCK
# Line of the back wall from u = 0 to u = width, as (along, behind).
var profile := PackedVector2Array()
var shape := PackedVector2Array()
var stand := Vector2.ZERO # Straight part of the back wall with the stair.
var back := 0. # Its depth.
var zones: Array[Vector3] = [] # From, to and style of each part.
var wreck := Vector3.ZERO # Centre and radius of a collapse in the frame.
var sheets: Array[Sheet] = []
var origin: Vector3
var along: Vector3
var inward: Vector3
var width: float
var depth: float
var parts: Array[Part] = []
var lights: Array[Transform3D] = []
var _rng := RandomNumberGenerator.new()
var _level := WALK
var landing := Vector3.ZERO # End of the stair, for the way into the box.
var _drains: Array[PackedVector3Array] = [] # Mains of the sewer, u, level, w.


func _init(n: int,a: Vector3,b: Vector3,start: float,across: float,back: float,salt: int,kind := FRAME) -> void:
	edge = n
	style = kind
	along = (b-a).normalized()
	inward = -UP.cross(along)
	origin = a+along*start
	width = across
	depth = back
	_rng.seed = salt


# Position in the opening: along the edge, behind it and below the deck.
func at(u: float,w: float,down := 0.) -> Vector3:
	return origin+along*u+inward*w-UP*down


# Sewer mains hang in the depth of the frame. Its webs open where one passes.
func route(paths: Array[PackedVector3Array]) -> void:
	_drains.clear()
	for path in paths:
		for i in range(1,path.size()):
			var a := path[i-1]-origin
			var b := path[i]-origin
			_drains.append(PackedVector3Array([Vector3(a.dot(along),-a.y,a.dot(inward)),Vector3(b.dot(along),-b.y,b.dot(inward))]))


func contains(p: Vector3,margin := 0.) -> bool:
	var d := p-origin
	var u := d.dot(along)
	var w := d.dot(inward)
	if u<=-margin or u>=width+margin or w<=-margin or w>=depth+margin: return false
	return w<reach(u-margin,u+margin,true)+margin


# Depth of the back wall over a stretch of the edge.
func reach(a: float,b: float,deepest := false) -> float:
	var best := 0. if deepest else depth*2.
	for i in range(1,profile.size()):
		var p := profile[i-1]
		var q := profile[i]
		if q.x<a or p.x>b: continue
		for t: float in [a,b]:
			var y := p.y if p.x==q.x else lerpf(p.y,q.y,clampf((t-p.x)/(q.x-p.x),0.,1.))
			best = maxf(best,y) if deepest else minf(best,y)
	return best


func area() -> float:
	var sum := 0.
	for i in shape.size(): sum += shape[i-1].cross(shape[i])
	return absf(sum)*.5


# Settle the outline before the deck is cut. The stair always keeps a long
# straight piece of wall, everything else may step, slope or curve.
func lay_out(kind: int,ruined: bool) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(Vector2i(_rng.seed & 0x7fffffff,4177))
	var least := maxf(36.,depth*.34)
	if width<66.: kind = Form.BLOCK
	elif width<84. and kind!=Form.BLOCK: kind = Form.CHAMFER
	if width<150. and kind in [Form.TEE,Form.STEPS,Form.PATCH]: kind = Form.ELL
	form = kind as Form
	zones.clear()
	wreck = Vector3.ZERO
	var p := PackedVector2Array()
	var low := roundf(dice.randf_range(least,maxf(least,depth*.62)))
	match kind:
		Form.ELL:
			var k := roundf(maxf(STAIR,width*dice.randf_range(.42,.62)))
			p = [Vector2(0,depth),Vector2(k,depth),Vector2(k,low),Vector2(width,low)]
			stand = Vector2(0.,k)
		Form.TEE:
			var k := roundf(width*dice.randf_range(.2,.3))
			var m := roundf(maxf(k+STAIR,width*dice.randf_range(.68,.8)))
			var other := roundf(dice.randf_range(least,maxf(least,depth*.62)))
			p = [Vector2(0,low),Vector2(k,low),Vector2(k,depth),Vector2(m,depth),Vector2(m,other),Vector2(width,other)]
			stand = Vector2(k,m)
		Form.STEPS:
			var k := roundf(maxf(STAIR,width*.34))
			var n := 3 if width>180. else 2
			p = [Vector2(0,depth),Vector2(k,depth)]
			for i in n:
				var y := roundf(lerpf(depth,least,(i+1.)/n))
				p.append(Vector2(lerpf(k,width,float(i)/n),y))
				p.append(Vector2(lerpf(k,width,(i+1.)/n),y))
			stand = Vector2(0.,k)
		Form.CHAMFER:
			var room := width-STAIR
			var a := roundf(minf(room*.5,width*dice.randf_range(.16,.34)))
			var b := roundf(minf(room*.5,width*dice.randf_range(.16,.34))) if dice.randf()<.6 else 0.
			if a>1.: p.append(Vector2(0,roundf(maxf(least,depth-a*dice.randf_range(.8,1.7)))))
			p.append(Vector2(a,depth))
			p.append(Vector2(width-b,depth))
			if b>1.: p.append(Vector2(width,roundf(maxf(least,depth-b*dice.randf_range(.8,1.7)))))
			stand = Vector2(a,width-b)
		Form.ARC:
			var a := (width-STAIR)*.5
			for i in 7: p.append(Vector2(a*i/6.,least+(depth-least)*sqrt(1.-pow(1.-i/6.,2.))))
			for i in range(6,-1,-1): p.append(Vector2(width-a*i/6.,least+(depth-least)*sqrt(1.-pow(1.-i/6.,2.))))
			stand = Vector2(a,width-a)
		Form.PATCH:
			# Blocks of different sizes and finishes built up against each other.
			var n := dice.randi_range(3,4 if width>180. else 3)
			var first := dice.randi_range(0,n-1)
			var rest := (width-STAIR-2.)/(n-1)
			var u := 0.
			var last := 0.
			for i in n:
				var v := width if i==n-1 else roundf(u+(STAIR+2. if i==first else rest))
				var y := depth if i==first else roundf(dice.randf_range(least,depth*.86))
				if absf(y-last)<16.: y = maxf(least,last-20.) if last-20.>=least else minf(depth*.9,last+20.)
				last = y
				p.append(Vector2(u,y))
				p.append(Vector2(v,y))
				zones.append(Vector3(u,v,style if i==first else dice.randi_range(0,STYLES.size()-1)))
				if i==first: stand = Vector2(u,v)
				u = v
		_:
			p = [Vector2(0,depth),Vector2(width,depth)]
			stand = Vector2(0.,width)
	if kind!=Form.BLOCK and dice.randf()<.5:
		p.reverse()
		for i in p.size(): p[i].x = width-p[i].x
		zones.reverse()
		for i in zones.size(): zones[i] = Vector3(width-zones[i].y,width-zones[i].x,zones[i].z)
		stand = Vector2(width-stand.y,width-stand.x)
	back = depth
	if zones.is_empty(): zones.append(Vector3(0.,width,style))
	if ruined: p = _bitten(p,dice)
	profile = p
	shape = PackedVector2Array([Vector2.ZERO])
	for q in p: if q!=shape[-1]: shape.append(q)
	shape.append(Vector2(width,0.))
	if ruined: _fail(dice)


# Slab lost from the walls of a ruined block, away from its bearings.
func _bitten(line: PackedVector2Array,dice: RandomNumberGenerator) -> PackedVector2Array:
	var r := PackedVector2Array([line[0]])
	for i in range(1,line.size()):
		var a := line[i-1]
		var b := line[i]
		if b.x-a.x>26. and not (a.x<=stand.x+.1 and b.x>=stand.y-.1):
			var n := ceili((b.x-a.x)/7.)
			for j in range(1,n):
				var t := (j+dice.randf_range(-.3,.3))/n
				var q := a.lerp(b,t)
				var free := smoothstep(20.,44.,minf(q.x,width-q.x))*minf(1.,sin(PI*t)*2.)
				var bite := dice.randf_range(1.,11.)*free
				if bite>.6: r.append(q+Vector2(0.,bite))
		r.append(b)
	return r


# Where part of the frame came down. The stair and the road stay in use.
func _fail(dice: RandomNumberGenerator) -> void:
	for n in 24:
		var size := clampf(minf(width,depth)*dice.randf_range(.15,.24),10.,42.)*(1. if n<12 else .7)
		var low := LANE.y+size+2. if road else size*.35
		var c := Vector2(dice.randf_range(size*.4,width-size*.4),dice.randf_range(low,maxf(low,depth-size)))
		if c.y>reach(c.x,c.x)-size*.3: continue
		if c.x+size>stand.x-2. and c.x-size<stand.y+2. and c.y+size>back-LIP-9.: continue
		wreck = Vector3(c.x,c.y,size)
		return


func _bar(a: Vector3,b: Vector3,across: float,high: float,ink := STEEL,solid := false,coarse := false,finish := METAL) -> void:
	if a.distance_squared_to(b)<.01: return
	var part := Part.new()
	var reference := inward if absf((b-a).normalized().y)>.999 else UP
	part.t = Transform3D(Basis.looking_at(b-a,reference)*Basis.from_scale(Vector3(across,high,a.distance_to(b))),(a+b)*.5)
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.coarse = coarse
	parts.append(part)


# Points are given as (along the edge, behind it).
func _sheet(points,down := 0.,thick := SKIN) -> void:
	var sheet := Sheet.new()
	for p: Vector2 in points:
		var q := at(p.x,p.y)
		sheet.shape.append(Vector2(q.x,q.z))
	if not Geometry2D.is_polygon_clockwise(sheet.shape)==Geometry2D.is_polygon_clockwise(PackedVector2Array(V.Plate.FULL)): sheet.shape.reverse()
	sheet.top = origin.y-down
	sheet.depth = thick
	sheets.append(sheet)


func _panel(a: Vector2,b: Vector2,down := 0.,thick := SKIN) -> void:
	_sheet([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)],down,thick)


func covered(kind := style) -> bool:
	return kind in [ROOFED,SKINS,TORN]


# Stretches of a line parallel to the edge that cross the opening.
func _spans(w: float) -> Array[Vector2]:
	var r: Array[Vector2] = []
	for line in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([Vector2(-1.,w),Vector2(width+1.,w)]),shape):
		var a: float = line[0].x
		var b: float = line[-1].x
		if absf(b-a)>8.: r.append(Vector2(minf(a,b),maxf(a,b)))
	return r


func _span(w: float) -> Vector2:
	var middle := (stand.x+stand.y)*.5
	for s in _spans(w): if s.x<=middle and s.y>=middle: return s
	return stand


static func _cut(polygons: Array,by: PackedVector2Array) -> Array:
	var r := []
	for p in polygons:
		for q in Geometry2D.intersect_polygons(p,by):
			var sum := 0.
			for i in q.size(): sum += q[i-1].cross(q[i])
			if absf(sum)>1.: r.append(q)
	return r


static func _box(a: Vector2,b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])


# Structural steel. A collapse shears it off and leaves the ends hanging.
func _member(a: Vector3,b: Vector3,across: float,high: float,ink := STEEL,solid := false,coarse := false,finish := METAL) -> void:
	if wreck.z<=0.:
		_bar(a,b,across,high,ink,solid,coarse,finish)
		return
	var p := Vector2((a-origin).dot(along),(a-origin).dot(inward))
	var q := Vector2((b-origin).dot(along),(b-origin).dot(inward))
	var c := Vector2(wreck.x,wreck.y)
	var d := q-p
	var room := wreck.z*_rng.randf_range(.82,1.1)
	var k := d.length_squared()
	if k<.01:
		if p.distance_to(c)>room: _bar(a,b,across,high,ink,solid,coarse,finish)
		return
	var mid := (c-p).dot(d)/k
	var off := (p+d*mid).distance_to(c)
	var half := sqrt(maxf(0.,room*room-off*off)/k)
	if off>=room or mid+half<=0. or mid-half>=1.:
		_bar(a,b,across,high,ink,solid,coarse,finish)
		return
	var way := (b-a).normalized()
	for side: Array in [[a,mid-half,1.],[b,1.-mid-half,-1.]]:
		var left: float = side[1]*a.distance_to(b)
		if left<2.5: continue
		var end: Vector3 = side[0]+way*side[2]*left
		_bar(side[0],end,across,high,ink,solid,coarse,finish)
		# Bent down past the break, twice for a long piece.
		var long := _rng.randf_range(4.,10.)
		var knee: Vector3 = end+way*side[2]*long*.75-UP*long*_rng.randf_range(.3,.8)
		if _meets(end,knee,maxf(across,high)): continue
		_bar(end,knee,across*.9,high*.9,ink,false,coarse,finish)
		if across>1.2: _bar(knee,knee+way*side[2]*long*.25-UP*long*_rng.randf_range(.5,1.),across*.75,high*.75,ink,false,false,finish)


func build() -> void:
	if profile.is_empty(): lay_out(Form.BLOCK,false)
	_skins()
	# The web is confined between the chords of the deck, not tied to a post.
	var bays := maxi(2,roundi((width-6.)/34.))*2
	var deep := depth>DEEP
	var frames := PackedFloat32Array()
	for i in bays+1: frames.append(lerpf(3.,width-3.,float(i)/bays))
	for i in range(0,bays+1,2):
		var u := frames[i]
		# Every second frame reads the same from across the city.
		var main := not deep or i%4==0
		var wall := reach(u-1.6,u+1.6)
		var stair := back-LIP-1.7
		var clear := u-stand.x-LIP-5.2
		var trimmed := clear>4.5 and clear<16. and u<stand.y
		if trimmed: _bar(at(stand.x,stair-3.,TOP),at(minf(stand.y,u+20.),stair-3.,TOP),2.,3.,STEEL,true,true)
		for y: float in [TOP,LOW]:
			_member(at(u,0.,y),at(u,stair-3. if trimmed and y==TOP else wall+3.,y),2.6,3.,STEEL,y==TOP,main)
		var steps := maxi(2,roundi((wall-1.4)/(22. if deep else 18.)))
		_zigzag(at(u,1.4),at(u,stair-3. if trimmed else wall),steps,1.8,main)
	var rows := PackedFloat32Array([1.4,depth*.52])
	if deep:
		rows.clear()
		var count := roundi(depth/48.)
		for i in count: rows.append(lerpf(1.4,depth,float(i)/count))
	for w in rows:
		var front := w<2.
		for s in _spans(w):
			for y: float in [TOP,LOW]: _member(at(s.x-minf(1.,s.x),w,y),at(minf(width,s.y+1.),w,y),2.8 if front else 1.6,3.2 if front else 1.8,STEEL,front,front)
			var first := -1
			var last := -1
			for i in frames.size():
				if frames[i]<s.x-.1 or frames[i]>s.y+.1: continue
				if first<0: first = i
				last = i
			if last>first: _zigzag(at(frames[first],w),at(frames[last],w),last-first,2. if front else 1.3,front,first)
	for i in range(0,bays,2):
		for j in rows.size():
			var w := rows[j+1] if j+1<rows.size() else depth
			var a := reach(frames[i],frames[i])
			var b := reach(frames[i+2],frames[i+2])
			if rows[j]>minf(a,b)-6. or reach(frames[i],frames[i+2])<w-.5: continue
			_member(at(frames[i],rows[j],LOW),at(frames[i+2],w,LOW),.8,.8)
	if road and zones.any(func(z): return int(z.z)!=ROOFED and int(z.z)!=SKINS): _bridge(frames)
	_mains()
	_walks(frames)
	if deep: _crossing(frames)
	if fenced: _guard(at(0.,-.6),at(width,-.6))
	if wreck.z>0.: _debris()


# Slab panels that swung down with the broken steel and stayed caught in it.
func _debris() -> void:
	var c := Vector2(wreck.x,wreck.y)
	var n := 5+roundi(wreck.z/7.)
	for i in n:
		var way := Vector2.from_angle((i+_rng.randf_range(-.3,.3))*TAU/n)
		var p := c+way*wreck.z*_rng.randf_range(.88,1.05)
		var size := Vector3(_rng.randf_range(6.,12.),1.3,_rng.randf_range(8.,17.))
		if p.x<size.x or p.x>width-size.x or p.y<4. or p.y>reach(p.x-6.,p.x+6.)-4.: continue
		if p.x>stand.x-8. and p.x<stand.y+8. and p.y>back-LIP-16.: continue
		var out := along*way.x+inward*way.y
		var caught := i%3==2
		var tilt := _rng.randf_range(.15,.4) if caught else _rng.randf_range(1.05,1.5)
		var turn := Basis(UP.cross(out).normalized(),UP,-out).orthonormalized()
		turn = Basis(turn.x,-tilt)*turn
		var root := at(p.x,p.y,LOW-3. if caught else TOP+.5)
		var part := Part.new()
		part.t = Transform3D(turn*Basis.from_scale(size),root-out*cos(tilt)*size.z*.5-UP*sin(tilt)*size.z*.5)
		part.ink = "737b78"
		part.finish = STONE
		part.coarse = i%2==0
		parts.append(part)
		for m in 3:
			var from := root+turn.x*size.x*(m-1)*.36
			_bar(from,from+out*_rng.randf_range(1.5,4.)+UP*_rng.randf_range(.5,3.),.24,.24,"643f2b")


# A service walk through the middle of a large frame, over the lower chords,
# with the mains that leave the back wall beside it.
func _crossing(frames: PackedFloat32Array) -> void:
	var i := frames.size()/2
	if i%2==0: i += 1
	var u := frames[i]
	var wall := reach(u-2.,u+2.)
	var line := back-LIP-4.7
	var back := line if u>stand.x and u<stand.y else wall
	var level := _level+.2
	var clear := absf(u-wreck.x)>wreck.z+4. or wreck.z<=0.
	if not clear: back = 0.
	if clear:
		_bar(at(u,3.,level),at(u,back-1.7,level),3.,.4,DARK,true,true)
		for side: float in [-1.4,1.4]: _rail(at(u+side,3.,_level),at(u+side,back-1.9,_level))
		_rail(at(u-1.4,3.,_level),at(u+1.4,3.,_level))
	for w in range(12,int(back)-4,24): _bar(at(frames[i-1],w,level+.9),at(frames[i+1],w,level+.9),.8,1.)
	for part: Array in [[6.5,3.4,"496470"],[10.4,2.4,"8a4f38"],[-7.,1.6,"496470"]]:
		var x: float = u+part[0]
		_pipe(at(x,1.,31.),at(x,reach(x-1.7,x+1.7)+1.,31.),part[1],part[2],part[1]>2.)
	for w: float in [depth*.3,depth*.62]:
		for s in _spans(w): _pipe(at(s.x-1.,w,12.6),at(s.y+1.,w,12.6),2.8,"496470",true)
		for s in _spans(w+5.): _member(at(s.x-1.,w+5.,17.6),at(s.y+1.,w+5.,17.6),4.,.4,DARK)
	for w in range(20,int(back)-20,60):
		lights.append(Transform3D(Basis.looking_at(inward,UP)*Basis.from_scale(Vector3(1.2,.2,.3)),at(u,w,_level-3.)))


func _bridge(frames: PackedFloat32Array) -> void:
	var w := (LANE.x+LANE.y)*.5
	_panel(Vector2(0.,LANE.x),Vector2(width,LANE.y),.02,1.5)
	for side: float in [LANE.x+.4,LANE.y-.4]:
		_bar(at(0.,side,2.4),at(width,side,2.4),.8,1.9,STEEL,false,true)
		_guard(at(LIP-.5,side),at(width-LIP+.5,side))
	for i in frames.size():
		if i%2: _bar(at(frames[i],LANE.x-.5,2.7),at(frames[i],LANE.y+.5,2.7),1.1,1.3)
		else: _bar(at(frames[i],w-6.5,3.),at(frames[i],w+6.5,3.),1.8,2.6)


func _zigzag(a: Vector3,b: Vector3,steps: int,size: float,coarse: bool,phase := 0) -> void:
	var gates := _gates(a,b,size)
	for i in steps:
		var high := (i+phase)%2==0
		var p := a.lerp(b,float(i)/steps)-UP*(TOP if high else LOW)
		var q := a.lerp(b,float(i+1)/steps)-UP*(LOW if high else TOP)
		if not gates.is_empty() and _meets(p,q,size): continue
		_member(p,q,size,size,STEEL,false,coarse)
	# A stiff portal takes over from the diagonal that had to go.
	for gate in gates:
		for u: float in [gate.x,gate.y]:
			var p := a.move_toward(b,u)
			if not _meets(p-UP*TOP,p-UP*LOW,size*.7): _member(p-UP*TOP,p-UP*LOW,size,size,STEEL,false,coarse)
		for side: float in [-1.,1.]:
			# The pipe rests on the lower rail.
			var down := gate.z+(BORE-.4+size*.4 if side>0. else -BORE-size*.4-.3)
			_member(a.move_toward(b,gate.x)-UP*down,a.move_toward(b,gate.y)-UP*down,size*.8,size*.8,STEEL,false,coarse)


func _drain(line: PackedVector3Array,n: int) -> Vector3:
	return at(line[n].x,line[n].z,line[n].y)


func _meets(p: Vector3,q: Vector3,size: float) -> bool:
	for line in _drains:
		var near := Geometry3D.get_closest_points_between_segments(p,q,_drain(line,0),_drain(line,1))
		if near[0].distance_to(near[1])<BORE+size*.7: return true
	return false


# Where a drain passes a web: both sides along it and the level of the drain.
func _gates(a: Vector3,b: Vector3,size: float) -> Array[Vector3]:
	var r: Array[Vector3] = []
	var way := (b-a).normalized()
	var length := a.distance_to(b)
	for line in _drains:
		var c := _drain(line,0)-a
		var d := _drain(line,1)-a
		var p := Vector2(c.dot(way),UP.cross(way).dot(c))
		var q := Vector2(d.dot(way),UP.cross(way).dot(d))
		if p.y*q.y>0. or absf((q-p).normalized().y)<.7: continue
		var u := lerpf(p.x,q.x,p.y/(p.y-q.y))
		var room := BORE+size*.5+.3
		if u<-room or u>length+room: continue
		r.append(Vector3(clampf(u-room,0.,length),clampf(u+room,0.,length),line[0].y))
	return r


func _skins() -> void:
	# Both skins of the box run on for a few metres round the gap, so the
	# frame is seen coming out from between them.
	var rim := _inset(LIP)
	for z in zones:
		var kind := int(z.z)
		var zone := _cut([shape],_box(Vector2(z.x,-1.),Vector2(z.y,depth*2.)))
		var lip := []
		for p in zone:
			var rest := [p]
			for hole in rim:
				var next := []
				for q in rest: next.append_array(Geometry2D.clip_polygons(q,hole))
				rest = next
			lip.append_array(rest)
		for p in (_broken(zone) if kind==SKINS else lip): _sheet(p,DEPTH-SKIN)
		if not covered(kind):
			for p in lip: _sheet(p)
			if kind==GRATED: _grating(z)
			continue
		var top := zone
		if kind==TORN: top = _cut(top,_tear(z))
		top = _broken(top)
		if z.x<=stand.x and z.y>=stand.y:
			# A hatch above the stair keeps headroom through the sheet.
			var inner := back-LIP
			var row := inner-HATCH.y
			var u := stand.x+LIP+2.
			var v := stand.x+LIP+HATCH.x
			var far := Vector2(width+1.,depth*2.)
			var pieces := []
			for part in [_box(-Vector2.ONE,Vector2(far.x,row)),_box(Vector2(-1.,row),Vector2(u,inner)),_box(Vector2(v,row),Vector2(far.x,inner)),_box(Vector2(-1.,inner),far)]: pieces.append_array(_cut(top,part))
			top = pieces
		for p in top: _sheet(p)


# The opening less a strip along its walls, running on past the edge.
func _inset(margin: float) -> Array:
	var outer := PackedVector2Array([Vector2(0.,-40.)])
	outer.append_array(profile)
	outer.append(Vector2(width,-40.))
	var clean := PackedVector2Array()
	for p in outer: if clean.is_empty() or p!=clean[-1]: clean.append(p)
	return Geometry2D.offset_polygon(clean,-margin,Geometry2D.JOIN_MITER)


# Sheets lose the panels over a collapse. Split there first, so that no piece
# has to enclose a hole.
func _broken(sheet: Array) -> Array:
	if wreck.z<=0.: return sheet
	var gap := PackedVector2Array()
	for i in 13: gap.append(Vector2(wreck.x,wreck.y)+Vector2.from_angle(i*TAU/13.)*wreck.z*_rng.randf_range(.72,1.12))
	var r := []
	for half in [_box(Vector2(-1.,-1.),Vector2(wreck.x,depth*2.)),_box(Vector2(wreck.x,-1.),Vector2(width+1.,depth*2.))]:
		for p in _cut(sheet,half): r.append_array(Geometry2D.clip_polygons(p,gap))
	return r


func _grating(z: Vector3) -> void:
	# Inspection gratings lie on the upper chords, some long gone.
	var tile := Vector2(22.,17.) if depth>DEEP else Vector2(11.,9.)
	var limit := (back if z.x<=stand.x and z.y>=stand.y else reach(z.x+.1,z.y-.1,true))-LIP-HATCH.y
	var columns := maxi(1 if zones.size()>1 else 3,roundi((z.y-z.x-LIP*2.)/tile.x))
	var rows := maxi(2,roundi(limit/tile.y))
	for i in columns:
		for j in rows:
			if _rng.randf()>.62: continue
			var u := lerpf(z.x+LIP,z.y-LIP,float(i)/columns)+.15
			var v := lerpf(z.x+LIP,z.y-LIP,float(i+1)/columns)-.15
			var w := limit*(j+.5)/rows
			if limit*(j+1.)/rows>reach(u,v)-LIP+.5: continue
			if wreck.z>0. and Vector2((u+v)*.5,w).distance_to(Vector2(wreck.x,wreck.y))<wreck.z: continue
			_bar(at(u,w,TOP-1.7),at(v,w,TOP-1.7),limit/rows-.3,.35,"6a6f6c" if _rng.randf()<.7 else "8a5f42",true,true,SHUTTER)


# What is left of a sheet whose outer part fell away along a ragged line.
func _tear(z: Vector3) -> PackedVector2Array:
	var line := PackedVector2Array()
	var u := z.x
	var level := _rng.randf_range(.15,.4)
	while true:
		var room := reach(maxf(z.x+.1,u-9.),minf(z.y-.1,u+9.))-LIP-HATCH.y
		var bite := minf(1.,62./room) # Teeth stay the same size on a large sheet.
		line.append(Vector2(u,room*clampf(level+_rng.randf_range(-.12,.12)*bite,.04,.82)))
		if u>=z.y: break
		u = minf(z.y,u+_rng.randf_range(3.5,8.5))
		level = clampf(level+_rng.randf_range(-.26,.26)*lerpf(bite,1.,.25),.1,.72)
	for i in range(1,line.size()-1):
		for k in _rng.randi_range(1,3):
			var p := line[i].lerp(line[i+1],_rng.randf())
			var root := at(p.x,p.y+1.,_rng.randf_range(.7,3.3))
			var tip := root-inward*_rng.randf_range(3.,8.)-UP*_rng.randf_range(.5,4.)
			_bar(root,tip,.24,.24,"643f2b")
	line.append(Vector2(z.y,depth*2.))
	line.append(Vector2(z.x,depth*2.))
	return line


func _pipe(a: Vector3,b: Vector3,size: float,ink: String,coarse := false) -> void:
	_bar(a,b,size,size,ink,false,coarse,PIPE)


func _mains() -> void:
	var wall := back-8.
	# Water, exhaust and power cross from wall to wall.
	for line: Array in [[-3.,13.,4.2,"496470",true],[1.8,12.,2.6,"496470",false],[-1.,34.,3.6,"8a4f38",true],[-8.,18.4,1.05,"292c2a",false],[-9.5,18.4,1.05,"292c2a",false],[-11.,18.4,1.05,"292c2a",false]]:
		var s := _span(wall+line[0])
		_pipe(at(s.x-1.,wall+line[0],line[1]),at(s.y+1.,wall+line[0],line[1]),line[2],line[3],line[4])
	var s := _span(wall-9.5)
	_bar(at(s.x-1.,wall-9.5,19.4),at(s.y+1.,wall-9.5,19.4),6.,.4,DARK)
	# A branch leaves the box, turns along a frame and ends in a cut stub.
	var u := _rng.randf_range(width*.3,width*.62)
	var far := reach(u-2.,u+2.)
	_pipe(at(u,far+1.,29.5),at(u,_rng.randf_range(3.,far*.35),29.5),2.8,"496470")
	far = reach(u+2.,u+6.)
	_pipe(at(u+4.,far+1.,30.),at(u+4.,_rng.randf_range(far*.3,far*.6),30.),1.8,"8a4f38")
	# Plant stands on the lower chords against the back wall.
	var x := stand.x+12.
	while x<stand.y-20.:
		var run := _rng.randf_range(8.,15.)
		if _rng.randf()<.68:
			var high := _rng.randf_range(4.,8.)
			_bar(at(x,back-6.,LOW-1.5-high*.5),at(x+run,back-6.,LOW-1.5-high*.5),7.,high,["5e7169","8d8779","6b6257"][_rng.randi()%3],false,true)
		x += run+_rng.randf_range(4.,14.)


func _rail(a: Vector3,b: Vector3) -> void:
	for h: float in [.55,1.1]: _bar(a+UP*h,b+UP*h,.1,.12,RAIL)
	var n := maxi(1,roundi(a.distance_to(b)/4.))
	for i in n+1:
		var p := a.lerp(b,float(i)/n)
		_bar(p,p+UP*1.1,.12,.12,RAIL)


func _walks(frames: PackedFloat32Array) -> void:
	# Around the gap on the deck, with one gate at the stair.
	var gate := stand.x+LIP+2.
	var inner := back-LIP
	for hole in _inset(LIP-.5):
		for i in hole.size():
			for z in zones:
				if covered(int(z.z)): continue
				for line in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([hole[i-1],hole[i]]),_box(Vector2(z.x,0.),Vector2(z.y,depth*2.))): _border(line[0],line[-1],gate)
	for i in range(1,zones.size()):
		var a := covered(int(zones[i-1].z))
		if a==covered(int(zones[i].z)): continue
		var u := zones[i].x+(-.5 if a else .5)
		_border(Vector2(u,0.),Vector2(u,reach(u-1.,u+1.)-LIP+.5),gate)
	if zones.any(func(z): return covered(int(z.z)) and z.x<=stand.x and z.y>=stand.y):
		var row := inner-HATCH.y
		_guard(at(gate,row-.2),at(stand.x+LIP+HATCH.x+.2,row-.2))
		_guard(at(stand.x+LIP+HATCH.x+.2,row-.2),at(stand.x+LIP+HATCH.x+.2,inner+.2))
		_guard(at(gate+3.2,inner+.2),at(stand.x+LIP+HATCH.x+.2,inner+.2))
	# Stair to the inspection walk. Its slope suits the walking controller.
	var w := inner-1.7
	var top := at(gate,w,.1)
	var run := WALK/tan(deg_to_rad(33.))
	run = minf(run,stand.y-gate-10.)
	var head := at(gate+3.2,w,.1)
	_bar(at(gate-.2,w,.2),at(gate+3.4,w,.2),3.4,.4,DARK,true)
	var drop := run*tan(deg_to_rad(33.))
	var foot := at(gate+3.2+run,w,.1+drop)
	_bar(head-UP*.25,foot-UP*.25,2.6,.3,DARK,true)
	for side: float in [-1.35,1.35]: _rail(head+inward*side,foot+inward*side)
	var steps := roundi(run/.62)
	for i in steps:
		var p := head.lerp(foot,(i+.5)/steps)
		_bar(p-inward*1.2+UP*.05,p+inward*1.2+UP*.05,.34,.08,STEEL)
	# Walk from wall to wall, closed doors into the box at both ends.
	var level := .1+drop
	_level = level
	var line := w-3.
	var s := _span(line+2.)
	_bar(at(s.x,line,level+.2),at(s.y,line,level+.2),3.4,.4,DARK,true,true)
	_bar(at(gate+3.2+run-.3,w,level+.2),at(minf(stand.y,gate+run+9.),w,level+.2),2.8,.4,DARK,true)
	landing = at(minf(stand.y-3.,gate+run+6.),w,level)
	_rail(at(s.x,line-1.6,level),at(s.y,line-1.6,level))
	_rail(at(s.x,line+1.6,level),at(gate+3.2+run-.4,line+1.6,level))
	for u in frames: if u>s.x and u<s.y: _bar(at(u,line-2.,level+.8),at(u,reach(u,u),level+.8),.7,.8)
	for u: float in [s.x+.25,s.y-.25]:
		_bar(at(u,line-1.3,level-1.45),at(u,line+1.3,level-1.45),.5,2.9,"1c2426")
		lights.append(Transform3D(Basis.looking_at(along,UP)*Basis.from_scale(Vector3(1.6,.22,.3)),at(clampf(u,s.x+.65,s.y-.65),line,level-3.3)))


# A length of parapet, left open at the stair and where the road passes.
func _border(a: Vector2,b: Vector2,gate: float) -> void:
	if a.distance_to(b)<.3: return
	var cuts: Array[Vector2] = []
	var flat := absf(a.y-b.y)<.01
	if flat and absf(a.y-back+LIP-.5)<.1: cuts.append(Vector2(gate,gate+3.2))
	if road and absf(a.x-b.x)<.01: cuts.append(LANE)
	if cuts.is_empty():
		_guard(at(a.x,a.y),at(b.x,b.y))
		return
	var p := a if (a.x<b.x if flat else a.y<b.y) else b
	var q := b if p==a else a
	var low := p.x if flat else p.y
	var high := q.x if flat else q.y
	for part: Vector2 in [Vector2(low,minf(high,cuts[0].x)),Vector2(maxf(low,cuts[0].y),high)]:
		if part.y-part.x<.3: continue
		_guard(at(part.x if flat else a.x,a.y if flat else part.x),at(part.y if flat else a.x,a.y if flat else part.y))


func _guard(a: Vector3,b: Vector3) -> void:
	_rail(a,b)
	# A thin invisible-width panel is enough for collision.
	_bar(a+UP*.56,b+UP*.56,.06,1.,"5b5f5c",true)
