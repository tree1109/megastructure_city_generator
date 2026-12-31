extends RefCounted
## One deck's industrial exteriors, in plan-local metres. The hall entrance
## is the origin of each works, with the process yard behind it (-Z).
const City := preload("res://scripts/world/ring/city_blocks.gd")
const Yard := preload("res://scripts/world/ring/industrial_yard.gd")
const WALL := ["858c80","718187","92908a","928677","7a8385"]
const TANK := ["a8b4aa","bab5a1","829a99","a9afa7","666c69"]
const FRAME := "36454b"
const STEEL := "596970"
const PIPE := "bd6238"
const STRIPE := "d69448"
const UP := Vector3.UP
var parts: Array[Yard.Part] = []
var base: Transform3D


static func wall(site: City.Site) -> String:
	match site.kind:
		City.MARKET: return "b1a48e"
		City.CIVIC: return "a8aca4"
		City.WORKSHOP: return "8e8375"
		City.WAREHOUSE: return "687d8d"
		City.PLANT: return "59676b"
		City.GREENHOUSE: return "73928b"
	return WALL[site.variant]


static func vessel(site: City.Site, index: int) -> Yard.Part:
	var box := site.parts[index]
	var part := Yard.Part.new()
	part.frame = Transform3D(Basis.IDENTITY,box.get_center())
	part.size = box.size
	part.ink = STEEL if site.stack(index) else TANK[site.variant]
	part.round_body = true
	part.solid = true
	return part


func _piece(p: Vector3, size: Vector3, ink: String, finish := Yard.METAL, round_body := false, basis := Basis.IDENTITY, solid := false) -> void:
	var part := Yard.Part.new()
	part.frame = base*Transform3D(basis,p)
	part.size = size
	part.ink = ink
	part.finish = finish
	part.round_body = round_body
	part.solid = solid
	parts.append(part)


func _ring(p: Vector3, diameter: float, height: float, ink: String) -> void:
	_piece(p,Vector3(diameter,height,diameter),ink,Yard.METAL,true)


func _pipe(a: Vector3, b: Vector3, diameter: float, ink: String) -> void:
	var axis := (b-a).normalized()
	var side := Vector3.RIGHT if axis.x==0. else Vector3.BACK
	_piece((a+b)*.5,Vector3(diameter,a.distance_to(b)+.06,diameter),ink,Yard.PIPE,true,Basis(side,axis,side.cross(axis)))


func append(site: City.Site, near: bool, far: bool) -> void:
	var front := (site.tap-site.entry).normalized()
	base = Transform3D(Basis(UP.cross(front),UP,front),site.entry)
	var size := site.parts[0].size
	var w := absf(size.dot(base.basis.x))
	var d := absf(size.dot(front))
	var h := size.y
	if site.low_rise():
		if not far: _low_rise(site,w,d,h,near)
		return
	var outlets: Array[Vector3] = []
	for i in range(1,site.main_count):
		var body := vessel(site,i)
		parts.append(body)
		var foot := base.affine_inverse()*body.frame.origin-UP*body.size.y*.5
		var drum := body.size.x
		var top := body.size.y
		var stack := site.stack(i)
		_ring(foot+UP*(top-3.5),drum+.25,3.2,PIPE if stack or site.variant%2==0 else STRIPE)
		if far: continue
		if not stack and site.variant<3:
			outlets.append(foot-Vector3.BACK*(drum*.5))
		_ring(foot+UP*(top-.45),drum+.68,.9,FRAME)
		_ring(foot+UP*(top+.02),drum*.76,.1,"242c30" if stack else STEEL)
		_ring(foot+UP*.85,drum+.6,1.7,FRAME)
		if stack: _ring(foot+UP*(top-10.),drum+.25,3.2,PIPE)
		if near:
			for y in range(7,int(top)-5,7): _ring(foot+UP*y,drum+.32,.36,STEEL)
			var riser := foot+Vector3(drum*.5+.42,0,0)
			_pipe(riser+UP*1.5,riser+UP*(top-1.),.73,STRIPE)
			_pipe(riser+UP*(top-1.),riser+UP*(top-1.)-Vector3.RIGHT*1.1,.73,STRIPE)
			_pipe(riser+UP*1.5,riser+UP*1.5-Vector3.RIGHT*1.1,.73,STRIPE)
		# A flue or process pipe joins each vessel to the header on the rear wall.
		_pipe(Vector3(foot.x,h*.54,-d),foot+Vector3(0,h*.54,drum*.5),2.2,PIPE)
	if far: return
	if outlets.size()>1: _manifold(outlets,near)
	_header(w,h,d,near)
	_roof(w,h,d,site.variant,near,site.services)
	_front(w,h,near,site.frontage & City.FREIGHT)


