extends RefCounted
## What the main buildings carry on their walls and roofs: housing towers,
## stations, pumping stations and substations.
##
## bodies() lists the parts that change the outline, for every tier. detail()
## adds what only NEAR shows and draws into fittings.gd. As in house_trim.gd,
## windows stay with facade.gd: piers, panels and boxes are laid out from its
## openings and keep clear of every one of them.
const Trim := preload("res://scripts/world/view/house_trim.gd")
const Facade := Trim.Facade
const City := Facade.City
const Part := Trim.Part
const Works := preload("res://scripts/world/ring/works_exterior.gd")
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const UP := Vector3.UP
const SIDES := [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]
const PARAPET := 1.05
const HEAD := 2.9 # Greatest height on a roof, below ducts and slabs.
const CLEAR := .16 # Least wall between a pier and an opening.
const REACH := 26. # Above this, things on the wall are plain boxes.
const GATE := 4.4 # Kept free above the entrance.
const PANEL := Facade.PANEL
const PIER_INK := ["b1aa9c","a3a9a7","b0afa5","9b9689","929897"]
const STEEL := "5f6e73"
const PIPE := "7d6a5b"


# The way into a building. Nothing may stand where a bridge ends.
class Door:
	var clear := AABB() # Empty at the entrance from the street.
	var ring: PackedVector2Array # Outline of what stands askew in there.
	var blind: AABB # Windows touching this are walled up, as in _doorways.

	# What remains of a box beside the doors, as offsets in its own frame and
	# sizes. Long ones are cut, short ones go.
	static func spared(t: Transform3D, size: Vector3, ways: Array[Door]) -> Array:
		var list := [[Vector3.ZERO,size]]
		for way in ways:
			if way.clear.size==Vector3.ZERO: continue
			var kept := []
			for piece in list:
				var at: Vector3 = piece[0]
				var s: Vector3 = piece[1]
				var common := PackedVector2Array()
				var free := not way.clear.intersects(t*AABB(at-s*.5,s))
				if not free and way.ring:
					common = way._shared(t,at,s)
					free = common.is_empty()
				if free:
					kept.append(piece)
					continue
				var k := s.max_axis_index()
				if s[k]<2.: continue
				var axis := t.basis[k]
				var middle := axis.dot(way.clear.get_center()-t*at)
				var half := axis.abs().dot(way.clear.size)*.5
				if common and absf(axis.y)<.5:
					var low := INF
					var high := -INF
					for p in common:
						var along := axis.dot(Vector3(p.x,(t*at).y,p.y)-t*at)
						low = minf(low,along)
						high = maxf(high,along)
					middle = (low+high)*.5
					half = (high-low)*.5
				for run: Vector2 in [Vector2(-s[k]*.5,middle-half),Vector2(middle+half,s[k]*.5)]:
					if run.y-run.x<.3: continue
					var shift := Vector3.ZERO
					shift[k] = (run.x+run.y)*.5
					var rest := s
					rest[k] = run.y-run.x
					kept.append([at+shift,rest])
			list = kept
		return list

	func _shared(t: Transform3D, at: Vector3, s: Vector3) -> PackedVector2Array:
		var foot := PackedVector2Array()
		var box := AABB(at-s*.5,s)
		for i in 8:
			var p := t*box.get_endpoint(i)
			foot.append(Vector2(p.x,p.z))
		var parts := Geometry2D.intersect_polygons(Geometry2D.convex_hull(foot),ring)
		return PackedVector2Array() if parts.is_empty() else parts[0]


# Small houses that lean on a building, for nothing of it may stand in their
# rooms. `houses` are those of an old quarter, `y` is the deck.
static func neighbours(site: City.Site, houses: Array, y: float) -> Array[Door]:
	var list: Array[Door] = []
	var near := Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z).grow(4.)
	for house in houses:
		var a: Vector2 = house.front.orthogonal()*(house.half.x-.1)
		var b: Vector2 = house.front*(house.half.y-.1)
		var area := Rect2(house.center,Vector2.ZERO).grow_individual(absf(a.x)+absf(b.x),absf(a.y)+absf(b.y),absf(a.x)+absf(b.x),absf(a.y)+absf(b.y))
		if not near.intersects(area): continue
		var door := Door.new()
		door.ring = PackedVector2Array([house.center-a-b,house.center+a-b,house.center+a+b,house.center-a+b])
		door.clear = AABB(Vector3(area.position.x,y-.1,area.position.y),Vector3(area.size.x,house.base+house.floors*3.8+.1,area.size.y))
		door.blind = AABB(Vector3(0,-1e6,0),Vector3.ZERO) # It walls up no window.
		list.append(door)
	return list


# The same for parts of works_exterior.gd, from the given one on.
static func part_from(parts: Array, from: int, ways: Array[Door]) -> void:
	if ways.is_empty(): return
	var fresh := parts.slice(from)
	parts.resize(from)
	for part in fresh:
		if part.round_body:
			var box: AABB = part.frame*AABB(-part.size*.5,part.size)
			if part.solid or not ways.any(func(way: Door) -> bool: return way.clear.intersects(box) and way._shared(part.frame,Vector3.ZERO,part.size)): parts.append(part)
			continue
		for piece in Door.spared(part.frame,part.size,ways):
			if piece[1]==part.size:
				parts.append(part)
				continue
			var rest = part.get_script().new()
			rest.frame = part.frame.translated_local(piece[0])
			rest.size = piece[1]
			rest.ink = part.ink
			rest.finish = part.finish
			rest.solid = part.solid
			parts.append(rest)


