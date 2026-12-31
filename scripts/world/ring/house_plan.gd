extends "res://scripts/world/ring/interior_plan.gd"
## One storey of a small house that can be entered. Metres from the doorstep: X
## along the wall with the door, Z into the house. The layout of the large
## buildings needs 12 m, so a house has its own: a room behind the door, one
## behind that if there is the depth, and a narrow stair at the back. Sheds,
## garages and warehouses are a single hall as high as they look from outside.
##
## Where there is less room the stair turns round, so that its foot is beside
## the door, or stands along the rear wall. The few houses that are too small
## for any stair have only their ground floor.
const Street := preload("res://scripts/world/ring/street_infill.gd")
const Facade := Space.Facade
const RISE := 3.8
const ROOF := .12
const LEAF := .1 # From the face of the wall to the middle of the door.
const FLIGHT := .95
const STAIR := Vector2(2.*FLIGHT+.12,4.76)
const PATH := .52 # Half of the way through the house.
const INNER := 1.1 # Width of the door between the rooms.
const WIDE := 11.6 # Above this a second room lies beside the one at the back.
const LONG := 6.95 # Deepest room behind the door.
const AISLE := .62 # Beside a stair with its foot at the door.
const LEAST := 1.6 # Depth in front of a stair along the rear wall, and what
const SMALL := 2.45 # also leaves room for a cabinet there.
const USES := {Street.SHOP:City.MARKET,Street.ARCADE:City.MARKET,Street.FLATS:City.HOUSING,
	Street.SHED:City.WORKS,Street.GARAGE:City.WORKSHOP,Street.DEPOT:City.WAREHOUSE}
enum Foot { REAR, FRONT, SIDE } # Where the stair begins.

# A partition across the house or along it, with its doors as distances from
# one end and their widths.
class Screen:
	var from: Vector2
	var to: Vector2
	var doors: Array[Vector2] = []

	func _init(a: Vector2,b: Vector2) -> void:
		from = a
		to = b

var screens: Array[Screen] = []
var turn: Basis # To the compass, for the wind.
var face: Facade
var facing: Basis # To the axes of the facade.
var stairway: Space.Plot # The house as the stair sees it, if there is one.
var foot := Foot.REAR
var hangar := false # A hall.
var plain := false # Open from the beginning. What stands in there never changes.


# The same switchback as in the large buildings, in a well of its own.
class Stairs extends "res://scripts/world/ring/vertical_routes.gd":
	var foot: int
	var strip: float # Middle of the way past a stair along the rear wall.

	func _init(building: Space.Plot,begin: int) -> void:
		foot = begin
		plot = Space.Plot.new()
		plot.id = building.id
		plot.site = building.site
		plot.floors = building.floors
		plot.entrance = building.entrance
		plot.across = [Vector2.RIGHT,Vector2.LEFT,Vector2.DOWN][foot]
		plot.direction = [Vector2.DOWN,Vector2.UP,Vector2.LEFT][foot]
		origin = plot.entrance
		across = plot.across
		outward = plot.direction
		var well := plot.floors[0].shaft
		strip = well.position.y-FLIGHT*.5
		for i in plot.floors.size()-1:
			var pair: Array[Link] = [_make(i,STAIR,_local(well),FLIGHT,FLIGHT)]
			links.append(pair)

	# The other two go by way of the hall, this one straight along the well.
	func _approach(edge: Link,f: Space.Floor,lane: float,pad: float,reverse: bool) -> void:
		if foot!=Foot.SIDE:
			super(edge,f,lane,pad,reverse)
			return
		var points := PackedVector3Array([Vector3(0.,f.y,strip),Vector3(-pad,f.y,strip),Vector3(-pad,f.y,lane)])
		if reverse: points.reverse()
		edge.path.append_array(points)