func _manifold(outlets: Array[Vector3], near: bool) -> void:
	# The outer 2.5 m of the yard carries the elevated return line.
	var lift := Vector3(0,8.,-1.36)
	_pipe(outlets.front()+lift,outlets.back()+lift,1.45,PIPE)
	for outlet in outlets:
		var joint := outlet+lift
		var intake := outlet+UP*16.
		_pipe(joint,joint+UP*8.,1.45,PIPE)
		_pipe(joint+UP*8.,intake+Vector3.BACK*.4,1.45,PIPE)
		if near:
			_ring(joint+UP*4.,1.88,.58,FRAME)
			_piece(joint+Vector3(0,-.91,.74),Vector3(1.2,.52,2.66),STEEL)
			_piece(joint+Vector3(0,-1.6,1.39),Vector3(1.2,1.6,.65),STEEL)


func _header(w: float, h: float, d: float, near: bool) -> void:
	var y := h*.54
	var z := -d-1.05
	for k: int in [-1,1]:
		var x := k*(w*.5-3.)
		_pipe(Vector3(x,y,z),Vector3(x,h+1.,z),1.95,PIPE)
		_pipe(Vector3(x,h+1.,z),Vector3(x,h+1.,-d*.48),1.95,PIPE)
		_piece(Vector3(x,h+1.6,-d*.44),Vector3(4,3.2,6),STEEL,Yard.METAL,false,Basis.IDENTITY,true)
		if near:
			for j in 5:
				_piece(Vector3(x,h+.65+j*.48,-d*.44+3.),Vector3(3.4,.19,.35),FRAME)
	_pipe(Vector3(3.-w*.5,y,z),Vector3(w*.5-3.,y,z),1.95,PIPE)
	if near:
		for x in range(6,int(w)-3,8):
			_piece(Vector3(x-w*.5,y-1.,z),Vector3(.48,.48,2.45),FRAME)


func _roof(w: float, h: float, d: float, variant: int, near: bool, services: int) -> void:
	# Alternating bands of industrial roof lights and sloped metal covers.
	var count := 2 if variant in [1,4] else 3
	var span := w-14.
	var pitch := (d-14.)/count
	for j in count:
		var z := -2.-pitch*(j+.5)
		_piece(Vector3(0,h+1.1,z),Vector3(span,2.2,pitch-.9),FRAME,Yard.METAL,false,Basis.IDENTITY,true)
		_piece(Vector3(0,h+2.3,z),Vector3(span+.6,.48,pitch-.45),STEEL,Yard.METAL,false,Basis(Vector3.RIGHT,-atan(1.45/pitch)))
		_piece(Vector3(0,h+1.42,z+pitch*.5-.42),Vector3(span-.4,1.44,.16),"7a9a9c",Yard.GLASS)
		if near:
			for x in range(4,int(span),5):
				_piece(Vector3(x-span*.5,h+1.42,z+pitch*.5-.27),Vector3(.16,1.9,.22),FRAME)
	# Fan housings on the rear plant deck. De-energised equipment stays in place.
	var n := 3 if services & City.POWER else 1
	for i in n:
		var p := Vector3((i-(n-1)*.5)*14.,h,-d+7.)
		_piece(p+UP*1.9,Vector3(12,3.8,10),"687b79",Yard.METAL,false,Basis.IDENTITY,true)
		_ring(p+UP*4.,8.,1.1,FRAME)
		_ring(p+UP*4.55,6.7,.2,"1f3031")
		if near:
			_ring(p+UP*4.9,2.1,.8,"929889")
			for j in 4:
				_piece(p+UP*4.7,Vector3(6.6,.14,.52),STEEL,Yard.METAL,false,Basis(UP,j*PI*.25))
		if services & City.WATER:
			_pipe(p+Vector3(0,2.6,-4.8),p+Vector3(0,2.6,-7.7),1.1,"70989c")
			_pipe(p+Vector3(0,2.6,-7.7),p+Vector3(0,-h*.46,-7.7),1.1,"70989c")


