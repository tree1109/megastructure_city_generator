extends RefCounted
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Life := preload("res://scripts/world/ring/street_life.gd")
const Props := preload("res://scripts/world/view/street_props.gd")
const Facade := preload("res://scripts/world/ring/facade.gd")
const Trim := preload("res://scripts/world/view/house_trim.gd")
const UP := Vector3.UP
const CONCRETE := ["989d98","b3a18e","858d8c","a9a699","737e82"]
const TRIM := ["96563f","a17948","416966","526372","7d7158"]
const LEAF := "5f7673" # Door of a house that can be entered.
const SOFFIT := 3.12 # Lowest beam over the covered walk of an arcade.


static func draw(target, layout: Plan, near: bool) -> void:
	if near and layout.density>0.:
		var first: int = target.surfaces.size()
		Props.draw(target,Life.new(layout,target.layout,target.present))
		_crossings(target,layout)
		target.close_from(first)
	for unit in layout.blocks:
		var box := unit.box
		var ink: String = CONCRETE[unit.variant]
		if unit.style in [Plan.SHED,Plan.GARAGE,Plan.DEPOT]: ink = _shed_color(unit.style)
		var front := unit.front
		var b := Basis(UP.cross(front),UP,front)
		var size := Vector3(absf(box.size.dot(b.x)),box.size.y,absf(box.size.dot(front)))
		if not near:
			var wall := facade(size,unit.style)
			target._box(box.get_center(),size,ink,false,false,b,target.Finish.FACADE if wall else target.Finish.STONE,wall)
			Trim.draw(target,box.get_center()-UP*box.size.y*.5,b,roof_bodies(size,unit.style,unit.variant))
			continue
		building(target,box.get_center()-UP*box.size.y*.5,b,size,unit.style,unit.floors,unit.variant,unit.home)


# Height of the gate of a shed, and where its shutters are: the middle of each
# one along the front, and its width.
static func gate(size: Vector3) -> float: return minf(5.6,size.y-.7)


static func bays(size: Vector3, style: int) -> PackedVector2Array:
	var count := 2 if style==Plan.DEPOT else 1
	var list := PackedVector2Array()
	for j in count: list.append(Vector2(size.x*((j+.5)/count-.5),size.x*.68/count))
	return list


# Sheds only have the lights in their gates.
static func facade(size: Vector3, style: int) -> Facade:
	if style in [Plan.SHED,Plan.GARAGE,Plan.DEPOT]: return null
	return Facade.shop(size,style==Plan.FLATS)


# Parts above the outline, for every distance that draws the block at all.
static func roof_bodies(size: Vector3, style: int, variant: int) -> Array[Trim.Part]:
	match style:
		Plan.SHED: return Trim.shed_bodies(size,_shed_color(style))
		Plan.GARAGE: return Trim.garage_bodies(size,_shed_color(style))
		Plan.DEPOT: return Trim.depot_bodies(size,_shed_color(style))
		Plan.FLATS: return Trim.flats_bodies(size,CONCRETE[variant],variant)
	return Trim.shop_bodies(size,CONCRETE[variant],variant)


static func _shed_color(style: int) -> String:
	if style==Plan.DEPOT: return "647787"
	if style==Plan.GARAGE: return "918679"
	return "687879"


# Sliding door of a house that can be entered. It gives way with the walls.
static func entrance(target, home: Plan.Home) -> void:
	var first: int = target.geometry.size()
	var at := home.gate()
	target._box(at*Vector3(0,Plan.DOOR.y*.5,0),Vector3(Plan.DOOR.x,Plan.DOOR.y,.1),LEAF,false,false,at.basis,target.Finish.STEEL)
	target.veil(home,first)