static func doors(plot, links: Array, index: int) -> Array[Door]:
	var list: Array[Door] = []
	var ports := [[plot.floors[0],plot.site.entry,(plot.site.tap-plot.site.entry).normalized(),plot.floors[0].width,false]]
	for link in links:
		for port in [link.a,link.b]:
			if port.plot==index: ports.append([plot.floors[port.floor_id],port.door,port.normal,Routes.WIDTH,true])
	for port in ports:
		var door := Door.new()
		var normal: Vector3 = port[2]
		var along := UP.cross(normal).abs()
		var look := Facade.block(plot.site,port[0].part)
		var foot: Vector3 = port[1]
		var reach: Vector3 = along*(port[3]*.5+Facade.PIER)
		foot.y = port[0].y
		door.blind = AABB(foot-reach-normal*.5,Vector3.ZERO).expand(foot+reach+normal*.5+UP*(look.rise if look else 4.))
		if port[4]:
			reach = along*(Routes.WIDTH*.565+.35)
			door.clear = AABB(port[1]-reach-normal*.4-UP*.95,Vector3.ZERO).expand(port[1]+reach+normal*40.+UP*3.75)
		list.append(door)
	return list


class Pen extends Trim.Pen:
	var ways: Array[Door]

	func box(at: Vector3, size: Vector3, ink: String, finish := 0, turn := Basis.IDENTITY, solid := false) -> void:
		for piece in Door.spared(frame*Transform3D(turn,at),size,ways): super.box(at+turn*piece[0],piece[1],ink,finish,turn,solid)

	# Ends as early as the pipes, for the wall behind it has the same colour.
	func sheet(at: Vector3, size: Vector3, ink: String) -> void:
		for piece in Door.spared(frame.translated_local(at),size,ways): target.trim(frame*(at+piece[0]),piece[1],ink,frame.basis,0)


static func _pen(target, ways: Array[Door], key: Array) -> Pen:
	var pen := Pen.new(target,Vector3.ZERO,Basis.IDENTITY,key)
	pen.ways = ways
	return pen


static func _walled(wall: Wall, bay: Vector2, y: float, tall: float, ways: Array[Door]) -> bool:
	var box := wall.frame*AABB(Vector3(bay.x-bay.y*.5,y,-.1),Vector3(bay.y,tall,.2))
	for way in ways:
		if way.blind.intersects(box): return true
	return false


static func _ink(site: City.Site, index: int) -> String:
	if site.low_rise(): return Works.wall(site) if index<site.main_count else Works.STEEL
	return City.FACADE[site.variant]


# One wall of one part of a building. X runs along it from its middle, Y up
# from its foot and Z out of it.
class Wall:
	var frame: Transform3D
	var span: float
	var tall: float
	var look: Facade # Null where nothing opens.
	var bays := PackedVector2Array()
	var index: int
	var side: int
	var normal: Vector3

	# The free stretches of wall between openings, as middle and width.
	func gaps() -> PackedVector2Array:
		var list := PackedVector2Array()
		var from := -span*.5
		for bay in bays:
			list.append(Vector2((from+bay.x-bay.y*.5)*.5,bay.x-bay.y*.5-from))
			from = bay.x+bay.y*.5
		list.append(Vector2((from+span*.5)*.5,span*.5-from))
		return list


static func walls(site: City.Site) -> Array[Wall]:
	var list: Array[Wall] = []
	for i in site.parts.size():
		var part := site.parts[i]
		for k in 4:
			var n: Vector3 = SIDES[k]
			var wall := Wall.new()
			var b := Basis(UP.cross(n),UP,n)
			wall.index = i
			wall.side = k
			wall.normal = n
			wall.span = absf(b.x.dot(part.size))
			wall.tall = part.size.y
			wall.look = Facade.block(site,i)
			if wall.look: wall.bays = wall.look.openings(n,wall.span)
			var c := part.get_center()
			wall.frame = Transform3D(b,Vector3(c.x,part.position.y,c.z)+n*absf(n.dot(part.size))*.5)
			list.append(wall)
	return list


static func _front(site: City.Site, wall: Wall) -> bool:
	return wall.normal.dot(site.tap-site.entry)>1.


# Where the entrance is on this wall, or far away.
static func _door(site: City.Site, wall: Wall) -> float:
	return (wall.frame.affine_inverse()*site.entry).x if wall.index==0 and _front(site,wall) else INF


static func _put(parts: Array[Part], wall: Wall, at: Vector3, size: Vector3, ink: String, metal := false, minor := false) -> void:
	var part := Part.new(wall.frame*at,size,ink,metal,wall.frame.basis)
	part.minor = minor
	parts.append(part)