# Front faces +Z. Leave the central eight metres clear for the playable
# entrance and the landings of overhead links. Roof fittings stay below 3 m.
func _low_rise(site: City.Site, w: float, d: float, h: float, near: bool) -> void:
	var use := site.kind
	var colors := ["995844","427571","ab824e","606c83","80544d"]
	for side: int in [-1,1]:
		var x := w*.26*side
		var span := w*.5-6.
		match use:
			City.MARKET, City.CIVIC:
				var shops := 3 if use==City.MARKET else 1
				var width := span/shops
				for j in shops:
					var shop := x+width*(j+.5-shops*.5)
					var trim: String = colors[(site.variant+j+side+1)%5] if shops>1 else "457974"
					_piece(Vector3(shop,2.1,.11),Vector3(width-.52,3.68,.3),"32474b",Yard.GLASS)
					_piece(Vector3(shop,4.34,1.28),Vector3(width-.14,.46,2.74),trim,Yard.METAL,false,Basis(Vector3.RIGHT,.14))
					if near:
						_piece(Vector3(shop,3.99,2.55),Vector3(width-.15,.52,.14),trim)
						_piece(Vector3(shop-width*.35,5.4,.9),Vector3(.35,1.75,1.65),"d8c698")
						_piece(Vector3(shop,2.,.31),Vector3(.18,3.88,.24),FRAME)
				for y in range(9,int(h),6):
					_piece(Vector3(x,y,.1),Vector3(span,2.7,.27),"3c5359",Yard.GLASS)
					_piece(Vector3(x,y-1.46,.36),Vector3(span+.5,.27,.96),"c3b8a6")
				if use==City.CIVIC:
					for j in 4:
						_piece(Vector3(x+(j-1.5)*span*.26,2.,2.1),Vector3(.85,4.,.85),"c7c4b4")
			City.WORKSHOP, City.WAREHOUSE:
				var freight := use==City.WAREHOUSE
				var bays := 3 if freight else 2
				var width := span/bays
				var gate := 5. if freight else 6.8
				var stripe := "c3c4b8" if freight else "bb6634"
				_piece(Vector3(x,gate+.7,1.6),Vector3(span+1.,.68,3.5),stripe)
				_piece(Vector3(x,h-2.25,.1),Vector3(span,1.68,.35),FRAME,Yard.GLASS)
				for j in bays:
					var door := x+width*(j+.5-bays*.5)
					_piece(Vector3(door,gate*.5,.12),Vector3(width-1.6,gate,.29),"374348",Yard.SHUTTER)
					if not near: continue
					_piece(Vector3(door,gate*.73,.31),Vector3(width-2.,.86,.14),"192930",Yard.GLASS)
					for k in [-1,1]:
						_piece(Vector3(door+k*(width*.5-.6),gate*.5,.26),Vector3(.52,gate,.7),STRIPE if not freight else FRAME)
				_piece(Vector3(side*w*.5,h*.7,-d*.5),Vector3(.34,h*.09,d),stripe)
				_piece(Vector3(x,h*.7,-d),Vector3(span,h*.09,.34),stripe)
			City.PLANT:
				for j in 3:
					var duct := Vector3(x,h+1.+.65*j,-d*(.3+.16*j))
					_pipe(duct,duct-Vector3.RIGHT*x,1.1,STEEL if j else PIPE)
					_pipe(duct,duct-UP*2.7,1.1,STEEL)
					_piece(Vector3(x,3.+j*2.,.24),Vector3(span,1.64,.6),FRAME,Yard.SHUTTER)
			City.GREENHOUSE:
				_piece(Vector3(x,h*.52,.12),Vector3(span,h*.8,.35),"557e7a",Yard.GLASS)
				if near:
					for j in 6:
						_piece(Vector3(x+span*(j-2.5)/6.,h*.52,.31),Vector3(.28,h*.8,.26),"a5b9a2")
	if use in [City.WORKSHOP,City.WAREHOUSE,City.GREENHOUSE]:
		var glass := use==City.GREENHOUSE
		var rows := 6 if glass else 3
		var step := d/rows
		for j in rows:
			var z := -step*(j+.5)
			var depth := step-.48 if glass else 3.6
			_piece(Vector3(0,h+.55,z),Vector3(w-3.,1.1,depth),FRAME)
			_piece(Vector3(0,h+1.34,z),Vector3(w-3.,.52,depth),"92b6b0" if glass else "a3b3b3",Yard.GLASS,false,Basis(Vector3.RIGHT,.12))


func _front(w: float, h: float, near: bool, freight: bool) -> void:
	# Keep the centre clear for the player door and upper bridge thresholds.
	for k: int in [-1,1]:
		var x := w*.26*k
		var span := 13. if freight else 9.
		_piece(Vector3(x,4.,.14),Vector3(span,8.,.32),"34454a",Yard.SHUTTER)
		_piece(Vector3(x,8.42,.91),Vector3(span+2.,.72,2.4),PIPE)
		_piece(Vector3(x,h-3.,.15),Vector3(w*.38,2.85,.34),"30454a",Yard.GLASS)
		if not near: continue
		for i in [-1,1]:
			_piece(Vector3(x+i*(span*.5+.33),4.,.3),Vector3(.66,8.,.75),STRIPE)
		for i in range(-3,4):
			_piece(Vector3(x+i*w*.05,h-3.,.39),Vector3(.22,2.9,.26),STEEL)
		for offset in [5.,w*.5-1.]:
			_piece(Vector3(k*offset,h*.5,.24),Vector3(1.3,h,.64),FRAME)

