extends RefCounted
## Boxes of the viaducts, listed by bay so that streaming can replace them.
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const V := Viaducts.V
const Facade := preload("res://scripts/world/ring/facade.gd")
const Expressway := preload("res://scripts/world/view/expressway_view.gd")
const UP := Vector3.UP
const PIECE := 32.
const STEEL := "71675c"
const STONE := "8b8f89"
const WALLS := ["a69f92","969c9a","a4a59c","908b80","858c8b","9c7f66"]
enum { CONCRETE, METAL, ASPHALT, WINDOW, PAINT, FACADE = 8 }

class Part:
	var t: Transform3D
	var ink: String
	var finish: int
	var solid: bool
	var facade: Facade # Of a house, windows and all.

var parts: Array[Part] = []
var _road: Viaducts.Viaduct
var _wide: bool


func _init(roads: Viaducts,bay: Vector2i,after: bool,detailed: bool) -> void:
	_wide = detailed
	var area := Rect2(bay*V.BAY,Vector2.ONE*V.BAY)
	for road in roads.list:
		if not Rect2(road.a,Vector2.ZERO).expand(road.b).grow(80.).intersects(area): continue
		_road = road
		var row := pieces(road)
		for i in row.size():
			var a := row[i].x
			var b := row[i].y
			var p := road.at((a+b)*.5)
			if not area.has_point(Vector2(p.x,p.z)): continue
			if after and road.lost((a+b)*.5): continue
			if b>-road.mouths.x and a<road.length+road.mouths.y: _deck(maxf(a,-road.mouths.x),minf(b,road.length+road.mouths.y),i)
			if road.homes and a>=0. and b<=road.length: _homes(a,b,i,after)
		for s in road.piers:
			var p := road.at(s)
			if not area.has_point(Vector2(p.x,p.z)): continue
			if road.homes: _leaf(roads,s)
			else: _pier(roads,s,after)
	if roads.ways and not roads.ways.list.is_empty(): Expressway.new(roads.ways,bay,after,detailed,_beam)


# Where the deck is cut along the road. A lost stretch loses whole pieces.
static func pieces(road: Viaducts.Viaduct) -> PackedVector2Array:
	var first := -Viaducts.LANDING
	var last := road.length+Viaducts.LANDING
	var count := ceili((last-first)/PIECE)
	var row := PackedVector2Array()
	for i in count: row.append(Vector2(lerpf(first,last,float(i)/count),lerpf(first,last,float(i+1)/count)))
	return row


func _add(a: Vector3,b: Vector3,width: float,high: float,ink: String,finish := METAL,solid := false,buried := 0.,lower := 1) -> void:
	var part := Part.new()
	var reference := UP if absf((b-a).normalized().y)<.999 else Vector3(_road.along.x,0,_road.along.y)
	part.t = Transform3D(Basis.looking_at(b-a,reference)*Basis.from_scale(Vector3(width,high,a.distance_to(b))),(a+b)*.5)
	part.ink = ink
	part.finish = finish
	part.solid = solid
	if finish==FACADE: part.facade = Facade.bridge(Vector3(width,high,a.distance_to(b)),buried,lower)
	parts.append(part)


func _beam(a: Vector3,b: Vector3,width: float,high: float,ink: String,finish: int,solid: bool) -> void:
	var part := Part.new()
	var way := b-a
	part.t = Transform3D(Basis.looking_at(way,UP if absf(way.normalized().y)<.999 else Vector3.RIGHT)*Basis.from_scale(Vector3(width,high,way.length())),(a+b)*.5)
	part.ink = ink
	part.finish = finish
	part.solid = solid
	parts.append(part)