static func bodies(site: City.Site, ways: Array[Door] = []) -> Array[Part]:
	var parts: Array[Part] = []
	var pier: String = PIER_INK[site.variant]
	for wall in walls(site):
		var box := site.parts[wall.index]
		# Parapet with a coping that throws a line of shade.
		var inset := .3 if wall.side%2 else 0.
		_put(parts,wall,Vector3(0,wall.tall+PARAPET*.5,-.15),Vector3(wall.span-inset*2.,PARAPET,.3),_ink(site,wall.index),false,true)
		_put(parts,wall,Vector3(0,wall.tall+PARAPET,-.1),Vector3(wall.span+.36,.16,.56),pier,false,true)
		if site.low_rise():
			_blank(parts,site,wall,pier)
			continue
		if not wall.look:
			_louvres(parts,wall)
			continue
		_piers(parts,site,wall,pier)
		# A course where the storeys start above a different use.
		if box.position.y==site.key.y and wall.index<site.main_count:
			_put(parts,wall,Vector3(0,wall.tall-.3,.16),Vector3(wall.span+.7,.5,.34),pier,false,true)
	for i in site.parts.size(): _roof(parts,site,i)
	var kept: Array[Part] = []
	for part in parts:
		for piece in Door.spared(Transform3D(part.basis,part.center),part.size,ways):
			var rest := Part.new(part.center+part.basis*piece[0],piece[1],part.ink,part.steel,part.basis)
			rest.minor = part.minor
			kept.append(rest)
	return kept


# Closed walls of the market halls and public houses, and of their stores.
# The street side has its shop fronts from works_exterior.gd.
static func _blank(parts: Array[Part], site: City.Site, wall: Wall, ink: String) -> void:
	if wall.index==0 and _front(site,wall): return
	if wall.index:
		for i in roundi(wall.span/2.6)+1:
			_put(parts,wall,Vector3((i/roundf(wall.span/2.6)-.5)*(wall.span-.3),wall.tall*.5,.06),Vector3(.24,wall.tall,.16),"4d5d64",true,true)
		_put(parts,wall,Vector3(0,wall.tall*.62,.08),Vector3(wall.span,.3,.2),"4d5d64",true,true)
		return
	var bays := roundi(wall.span/7.5)
	for i in bays+1:
		_put(parts,wall,Vector3((float(i)/bays-.5)*(wall.span-.8),wall.tall*.5,.16),Vector3(.8,wall.tall,.36),ink,false,true)
	for y in range(6,int(wall.tall),6):
		_put(parts,wall,Vector3(0,y,.09),Vector3(wall.span,.34,.2),ink,false,true)


# Plant rooms have ribs and long intakes in place of windows.
static func _louvres(parts: Array[Part], wall: Wall) -> void:
	var count := maxi(2,roundi(wall.span/4.))
	for i in count+1:
		_put(parts,wall,Vector3((float(i)/count-.5)*(wall.span-.4),wall.tall*.5,.1),Vector3(.4,wall.tall,.24),STEEL,false,true)
	var rows := maxi(1,int(wall.tall/8.))
	for j in rows:
		_put(parts,wall,Vector3(0,(j+.62)*wall.tall/rows,.05),Vector3(wall.span*.84,minf(2.6,wall.tall*.4),.12),"465155",false,true)


# How the wall is divided depends on the variant.
static func _piers(parts: Array[Part], site: City.Site, wall: Wall, ink: String) -> void:
	var door := _door(site,wall)
	var gaps := wall.gaps()
	var high := wall.look.storeys*wall.look.rise
	for i in gaps.size():
		var gap := gaps[i]
		var edge := i==0 or i==gaps.size()-1
		var spots := PackedVector3Array() # Middle, width and depth.
		match site.variant:
			0: # Slim blades to both sides of every column of windows.
				for k: float in [-1.,1.]:
					if edge and k==(-1. if i==0 else 1.): continue
					if gap.y>.9: spots.append(Vector3(gap.x+k*(gap.y*.5-CLEAR-.13),.26,.42))
				if edge: spots.append(Vector3(signf(gap.x)*(wall.span*.5-.35),.7,.3))
			1: # One broad pier in each gap.
				if gap.y>.8: spots.append(Vector3(gap.x,minf(1.5,gap.y-CLEAR*2.),.34))
			2: # Corners only. Ledges run round every storey instead.
				if edge and gap.y>.8: spots.append(Vector3(signf(gap.x)*(wall.span*.5-.45),.9,.5))
			3: # Every second gap, so that windows stand in pairs.
				if (edge or i%2==0) and gap.y>.8: spots.append(Vector3(gap.x,minf(1.9,gap.y-CLEAR*2.),.4))
			_:
				if gap.y>.8: spots.append(Vector3(gap.x,.5,.5))
		for spot in spots:
			var from := GATE if absf(spot.x-door)<4.5+spot.y*.5 else 0.
			_put(parts,wall,Vector3(spot.x,(from+high)*.5,spot.z*.5),Vector3(spot.y,high-from,spot.z),ink,false,true)
	if site.variant!=2 and site.variant!=4: return
	var step := 1 if site.variant==2 else 4
	for storey in range(step,wall.look.storeys,step):
		_put(parts,wall,Vector3(0,storey*wall.look.rise+.06,.24),Vector3(wall.span-1.,.18,.48),ink,false,true)