# Something flat on the front of a house, `along` it and as high as `y` says. It
# stops on both sides of a door in the front and goes on above it.
static func _panel(target, face: Vector3, b: Basis, along: Vector2, y: Vector2, deep: float, ink: String, finish: int, door := NAN) -> void:
	var parts := [[along,y]]
	var hole := Vector2(door-Plan.DOOR.x*.5-.02,door+Plan.DOOR.x*.5+.02)
	if not is_nan(door) and hole.y>along.x and hole.x<along.y:
		parts = [[Vector2(along.x,hole.x),y],[Vector2(hole.y,along.y),y],[Vector2(maxf(along.x,hole.x),minf(along.y,hole.y)),Vector2(maxf(y.x,Plan.DOOR.y+.02),y.y)]]
	for part in parts:
		var x: Vector2 = part[0]
		var h: Vector2 = part[1]
		if x.y-x.x<.04 or h.y-h.x<.04: continue
		target._box(face+b.x*(x.x+x.y)*.5+UP*(h.x+h.y)*.5,Vector3(x.y-x.x,h.y-h.x,deep),ink,false,false,b,finish)


# The door of a house on whichever side it is, with its frame.
static func way_in(target, home: Plan.Home) -> void:
	entrance(target,home)
	target.fit(_frame.bind(home))


static func _frame(target, home: Plan.Home) -> void:
	var at := home.gate()
	Trim.doorway(Trim.Pen.new(target,at.origin,at.basis,["door",home.name]),Vector3.ZERO)


