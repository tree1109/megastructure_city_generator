extends RefCounted
## Plan of the storeys in one part of a building: stairs, corridors and rooms.
## The walk-in storeys are built from it and the windows of every distance
## follow it, so it depends on the site alone. Metres from the entrance: X runs
## along the street and Y out of the building.
const City := preload("res://scripts/world/ring/city_blocks.gd")
# By profile.
const STOREY := [4.,9.,6.,8.,6.]
const CORRIDOR := [3.,6.,6.,4.,4.]
const MODULE := [7.5,18.,13.,12.,11.] # Width of a room.
const LOBBY := 8. # Ground floor of a station.
const SKIN := .32 # Outer wall.
const SMALLEST := 12. # Parts narrower than this have no floors.
var outline: Rect2
var shaft: Rect2
var cross: Rect2 # Corridor between the sides.
var hall: Rect2 # From there to the front.
var bridge: Rect2 # From there to the stairs.
var width: float # Of the corridors.
var kind: int
var count: int # Storeys, each `rise` high.
var rise: float
var ground: bool


func _init(site: City.Site, index: int) -> void:
	var part := site.parts[index]
	kind = site.profile()
	ground = part.position.y==site.key.y
	count = storey_count(site,part)
	rise = part.size.y/count
	outline = footprint(site,part)
	var top := index
	for i in range(site.interior_count()-1,-1,-1):
		if habitable(site.parts[i]):
			top = i
			break
	var core := footprint(site,site.parts[top])
	# Leave room for two flights, a ladder and two full turn platforms.
	var size := Vector2(minf(6.,core.size.x*.26),clampf(core.size.y*.23,6.6,8.))
	shaft = Rect2(core.position+core.size*Vector2(.5,.31)-size*.5,size)
	width = minf(CORRIDOR[kind],minf(outline.size.x*.2,outline.size.y*.22))
	var x := 0. if ground else shaft.get_center().x
	var z := maxf(outline.position.y+outline.size.y*.55,shaft.end.y+width*.5+1.2)
	cross = Rect2(outline.position.x,z-width*.5,outline.size.x,width)
	hall = Rect2(x-width*.5,cross.end.y,width,outline.end.y-cross.end.y)
	bridge = Rect2(shaft.get_center().x-width*.5,shaft.end.y,width,cross.position.y-shaft.end.y)


static func habitable(part: AABB) -> bool:
	return minf(part.size.x,part.size.z)>=SMALLEST and part.size.y>0.


static func storey_count(site: City.Site, part: AABB) -> int:
	var lobby := part.position.y==site.key.y and site.kind==City.STATION
	return maxi(1,floori(part.size.y/(LOBBY if lobby else STOREY[site.profile()])))


static func footprint(site: City.Site, box: AABB) -> Rect2:
	var out := Vector2(site.tap.x-site.entry.x,site.tap.z-site.entry.z).normalized()
	var along := Vector2(out.y,-out.x)
	var a := Vector2(box.position.x-site.entry.x,box.position.z-site.entry.z)
	var b := Vector2(box.size.x,box.size.z)
	return Rect2(a.dot(along),a.dot(out),b.dot(along),b.dot(out)).abs()


## Rooms side by side in the strip on one side of the hall.
static func rooms(use: int, strip: float, depth: float) -> int:
	if depth<3. or strip<3.8: return 0
	return maxi(1,roundi(strip/MODULE[use]))


## Width and depth of the strips left and right of the hall, inside the walls.
func strips() -> Vector3:
	return Vector3(hall.position.x-outline.position.x-SKIN,outline.end.x-SKIN-hall.end.x,outline.end.y-SKIN-cross.end.y)