static func storeys(home: Street.Home, deck: Space) -> Array:
	var id := "%s/%s%d"%[deck.id,"b" if home.planned else "h",home.name]
	var begin := _foot(home)
	var plot := _plot(home,id,begin)
	var stairs: Stairs
	if plot.floors.size()>1: stairs = Stairs.new(plot,begin)
	var links: Array[Array] = []
	if stairs: links = stairs.links
	var usual := early(home)
	var face := null if home.hall() else Facade.shop(home.size,home.style==Street.FLATS)
	var out := home.inside().basis
	var result := []
	for i in plot.floors.size():
		var level := new(plot,i,links,begin,home.hall())
		level.turn = out
		level.face = face
		level.facing = Basis(Vector3.UP,PI+home.turn*PI*.5)
		level.plain = usual
		if stairs: level.stairway = stairs.plot
		result.append(level)
	return result


# Some houses had a door before all of them got one. People have searched their
# cabinets, so nothing in there may move.
static func early(home: Street.Home) -> bool:
	return home.early and home.style in [Street.SHOP,Street.FLATS] and home.floors<=3 \
		and home.size.x>=6.2 and home.size.x<=WIDE and home.size.z>=(5.4 if home.floors==1 else 7.) and home.size.z<=12.6


static func _foot(home: Street.Home) -> int:
	var span := home.span()-Vector2(0.,home.recess)
	if span.y-2.*DEPTH<STAIR.y+.08: return Foot.SIDE
	return Foot.FRONT if span.y<7. or (span.x<6.2 and span.y<8.15) else Foot.REAR


static func _plot(home: Street.Home, id: String, begin: int) -> Space.Plot:
	var site := City.Site.new()
	site.kind = USES[home.style]
	site.variant = home.variant
	site.main_count = 1
	var plot := Space.Plot.new()
	plot.id = id
	plot.site = site
	plot.across = Vector2.RIGHT
	plot.direction = Vector2.DOWN
	var span := home.span()
	var shell := Rect2(home.door-span.x*.5,-home.recess,span.x,span.y)
	var ground := Rect2(shell.position.x,0.,span.x,span.y-home.recess)
	site.parts = [AABB(Vector3(shell.position.x,0,shell.position.y),Vector3(span.x,home.size.y,span.y))]
	site.bounds = site.parts[0]
	var inner := ground.grow(-DEPTH)
	var count := 1 if home.hall() else home.floors
	var rise := home.size.y if home.hall() else RISE
	var well := Rect2()
	if count>1:
		if begin==Foot.SIDE:
			well = Rect2(inner.end-Vector2(STAIR.y+.08,STAIR.x),Vector2(STAIR.y,STAIR.x))
			var ahead := well.position.y-inner.position.y
			if well.position.x<inner.position.x or ahead<LEAST or (ahead<SMALL and well.position.x-inner.position.x<1.):
				well = Rect2()
				count = 1
		else:
			well = Rect2(inner.end-STAIR-Vector2(0.,.08),STAIR)
			if span.x>WIDE: well.position.x = PATH+.18
	for i in count:
		var f := Space.Floor.new()
		f.outline = shell if i else ground
		f.y = i*rise
		f.rise = rise
		# The roof lies a little lower than a floor would.
		f.clearance = rise-Space.SLAB-(ROOF if i==count-1 else 0.)
		f.storey = i
		f.width = Street.DOOR.x
		f.shaft = well
		# The way in, the way past the stair and its foot.
		var from := f.outline.position.y
		var pad := Rect2(well.position.x,well.end.y-FLIGHT,well.size.x,FLIGHT)
		var hall := Rect2(-PATH,from,2.*PATH,inner.end.y-from)
		var cross := Rect2(-PATH,pad.position.y,well.end.x+PATH,FLIGHT)
		if well.has_area() and begin==Foot.FRONT:
			pad.position.y = well.position.y
			hall.size.y = pad.end.y-from
			cross.position.y = pad.position.y
		elif well.has_area() and begin==Foot.SIDE:
			pad = Rect2(well.position,Vector2(FLIGHT,well.size.y))
			hall.size.y = well.position.y-from
			cross = Rect2(-PATH,well.position.y-FLIGHT,2.*PATH,FLIGHT).merge(Rect2(pad.position.x,well.position.y-FLIGHT,FLIGHT,FLIGHT))
		f.routes.assign([hall,cross,pad])
		plot.floors.append(f)
	return plot


