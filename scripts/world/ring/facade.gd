extends RefCounted
## Storeys and windows of one upright wall box. Every distance draws from this
## record: the walk-in storeys cut the openings, streamed bays and the skyline
## paint the same ones. A renderer may leave parts out, never add its own.
##
## The windows follow the floor plan. The front has the rooms left of the hall,
## the hall and the rooms right of it, a side has the service bay, the end of
## the corridor and the depth of the end room, the rear has the service bay
## alone. Every such stretch is divided into equal bays with a window in the
## middle, one or two to a room. Smaller houses, which have no floor plan, use
## the outer stretches only.
const Layout := preload("res://scripts/world/ring/storey_layout.gd")
const City := Layout.City
## Sill, head and width of an opening are 32nds of their storey or bay.
const GRAIN := 32
const MULLION := .13 # One in the middle of every opening.
const RECESS := .24 # From the wall back to the panes.
const PIER := .3 # Least wall between a door and the next window.
const WIDE := 9.5 # A room above this width has two windows.
# Openings of the towers by variant, sill and head by use.
const OPENING := [16,11,19,13,15]
const LIGHTS := [Vector2i(10,22),Vector2i(6,22),Vector2i(10,20)]
const USES := {City.HOUSING:0,City.STATION:1,City.PUMP:2,City.SUBSTATION:2}
# Width, sill and head of everything else, from style FIRST on. HOUSE and the
# following ones repeat for up to three lower storeys without windows.
enum { FIRST = 15, SCHOOL = 15, HOUSE = 16, SHOP = 20, BRIDGE = 24 }
const FORMS := [Vector3i(26,10,24),Vector3i(18,9,23),Vector3i(20,10,21),Vector3i(17,10,22)]
## Edge of the slab above, as a darker course round the building. Share of a
## storey and of the light of the wall.
const BAND := .1
const BAND_TONE := .7
## Infill between the windows of a column on the towers, by variant.
const PANEL := ["8d8574","78868a","a4a59c","84705f","6f7d80"]
const HOUSE_RISE := 4. # Storey of a roadside house and of a house on a viaduct.
const SHOP_RISE := 3.8 # Storey of a street block.
const STEPS := 255. # Of the lines between the stretches.
var style: int
var storeys: int
var rise: float
var tall: float # The whole box, with the foundation and the parapet.
var lift := 0. # Foundation below the first storey.
var facing := 0 # Quarter turns from +Z over +X.
var halls := Vector2i.ZERO # Left and right edge of the hall, seen along +X.
var ends := Vector2i.ZERO # Rear and front edge of the corridor.
var front := Vector2i.ZERO # Windows left and right of the hall.
var sides := Vector2i.ZERO # Behind and before the corridor.
var rear := 0


func _init(look: int, height: float, storey: float, count: int) -> void:
	style = look
	tall = height
	rise = storey
	storeys = mini(count,127)


## Null for plant rooms and for halls, which bring their own fittings.
static func block(site: City.Site, index: int) -> RefCounted:
	var part := site.parts[index]
	if not USES.has(site.kind) or minf(part.size.x,part.size.z)<Layout.SMALLEST: return null
	var wing := index>=site.main_count
	if wing and part.position.y>site.key.y: return null
	var plan := Layout.new(site,index)
	var wall := new(site.variant+5*USES[site.kind],part.size.y,plan.rise,plan.count)
	var out := site.tap-site.entry
	wall.facing = (0 if out.z>0. else 2) if absf(out.z)>absf(out.x) else (1 if out.x>0. else 3)
	var size := plan.outline.size
	var bay: float = Layout.MODULE[plan.kind]
	if bay>WIDE: bay *= .5
	if wing:
		# A closed volume without a floor plan.
		wall._plain(roundi(size.x/bay),roundi(size.y/bay),roundi(size.x/bay))
		return wall
	var strips := plan.strips()
	wall.front = Vector2i(_windows(plan.kind,strips.x,strips.z),_windows(plan.kind,strips.y,strips.z))
	wall.sides = Vector2i(clampi(roundi((plan.cross.position.y-plan.outline.position.y)/bay),1,3),clampi(roundi(strips.z/bay),1,7))
	wall.rear = clampi(roundi(size.x/bay),1,15)
	var a := (plan.hall.position-plan.outline.position)/size
	var b := (plan.hall.end-plan.outline.position)/size
	wall.halls = Vector2i(roundi(a.x*STEPS),roundi(b.x*STEPS))
	wall.ends = Vector2i(roundi((plan.cross.position.y-plan.outline.position.y)/size.y*STEPS),roundi((plan.cross.end.y-plan.outline.position.y)/size.y*STEPS))
	return wall


static func _windows(kind: int, strip: float, depth: float) -> int:
	var count := Layout.rooms(kind,strip,depth)
	if count and strip/count>WIDE: count *= 2
	return mini(count,7)


# Equal bays all along a wall, over both outer stretches.
func _plain(across: int, along: int, behind: int) -> void:
	front.x = mini(across/2,7)
	front.y = mini(across-front.x,7)
	halls = Vector2i.ONE*(roundi(STEPS*front.x/(front.x+front.y)) if across else 0)
	sides.x = mini(along/2,3)
	sides.y = mini(along-sides.x,7)
	ends = Vector2i.ONE*(roundi(STEPS*sides.x/(sides.x+sides.y)) if along else 0)
	rear = mini(behind,15)


