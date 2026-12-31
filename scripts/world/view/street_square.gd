extends RefCounted
## Turning circle and plaza of an important crossing. Everything on the axes
## and diagonals of the junction stays flat, because walking routes use them.
const Space := preload("res://scripts/world/ring/local_space.gd")
const City := Space.City
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const UP := Vector3.UP


static func draw(target, history: Space.History, key: Vector3i) -> void:
	var city := history.city
	var c := history.built_roads.position(key)
	var near: bool = target.detail!=target.Detail.FAR
	if city.roundabouts.has(key): _circle(target,c,near)
	if city.plazas.has(key): _plaza(target,history,key,c,Vector3(city.plazas[key]),near)


static func _circle(target, c: Vector3, near: bool) -> void:
	var r := (City.CIRCLE+City.ISLAND)*.5
	var step := TAU/24
	for i in 24:
		var n := Vector3.RIGHT.rotated(UP,(i+.5)*step)
		var t := UP.cross(n)*(City.CIRCLE*tan(step*.5))
		if not near: target._span(c+n*r-t+UP*.032,c+n*r+t+UP*.032,City.CIRCLE-City.ISLAND,.05,"414a51",false,target.Finish.ROAD)
		if not near: continue
		var kerb := UP.cross(n)*(City.ISLAND*tan(step*.5))
		target._span(c+n*City.ISLAND-kerb+UP*.17,c+n*City.ISLAND+kerb+UP*.17,.34,.17,"8b8f8a",false,target.Finish.STONE)
		if i%2==0: target._span(c+n*(r+.4)-t*.55+UP*.07,c+n*(r+.4)+t*.55+UP*.07,.16,.012,"cdc5ad",false,target.Finish.PAINT)
	# Twelve-sided island from three flat strips each way.
	for i in 6:
		var n := Vector3.RIGHT.rotated(UP,i*PI/6.)
		target._span(c-n*City.ISLAND*.97+UP*.12,c+n*City.ISLAND*.97+UP*.12,5.36,.12,"66744a",false,target.Finish.STONE)
	for i in 8:
		var n := Vector3.RIGHT.rotated(UP,(i+.5)*TAU/8.)
		_tree(target,c+n*7.4,5.6+(i%3)*.9,near)


static func _plaza(target, history: Space.History, key: Vector3i, c: Vector3, q: Vector3, near: bool) -> void:
	var roads: Space.Net = history.built_roads
	var dx := Vector3(q.x,0,0)
	var dz := Vector3(0,0,q.z)
	# Leave the outer lanes and the setback behind them untouched.
	var u0 := maxf(roads.half_width(key,Vector3i(0,0,int(q.z)))+1.2,0.)
	var v0 := maxf(roads.half_width(key,Vector3i(int(q.x),0,0))+1.2,0.)
	var last := 90.
	var a := c+dx*u0+dz*v0
	var size := Vector2(last-u0,last-v0)
	var mid := a+dx*size.x*.5+dz*size.y*.5
	if near:
		# Paved up to the kerb round the corner of the junction.
		var ways: Paving.Graph = Paving.Graph.bay(history.city,key,history.fallen if target.present else {})
		var ring := PackedVector2Array()
		for row in ways.outline(ways.hub): ring.append_array(row)
		var flags := Rect2(a.x,a.z,0,0).expand(Vector2(a.x,a.z)+Vector2(q.x*size.x,q.z*size.y))
		var shape := PackedVector2Array([flags.position,Vector2(flags.end.x,flags.position.y),flags.end,Vector2(flags.position.x,flags.end.y)])
		var tiles := Paving.new(key.y,target.weather)
		for grown in Geometry2D.offset_polygon(ring,Paving.CURB):
			var rest := Geometry2D.clip_polygons(shape,grown)
			if not rest.is_empty(): shape = rest[0]
		tiles.area(shape,.075,Color("8d8c80"),target.Finish.STONE)
		tiles.install(target)
	else: target._box(mid+UP*.04,Vector3(size.x,.07,size.y),"8d8c80",false,false,Basis.IDENTITY,target.Finish.STONE)
	# Sunken-looking inner court, one tone darker, round the landmark.
	var court := c+(dx+dz)*56.
	for ring in [[21.,.1,"6f716a"],[17.,.13,"a29c88"],[7.,.17,"6f716a"]]:
		for i in 4: target._box(court+UP*ring[1],Vector3(ring[0]*1.9,.05,ring[0]*.8),ring[2],false,false,Basis(UP,i*PI*.25),target.Finish.STONE)
	var tall := clampf(history.city._headroom(key)-14.,12.,30.)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([roads.global_key(key),"plaza"])
	var spin := Basis(UP,PI*.25)
	target._box(court+UP*1.1,Vector3(5.2,2.2,5.2),"85847a",true,false,spin,target.Finish.STONE)
	if rng.randf()<.5:
		target._box(court+UP*(2.2+tall*.5),Vector3(2.1,tall,2.1),"9a9484",true,false,spin,target.Finish.STONE)
		target._box(court+UP*(2.8+tall),Vector3(2.7,1.2,2.7),"6b4a36",false,false,spin,target.Finish.STEEL)
	else:
		# Leaning frames meet above the plinth.
		for i in 3:
			var n := Vector3.RIGHT.rotated(UP,i*TAU/3.+.4)
			target._span(court+n*2.1+UP*2.2,court-n*2.4+UP*tall*(.72+i*.14),1.1,.9,"7a4d34",false,target.Finish.STEEL)
	for i in 12:
		var n := Vector3.RIGHT.rotated(UP,(i+.5)*TAU/12.)
		var p := court+n*26.5
		if i%3==1: continue
		if near: target._box(p+UP*.42,Vector3(3.4,.72,3.4),"74776f",true,false,Basis(UP,-(i+.5)*TAU/12.),target.Finish.STONE)
		_tree(target,p+UP*.6,8.+rng.randf()*4.,near)
	if not near: return
	for i in 8:
		var n := Vector3.RIGHT.rotated(UP,i*TAU/8.+.13)
		var b := Basis(UP,-i*TAU/8.-.13+PI*.5)
		target._box(court+n*13.6+UP*.45,Vector3(3.1,.13,.7),"7c5a3c",true,false,b,target.Finish.STEEL)
		for k: float in [-1.2,1.2]: target._box(court+n*13.6+b.x*k+UP*.2,Vector3(.16,.42,.6),"464b4b",false,false,b,target.Finish.STEEL)
	# Joints of the paving.
	for i in range(1,6):
		var t := i/6.
		target._span(a+dx*size.x*t+dz*15.+UP*.082,a+dx*size.x*t+dz*size.y+UP*.082,.22,.012,"6d6d65",false,target.Finish.STONE)
		target._span(a+dz*size.y*t+dx*15.+UP*.082,a+dz*size.y*t+dx*size.x+UP*.082,.22,.012,"6d6d65",false,target.Finish.STONE)


static func _tree(target, p: Vector3, h: float, solid: bool) -> void:
	target._box(p+UP*h*.3,Vector3(.07*h,h*.62,.07*h),"544238",solid)
	target._crown(Transform3D(Basis(UP,h*7.)*Basis.from_scale(Vector3(.62,.56,.6)*h),p+UP*h*.72))