# Stairs, tanks and air plant, wherever no taller part stands on the roof.
static func _roof(parts: Array[Part], site: City.Site, index: int) -> void:
	var part := site.parts[index]
	if minf(part.size.x,part.size.z)<11.: return
	var top := Vector3(part.get_center().x,part.end.y,part.get_center().z)
	for other in site.parts:
		if absf(other.position.y-part.end.y)<.1 and AABB(other.position,other.size).grow(-.1).intersects(AABB(part.position+UP*.2,part.size)): return
	var along := Vector3.RIGHT if part.size.x>part.size.z else Vector3.BACK
	var across := UP.cross(along)
	var a := absf(along.dot(part.size))
	var c := absf(across.dot(part.size))
	var b := Basis(along,UP,along.cross(UP))
	var hut := Vector3(minf(7.,a*.26),HEAD-.2,minf(5.,c*.3))
	parts.append(Part.new(top-along*a*.2+UP*hut.y*.5,hut,_ink(site,index),false,b))
	parts.append(Part.new(top-along*a*.2+UP*(hut.y+.08),hut*Vector3(1,0,1)+Vector3(.5,.18,.5),PIER_INK[site.variant],false,b))
	for i in 2:
		parts.append(Part.new(top+along*(a*.12+i*3.1)+across*c*.18+UP*1.45,Vector3(2.5,2.1,2.5),"7b8786",true,b))
	parts.append(Part.new(top+along*a*.2-across*c*.2+UP*.8,Vector3(minf(6.,a*.24),1.2,2.2),STEEL,true,b))


# --- Close by -------------------------------------------------------------

static func detail(target, site: City.Site, ways: Array[Door] = []) -> void:
	for job in jobs(site,ways): job.call(target)


## The same wall by wall. A tower at once would hold up a frame.
static func jobs(site: City.Site, ways: Array[Door] = []) -> Array[Callable]:
	var list: Array[Callable] = []
	var sides := walls(site)
	for wall in sides: list.append(_dress.bind(site,wall,ways))
	for i in site.parts.size(): list.append(_top.bind(site,i,ways))
	if site.kind in [City.PUMP,City.SUBSTATION]: list.append(_plant.bind(site,sides,ways))
	return list


static func _dress(target, site: City.Site, wall: Wall, ways: Array[Door]) -> void:
	var pen := _pen(target,ways,[site.key,site.kind,site.variant,wall.index,wall.side])
	pen.frame = wall.frame
	_coping(pen,wall)
	if site.low_rise():
		_yard_side(pen,site,wall)
	elif not wall.look:
		_slats(pen,wall)
	else:
		_panels(pen,site,wall)
		_storeys(pen,site,wall)
		_pipes(pen,site,wall)
		if wall.index==0: _foot(pen,site,wall)


static func _top(target, site: City.Site, index: int, ways: Array[Door]) -> void:
	_rooftop(_pen(target,ways,[site.key,site.kind,index,"roof"]),site,index)


static func _coping(pen: Pen, wall: Wall) -> void:
	for i in int(wall.span/6.):
		pen.steel(Vector3(-wall.span*.5+3.+i*6.,wall.tall+PARAPET+.42,-.2),Vector3(.06,.7,.06),Trim.RAIL)
	for y: float in [.45,.76]:
		pen.steel(Vector3(0,wall.tall+PARAPET+y,-.2),Vector3(wall.span-.4,.05,.05),Trim.RAIL)


static func _slats(pen: Pen, wall: Wall) -> void:
	var rows := maxi(1,int(wall.tall/8.))
	var high := minf(2.6,wall.tall*.4)
	for j in rows:
		var y := (j+.62)*wall.tall/rows
		for i in 6: pen.box(Vector3(0,y+((i+.5)/6.-.5)*high,.16),Vector3(wall.span*.83,.07,.2),"818a88",0,Basis(Vector3.RIGHT,.5))


# Service doors, vents and pipes of the closed walls, by the bay.
static func _yard_side(pen: Pen, site: City.Site, wall: Wall) -> void:
	if wall.index==0 and _front(site,wall):
		if site.kind==City.MARKET: _roof_sign(pen,site,wall)
		return
	var bays := maxi(2,roundi(wall.span/7.5))
	var wide := (wall.span-.8)/bays
	var market := site.kind==City.MARKET
	for i in bays:
		var x := (i-(bays-1)*.5)*wide
		if wall.index==0: pen.box(Vector3(x,.4,.08),Vector3(wide-.8,.8,.16),"6f716c")
		var use := (i+site.variant+wall.side)%4
		if use==0:
			# A shutter with its step and lamp.
			var ink: String = ["5f6d6e","76604f","5d6a5c","6d6a5e","56646e"][site.variant]
			pen.steel(Vector3(x,1.75,.2),Vector3(3.4,3.5,.14),"464f51")
			for j in 9: pen.steel(Vector3(x,.25+j*.36,.29),Vector3(3.1,.3,.06),ink,Basis(Vector3.RIGHT,.12))
			pen.steel(Vector3(x,3.75,.75),Vector3(3.9,.12,1.3),ink,Basis(Vector3.RIGHT,.1))
			pen.box(Vector3(x,.1,.7),Vector3(3.8,.2,1.),"82837c")
			pen.steel(Vector3(x,4.3,.35),Vector3(.5,.22,.4),Trim.DARK)
		elif use==2 and wall.index==0:
			# A back door, its meter boxes and a cable down to them.
			pen.steel(Vector3(x-.9,1.1,.2),Vector3(1.1,2.2,.12),"6d4a3b")
			pen.box(Vector3(x-.9,2.45,.45),Vector3(1.6,.1,.7),"7a7d76")
			for j in 3: pen.steel(Vector3(x+.6+j*.55,1.5,.26),Vector3(.46,.7,.22),"8b918a")
			pen.steel(Vector3(x+1.15,wall.tall*.5+.9,.22),Vector3(.07,wall.tall-1.9,.07),"59605e")
		for storey in int(wall.tall/6.):
			var y := storey*6.
			if storey==0 or wall.index: continue
			var luck := pen.chance.randf()
			if luck<.4:
				# An intake with fixed blades.
				pen.steel(Vector3(x,y+3.9,.1),Vector3(1.7,.9,.14),"7f8783")
				for j in 4: pen.steel(Vector3(x,y+3.6+j*.21,.2),Vector3(1.6,.05,.2),"9ba19b",Basis(Vector3.RIGHT,.5))
			elif luck<.68:
				for j in 2: _cooler(pen,Vector3(x-1.+j*1.7,y+2.3,.05),1.6,y>REACH)
		if i%2: Trim._downpipe(pen,Vector3(x+wide*.5-.62,0,.16),wall.tall)
	if market and wall.index==0 and wall.normal.dot(site.tap-site.entry)>-1. and wall.tall>12.:
		# What the sun has left of an advertisement.
		var y := wall.tall-4.4
		pen.box(Vector3(0,y,.44),Vector3(wide*2.4,5.6,.16),"a59c87")
		pen.box(Vector3(-wide*.62,y+.2,.54),Vector3(wide*.8,3.9,.04),["8f6050","5f7577","a08250","6c7485","80615c"][site.variant])
		for j in 4: pen.box(Vector3(wide*.45,y+1.5-j*.95,.54),Vector3(wide*(1. if j else 1.2)*(1.-.12*j),.55 if j==0 else .3,.04),"6c665a")
		if pen.worn: pen.box(Vector3(wide*.8,y-2.,.55),Vector3(wide*.6,1.2,.04),"8b8474",0,Basis(Vector3.BACK,.12))


