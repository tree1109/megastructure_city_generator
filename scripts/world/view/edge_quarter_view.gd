extends RefCounted
## Buildings and open-air uses of a cut bay. `bodies` is the outline shared by
## the skyline and the middle distance, `draw` adds the details close by.
const Quarter := preload("res://scripts/world/ring/edge_quarter.gd")
const Street := preload("res://scripts/world/view/street_infill_view.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Facade := preload("res://scripts/world/ring/facade.gd")
const UP := Vector3.UP
const STEEL := "71675c"
const RUST := "96563f"
const GLASS := "8fa6a0"
const LEAF := "5d7040"
const SOIL := "5b4f3f"
const CRATE := ["8a5a3c","5f7276","a08a5a","6b6f66","7d4f43"]

class Body:
	var t: Transform3D
	var ink: String
	var solid := true
	var facade: Facade


static func _body(list: Array[Body],lot: Quarter.Lot,at: Vector3,size: Vector3,ink: String,solid := true) -> void:
	var body := Body.new()
	body.t = Transform3D(lot.frame.basis*Basis.from_scale(size),lot.frame*at)
	body.ink = ink
	body.solid = solid
	list.append(body)


# Masses readable from another megastructure. Stalls are too small for that.
static func bodies(lot: Quarter.Lot) -> Array[Body]:
	var list: Array[Body] = []
	var s := lot.size
	var ink: String = Street.CONCRETE[lot.variant]
	match lot.kind:
		Quarter.HOUSE,Quarter.SCHOOL:
			_body(list,lot,UP*s.y*.5,s,ink)
			list[0].facade = Facade.school(s) if lot.kind==Quarter.SCHOOL else Street.facade(s,lot.style)
		Quarter.GREENHOUSE: _body(list,lot,UP*1.7,Vector3(s.x,3.4,s.z),GLASS)
		Quarter.BED: _body(list,lot,UP*.35,Vector3(s.x-1.6,.7,s.z),LEAF)
		Quarter.STACK: _body(list,lot,UP*1.3,Vector3(s.x*.8,2.6,s.z*.8),CRATE[lot.variant])
		Quarter.PAD: _body(list,lot,UP*s.y*.5,s,"6f7777")
		Quarter.LOOKOUT: _body(list,lot,UP*.6,Vector3(s.x,1.2,s.z),ink)
		Quarter.MAST: _body(list,lot,UP*s.y*.5,Vector3(1.6,s.y,1.6),STEEL)
		Quarter.TANK:
			_body(list,lot,UP*(s.y-4.),Vector3(9,8,9),RUST)
			_body(list,lot,UP*(s.y-8.)*.5,Vector3(3,s.y-8.,3),STEEL)
		Quarter.FRAME:
			for j in lot.floors: _body(list,lot,UP*((j+1)*Quarter.STOREY-.25),Vector3(s.x,.5,s.z),ink)
			for i in 4: _body(list,lot,Vector3((i&1)-.5,0,(i>>1)-.5)*(s-Vector3(1.4,0,1.4))+UP*(s.y+2.)*.5,Vector3(.9,s.y+2.,.9),ink)
		Quarter.CRANE:
			_body(list,lot,UP*s.y*.5,Vector3(2.4,s.y,2.4),RUST)
			_body(list,lot,Vector3(0,s.y-6.,_reach(lot)*.5-6.),Vector3(1.8,2.,_reach(lot)+12.),RUST,false)
			_body(list,lot,Vector3(0,s.y-8.,-10),Vector3(3.6,4.,3.6),"6b7075",false)
	return list


static func _reach(lot: Quarter.Lot) -> float:
	return lot.size.y*.62


# Back streets and stalls, which the skyline leaves out.
static func furnish(target, plan: Quarter) -> void:
	if not plan.lanes.is_empty():
		var carpet := Paving.new(plan.key.y,target.weather)
		carpet.lanes(Paving.Lanes.quarter(plan),plan.frame())
		carpet.install(target)
	for lot in plan.lots:
		if lot.kind==Quarter.STALL: _details(target,lot,target.detail==target.Detail.NEAR)


# Up close the houses belong to the streets, which outlast a door that opens.
static func settle(street, plan: Quarter, form: Quarter.Terrace) -> void:
	for lot in plan.lots:
		if lot.kind==Quarter.HOUSE: Street.building(street,lot.frame.origin,lot.frame.basis,lot.size,lot.style,lot.floors,lot.variant,plan.home(lot,form))


static func draw(target, plan: Quarter, settled := false) -> void:
	var near: bool = target.detail==target.Detail.NEAR
	for lot in plan.lots:
		if lot.kind==Quarter.STALL: continue
		if near and lot.kind==Quarter.HOUSE:
			if not settled: Street.building(target,lot.frame.origin,lot.frame.basis,lot.size,lot.style,lot.floors,lot.variant)
			continue
		for body in bodies(lot):
			var metal := body.ink in [STEEL,RUST]
			var finish: int = target.Finish.STEEL if metal else (target.Finish.WINDOW if body.ink==GLASS else target.Finish.STONE)
			if body.facade: finish = target.Finish.FACADE
			target._box(body.t.origin,body.t.basis.get_scale().abs(),body.ink,body.solid,false,body.t.basis.orthonormalized(),finish,body.facade)
		if lot.kind==Quarter.HOUSE:
			Street.Trim.draw(target,lot.frame.origin,lot.frame.basis,Street.roof_bodies(lot.size,lot.style,lot.variant))
		if near:
			var first: int = target.surfaces.size()
			_details(target,lot,near)
			target.close_from(first)


static func _part(target, lot: Quarter.Lot, at: Vector3, size: Vector3, ink: String, finish: int, solid := false, turn := Basis.IDENTITY) -> void:
	target._box(lot.frame*at,size,ink,solid,false,lot.frame.basis*turn,finish)


static func _details(target, lot: Quarter.Lot, near: bool) -> void:
	var s := lot.size
	var f = target.Finish
	var trim: String = Street.TRIM[lot.variant]
	match lot.kind:
		Quarter.STALL:
			_part(target,lot,UP*2.5,Vector3(s.x,.16,s.z),trim,f.STEEL,false,Basis(Vector3.RIGHT,.12))
			if not near: return
			_part(target,lot,Vector3(0,.5,s.z*.24),Vector3(s.x*.86,1.,.9),"7c6a4e",f.STEEL,true)
			_part(target,lot,Vector3(0,1.2,-s.z*.4),Vector3(s.x*.9,2.4,.12),"6d6f66",f.SHUTTER,true)
			for k: float in [-1.,1.]: _part(target,lot,Vector3(k*(s.x*.5-.15),1.15,s.z*.42),Vector3(.12,2.3,.12),STEEL,f.STEEL)
			if lot.variant<3: _part(target,lot,Vector3(-.6,1.15,s.z*.24),Vector3(1.3,.3,.7),CRATE[lot.variant],f.STEEL)
		Quarter.SCHOOL:
			for j in lot.size.y/Quarter.STOREY:
				_part(target,lot,Vector3(0,(j+1)*Quarter.STOREY-.2,s.z*.5+1.),Vector3(s.x,.3,2.),"6f7976",f.STONE)
			_part(target,lot,Vector3(0,1.4,s.z*.5+.1),Vector3(4.4,2.8,.2),trim,f.SHUTTER)
			_part(target,lot,Vector3(0,4.,s.z*.5+1.2),Vector3(7.,.35,2.4),trim,f.STEEL)
			_part(target,lot,UP*(s.y+1.4),Vector3(5,2.8,5),"6b7578",f.STEEL,true)
			_part(target,lot,Vector3(s.x*.5-3.,5.,s.z*.5+1.4),Vector3(.14,10,.14),STEEL,f.STEEL)
		Quarter.GREENHOUSE:
			for k: float in [-1.,1.]:
				_part(target,lot,Vector3(k*s.x*.25,4.1,0),Vector3(s.x*.545,.14,s.z),GLASS,f.WINDOW,false,Basis(Vector3.BACK,-k*.4))
				_part(target,lot,Vector3(k*s.x*.5,.5,0),Vector3(.3,1.,s.z+.2),"7f7a6e",f.STONE)
			for i in range(0,int(s.z)+1,4):
				for k: float in [-1.,1.]: _part(target,lot,Vector3(k*(s.x*.5+.02),1.7,i-s.z*.5),Vector3(.18,3.4,.18),STEEL,f.STEEL)
			_part(target,lot,Vector3(0,1.3,s.z*.5+.05),Vector3(2.4,2.6,.14),"4a5553",f.STEEL)
		Quarter.BED:
			for k: float in [-1.,1.]: _part(target,lot,Vector3(k*(s.x-1.4)*.5,.4,0),Vector3(.26,.8,s.z+.2),"807a6c",f.STONE)
			for i in range(1,int(s.z/1.7)):
				_part(target,lot,Vector3(0,.95,i*1.7-s.z*.5),Vector3(s.x-2.4,.5,.75),"647a45" if (i+lot.variant)%3 else "7d7a45",f.STONE)
		Quarter.STACK:
			_part(target,lot,Vector3(-s.x*.12,3.5,0),Vector3(s.x*.5,1.8,s.z*.7),CRATE[(lot.variant+2)%5],f.STEEL,true)
			for i in 4: _part(target,lot,Vector3(s.x*.43+i%2*.35,.3+(i>>1)*.4,0),Vector3(.32,.32,s.z*.94),STEEL,f.STEEL)
		Quarter.PAD:
			for i in 12:
				var a := i*TAU/12.
				var r := s.x*.36
				_part(target,lot,Vector3(sin(a)*r,s.y+.02,cos(a)*r),Vector3(r*.4,.03,.5),"d0bd7b",f.PAINT,false,Basis(UP,a))
			for k: float in [-1.,1.]: _part(target,lot,Vector3(k*2.2,s.y+.02,0),Vector3(.8,.03,6.),"d0bd7b",f.PAINT)
			_part(target,lot,UP*(s.y+.02),Vector3(4.,.03,.8),"d0bd7b",f.PAINT)
			_ramp(target,lot,s.y)
		Quarter.LOOKOUT:
			_ramp(target,lot,1.2)
			for k: float in [-1.,1.]: _rail(target,lot,Vector3(k*(s.x*.5-.2),1.2,-s.z*.5),Vector3(k*(s.x*.5-.2),1.2,s.z*.5))
			_rail(target,lot,Vector3(-s.x*.5,1.2,s.z*.5-.2),Vector3(s.x*.5,1.2,s.z*.5-.2))
			for k: float in [-1.,0.,1.]: _part(target,lot,Vector3(k*s.x*.3,1.45,s.z*.24),Vector3(3.2,.5,.8),"7c6a4e",f.STEEL,true)
			_part(target,lot,Vector3(s.x*.3,2.,s.z*.42),Vector3(.5,1.6,.5),trim,f.STEEL,true)
		Quarter.TANK:
			for i in 4: _part(target,lot,Vector3((i&1)*8.-4.,(s.y-8.)*.5,(i>>1)*8.-4.),Vector3(.6,s.y-8.,.6),STEEL,f.STEEL,true)
			_part(target,lot,UP*(s.y+.2),Vector3(9.8,.4,9.8),"5a6262",f.STEEL)
		Quarter.MAST:
			for i in range(8,int(s.y),9):
				_part(target,lot,UP*i,Vector3(5.*(1.-i/s.y)+1.8,.22,.22),STEEL,f.STEEL)
				_part(target,lot,UP*i,Vector3(.22,.22,5.*(1.-i/s.y)+1.8),STEEL,f.STEEL)
			_part(target,lot,Vector3(0,s.y*.72,1.3),Vector3(3.4,3.4,.5),"b0b2a8",f.STEEL,false,Basis(Vector3.RIGHT,-.3))
			_part(target,lot,UP*1.4,Vector3(s.x,2.8,s.z*.6),"6d6f66",f.STEEL,true)
		Quarter.FRAME:
			var bays := maxi(2,roundi(s.x/9.))
			for i in bays+1:
				for k: float in [-1.,1.]: _part(target,lot,Vector3((float(i)/bays-.5)*(s.x-1.4),s.y*.5+.8,k*(s.z-1.4)*.5),Vector3(.8,s.y+1.6,.8),"8b8a83",f.STONE,true)
			for k: float in [-1.,1.]: _part(target,lot,Vector3((lot.variant%3-1)*s.x*.25,1.9,k*(s.z*.5-1.)),Vector3(s.x*.3,3.2,.3),"8a8174",f.STONE,true)
			# Scaffold along one side, tied back to the end columns.
			for i in 5: _part(target,lot,Vector3(s.x*.5+.9,i*s.y/5.+1.,0),Vector3(.12,.12,s.z),RUST,f.STEEL)
			for k: float in [-1.,0.,1.]: _part(target,lot,Vector3(s.x*.5+.9,s.y*.4+.8,k*(s.z-1.4)*.5),Vector3(.12,s.y*.8+1.6,.12),RUST,f.STEEL)
			for i in 5:
				for k: float in [-1.,1.]: _part(target,lot,Vector3(s.x*.5+.3,i*s.y/5.+1.,k*(s.z-1.4)*.5),Vector3(1.3,.12,.12),RUST,f.STEEL)
		Quarter.CRANE:
			_part(target,lot,UP*.6,Vector3(s.x*.8,1.2,s.z*.8),"858a86",f.STONE,true)
			_part(target,lot,Vector3(1.9,s.y-8.6,1.6),Vector3(1.8,2.4,2.4),"b08a3c",f.STEEL)
			var hook := _reach(lot)*.7
			_part(target,lot,Vector3(0,s.y*.7-.4,hook),Vector3(.12,s.y*.6-13.2,.12),"303634",f.STEEL)
			_part(target,lot,Vector3(0,s.y*.4+6.,hook),Vector3(4.,.5,1.2),STEEL,f.STEEL)


# Shallow enough to walk, on the side away from the drop.
static func _ramp(target, lot: Quarter.Lot, rise: float) -> void:
	var length := rise/tan(deg_to_rad(18.))
	var a := lot.frame*Vector3(0,-.12,-lot.size.z*.5-length)
	var b := lot.frame*Vector3(0,rise-.12,-lot.size.z*.5+.1)
	target._span(a,b,3.2,.24,"7b807b",true,target.Finish.STONE)


static func _rail(target, lot: Quarter.Lot, a: Vector3, b: Vector3) -> void:
	for h: float in [.55,1.05]: target._span(lot.frame*(a+UP*h),lot.frame*(b+UP*h),.08,.08,"604d40",h>1.)
	for i in 6: target._box(lot.frame*(a.lerp(b,i/5.)+UP*.52),Vector3(.09,1.05,.09),"414449",false,false,lot.frame.basis,target.Finish.STEEL)