func _deck(a: float,b: float,index: int) -> void:
	var r := _road
	var half := Viaducts.HALF
	var over := a>=-.1 and b<=r.length+.1
	# Over a slab only the surfacing remains.
	var from := maxf(a,-2.)
	var to := minf(b,r.length+2.)
	if to>from:
		_add(r.at(from)-UP*1.35,r.at(to)-UP*1.35,half*2.+2.4,2.7,STONE,CONCRETE,true)
		if not r.short_span: _add(r.at(from)-UP*4.2,r.at(to)-UP*4.2,9.,3.4,STONE,CONCRETE)
	_add(r.at(a)+UP*.02,r.at(b)+UP*.02,half*2.,.04,"414a51",ASPHALT,true)
	if r.short_span and to>from:
		# Warren web suspended between the kerbs and the lower chords.
		var deep := 17.
		for side: float in [-half+.6,half-.6]:
			_add(r.at(from,side)-UP*deep,r.at(to,side)-UP*deep,1.5,1.7,STEEL)
			var m := (from+to)*.5
			_add(r.at(from,side)-UP*2.7,r.at(m,side)-UP*deep,1.2,1.2,STEEL)
			_add(r.at(m,side)-UP*deep,r.at(to,side)-UP*2.7,1.2,1.2,STEEL)
		_add(r.at(from,-half)-UP*deep,r.at(from,half)-UP*deep,1.,1.2,STEEL)
	if over:
		for side: float in [-half-.75,half+.75]:
			_add(r.at(a,side)+UP*.55,r.at(b,side)+UP*.55,.45,1.1,"858a86",CONCRETE,true)
	if not _wide: return
	for side: float in [-half+.4,half-.4,-.45,.45]: _add(r.at(a,side)+UP*.052,r.at(b,side)+UP*.052,.14,.012,"b9a787",PAINT)
	for side: float in [-half*.5,half*.5]:
		for k in 3: _add(r.at(lerpf(a,b,k/3.),side)+UP*.052,r.at(lerpf(a,b,(k+.5)/3.),side)+UP*.052,.16,.012,"cdc5ad",PAINT)
	if not over: return
	for side: float in [-half-.75,half+.75]: _add(r.at(a,side)+UP*1.5,r.at(b,side)+UP*1.5,.12,.12,"604d40")
	var side := half+.75 if index%2 else -half-.75
	if r.homes: return
	var foot := r.at(a,side)
	_add(foot+UP,foot+UP*9.,.2,.2,"2c404a")
	_add(foot+UP*9.,r.at(a,side*.6)+UP*9.2,.26,.2,"35464b")


# Houses fill both sides of a street over the gap, some hang below its edge.
func _homes(a: float,b: float,index: int,after: bool) -> void:
	var r := _road
	var wide := Viaducts.WIDE
	_add(r.at(a)-UP*6.6,r.at(b)-UP*6.6,wide*2.,7.4,STONE,CONCRETE)
	_add(r.at(a)-UP*12.,r.at(b)-UP*12.,wide*1.6,3.6,"a3a69e",CONCRETE)
	var pier_a := 0.
	var pier_b := r.length
	var middle := (a+b)*.5
	for s in r.piers:
		if s<=middle: pier_a = s
		elif pier_b==r.length: pier_b = s
	for side: float in [-1.,1.]:
		_add(r.at(a,side*(wide+Viaducts.HALF+.6)*.5)-UP*1.5,r.at(b,side*(wide+Viaducts.HALF+.6)*.5)-UP*1.5,wide-Viaducts.HALF-.6,3.,STONE,CONCRETE,true)
		# Shallow arches spring from the piers.
		var arch := func(s: float) -> Vector3:
			var u := (s-pier_a)/maxf(1.,pier_b-pier_a)*2.-1.
			return r.at(s,side*Viaducts.LEAF)-UP*(17.+58.*u*u)
		_add(arch.call(a),arch.call(b),10.,8.,STONE,CONCRETE)
		if index%2==0: _add(arch.call(a),r.at(a,side*Viaducts.LEAF)-UP*12.,4.,4.,STONE,CONCRETE)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(Vector3i(r.id,index,int(side)))
		if rng.randf()<.1: continue # A small square.
		var parts_here := 2 if rng.randf()<.55 else 1
		for n in parts_here:
			var from := lerpf(a,b,float(n)/parts_here)+.8
			var to := lerpf(a,b,float(n+1)/parts_here)-.8
			var high := rng.randf_range(11.,27.)+18.*pow(rng.randf(),3.)
			if after and rng.randf()<.13: high *= .4
			var deep := rng.randf_range(18.,27.)
			var x := side*(15.5+deep*.5)
			var ink: String = WALLS[rng.randi()%WALLS.size()]
			_add(r.at(from,x)+UP*(high*.5-.2),r.at(to,x)+UP*(high*.5-.2),deep,high,ink,FACADE,true)
			if not _wide: continue
			_add(r.at(from+1.,side*15.2)+UP*3.6,r.at(to-1.,side*15.2)+UP*3.6,2.4,.35,["a0573a","5f7f88","b08a3c"][rng.randi()%3],PAINT)
			if rng.randf()<.6:
				var at := r.at(lerpf(from,to,rng.randf_range(.3,.7)),x)
				_add(at+UP*high,at+UP*(high+rng.randf_range(3.,7.)),4.5,4.5,"7c5a45",METAL)
			if rng.randf()<.5:
				var drop := rng.randf_range(8.,22.)
				_add(r.at(from+1.,side*(wide-5.))-UP*(10.+drop*.5),r.at(to-1.,side*(wide-5.))-UP*(10.+drop*.5),12.,drop,WALLS[rng.randi()%WALLS.size()],FACADE)
		_add(r.at(a,side*(wide-.4))+UP*.7,r.at(b,side*(wide-.4))+UP*.7,.4,1.4,"858a86",CONCRETE,true)