# A small building at any angle. The front faces along the Z axis of `b`. Only
# `home` can be entered.
static func building(target, foot: Vector3, b: Basis, size: Vector3, style: int, floors: int, variant: int, home: Plan.Home = null) -> void:
	var ink: String = CONCRETE[variant]
	var front := b.z
	var w := size.x
	var d := size.z
	var h := size.y
	var door := foot+front*d*.5
	var paint: String = TRIM[variant]
	var shed := style in [Plan.SHED,Plan.GARAGE,Plan.DEPOT]
	var cap := .5 if shed else .24
	var roof_center := h-cap*.5
	var base := SOFFIT if style==Plan.ARCADE else 0.
	# End the walls inside the roof so only its cap has a face at h.
	# Keep a single full-height hull without making the overhang solid.
	var wall := facade(size,style)
	if wall and base>0.:
		wall = wall.slice(1,wall.storeys)
		wall.lift = Facade.SHOP_RISE-base
	var open := home!=null and home.enters()
	var enters := open and home.turn==0 # By the front.
	var hull: int = target.geometry.size()
	target._box(foot+UP*(roof_center+base)*.5,Vector3(w,roof_center-base,d),_shed_color(style) if shed else ink,
		false,false,b,target.Finish.STEEL if shed else target.Finish.FACADE,wall)
	var old := home!=null and not home.planned
	if old: target.outline_from(hull)
	if target.detail==target.Detail.NEAR:
		var body: CollisionShape3D = target._collider(foot+UP*(h+base)*.5,Vector3(w,h-base,d),b)
		if open: target.veil(home,hull,body)
	Trim.draw(target,foot,b,roof_bodies(size,style,variant),true)
	var first: int = target.surfaces.size() # All but the outline.
	var way := Trim.gap(home) if open else AABB()
	if shed:
		var tall := gate(size)
		var wicket := home.door if enters else NAN
		for bay in bays(size,style):
			_panel(target,door+front*.04,b,Vector2(bay.x-bay.y*.5,bay.x+bay.y*.5),Vector2(0.,tall),.15,"374347",target.Finish.SHUTTER,wicket)
		if style==Plan.GARAGE: _panel(target,door+front*.13,b,Vector2(-w*.31,w*.31),Vector2(tall*.68-.3,tall*.68+.3),.07,"202f34",target.Finish.WINDOW,wicket)
		if open: way_in(target,home)
		target._box(foot+UP*roof_center,Vector3(w-.02,cap,d-.02),_shed_color(style) if style==Plan.SHED else "3e4d51",false,false,b,target.Finish.STEEL)
		match style:
			Plan.SHED: target.fit(Trim.shed.bind(foot,b,size,variant,tall,w*.68,_shed_color(style),way))
			Plan.GARAGE: target.fit(Trim.garage.bind(foot,b,size,variant,tall,w*.68,way))
			Plan.DEPOT: target.fit(Trim.depot.bind(foot,b,size,variant,tall,w*.34,_shed_color(style),way))
		target.close_from(first)
		return
	if style==Plan.ARCADE:
		# Recessed loading bay with a covered walk under the upper storeys.
		hull = target.geometry.size()
		target._box(foot-front*Plan.WALKWAY*.5+UP*SOFFIT*.5,Vector3(w,SOFFIT,d-Plan.WALKWAY),ink,false,false,b)
		var body: CollisionShape3D = target._collider(foot-front*Plan.WALKWAY*.5+UP*SOFFIT*.5,Vector3(w,SOFFIT,d-Plan.WALKWAY),b)
		if open: target.veil(home,hull,body)
		if old: target.outline_from(first)
		for k: float in [-1.,1.]:
			target._box(door-front*.25+b.x*k*(w*.5-.26)+UP*1.56,Vector3(.48,3.12,.5),ink,true,false,b)
		first = target.surfaces.size()
		# The door stands at its right end, so what is nailed across it ends there.
		var shut := Vector2(-w*.34,home.door-Plan.DOOR.x*.5-.16 if enters else w*.34)
		var middle := b.x*(shut.x+shut.y)*.5
		target._box(door-front*(Plan.WALKWAY-.02)+middle+UP*1.4,Vector3(shut.y-shut.x,2.8,.1),"373f41",false,false,b,target.Finish.SHUTTER)
		_storefront(target,door-front*(Plan.WALKWAY-.1)+middle,b,(shut.y-shut.x)/.76 if enters else w*.8,variant,paint,NAN,true)
		if open: way_in(target,home)
	else:
		var shop := style==Plan.SHOP or (style==Plan.FLATS and variant==0)
		var shut := Vector2(-w*.385,w*.385)
		if enters: shut.y = home.door-Plan.DOOR.x*.5-.16
		var wide := shut.y-shut.x
		var middle := door+b.x*(shut.x+shut.y)*.5
		target._box(middle+UP*1.42,Vector3(wide,2.84,.13),"41494b",false,false,b,target.Finish.SHUTTER)
		if shop and target.present:
			_storefront(target,door+front*.08,b,w,variant,paint,home.door if enters else NAN)
		elif shop:
			target._box(middle+front*.09+UP*1.51,Vector3(wide-w*.03,1.46,.08),"243135",false,false,b,target.Finish.WINDOW)
			_storefront(target,door+front*.08,b,w,variant,paint,home.door if enters else NAN)
		if enters: entrance(target,home)
		elif open: way_in(target,home)
		if not enters and (not shop or not target.present):
			target._box(door+b.x*w*.24+UP*1.26+front*.14,Vector3(1.24,2.52,.12),"293538",false,false,b)
	target._box(foot+UP*roof_center,Vector3(w+.02,cap,d+.02),"5a6262",false,false,b)
	var whole := facade(size,style)
	match style:
		Plan.FLATS: target.fit(Trim.flats.bind(foot,b,size,whole,variant,paint,home.door if enters else NAN,way))
		Plan.ARCADE: target.fit(Trim.arcade.bind(foot,b,size,whole,variant,paint,way))
		_: target.fit(Trim.shop.bind(foot,b,size,whole,variant,paint,home.door if enters else NAN,way))
	target.close_from(first)


