extends RefCounted
## Night lamps that the trunk line carries: those of the arterial streets and
## the bands of light on the core columns of a structure. The same places serve
## the street furniture up close and the points of light of the skyline.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const City := preload("res://scripts/world/ring/city_blocks.gd")
const Receiving := preload("res://scripts/world/ring/receiving_plan.gd")
const UP := Vector3.UP
const FIRST := 12 # Metres from the middle of the bay to the first post,
const STEP := 24 # and between two posts on one side of the street.
const LAST := 128
const HEAD := 6.73
const BAND := 48. # Between the bands of a column.
const FACES := [6,14,22,30] # Panels of the shell without a gate or a slot.


# One substation and what it lights inside a window.
class Lights:
	var site: Receiving.Site
	var streets := PackedVector3Array()
	var columns := PackedVector3Array()


# Middle of the light under a lamp head. `side` points across the street.
static func head(post: Vector3,side: Vector3) -> Vector3:
	return post+UP*HEAD-side*1.8


# Every fourth post, on alternate sides. Closer ones would melt into a line.
static func street(center: Vector3,d: Vector3i,half: float) -> PackedVector3Array:
	var found := PackedVector3Array()
	var dir := Vector3(d)
	var across := UP.cross(dir)
	var k := 1.
	for j in range(FIRST,LAST,STEP*2):
		found.append(head(center+dir*j+across*k*(half+.5),across*k))
		k = -k
	return found


static func column(post: Volume.Core) -> PackedVector3Array:
	var found := PackedVector3Array()
	var y := post.center.y+30.
	while y<post.shell_top-8.:
		for i: int in FACES:
			var n := face(i)
			found.append(Vector3(post.center.x,y,post.center.z)+n*(Volume.Core.OUTER+1.6))
		y += BAND
	return found


static func face(i: int) -> Vector3: return Vector3.BACK.rotated(UP,(i+.5)*TAU/32.)


# Lights of all streets and columns in a window, by the id of the substation.
# Those of a structure without any voltage never burn, so they are left out.
static func survey(city: City,fallen: Dictionary) -> Dictionary[int,Lights]:
	var found: Dictionary[int,Lights] = {}
	var volume := city.plan.volume
	var net = city.built_networks[City.Net.ROAD]
	for key: Vector3i in city.street_arms:
		if key.x<0 or key.z<0 or key.x>=Volume.SIDE or key.z>=Volume.SIDE or fallen.has(key): continue
		var site: Receiving.Site
		for d: Vector3i in city.street_arms[key]:
			if fallen.has(key+d) or not net.arterial(key,d) or volume.crosses_wall(key.x,key.x+d.x): continue
			if not site: site = volume.factories.feeding(key)
			if not site: break
			_of(found,site).streets.append_array(street(net.position(key),d,net.half_width(key,d)))
	for post: Volume.Core in volume.cores.values():
		if post.center.x<0. or post.center.z<0. or post.center.x>=Volume.SPAN or post.center.z>=Volume.SPAN: continue
		var site := main(volume.factories.supplies(post.cell))
		if site: _of(found,site).columns.append_array(column(post))
	return found


# Where structures meet, the lower number feeds both.
static func main(sites: Array[Receiving.Site]) -> Receiving.Site:
	var pick: Receiving.Site
	for site in sites:
		if site.state!=Receiving.DARK and (not pick or site.id<pick.id): pick = site
	return pick


static func _of(found: Dictionary[int,Lights],site: Receiving.Site) -> Lights:
	if not found.has(site.id):
		found[site.id] = Lights.new()
		found[site.id].site = site
	return found[site.id]
