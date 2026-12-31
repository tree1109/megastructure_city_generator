extends RefCounted
## Draws what is left where a park gave way, see park_wounds.gd: the open deck
## round a hole, the ends of a torn retaining wall, roots and drains hanging
## out of the soil. It works through the ParkView of the bay.
const Wounds := preload("res://scripts/world/ring/park_wounds.gd")
const Section := preload("res://scripts/world/ring/deck_section.gd")
const UP := Vector3.UP
const BACK := 9. # Depth of the rooms round a hole.
const ROOT := "4a3826"
const PIPE := "7b8076"


static func draw(view, w: Dictionary) -> void:
	if w.kind==Wounds.SINK: return
	if w.kind==Wounds.HOLE: _shaft(view,w)
	else: _stubs(view,w)
	_lip(view,w)
	if view.far: return
	_blocks(view,w)
	if view.near: _threads(view,w)


# Which way is out of the hole, or into the deck behind a torn rim.
static func _back(w: Dictionary, i: int) -> Vector2:
	var line: PackedVector2Array = w.line
	if w.kind==Wounds.HOLE: return (line[i]-w.at).normalized()
	return (line[0]-w.ring[-1]).normalized()


static func _wall(view, a: Vector2, b: Vector2, high: float, low: float, facing: Vector2, ink: Color) -> void:
	var p: Vector3 = view.at(a,high)
	var q: Vector3 = view.at(b,high)
	var down := UP*(high-low)
	# The visible side of a triangle is where (c-a)x(b-a) points.
	if (q-down-p).cross(p-down-p).dot(Vector3(facing.x,0,facing.y))>0.: view.quad(p,p-down,q-down,q,ink)
	else: view.quad(p,q,q-down,p-down,ink)


static func _flat(view, a: Vector2, b: Vector2, c: Vector2, d: Vector2, y: float, up: bool, ink: Color) -> void:
	var flip := (b-a).cross(c-a)>0.
	if flip==up: view.quad(view.at(a,y),view.at(b,y),view.at(c,y),view.at(d,y),ink)
	else: view.quad(view.at(a,y),view.at(d,y),view.at(c,y),view.at(b,y),ink)


# The last of the soil on the broken edge of the slab.
static func _lip(view, w: Dictionary) -> void:
	var line: PackedVector2Array = w.line
	var ink := Color(Color("4a3726"),view.host.weather.a)
	for i in line.size() if w.kind==Wounds.HOLE else line.size()-1:
		var j := (i+1)%line.size()
		_wall(view,line[i],line[j],Wounds.FLOOR+.55,Wounds.FLOOR,-_back(w,i),ink)


# A look into every storey of the deck, down to the one below.
static func _shaft(view, w: Dictionary) -> void:
	var line: PackedVector2Array = w.line
	var n := line.size()
	var skin := Color(Color(Section.CONCRETE),view.host.weather.a)
	var inner := Color(Color(Section.INNER),view.host.weather.a)
	var dark := Color(Color(Section.BACK),view.host.weather.a)
	var wide := PackedVector2Array()
	var ragged := PackedVector2Array()
	for i in n:
		var o := _back(w,i)
		wide.append(line[i]+o*BACK)
		ragged.append(line[i]+o*lerpf(.6,4.6,Wounds.roll(w.salt,i+300)))
	var top := -Section.SOIL
	var sole := -Section.SOLE
	for i in n:
		var j := (i+1)%n
		var facing := -(_back(w,i)+_back(w,j)).normalized()
		_wall(view,line[i],line[j],Wounds.FLOOR,top,facing,skin)
		_wall(view,line[i],line[j],sole,-Section.DEPTH,facing,skin)
		_flat(view,line[i],line[j],wide[j],wide[i],top,false,inner)
		_flat(view,line[i],line[j],wide[j],wide[i],sole,true,inner)
		_wall(view,wide[i],wide[j],top,sole,facing,dark)
		var y: float = -Section.FLOORS[1]
		_flat(view,ragged[i],ragged[j],wide[j],wide[i],y,true,inner)
		_flat(view,ragged[i],ragged[j],wide[j],wide[i],y-Section.THICK,false,inner)
		_wall(view,ragged[i],ragged[j],y,y-Section.THICK,facing,skin)
		if view.far: continue
		# Frames of the box deck stand behind the edge, some of them bent.
		if i%2: continue
		var o := _back(w,i)
		var p: Vector2 = line[i]+o*6.2
		var lean := o*lerpf(-2.6,.4,Wounds.roll(w.salt,i+330)) if Wounds.roll(w.salt,i+331)<.4 else Vector2.ZERO
		view.beam(view.at(p,y),view.at(p+lean,top),.7,.7,Section.STEEL,true,1)
		view.beam(view.at(p,sole),view.at(p,y-Section.THICK),.8,.8,Section.STEEL,true,1)
		view.beam(view.at(wide[i],top-.6),view.at(line[i]+o*.3,top-.6),.5,1.,Section.STEEL,false,1)
	if view.far: return
	# Plates of the smooth underside, bent down round the edge.
	for i in range(1,n,3):
		var o := _back(w,i)
		var size := Vector3(lerpf(4.5,8.,Wounds.roll(w.salt,i+380)),.35,lerpf(3.,5.5,Wounds.roll(w.salt,i+390)))
		var drop := lerpf(.35,1.,Wounds.roll(w.salt,i+395))
		var turn := Basis.looking_at(Vector3(o.x,0,o.y),UP)*Basis(Vector3.RIGHT,-drop)
		view.box(view.at(line[i]+o*.4,-Section.DEPTH+.1)+turn.z*size.z*.5,size,"7b7e74",turn,false)
	# Mains that ran across, sheared off on both sides.
	var turn := Wounds.roll(w.salt,350)*TAU
	for k in 3:
		var d := Vector2.from_angle(turn+k*.09)
		var side := Vector2(-d.y,d.x)*(k*3.4-3.)
		var y: float = [-18.4,-20.6,-29.6][k]
		var size: float = [1.5,.7,2.2][k]
		for way: float in [-1.,1.]:
			var far_end: Vector2 = w.at+side+d*way*60.
			var hit := Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([w.at+side,far_end]),wide)
			var edge := Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([w.at+side,far_end]),line)
			if hit.is_empty() or edge.is_empty(): continue
			var tip: Vector2 = edge[0][-1]-d*way*lerpf(-2.,3.5,Wounds.roll(w.salt,k*2+int(way>0.)+360))
			view.tube(view.at(hit[0][-1],y),view.at(tip,y-lerpf(0.,1.4,Wounds.roll(w.salt,k+370))),size*.5,[Section.RUST,Section.PALE,Section.WATER][k])