# Two broad leaves under such a bridge, lived in as well.
func _leaf(roads: Viaducts,s: float) -> void:
	var r := _road
	var volume := roads._volume
	var along := Vector3(r.along.x,0,r.along.y)
	for side: float in [-Viaducts.LEAF,Viaducts.LEAF]:
		var p := r.at(s,side)
		var ground: float = volume.data.ground_at(volume.x-V.HALF+roundi(p.x),volume.z-V.HALF+roundi(p.z))
		var middle := Vector3(p.x,0,p.z)
		_add(middle-along*15.+UP*(ground-22.+p.y-12.)*.5,middle+along*15.+UP*(ground-22.+p.y-12.)*.5,26.,p.y-12.-ground+22.,"a3a69e",FACADE,true,44.,0)
		_add(middle-along*22.+UP*(ground+2.),middle+along*22.+UP*(ground+2.),36.,44.,STONE,CONCRETE,true)


func _pier(roads: Viaducts,s: float,after: bool) -> void:
	var r := _road
	var volume := roads._volume
	var top := r.at(s).y+Viaducts.MAST
	for side: float in [-Viaducts.LEG,Viaducts.LEG]:
		var p := r.at(s,side)
		var ground: float = volume.data.ground_at(volume.x-V.HALF+roundi(p.x),volume.z-V.HALF+roundi(p.z))
		var foot := Vector3(p.x,ground-22.,p.z)
		_add(foot,Vector3(p.x,p.y-8.,p.z),6.4,7.6,STONE,CONCRETE,true)
		_add(Vector3(p.x,p.y-8.,p.z),r.at(s,side*.62)+UP*Viaducts.MAST,4.2,5.4,STONE,CONCRETE,true)
	for y: float in [-9.,34.,MAST_TIE]:
		var narrow := 1. if y<0. else lerpf(1.,.62,(y+8.)/(Viaducts.MAST+8.))
		_add(r.at(s,-Viaducts.LEG*narrow)+UP*y,r.at(s,Viaducts.LEG*narrow)+UP*y,4.4,5. if y<0. else 3.4,STONE,CONCRETE)
	# Horizontal frames stiffen tall legs down to the ground.
	var low: float = volume.data.ground_at(volume.x-V.HALF+roundi(r.at(s).x),volume.z-V.HALF+roundi(r.at(s).z))
	var y := r.at(s).y-96.
	while y>low+40.:
		var level := Vector3(0,y-r.at(s).y,0)
		_add(r.at(s,-Viaducts.LEG)+level,r.at(s,Viaducts.LEG)+level,3.6,4.6,STONE,CONCRETE)
		y -= 88.
	for side: float in [-1.,1.]:
		for toward: float in [-1.,1.]:
			for i in range(1,5 if _wide else 4):
				var reach := i*(32. if _wide else 42.)
				var end := s+toward*reach
				if end<0. or end>r.length or (after and r.lost(end)): continue
				_add(r.at(s,side*Viaducts.LEG*.66)+UP*(Viaducts.MAST-(5-i)*5.),r.at(end,side*(Viaducts.HALF+.9))+UP*.6,.55,.55,"3d4442")


const MAST_TIE := Viaducts.MAST-3.
