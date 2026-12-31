extends RefCounted
## Streets that gave way, see street_breaks.gd: the hollow with the slab that
## hangs into it, the bridge people laid over it, and what they put up in front
## of it and of every street that ends at the edge of a fallen deck.
const Breaks := preload("res://scripts/world/ring/street_breaks.gd")
const Closure := preload("res://scripts/world/view/road_closure.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Quarter := preload("res://scripts/world/view/grown_street_view.gd")
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const UP := Vector3.UP
const RIM := "7d817c"
const HOLLOW := "474c4b"
const TAR := "414a51"
const RUST := "643f2b"
const TIMBER := ["8a7355","7c6549","94805f"]
const RISE := .2 # Top of a bridge above the deck.
const BOARD := 20. # Metres from a board to what it warns of.
const TORN := 7. # The last metres of a street that broke off.


static func _frame(way: Vector2) -> Basis:
	var ahead := Vector3(way.x,0,way.y)
	return Basis(UP.cross(ahead),UP,ahead) # Z along the street.


static func pit(target,p: Breaks.Pit) -> void:
	var b := _frame(p.way)
	var y := float(p.key.y)
	var steel: int = target.Finish.STEEL
	var stone: int = target.Finish.STONE
	var c := Vector3(p.center.x,y,p.center.y)
	var half := p.half
	var deep := Breaks.DEEP
	var first: int = target.surfaces.size()
	# The sides of the hollow. The skin on top is thin, below it is dark.
	for side: float in [-1.,1.]:
		for band: Array in [[0.,.55,RIM,.34],[.55,deep+.5,HOLLOW,.3]]:
			var h: float = band[1]-band[0]
			target._box(c+b.z*side*(half.x+.15)-UP*(band[0]+h*.5),Vector3(half.y*2.+.6,h,band[3]),band[2],true,false,b,stone)
			target._box(c+b.x*side*(half.y+.15)-UP*(band[0]+h*.5),Vector3(band[3],h,half.x*2.),band[2],true,false,b,stone)
	target._box(c-UP*(deep+.35),Vector3(half.y*2.,.3,half.x*2.),HOLLOW,true,false,b,stone)
	# The slab hangs from the end the street comes from.
	# It lies over the edge a little, so that no foot catches on it.
	var head := c-b.z*(half.x+.12)+UP*.06
	var foot := c+b.z*(half.x-1.5)-UP*(deep-.1)
	var way := (foot-head).normalized()
	var over := way.cross(b.x).normalized()
	if over.y<0.: over = -over
	var lean := Basis(over.cross(way),over,way)
	target._box((head+foot)*.5-over*.16,Vector3(half.y*2.-.24,.32,head.distance_to(foot)),TAR,true,false,lean,target.Finish.ROAD)
	target._box((head+foot)*.5-over*.4,Vector3(half.y*2.-.5,.2,head.distance_to(foot)-.3),RIM,false,false,lean,stone)
	var rng := RandomNumberGenerator.new()
	rng.seed = p.name
	# Rubble at its foot, against the far side.
	for i in 11:
		var size := rng.randf_range(.35,1.05)
		var at := c+b.x*rng.randf_range(-half.y+.6,half.y-.6)+b.z*(half.x-rng.randf_range(.4,1.6))-UP*(deep-size*.25)
		target._box(at,Vector3(size,size*.55,size*.8),RIM if i%3 else TAR,true,false,b*Basis.from_euler(Vector3(rng.randf_range(-.5,.5),rng.randf()*TAU,rng.randf_range(-.4,.4))),stone)
	# The edge crumbled, and steel sticks out of it.
	for i in 18:
		var end := i%3==0
		var side := 1. if rng.randf()<.5 or end else -1.
		var s := rng.randf_range(-.95,.95)
		var q := c+(b.x*s*half.y+b.z*half.x if end else b.x*side*half.y+b.z*s*half.x)
		var inward := -b.z if end else -b.x*side
		var size := Vector3(rng.randf_range(.5,1.3),.1,rng.randf_range(.5,1.1))
		var tilt := Basis(b.z if not end else b.x,(1. if (b.z if not end else b.x).cross(inward).y<0. else -1.)*rng.randf_range(.25,.6))
		target._box(q+inward*size.z*.22-UP*.12,size,TAR if i%2 else RIM,false,false,tilt*b*Basis(UP,rng.randf()*TAU),stone)
		if i%2: target._box(q+inward*.35-UP*.3,Vector3(.03,.03,rng.randf_range(.7,1.5)),RUST,false,false,Basis.looking_at(inward+b.x*rng.randf_range(-.3,.3)-UP*rng.randf_range(0.,.5),UP),steel)
	# A main crosses the hollow and broke with the street.
	var pipe := b.x*(half.y*.62)
	target._box(c+pipe+b.z*(half.x-1.)-UP*1.2,Vector3(.42,.42,2.),"6f5a4a",false,false,b,steel)
	target._box(c+pipe-b.z*(half.x-.5)-UP*2.6,Vector3(.42,.42,1.),"6f5a4a",false,false,b,steel)
	if p.bridge: _bridge(target,p,c,b,rng)
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL


# Two girders, planks across them and a plate at each end to drive up on.
static func _bridge(target,p: Breaks.Pit,c: Vector3,b: Basis,rng: RandomNumberGenerator) -> void:
	var steel: int = target.Finish.STEEL
	var wide := Breaks.BRIDGE
	var long := p.half.x*2.+1.6
	for x: float in [-1.,1.]:
		target._box(c+b.x*x*wide*.36-UP*.1,Vector3(.24,.42,long),"5b4438",false,false,b,steel)
		target._box(c+b.x*x*(wide*.5-.08)+UP*(RISE+.09),Vector3(.16,.18,long),"d49234",true,false,b,target.Finish.PAINT)
	target._box(c+UP*(RISE-.05),Vector3(wide,.1,long),"5d5648",true,false,b,steel)
	var count := roundi(long/.42)
	for i in count:
		var at := c+b.z*((i+.5)/count-.5)*long+UP*(RISE+.012)
		target._box(at+b.x*rng.randf_range(-.05,.05),Vector3(wide-.4,.03,long/count-.05),TIMBER[rng.randi_range(0,2)],false,false,b*Basis(UP,rng.randf_range(-.02,.02)),target.Finish.STONE)
	for end: float in [-1.,1.]:
		var top := c+b.z*end*long*.5+UP*RISE
		var low := c+b.z*end*(long*.5+Breaks.APRON-.8)+UP*.03
		var way := (low-top).normalized()
		var over := UP.slide(way).normalized()
		target._box((top+low)*.5-over*.04,Vector3(wide,.08,top.distance_to(low)+.04),"6f6a5d",true,false,Basis(over.cross(way),over,way),steel)


# --- In front of it -------------------------------------------------------

# The part that is left of a street towards a fallen deck.
static func stubs(carpet: Paving,infill: Plan) -> void:
	var bay := Rect2(infill._center.x,infill._center.z,0,0).grow(Plan.HALF)
	for stub in infill.breaks.stubs:
		var side := stub.way.orthogonal()
		var from := stub.from
		var to := stub.to-stub.way*TORN
		var ring := PackedVector2Array([from-side*stub.half,to-side*stub.half,to+side*stub.half,from+side*stub.half])
		Quarter._lay(carpet,ring,bay,infill.ground if not infill.ground.is_empty() else _corners(bay),infill.whole,Paving.LOW-.004,Color(TAR).darkened(.06),Paving.ROAD)
		# Strips of the surface went with the edge.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([infill._key,Vector2i(stub.way),"torn"])
		var count := 7
		for i in count:
			var v := -stub.half+stub.half*2.*i/count
			var w := -stub.half+stub.half*2.*(i+1)/count
			var a := rng.randf_range(1.,TORN-.8)
			var c := rng.randf_range(1.,TORN-.8)
			Quarter._lay(carpet,PackedVector2Array([to+side*v,to+side*v+stub.way*a,to+side*w+stub.way*c,to+side*w]),bay,infill.ground if not infill.ground.is_empty() else _corners(bay),infill.whole,Paving.LOW-.004,Color(TAR).darkened(.06),Paving.ROAD)


static func _corners(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


## Every place that is closed on one bay: blocks across the way, and where a
## board stands. Boards need room, so lanes of an old quarter have none.
static func edges(infill: Plan,fallen: Dictionary) -> Array[Closure.Edge]:
	var all: Array[Closure.Edge] = []
	if not infill.breaks: return all
	var y := float(infill._key.y)
	for pit in infill.breaks.pits:
		for way: float in [-1.,1.]:
			var edge := Closure._edge(all,-way*pit.half.x,way,_along(pit.center,pit.way,y))
			var half := pit.half.y+(Breaks.KERB-.4 if pit.bridge else .5)
			var free := Breaks.BRIDGE*.5+.35
			if pit.bridge: edge.lanes = [Vector2(-half,-free),Vector2(free,half)]
			else: edge.lanes = [Vector2(-half,half)]
			edge.setback = 1.9
	for stub in infill.breaks.stubs:
		var edge := Closure._edge(all,stub.from.distance_to(stub.to),1.,_along(stub.from,stub.way,y))
		edge.lanes = [Vector2(-stub.half+.2,stub.half-.2)]
		edge.setback = TORN+2.
	if not infill.grown: return all
	var bay := Rect2(infill._center.x,infill._center.z,0,0).grow(Plan.HALF)
	for road in infill.grown.roads:
		if road.given or road.rank>Weave.Class.WALK or not road.area.intersects(bay): continue
		for piece in Geometry2D.intersect_polyline_with_polygon(road.line,infill.ground):
			for end: int in [0,-1]:
				var p := piece[end]
				if p.distance_to(road.line[0])<.2 or p.distance_to(road.line[-1])<.2 or not _open(p,bay,infill,fallen): continue
				var s := Weave.beside(road.line,p).x
				var other := Weave.beside(road.line,piece[-1 if end==0 else 0]).x
				if absf(other-s)<9.: continue
				var way := signf(s-other)
				var high := road.height(s-way*3.)
				if not is_equal_approx(high,road.height(s-way*2.)): continue
				var edge := Closure._edge(all,s,way,func(t: float,v := 0.) -> Vector3:
					var spot := Weave.along(road.line,maxf(t,0.))
					var q := spot[0]+spot[1].orthogonal()*v
					return Vector3(q.x,y+high,q.y))
				edge.lanes = [Vector2(-road.half+.1,road.half-.1)]
				edge.setback = 3.
	return all


static func _along(from: Vector2,way: Vector2,y: float) -> Callable:
	return func(s: float,v := 0.) -> Vector3:
		var p := from+way*s+way.orthogonal()*v
		return Vector3(p.x,y+.02,p.y)


# Whether there is nothing behind this place on the outline of the bay.
static func _open(p: Vector2,bay: Rect2,infill: Plan,fallen: Dictionary) -> bool:
	var next := infill._key
	if p.x<bay.position.x+.1: next.x -= 1
	elif p.x>bay.end.x-.1: next.x += 1
	if p.y<bay.position.y+.1: next.z -= 1
	elif p.y>bay.end.y-.1: next.z += 1
	return next==infill._key or fallen.has(next)


static func close(target,infill: Plan,history: Plan.Space.History) -> void:
	var first: int = target.surfaces.size()
	for edge in edges(infill,history.fallen):
		var middle: Vector3 = edge.at.call(edge.blocks())
		Closure._barrier(target,edge,middle)
	if target.detail==target.Detail.NEAR:
		var y := float(infill._key.y)
		for pit in infill.breaks.pits:
			for way: float in [-1.,1.]:
				var side := pit.half.y+Breaks.KERB+.75
				var p := pit.at(-way*(pit.half.x+BOARD),way*side) if pit.bridge else pit.at(-way*(pit.half.x+BOARD),_outer(pit,infill)*side)
				_board(target,infill,Vector3(p.x,y,p.y),pit.way*way,"路面塌陷")
		for stub in infill.breaks.stubs:
			var p := stub.to-stub.way*(TORN+2.+BOARD*2.)+stub.way.orthogonal()*(stub.half+.75)
			_board(target,infill,Vector3(p.x,y,p.y),stub.way,"前方路斷",BOARD*2.)
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL


# The side of an arterial that the kerb is on, as seen along the pit.
static func _outer(pit: Breaks.Pit,infill: Plan) -> float:
	return signf((pit.center-Vector2(infill._center.x,infill._center.z)).dot(pit.way.orthogonal()))


static func _board(target,infill: Plan,foot: Vector3,way: Vector2,words: String,metres := BOARD) -> void:
	var p := Vector2(foot.x,foot.z)
	for mouth in infill.mouths: if mouth.grow(1.).has_point(p): return
	for home in infill.homes: if home.area.grow(1.).has_point(p): return
	Closure._board(target,foot,Basis.looking_at(Vector3(way.x,0,way.y),UP),metres,words)
