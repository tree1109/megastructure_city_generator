extends "res://scripts/assets/environment_assets.gd".Special
## Whole bays given to a single use: reservoirs, farms, unfinished blocks,
## recycling plants, data centres and memorial gardens.
## They replace the buildings of a bay but keep its streets, networks and
## columns. Groups of two by two bays share a use. Everything follows from
## world coordinates and the zoning of the bay itself.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const FIELD := 8 # Bays. At most one reservoir group and one farm group per field and storey.
const EDGE := 88. # Outer limit beside open air, behind the perimeter road.
const FAR := 108.
const INNER := 14. # From the middle of the street to the fence.
const RECYCLED := .15 # Share of the industrial groups beside a main column.
const COMPUTED := .05 # Share of the unlit industrial groups.
const MOURNED := .55 # Share of the planted groups, which have no streets.
const PATH := 5. # From the middle of a memorial garden to its hedges.
const LEAST := 24. # Clear height worth using.

class Lot:
	var key: Vector3i
	var kind: int
	var area: Rect2
	var corner: Vector2 # Signs of its quadrant, seen from the junction.
	var height: float
	var seed_id: int
	var role := 0 # Of the four yards of a larger use.

	# Trees may stand among the rows of graves, not in the built yards.
	func planted() -> bool: return role&1==1


# Use of a bay, or -1. Unsuitable bays of a group keep their buildings.
static func kind_at(plan: Plan,key: Vector3i) -> int:
	var v := plan.volume
	var lot: Plan.Parcel = plan.parcels.get(key)
	if not lot or lot.kind not in [Plan.HOME,Plan.INDUSTRY,Plan.NATURE] or lot.core or lot.frame!=Plan.Frame.BLOCK: return -1
	if v.is_partial(key) or v.corner_core(Vector2i(key.x,key.z)): return -1
	# Factories choose their decks first.
	var factories = v.get("factories")
	if factories and factories.holds(key): return -1
	var i := (v.x>>8)-(Plan.SIDE>>1)+key.x
	var k := (v.z>>8)-(Plan.SIDE>>1)+key.z
	var group := Vector2i(i>>1,k>>1)
	if lot.kind==Plan.NATURE:
		return MEMORIAL if v.sampler._corner(group.x,key.y,group.y,v.PERIOD>>1,499)<MOURNED else -1
	for kind: int in [RESERVOIR,FARM]:
		var salt := hash(Vector3i(posmod(i>>3,v.PERIOD>>3),key.y,(k>>3)^v.data.sub_seed(471+kind,256)))
		if group!=Vector2i((i>>3)*4+(salt&3),(k>>3)*4+((salt>>2)&3)): continue
		match kind:
			RESERVOIR: if lot.light==1. and lot.links>=2: return kind # Rain falls in.
			FARM: if lot.light>=.28 and lot.light<1.: return kind
	if lot.kind==Plan.INDUSTRY and lot.light<1. and _beside_main(v,Vector2i(group.x*2+1-i+key.x,group.y*2+1-k+key.z)):
		if v.sampler._corner(group.x,key.y,group.y,v.PERIOD>>1,487)<RECYCLED: return RECYCLING
	# Machines need cooling and power, never daylight.
	if lot.kind==Plan.INDUSTRY and lot.light<.28 and lot.links>=2 and v.sampler._corner(group.x,key.y,group.y,v.PERIOD>>1,491)<COMPUTED: return DATA
	# Work stopped along the edges of the plate, wherever it had reached.
	var halted := v.sampler._corner(group.x,key.y,group.y,v.PERIOD>>1,479)<.3
	if not halted or lot.light<.28: return -1
	for d: Vector3i in Plan.Volume.SIDES:
		if not v.surrounding_cell(key.x+d.x,key.z+d.z).floors.has(key.y) or v.is_partial(key+d): return UNFINISHED
	return -1


# Waste comes down with the sewer main of a column at the group.
static func _beside_main(v: Plan.Volume,middle: Vector2i) -> bool:
	for dz in range(-1,2):
		for dx in range(-1,2):
			if v.cores.has(middle+Vector2i(dx,dz)): return true
	return false


# The quadrant the ordinary building would have used.
static func quadrant(plan: Plan,key: Vector3i,kind: int,center: Vector3,corner: Vector2,room: float,salt: int) -> Lot:
	if room<LEAST: return null
	var far := Vector2.ONE*FAR
	var here: Plan.Parcel = plan.parcels[key]
	for axis in 2:
		var d := Vector3i(int(corner.x),0,0) if axis==0 else Vector3i(0,0,int(corner.y))
		var other: Plan.Parcel = plan.parcels.get(key+d,plan.rim.get(key+d))
		if not other or plan.volume.is_partial(key+d) or other.frame!=here.frame: far[axis] = EDGE
	# A main column that goes on to the next storey takes the outer corner.
	var post: Plan.Volume.Member = plan.volume.posts.get(Vector2i(key.x+int(corner.x>0),key.z+int(corner.y>0)))
	if post and post.stops[-1]>key.y: far = far.min(Vector2.ONE*(Plan.BAY*.5-post.box.size.x*.5-4.))
	var middle := Vector2(center.x,center.z)
	var lot := Lot.new()
	lot.key = key
	lot.kind = kind
	lot.corner = corner
	lot.area = Rect2(middle+corner*(PATH if kind==MEMORIAL else INNER),Vector2.ZERO).expand(middle+corner*far)
	lot.height = minf(room,192.)
	lot.seed_id = salt
	# Every bay holds each yard once, turned by its place in the group.
	lot.role = (int(corner.x>0)+2*int(corner.y>0)+((plan.volume.x>>8)+key.x+(plan.volume.z>>8)+key.z))&3
	return lot