# With a way in at `at` on the right, nothing is nailed across it. Under upper
# storeys there is no room for the blade.
static func _storefront(target, p: Vector3, b: Basis, width: float, style: int, paint: String, at := NAN, covered := false) -> void:
	var enters := not is_nan(at)
	# Sun-bleached fascia with a pharmacy cross, old stripes or a boxed emblem.
	var top := p+UP*2.61
	target._box(top,Vector3(width*.8,.65,.21),paint,false,false,b,target.Finish.STEEL)
	var sign_at := top+b.z*.12
	var faded := "c6bd9e"
	if style==2:
		target._box(sign_at,Vector3(.43,.13,.035),faded,false,false,b)
		target._box(sign_at+b.z*.01,Vector3(.13,.43,.035),faded,false,false,b)
	else:
		for j in 3:
			var mark := sign_at+b.x*(j-1)*.39
			target._box(mark,Vector3(.26,.31,.03),faded,false,false,b*Basis(Vector3.BACK,-.28 if style%2 else 0.))
		for k: float in [-1.,1.]:
			target._box(sign_at+b.x*width*.25*k,Vector3(width*.23,.085,.025),faded,false,false,b)
	if not target.present: return
	if style%2==0 and not covered:
		# A double-sided blade sign above head height, readable along the alley.
		var blade := p-b.x*width*.33+UP*3.91+b.z*.71
		var lean := b*Basis(Vector3.RIGHT,.095 if style else -.18)
		target._box(blade,Vector3(.14,1.1,1.29),paint,false,false,lean,target.Finish.STEEL)
		for k: float in [-1.,1.]:
			var face := blade+b.x*k*.08
			target._box(face,Vector3(.03,.19,.77),faded,false,false,lean)
			if style==2:
				target._box(face+b.x*k*.01,Vector3(.03,.76,.19),faded,false,false,lean)
			else:
				target._box(face+lean.y*.24,Vector3(.03,.09,.56),faded,false,false,lean)
				target._box(face-lean.y*.24,Vector3(.03,.09,.56),faded,false,false,lean)
	if style%2==0:
		# Torn notices left below the sign.
		for j in 3:
			var flyer := p+b.x*(-width*.33+.19*j)+b.z*(.045+j*.009)+UP*(1.29+.16*cos(j*4.))
			target._box(flyer,Vector3(.27,.36,.008),["b8aa89","907a60","a6a99d"][j],false,false,b*Basis(Vector3.BACK,.28-j*.23))
	for k: float in [-1.,1.]:
		if absf(width*.38*k-at)<Plan.DOOR.x*.5+.2: continue
		target._box(p+b.x*width*.38*k+UP*1.14,Vector3(.11,2.28,.11),"535958",false,false,b)
	if not enters: target._box(p+UP*.12,Vector3(width*.76,.11,.1),"784a37",false,false,b)
	if style in [0,3]:
		if enters: return
		for k: float in [-1.,1.]:
			target._box(p+UP*1.13+b.z*(.09+k*.034),Vector3(3.46,.17,.066),"947557",false,false,b*Basis(Vector3.BACK,.46*k))
	else:
		var poster := p+UP*1.47+b.x*width*(-.1 if enters else .16)+b.z*.04
		target._box(poster,Vector3(.48,.66,.03),faded,false,false,b*Basis(Vector3.BACK,.08))
		target._box(poster+UP*.1+b.z*.022,Vector3(.45,.13,.025),"924537",false,false,b*Basis(Vector3.BACK,.08))


static func _crossings(target, plan: Plan) -> void:
	for road in target.layout.deck.roads:
		if (target.present and road.broken) or not plan.ways.reach.has(road.direction): continue
		var axis := Vector3(road.direction)
		var side := UP.cross(axis)
		var b := Basis(side,UP,axis)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([road.id,target.layout.deck.id,"crosswalk"])
		var roads: Plan.Space.Net = target.layout.deck.history.built_roads
		var key: Vector3i = target.layout.deck.key
		var half := roads.half_width(key,road.direction)
		var stop: float = plan.ways.reach[road.direction].cuts.x
		if stop<4.: continue # The street runs straight on.
		var stripes := floori((half-.8)/.74)
		for j in range(-stripes,stripes+1):
			var length := 2.95
			if target.present:
				length -= rng.randf_range(0.,1.18)
				if rng.randf()<.18: continue
			var mark: Vector3 = plan._center+axis*(stop-length*.5)+side*j*.74+UP*.054
			target._box(mark,Vector3(.41,.009,length),"a8a792",false,false,b,target.Finish.PAINT)