# Where the rim broke, the wall that held the soil shows its section.
static func _stubs(view, w: Dictionary) -> void:
	var line: PackedVector2Array = w.line
	var along := (line[-1]-line[0]).normalized()
	var inward := _back(w,0)
	var turn := Basis(Vector3(along.x,0,along.y),UP,Vector3(along.x,0,along.y).cross(UP))
	for end in 2:
		var p := line[-1] if end else line[0]
		var out := along if end else -along
		var long: float = w.reach*1.25
		var middle: Vector2 = p+out*long*.5+inward*.62
		view.box(view.at(middle,Wounds.FLOOR*.5-.02),Vector3(long,-Wounds.FLOOR-.04,1.2),"7d827e",turn)
		# It broke off in steps, along the joints of the pour.
		for n in 4:
			var high := lerpf(1.6,3.4,Wounds.roll(w.salt,n+end*8+400))
			var jut := lerpf(.4,3.4,Wounds.roll(w.salt,n+end*8+404))*(.35+.65*(3-n)/3.)
			var y := Wounds.FLOOR+1.75+n*3.4
			view.box(view.at(p-out*jut*.5+inward*.62,y),Vector3(jut,high,1.16),"747976",turn)
			if view.near: for k in 3:
				var q: Vector2 = p-out*jut+inward*(.3+.3*k)
				var tip: Vector2 = q-out*lerpf(.6,1.7,Wounds.roll(w.salt,n*3+k+end*16+420))
				view.beam(view.at(q,y+k*.4-.4),view.at(tip,y+k*.4-.4-lerpf(0.,.8,Wounds.roll(w.salt,n+k+440))),.07,.07,view.RUST,false,1)


# Pieces of kerb, wall and slab that stopped on the slope.
static func _blocks(view, w: Dictionary) -> void:
	for n in 9 if view.near else 5:
		var i := int(Wounds.roll(w.salt,n+500)*(w.line.size()-.01))
		var o := _back(w,i)
		var p: Vector2 = w.line[i]+o*lerpf(2.6,w.reach*.72,Wounds.roll(w.salt,n+520))
		if w.kind==Wounds.BITE and (i==0 or i==w.line.size()-1) or not view._mine(p): continue
		var size := Vector3(lerpf(1.,4.2,Wounds.roll(w.salt,n+540)),lerpf(.5,1.1,Wounds.roll(w.salt,n+560)),lerpf(.8,2.6,Wounds.roll(w.salt,n+580)))
		var b := Basis.from_euler(Vector3((Wounds.roll(w.salt,n+600)-.5)*1.1,Wounds.roll(w.salt,n+620)*TAU,(Wounds.roll(w.salt,n+640)-.5)*.9))
		view.box(view.at(p,view.ground.height(p)+.1),size,["5d5f59","4f524e","686a63"][n%3],b)


# Roots along the fresh edge of the soil, and a drain that ran under the lawn.
static func _threads(view, w: Dictionary) -> void:
	for n in 30:
		var i := int(Wounds.roll(w.salt,n+700)*(w.line.size()-1.01))
		if w.kind==Wounds.BITE and i==0: continue
		var from: Vector2 = w.line[i].lerp(w.line[i+1],Wounds.roll(w.salt,n+740))
		var o := _back(w,i)
		var p: Vector2 = from
		while Wounds.share(w,p)<1.03: p += o
		if not view._mine(p) or view.ground.read(view.ground.d,p)<1.: continue
		var y: float = view.ground.height(p)-.35-Wounds.roll(w.salt,n+780)*.6
		var knee: Vector2 = p-o*lerpf(.5,1.1,Wounds.roll(w.salt,n+820))
		var fall := lerpf(.3,.9,Wounds.roll(w.salt,n+860))
		var tip := knee-o*.3+Vector2(-o.y,o.x)*(Wounds.roll(w.salt,n+900)-.5)*1.2
		var thick := lerpf(.02,.07,Wounds.roll(w.salt,n+940))
		view.tube(view.at(p,y),view.at(knee,y-.15),thick,ROOT)
		view.tube(view.at(knee,y-.15),view.at(tip,y-.15-fall),thick*.6,ROOT)
	var i := int(lerpf(1.,w.line.size()-2.,Wounds.roll(w.salt,980)))
	var o := _back(w,i)
	var p: Vector2 = w.line[i]+o*w.reach*.8
	if not view._mine(p): return
	var y: float = view.ground.height(p)+.3
	if y>-.8: return
	view.tube(view.at(p+o*5.,y+.25),view.at(p-o*2.4,y),.32,PIPE)
