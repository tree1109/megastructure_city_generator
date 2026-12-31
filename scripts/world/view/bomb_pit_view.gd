extends RefCounted
## The rooms under a deck that a bomb laid open, see bomb_pit.gd.
const Pit := preload("res://scripts/world/ring/bomb_pit.gd")
const Section := preload("res://scripts/world/ring/deck_section.gd")
const UP := Vector3.UP
const REBAR := "5e3521"
const SLAB := "7d817c"


static func _up(p: Vector2, y: float) -> Vector3: return Vector3(p.x,y,p.y)


# A triangle that faces `out`.
static func _face(plates, a: Vector3, b: Vector3, c: Vector3, out: Vector3, ink: Color, weather: Color) -> void:
	var first: int = plates.vertices.size()
	if (c-a).cross(b-a).dot(out)<0.: plates._triangle(a,c,b,ink)
	else: plates._triangle(a,b,c,ink)
	for i in 3: plates.exposure[first+i] = Vector2(2.+weather.g,weather.b)


static func _quad(plates, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, ink: Color, weather: Color) -> void:
	_face(plates,a,b,c,out,ink,weather)
	_face(plates,a,c,d,out,ink,weather)


## The thickness of the skin and the bare room, from any distance.
static func shell(plates, p: Pit, y: float, weather: Color) -> void:
	var n := p.ring.size()
	var c := p.center
	var low := y-Pit.SKIN
	var floor_y := y-Pit.FLOOR
	var torn := Color(Color("8b8c85"),weather.a)
	var inner := Color(Color(Section.INNER),weather.a)
	var back := Color(Color(Section.BACK),weather.a)
	for i in n:
		var a := p.ring[i-1]
		var b := p.ring[i]
		var out := _up(c-(a+b)*.5,0.)
		_quad(plates,_up(a,y),_up(b,y),_up(b,y-1.1),_up(a,y-1.1),out,torn,weather)
		_quad(plates,_up(a,y-1.1),_up(b,y-1.1),_up(b,low),_up(a,low),out,inner,weather)
	# The ceiling round the opening. Rays through all corners keep it convex.
	var box := Rect2(c,Vector2.ZERO).grow(Pit.HALF)
	var stops: Array[Vector2] = []
	for q in p.ring: stops.append(q-c)
	for q: Vector2 in [Vector2(1,1),Vector2(-1,1),Vector2(-1,-1),Vector2(1,-1)]: stops.append(q*Pit.HALF)
	stops.sort_custom(func(a: Vector2,b: Vector2) -> bool: return a.angle()<b.angle())
	for i in stops.size():
		var a := stops[i-1].normalized()
		var b := stops[i].normalized()
		if a.is_equal_approx(b): continue
		var far_a := c+a*Pit.HALF/maxf(absf(a.x),absf(a.y))
		var far_b := c+b*Pit.HALF/maxf(absf(b.x),absf(b.y))
		_quad(plates,_up(_ray(p,a),low),_up(_ray(p,b),low),_up(far_b,low),_up(far_a,low),-UP,back,weather)
		_quad(plates,_up(far_a,low),_up(far_b,low),_up(far_b,floor_y),_up(far_a,floor_y),_up(c-(far_a+far_b)*.5,0.),back.lerp(inner,.4),weather)
	_quad(plates,_up(box.position,floor_y),_up(Vector2(box.end.x,box.position.y),floor_y),_up(box.end,floor_y),_up(Vector2(box.position.x,box.end.y),floor_y),UP,inner,weather)


# Where a ray from the middle meets the rim.
static func _ray(p: Pit, way: Vector2) -> Vector2:
	for i in p.ring.size():
		var a := p.ring[i-1]
		var b := p.ring[i]
		if (a-p.center).cross(way)*(b-p.center).cross(way)>0. or (a+b-p.center*2.).dot(way)<=0.: continue
		var q = Geometry2D.line_intersects_line(p.center,way,a,b-a)
		if q!=null: return q
	return p.center