func _init(building: Space.Plot, level: int, stairs: Array[Array], begin := Foot.REAR, tall := false) -> void:
	plot = building
	index = level
	foot = begin
	hangar = tall
	floor_data = plot.floors[level]
	local = floor_data.outline
	hall = floor_data.routes[0]
	cross = floor_data.routes[1]
	if level>0:
		slabs.append(local)
		for edge in stairs[level-1]:
			wells.append(edge)
			slabs = cut(slabs,edge.opening)
	if level<stairs.size(): climbs.assign(stairs[level])
	clear.append(hall)
	var inner := local.grow(-DEPTH)
	if hangar: _room(inner)
	else: _divide(inner)
	if level==0:
		rooms[0].door = Vector2(0.,LEAF)
		rooms[0].width = Street.DOOR.x
	if floor_data.shaft.has_area():
		var well := floor_data.shaft
		clear.append(well)
		clear.append(cross)
		if foot==Foot.FRONT: clear.append(Rect2(well.position.x-.1-AISLE,well.position.y,AISLE+.1,well.size.y))


# From the wall with the door to the rear, and from the way in to the side.
func _divide(inner: Rect2) -> void:
	# In front of the stair, so that both are on the same side of the wall. Above
	# an arcade the storeys reach further forward than the stair.
	var middle := inner.end.y-STAIR.y-.25 if foot==Foot.REAR else DEPTH-.17
	if middle-inner.position.y<(2.5 if foot==Foot.REAR else 2.2):
		_room(inner)
		return
	var lines: Array[float] = [inner.position.y,middle,inner.end.y]
	if middle-inner.position.y>LONG+.01: lines.insert(1,(inner.position.y+middle)*.5)
	var two := foot==Foot.REAR and inner.size.x+2.*DEPTH>WIDE+.001
	var side := PATH+STAIR.x+.36
	for i in lines.size()-1:
		var last := two and i==lines.size()-2
		var room := _room(Rect2(inner.position.x,lines[i],side-inner.position.x if last else inner.size.x,lines[i+1]-lines[i]))
		if i==0: continue
		var wall := Screen.new(Vector2(inner.position.x,lines[i]),Vector2(inner.end.x,lines[i]))
		room.door = Vector2(0.,lines[i])
		room.width = INNER
		wall.doors.append(Vector2(-inner.position.x,INNER))
		screens.append(wall)
		if not last: continue
		var next := _room(Rect2(side,lines[i],inner.end.x-side,lines[i+1]-lines[i]))
		next.door = Vector2(side+1.3,lines[i])
		next.width = INNER
		wall.doors.append(Vector2(next.door.x-inner.position.x,INNER))
		screens.append(Screen.new(Vector2(side,lines[i]),Vector2(side,inner.end.y)))
		clear.append(Rect2(-PATH,lines[i]-1.1,next.door.x+INNER*.5+PATH,1.1))


func _room(area: Rect2) -> Room:
	var r := Room.new()
	r.area = area
	r.kind = City.WORKS if hangar else City.HOUSING
	r.tall = Street.DOOR.y
	r.first = rooms.is_empty()
	r.door = Vector2(0.,area.position.y)
	rooms.append(r)
	return r


# A street door of its own keeps the weather out, and the facade is that of
# the whole house, turned towards the street.
func wall() -> Facade: return face
func gates() -> Array: return []
func aspect(out: Vector3) -> Vector3: return (facing*out).round()
func compass(out: Vector3) -> Vector3: return turn*out