# Letters on a frame above the entrance, some of them gone.
static func _roof_sign(pen: Pen, site: City.Site, wall: Wall) -> void:
	var wide := 15.
	var foot := wall.tall+PARAPET
	for y: float in [.35,1.75]: pen.steel(Vector3(0,foot+y,-1.),Vector3(wide,.1,.1),Trim.RAIL)
	for i in 6:
		var x := (i/5.-.5)*(wide-.4)
		pen.steel(Vector3(x,foot+.4,-1.1),Vector3(.12,2.9,.12),Trim.RAIL)
		pen.steel(Vector3(x,foot-.1,-1.8),Vector3(.09,2.2,.09),Trim.RAIL,Basis(Vector3.RIGHT,.7))
	for i in 5:
		if pen.worn and pen.chance.randf()<.22: continue
		var x := (i-2)*2.9
		var lean := Basis(Vector3.BACK,pen.chance.randf_range(-.14,.14) if pen.worn and i%2 else 0.)
		pen.steel(Vector3(x,foot+1.05,-.86),Vector3(2.,1.75,.12),["9a5a46","4e7476","a5803f","66718a","865a53"][site.variant],lean)
		for j in 3: pen.box(Vector3(x,foot+.55+j*.5,-.78),Vector3(1.4-.4*float((i+j)%2),.16,.04),"c9c1aa",0,lean)
		pen.box(Vector3(x+.3*(i%3-1),foot+1.05,-.77),Vector3(.18,1.35,.04),"c9c1aa",0,lean)


# Tinted infill between the windows of one column, storey by storey.
static func _panels(pen: Pen, site: City.Site, wall: Wall) -> void:
	if site.variant==2: return
	var look := wall.look
	var sill := look.sill_height()
	var rest := look.rise-(look.head_height()-sill)
	# The colour that the shader gives them further away.
	var ink: String = PANEL[site.variant]
	for storey in look.storeys:
		var y := storey*look.rise+look.head_height()+rest*.5
		if y+rest*.5>look.storeys*look.rise: continue
		for bay in wall.bays:
			if _walled(wall,bay,y-rest*.4,rest*.8,pen.ways): continue
			var gone := pen.worn and pen.chance.randf()<.03
			pen.sheet(Vector3(bay.x,y,.03 if gone else .05),Vector3(bay.y,rest-.2,.06 if gone else .1),"5a544b" if gone else ink)


static func _storeys(pen: Pen, site: City.Site, wall: Wall) -> void:
	var look := wall.look
	var sill := look.sill_height()
	var tall := look.head_height()-sill
	var drop := clampf(look.rise-tall-.85,.4,2.) # Ends above the next window.
	var home := site.kind==City.HOUSING
	for storey in look.storeys:
		var y := storey*look.rise+sill
		for bay in wall.bays:
			if _walled(wall,bay,y,tall,pen.ways): continue
			var at := Vector3(bay.x,y,0)
			pen.box(at+Vector3(0,-.07,.13),Vector3(bay.y+.24,.12,.3),Trim.FRAME)
			pen.box(at+Vector3(0,tall+.06,.09),Vector3(bay.y+.2,.1,.2),Trim.FRAME)
			var luck := pen.chance.randf()
			if storey==0 and wall.frame.origin.y==site.key.y: continue # People walk past here.
			var high := y+wall.frame.origin.y-site.key.y>REACH
			if not home:
				if luck<.05: _cooler(pen,at+Vector3(bay.y*.2,-.6,.1),drop,high)
				continue
			if luck<.22: _cooler(pen,at+Vector3(bay.y*pen.chance.randf_range(-.25,.25),-.55,.1),drop,high)
			elif luck<.31: _washing(pen,at+Vector3(0,-.18,0),bay.y)
			elif luck<.40 and not high: Trim._cage(pen,at,bay.y,tall,Basis.IDENTITY)
			elif luck<.47: _boxes(pen,at+Vector3(0,-.17,0),bay.y)