## What hangs and lies in it. Gives the plants that found the light.
static func furnish(target, p: Pit, y: float) -> Array[Transform3D]:
	var green: Array[Transform3D] = []
	var near: bool = target.detail==target.Detail.NEAR
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	var first: int = target.surfaces.size()
	var ahead := _up(p.way,0.)
	var side := _up(p.way.orthogonal(),0.)
	var b := Basis(UP.cross(ahead),UP,ahead) # Z along the slab.
	var c := _up(p.center,y)
	var rng := RandomNumberGenerator.new()
	rng.seed = p.hit.salt
	# The slab that leads out. Its head lies on the rim, so that no foot catches.
	var head := c+ahead*(p.top-.15)+UP*.06
	var foot := c+ahead*p.foot-UP*(Pit.FLOOR-.08)
	var run := (foot-head).normalized()
	var lean := Basis(b.x,run.cross(b.x).normalized(),run)
	var long := head.distance_to(foot)
	target._box(c+ahead*(p.rim-.5+p.top)*.5-UP*.17,Vector3(Pit.WIDE,.44,p.top-p.rim+.5),SLAB,true,false,b,stone)
	var cut := long*rng.randf_range(.4,.6)
	for half: Array in [[0.,cut,0.],[cut-.02,long,.05]]: # It broke once more on the way.
		var size := Vector3(Pit.WIDE*(1. if half[2]==0. else .93),.9,half[1]-half[0])
		var at: Vector3 = head+run*(half[0]+half[1])*.5-lean.y*(.45+half[2])
		target._box(at,size,SLAB,false,false,lean,stone)
		var solid := BoxShape3D.new()
		solid.size = size
		target.hold(&"concrete",solid,Transform3D(lean,at))
	for v: float in [-2.2,-1.1,.2,1.3,2.3]: target._box(head+run*cut+b.x*v-lean.y*.1,Vector3(.06,.06,.9),REBAR,false,false,lean,steel)
	if near: for i in 9:
		var s := rng.randf_range(.05,.95)*long
		var one := rng.randf_range(.25,.7)
		target._box(head+run*s+b.x*(1. if i%2 else -1.)*Pit.WIDE*rng.randf_range(.36,.5)+lean.y*one*.1,Vector3(one,one*.5,one*.8),SLAB,false,false,lean*Basis.from_euler(Vector3(rng.randf_range(-.3,.3),rng.randf()*TAU,rng.randf_range(-.3,.3))),stone)
	# More of the skin, on edge and flat, between the slab and the walls.
	for way: float in [-1.,1.]:
		var size := Vector3(rng.randf_range(4.,6.5),.9,rng.randf_range(4.5,7.))
		target._box(c+ahead*rng.randf_range(-2.,3.)+side*way*(Pit.WIDE*.5+size.x*.42)-UP*(Pit.FLOOR-1.6),size,SLAB,true,false,b*Basis.from_euler(Vector3(rng.randf_range(-.25,.25),rng.randf_range(-.4,.4),way*rng.randf_range(.3,.62)*signf(b.x.dot(side)))),stone)
	for i in (26 if near else 9):
		var one := rng.randf_range(.7,2.6)*(1. if i<9 else .5)
		var q := Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*10.
		if absf(q.y)<Pit.WIDE*.5+one*.5 and q.x>p.top-1.: q.y = (Pit.WIDE*.5+one*.6)*(1. if q.y>0. else -1.)
		target._box(c+ahead*q.x+side*q.y-UP*(Pit.FLOOR-one*.16),Vector3(one,one*.55,one*.8),"8d8b84" if i%3 else "6d6f6b",i<9,false,b*Basis.from_euler(Vector3(rng.randf_range(-.4,.4),rng.randf()*TAU,rng.randf_range(-.4,.4))),stone)
	# Columns of the storey, and the ribs of the skin, broken off at the rim.
	for i: float in [-1.,1.]:
		for k: float in [-1.,1.]: target._box(c+ahead*i*10.5+side*k*10.5-UP*(Pit.SKIN+Pit.FLOOR)*.5,Vector3(1.1,Pit.FLOOR-Pit.SKIN,1.1),"7b807b",true,false,b,stone)
	for v: float in [-8.8,-5.2,5.2,8.8]:
		var from := Pit.HALF
		for way: float in [-1.,1.]:
			var till := _reach(p,v,way)
			if from-till<.6: continue
			var mid := c+side*v+ahead*way*(from+till)*.5-UP*(Pit.SKIN+.45)
			target._box(mid,Vector3(.5,.9,from-till),"6d4a34",false,false,b,steel)
			if till<=.1: continue
			# Its end sags into the opening.
			var a := c+side*v+ahead*way*till-UP*(Pit.SKIN+.45)
			var tip := a-ahead*way*rng.randf_range(1.2,2.6)-UP*rng.randf_range(.8,2.6)
			target._box((a+tip)*.5,Vector3(.44,.7,a.distance_to(tip)),"643f2b",false,false,Basis.looking_at(tip-a,UP),steel)
	# Mains along both walls. The one across the opening broke.
	for way: float in [-1.,1.]:
		var kind: Array = Section.MAINS[posmod(p.hit.salt+int(way),4)]
		var wide: float = kind[2]
		target._box(c+side*way*(Pit.HALF-1.-wide*.5)-UP*(Pit.SKIN+1.4+wide*.5),Vector3(wide,wide,Pit.HALF*2.),kind[3],false,false,b,steel)
		target._box(c+side*way*(Pit.HALF-.8)-UP*11.2,Vector3(.8,.16,Pit.HALF*2.),"a7a18c",false,false,b,steel)
		target._box(c+ahead*way*(Pit.HALF-2.6)-UP*(Pit.SKIN+2.),Vector3(1.,1.,5.2),"6f5a4a",false,false,b,steel)
	# Doors into the rest of the storey, blocked long ago.
	for i in 3:
		var d: Vector3 = [side,-side,-ahead][i]
		var at := c+d*(Pit.HALF-.06)-UP*(Pit.FLOOR-1.25)+UP.cross(d)*rng.randf_range(-7.,7.)
		target._box(at,Vector3(1.7,2.5,.12),"2c3232",false,false,Basis(UP.cross(d),UP,d),stone)
		target._box(at+UP*1.4,Vector3(2.1,.24,.3),"be733b",false,false,Basis(UP.cross(d),UP,d),steel)
	target._box(c-ahead*8.+side*5.-UP*(Pit.FLOOR-.02),Vector3(8.,.03,6.),"37474a",false,false,b,target.Finish.ROAD) # Rain stays.
	# The rim crumbled, with its steel bent into the hole.
	var n := p.ring.size()
	for i in n:
		var a := p.ring[i-1]
		var q := p.ring[i]
		var size := a.distance_to(q)
		var into := _up((p.center-(a+q)*.5).normalized(),0.)
		var slab := absf((p.at(0.,0.)-(a+q)*.5).normalized().dot(p.way))>.8 and into.dot(ahead)>0.
		var along := _up((q-a).normalized(),0.)
		for k in int(size/(.55 if near else 1.6)):
			var from := _up(a.lerp(q,rng.randf()),y-rng.randf_range(.25,1.))
			var droop := into+along*rng.randf_range(-.35,.35)-UP*rng.randf_range(.1,1.1)
			target._box(from+droop.normalized()*.6,Vector3(.05,.05,rng.randf_range(1.,2.2)),REBAR,false,false,Basis.looking_at(droop,UP),steel)
		if slab: continue
		if rng.randf()<.7: # A plate of the paving tips over the edge.
			var plate := Vector3(rng.randf_range(1.2,minf(3.2,size)),.3,rng.randf_range(1.2,2.4))
			var tilt := Basis(along,(1. if along.cross(into).y<0. else -1.)*rng.randf_range(.3,.8))
			target._box(_up(a.lerp(q,rng.randf_range(.3,.7)),y-.3)+into*plate.z*.3,plate,SLAB if i%2 else "9a9a90",false,false,tilt*Basis(along,UP,along.cross(UP)),stone)
		if rng.randf()<.75: _hang(green,_up(a.lerp(q,.5),y+.2),into,size,rng)
	# Whatever fell in took root where the light comes down.
	for i in 16:
		var q: Vector2 = Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*p.hit.radius*1.15
		if absf(q.y)<Pit.WIDE*.5+.4 and q.x>p.top: q.y = signf(q.y+.001)*(Pit.WIDE*.5+.7)
		var high := rng.randf_range(.7,2.3)
		green.append(Transform3D(Basis(UP,rng.randf()*TAU)*Basis.from_scale(Vector3(high*1.3,high,high*1.3)),c+ahead*q.x+side*q.y-UP*(Pit.FLOOR-.2)))
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL
	return green


# How far from the middle a rib across the opening is gone.
static func _reach(p: Pit, v: float, way: float) -> float:
	var a := p.at(0.,v)
	var b := p.at(way*40.,v)
	for i in p.ring.size():
		var q = Geometry2D.segment_intersects_segment(a,b,p.ring[i-1],p.ring[i])
		if q!=null: return absf((q-p.center).dot(p.way))
	return 0.


# Creepers that spill over the rim.
static func _hang(green: Array[Transform3D], at: Vector3, into: Vector3, wide: float, rng: RandomNumberGenerator) -> void:
	var drop := rng.randf_range(2.,6.5)
	for i in int(wide*drop*.45):
		var s := rng.randf()
		var tuft := rng.randf_range(.8,1.6)
		var p := at+into.cross(UP)*(rng.randf()-.5)*wide*(1.-s*.6)+into*.25-UP*(s*drop+tuft*.6)
		green.append(Transform3D(Basis(UP,rng.randf()*TAU)*Basis.from_scale(Vector3(tuft,tuft,tuft*.8)),p))