static func _small(look: int, blank: int, size: Vector3, buried: float, storey: float, pitch: float) -> RefCounted:
	var wall := new(look+blank,size.y,storey,maxi(1,floori((size.y-buried)/storey+.001)))
	wall.lift = buried
	var bays := Vector2i(maxi(1,roundi(size.x/pitch)),maxi(1,roundi(size.z/pitch)))
	wall._plain(bays.x,bays.y,bays.x)
	return wall


## A roadside house. Its box starts `buried` metres below the ground.
static func house(size: Vector3, buried := 0.) -> RefCounted:
	return _small(HOUSE,0,size+Vector3.UP*buried,buried,HOUSE_RISE,6.4)


## Shops keep their fittings on the ground floor and party walls at the sides.
static func shop(size: Vector3, open_sides: bool) -> RefCounted:
	var wall := _small(SHOP,1,size,0.,SHOP_RISE,4.6)
	if not open_sides: wall._plain(wall.front.x+wall.front.y,0,0)
	return wall


static func school(size: Vector3) -> RefCounted:
	var wall := _small(SCHOOL,0,size,0.,SHOP_RISE,4.2)
	wall._plain(wall.rear,0,wall.rear)
	return wall


## Houses on a bridge, and the inhabited piers below them.
static func bridge(size: Vector3, buried := 0., lower := 1) -> RefCounted:
	return _small(BRIDGE,lower,size,buried,HOUSE_RISE,6.6)


## Lower storeys without windows.
func blank() -> int: return style&3 if style>=HOUSE else 0


## Width, sill and head of the openings.
func form() -> Vector3i:
	if style>=FIRST: return FORMS[0 if style==SCHOOL else style/4-3]
	var light: Vector2i = LIGHTS[style/5]
	return Vector3i(OPENING[style%5],light.x,light.y)


## Storeys from `from` up to `to` as a wall of their own.
func slice(from: int, to: int) -> RefCounted:
	var wall = get_script().new(style-mini(from,blank()),(to-from)*rise,rise,to-from)
	for key in [&"facing",&"halls",&"ends",&"front",&"sides",&"rear"]: wall.set(key,get(key))
	return wall


## Openings of the wall towards `normal`, an axis of the box, where it is
## `span` metres wide. X is the middle, from that of the wall along UP×normal,
## and Y the width.
func openings(normal: Vector3, span: float) -> PackedVector2Array:
	var list := PackedVector2Array()
	var turn := posmod((0 if normal.z>.5 else 2 if normal.z<-.5 else 1 if normal.x>.5 else 3)-facing,4)
	var lines := halls if turn==0 else ends if turn!=2 else Vector2i.ONE*int(STEPS)
	var counts := front if turn==0 else sides if turn!=2 else Vector2i(rear,0)
	var way := -1. if turn==1 or turn==2 else 1. # Measured from the left or the rear.
	var share := form().x/float(GRAIN)
	for stretch: Vector3 in [Vector3(0,lines.x,counts.x),Vector3(lines.x,lines.y,1),Vector3(lines.y,STEPS,counts.y)]:
		if stretch.y<=stretch.x: continue
		var pitch := (stretch.y-stretch.x)/STEPS/maxf(stretch.z,1.)*span
		for i in int(stretch.z):
			list.append(Vector2(way*(stretch.x/STEPS*span+(i+.5)*pitch-span*.5),pitch*share))
	# _wall in the walk-in storeys goes along the side.
	if way<0.: list.reverse()
	return list


## Those that fit between a door and the next corner. The rest are walled up.
static func between(windows: PackedVector2Array, from: float, to: float) -> PackedVector2Array:
	var list := PackedVector2Array()
	for bay in windows:
		if bay.x-bay.y*.5>=from+PIER and bay.x+bay.y*.5<=to-PIER: list.append(bay)
	return list


## Sill and head above the floor, in metres.
func sill_height() -> float: return rise*form().y/GRAIN
func head_height() -> float: return rise*form().z/GRAIN


# Channels of the shaders. Counterpart in shaders/world/facade.gdshaderinc.
# Whole numbers of up to 24 bits, or their fraction of a power of two, which
# is what a float carries unharmed.

func _front_bits() -> int: return halls.x|halls.y<<8|front.x<<16
func _side_bits() -> int: return ends.x|ends.y<<8|rear<<16
func _count_bits() -> int: return style|storeys<<5|front.y<<12|sides.y<<15


## Finish of an instanced box, which spans whole storeys. Holds storeys<<11.
func box_finish(finish: int) -> float: return float(finish|_count_bits()<<6)


## Alpha of an instanced box `height` metres tall, which may end within its
## last storey.
func box_alpha(height: float) -> float:
	return (_front_bits()|clampi(roundi((storeys-height/rise)*32.),0,31)<<19)/16777216.


## Stands in for the historical wear, which moves in with the exposure.
func box_sides() -> float: return float(_side_bits()|facing<<20|sides.x<<22)
static func box_weather(exposure: float, wear: float) -> float:
	return floorf(clampf(exposure,0.,1.)*4095.)+4096.*floorf(clampf(wear,0.,1.)*4095.)


## UV2 of a skyline corner. `corner` is -1 or 1 on X and Z, 0 to 1 on Y.
func corner_uv(corner: Vector3) -> Vector2:
	var at := Vector2(corner.x,corner.z)
	for i in facing: at = Vector2(-at.y,at.x)
	return Vector2(3.+(_count_bits()|sides.x<<18|int(at.x>0.)<<20|int(at.y>0.)<<21),(corner.y*tall-lift)/rise)


## Kept in the fractions of the bay, where the skyline stores its owner.
func owner_share() -> Vector2: return Vector2(_front_bits()/524288.,_side_bits()/1048576.)