static func _cooler(pen: Pen, at: Vector3, drop: float, high: bool) -> void:
	if not high:
		Trim._cooler(pen,at,Basis.IDENTITY,drop)
		return
	pen.steel(at+Vector3(0,0,.3),Vector3(.86,.6,.36),"a7aaa1")
	pen.steel(at+Vector3(-.1,0,.49),Vector3(.5,.5,.02),"596364")


# Poles in front of the sill, with what nobody took in again.
static func _washing(pen: Pen, at: Vector3, width: float) -> void:
	for k: float in [-1.,1.]: pen.steel(at+Vector3(k*width*.42,0,.5),Vector3(.04,.04,1.),Trim.RAIL)
	for z: float in [.6,.95]: pen.steel(at+Vector3(0,.02,z),Vector3(width*.94,.03,.03),Trim.RAIL)
	for i in 3:
		if pen.chance.randf()<.35: continue
		var drop := pen.chance.randf_range(.5,.95)
		pen.box(at+Vector3((i-1)*width*.29,-drop*.5,.95 if i%2 else .6),Vector3(width*.22,drop,.02),
			["8f8a7a","6f7d86","94877f","76806f"][pen.chance.randi()%4],0,Basis(Vector3.RIGHT,pen.chance.randf_range(-.08,.08)))


# Planters on brackets, long dry.
static func _boxes(pen: Pen, at: Vector3, width: float) -> void:
	pen.box(at+Vector3(0,-.02,.42),Vector3(width*.8,.24,.28),"7b6253")
	for i in 5: pen.box(at+Vector3((i-2)*width*.15,.2,.42),Vector3(.10,pen.chance.randf_range(.12,.3),.08),"6c6a48",0,Basis(Vector3.BACK,pen.chance.randf_range(-.4,.4)))


static func _pipes(pen: Pen, site: City.Site, wall: Wall) -> void:
	# In the middle of the widest gap besides the corners, or at a corner.
	var gaps := wall.gaps()
	var pick := gaps[0]
	for i in range(1,gaps.size()-1):
		if gaps[i].y>pick.y or pick==gaps[0]: pick = gaps[i]
	if pick.y<.9 or absf(pick.x-_door(site,wall))<6.: return
	var out := .5 if site.variant in [1,3] else .12
	var high := wall.look.storeys*wall.look.rise
	pen.steel(Vector3(pick.x,high*.5,out),Vector3(.16,high,.16),PIPE)
	for storey in wall.look.storeys: pen.steel(Vector3(pick.x,storey*wall.look.rise+1.,out),Vector3(.26,.08,.22),Trim.RAIL)
	if wall.index and site.kind==City.HOUSING:
		pen.steel(Vector3(pick.x+.3,high*.5,out),Vector3(.09,high,.09),"8f8d80")


# The street side of the lowest part, and the plinth all round.
static func _foot(pen: Pen, site: City.Site, wall: Wall) -> void:
	var door := _door(site,wall)
	var at := -wall.span*.5
	var free: Array[Vector2] = [Vector2(at,wall.span*.5)]
	if door<INF: free = [Vector2(at,door-4.),Vector2(door+4.,wall.span*.5)]
	for run in free:
		if run.y-run.x<2.: continue
		var mid := (run.x+run.y)*.5
		pen.box(Vector3(mid,.35,.08),Vector3(run.y-run.x,.7,.16),"6f716c")
	if door==INF: return
	if site.kind==City.STATION: _concourse(pen,site,wall,door)
	else: _porch(pen,site,wall,door)
	for k: float in [-1.,1.]:
		# Raised beds along the front, below the sills.
		var from := door+k*7.
		var to := k*(wall.span*.5-1.5)
		if (to-from)*k<4. or site.kind==City.SUBSTATION: continue
		var long := minf(absf(to-from),16.)
		var mid := from+k*long*.5
		pen.box(Vector3(mid,.3,1.),Vector3(long,.6,1.3),"82837c",0,Basis.IDENTITY,true)
		pen.box(Vector3(mid,.62,1.),Vector3(long-.3,.06,1.),"54503f")
		for i in int(long/.8):
			var tall := pen.chance.randf_range(.2,.62)
			pen.box(Vector3(mid-long*.5+.6+i*.8,.62+tall*.5,1.+pen.chance.randf_range(-.25,.25)),Vector3(pen.chance.randf_range(.3,.62),tall,.5),
				["5f6844","6f6b48","57613f"][i%3],0,Basis(UP,pen.chance.randf()*3.))


# Porch of a housing block: a slab on two posts, letter boxes and a notice.
static func _porch(pen: Pen, site: City.Site, wall: Wall, x: float) -> void:
	var y := maxf(3.95,wall.look.head_height()+.3)
	var ink: String = PANEL[site.variant]
	pen.box(Vector3(x,y,1.5),Vector3(7.4,.34,3.),PIER_INK[site.variant])
	pen.box(Vector3(x,y,3.03),Vector3(7.5,.5,.12),ink)
	for k: float in [-1.,1.]:
		pen.box(Vector3(x+k*3.3,(y-.15)*.5,2.7),Vector3(.36,y-.15,.36),PIER_INK[site.variant],0,Basis.IDENTITY,true)
	for i in 5: pen.box(Vector3(x-1.4+i*.7,y,3.10),Vector3(.42,.26,.03),Trim.FRAME)
	# Both hang inside the porch where the wall is free, or not at all.
	if _blind(wall,x-2.6,.9):
		pen.steel(Vector3(x-2.6,1.9,.12),Vector3(.7,1.5,.14),"57635f")
		for j in 4:
			for i in 3: pen.steel(Vector3(x-2.6+(i-1)*.21,1.4+j*.3,.2),Vector3(.18,.24,.03),"8b918a")
	if _blind(wall,x+2.6,.9):
		pen.box(Vector3(x+2.6,1.95,.1),Vector3(.66,1.3,.1),"57635f")
		pen.box(Vector3(x+2.6,1.95,.16),Vector3(.56,1.2,.02),Trim.FRAME)
		for i in 3: pen.box(Vector3(x+2.5+.1*(i%2),2.25-i*.33,.18),Vector3(.24,.27,.01),["8c6a56","6f7f86","a39d8b"][i],0,Basis(Vector3.BACK,.06*(i-1)))


static func _blind(wall: Wall, x: float, width: float) -> bool:
	for bay in wall.bays:
		if absf(bay.x-x)<(bay.y+width)*.5: return false
	return true


# A wide canopy with the name of the station and a clock above it.
static func _concourse(pen: Pen, site: City.Site, wall: Wall, x: float) -> void:
	var y := maxf(4.5,wall.look.head_height()+.4) # Above the windows below it.
	var wide := minf(26.,wall.span-6.)
	var mid := clampf(x,-wall.span*.5+wide*.5+1.,wall.span*.5-wide*.5-1.)
	pen.steel(Vector3(mid,y,2.2),Vector3(wide,.3,4.4),STEEL)
	pen.steel(Vector3(mid,y+.05,4.42),Vector3(wide+.2,.75,.12),"8a6a4c")
	var ribs := roundi(wide/3.)
	for i in ribs+1:
		var at := mid+(float(i)/ribs-.5)*(wide-.4)
		pen.steel(Vector3(at,y+.25,2.2),Vector3(.16,.2,4.3),"78847f")
		pen.steel(Vector3(at,y+1.05,2.),Vector3(.09,.09,4.4),Trim.RAIL,Basis(Vector3.RIGHT,.42))
	for i in 11: pen.box(Vector3(mid-4.2+i*.84,y+.07,4.50),Vector3(.5 if i%3 else .34,.4,.03),Trim.FRAME)
	pen.steel(Vector3(mid,y-.23,2.6),Vector3(wide*.8,.08,.16),"b9b6a8")
	for k: float in [-1.,1.]:
		# Timetables and a ticket machine beside the doors.
		var side := INF
		for i in 12:
			if _blind(wall,x+k*(3.4+i*.25),2.4):
				side = x+k*(3.4+i*.25)
				break
		if side==INF: continue
		pen.steel(Vector3(side,1.7,.14),Vector3(2.3,1.5,.12),Trim.DARK)
		for i in 3:
			pen.box(Vector3(side+(i-1)*.72,1.7,.21),Vector3(.62,1.25,.02),Trim.FRAME)
			for j in 6: pen.box(Vector3(side+(i-1)*.72,2.12-j*.16,.225),Vector3(.46,.05,.01),"5e6a6b")
	# The clock stopped at different times.
	var tall := wall.look.head_height()-wall.look.sill_height()
	var size := minf(2.7,wall.look.rise-tall-.5)
	if size>1.2 and wall.look.storeys>2:
		var c := Vector3(mid,wall.look.rise+wall.look.head_height()+(wall.look.rise-tall)*.5,.7)
		pen.drum(c,Vector3.BACK,size,.36,Trim.DARK)
		pen.drum(c+Vector3(0,0,.2),Vector3.BACK,size*.87,.04,"bdb7a3")
		for i in 12: pen.box(c+Vector3(sin(i*TAU/12.),cos(i*TAU/12.),0)*size*.36+Vector3(0,0,.24),Vector3(.06,.2,.02),Trim.DARK,0,Basis(Vector3.BACK,-i*TAU/12.))
		var turn := pen.chance.randf()*TAU
		pen.box(c+Vector3(sin(turn)*size*.15,cos(turn)*size*.15,.26),Vector3(.08,size*.31,.02),Trim.DARK,0,Basis(Vector3.BACK,-turn))
		pen.box(c+Vector3(sin(turn*.3)*size*.1,cos(turn*.3)*size*.1,.26),Vector3(.11,size*.2,.02),"7a4a3c",0,Basis(Vector3.BACK,-turn*.3))
		for k: float in [-1.,1.]: pen.steel(c+Vector3(k*size*.3,0,-.4),Vector3(.12,.12,.6),Trim.RAIL)


static func _rooftop(pen: Pen, site: City.Site, index: int) -> void:
	var list: Array[Part] = []
	_roof(list,site,index)
	if list.is_empty(): return
	var hut := list[0]
	pen.frame = Transform3D(hut.basis,hut.center-UP*hut.size.y*.5)
	pen.steel(Vector3(0,1.05,hut.size.z*.5+.03),Vector3(1.1,2.1,.08),"6d4a3b")
	pen.box(Vector3(0,2.3,hut.size.z*.5+.3),Vector3(1.6,.1,.6),"686f6d")
	var last := hut.center+hut.basis.x*hut.size.x*.3+UP*hut.size.y*.5
	for tank: Part in [list[2],list[3]]:
		pen.frame = Transform3D(tank.basis,tank.center)
		for i in 3: pen.steel(Vector3(0,(i-1)*.7,0),Vector3(2.56,.07,2.56),"6a7675")
		for x: float in [-1.,1.]:
			for z: float in [-1.,1.]: pen.steel(Vector3(x,-1.25,z),Vector3(.16,.42,.16),Trim.RAIL)
		pen.steel(Vector3(.4,1.1,.3),Vector3(.7,.12,.7),"6a7675")
		for i in 6: pen.steel(Vector3(1.3,-.9+i*.34,0),Vector3(.03,.03,.4),Trim.RAIL)
		pen.steel(Vector3(-1.4,-.5,.6),Vector3(.12,1.8,.12),PIPE)
	var duct := list[4]
	pen.frame = Transform3D(duct.basis,duct.center)
	for i in 3:
		var x := (i-1)*duct.size.x*.31
		pen.drum(Vector3(x,.68,0),UP,1.3,.18,"4d5a5c")
		for j in 2: pen.steel(Vector3(x,.8,0),Vector3(1.1,.03,.16),"8b928c",Basis(UP,j*PI*.5+.4))
	pen.steel(Vector3(0,-.35,1.8),Vector3(duct.size.x*.8,.5,.6),"8a918d")
	# Masts and vents.
	pen.frame = Transform3D(hut.basis,last)
	var lean := Basis(Vector3.BACK,.09 if pen.worn else 0.)
	pen.steel(Vector3(0,.9,0),Vector3(.07,1.7,.07),Trim.RAIL,lean)
	for i in 4: pen.steel(Vector3(0,1.65-.22*i,0),Vector3(1.2-.2*i,.03,.03),Trim.RAIL,lean)
	pen.steel(Vector3(-.9,.5,.3),Vector3(.08,.8,.08),Trim.RAIL)
	pen.steel(Vector3(-.9,.85,.45),Vector3(.9,.9,.06),"a3a69d",Basis(UP,.5)*Basis(Vector3.RIGHT,-.5))


# Risers up the walls, and transformers or valves on the lower roof.
static func _plant(target, site: City.Site, list: Array[Wall], ways: Array[Door]) -> void:
	for wall in list:
		if wall.index!=0 or _front(site,wall): continue
		var pen := _pen(target,ways,[site.key,wall.side,"plant"])
		pen.frame = wall.frame
		var power := site.kind==City.SUBSTATION
		if wall.normal.dot(site.tap-site.entry)<-1.: continue
		# In the corner stretch, which has no window.
		var gap := wall.gaps()[0]
		var wide := .34 if power else .8
		var room := gap.y-CLEAR*2.
		for i in clampi(int(room/(wide*1.35)),0,3 if power else 2):
			var x := -wall.span*.5+CLEAR+wide*(.7+i*1.35)
			pen.drum(Vector3(x,wall.tall*.5+.4,.75),UP,wide,wall.tall+.8,["6b6155","8a5f48","5d6a6c"][i])
			for j in int(wall.tall/4.): pen.steel(Vector3(x,1.5+j*4.,.5),Vector3(wide+.14,.16,.7),Trim.RAIL)
			if not power: pen.drum(Vector3(x,1.4,.75),UP,wide+.36,.22,"4b5557")
		# On the roof beside the tower.
		for i in 2:
			var at := Vector3((i-.5)*13.,wall.tall,-3.9)
			if power: _transformer(pen,at)
			else: _vessel(pen,at)


static func _transformer(pen: Pen, at: Vector3) -> void:
	pen.box(at+UP*.12,Vector3(5.4,.24,4.),"74766f")
	pen.steel(at+UP*1.2,Vector3(3.2,1.9,1.7),"66756f")
	for k: float in [-1.,1.]:
		for i in 9: pen.steel(at+Vector3(-1.36+i*.34,1.15,k*1.18),Vector3(.07,1.5,.62),"5a6863")
		pen.steel(at+Vector3(0,1.75,k*1.18),Vector3(3.,.1,.12),"5a6863")
	pen.drum(at+Vector3(-.9,2.45,-.5),Vector3.RIGHT,.5,1.5,"74837c")
	for i in 3:
		var foot := at+Vector3(-.1+i*.62,2.15,.3)
		pen.steel(foot+UP*.3,Vector3(.16,.6,.16),"8c6a55")
		for j in 3: pen.steel(foot+UP*(.14+j*.18),Vector3(.3,.05,.3),"9a7a63")
	pen.steel(at+Vector3(1.7,.95,0),Vector3(.3,1.1,.9),"8d938b")
	pen.box(at+Vector3(1.86,1.1,0),Vector3(.02,.34,.34),"b58a45",0,Basis(Vector3.RIGHT,PI*.25))


static func _vessel(pen: Pen, at: Vector3) -> void:
	pen.box(at+UP*.12,Vector3(5.6,.24,3.6),"74766f")
	pen.drum(at+UP*1.45,Vector3.RIGHT,1.9,4.4,"6f8288")
	for k: float in [-1.,1.]:
		pen.steel(at+Vector3(k*1.4,.5,0),Vector3(.3,.8,1.5),Trim.RAIL)
		pen.drum(at+Vector3(k*2.24,1.45,0),Vector3.RIGHT,1.5,.16,"5b6b70")
	pen.drum(at+Vector3(.8,2.5,0),UP,.36,.5,PIPE)
	pen.drum(at+Vector3(.8,2.66,0),UP,.9,.07,"8a4f3c")
