extends RefCounted
## Places behind the houses that ask something of the body: a hollow with a
## girder over it, a slab to walk down and a wall to walk up on, curtains, a
## narrow gap and a ledge to climb. Nobody has to pass through one. There is a
## wide way around it, or a street leads to the same place.
##
## These were laid out by hand, close to where a quick start of seed 114514 sets
## the traveller down, among its old streets. With planned streets a house stands
## there. All other old quarters find room for theirs in back_lots.gd.
## Metres from the corner of a bay, axes of the plan.
enum { YARD, PASSAGE, GAP, MOUND }
const SEED := 114514
const SPOTS := {
	Vector3i(10562,1536,-263):[YARD,PASSAGE,MOUND],
	Vector3i(10563,1536,-263):[GAP]
}
const DEEP := 2.1 # Nobody is hurt, not even who jumps in. See fall_harm.gd.
const YARD_AT := Vector2(199.,175.) # Middle of the hollow,
const HALF := Vector2(7.,4.75) # and half of it.
const MOUND_AT := Vector2(170.,207.5) # Middle of what was dug out for the station.
const MOUND_HIGH := 4.4
## Ground that nothing else may take, by kind.
const AREAS := {
	YARD:Rect2(182.,166.,30.,25.),PASSAGE:Rect2(230.,178.,26.,12.),
	GAP:Rect2(0.,178.,32.,12.),MOUND:Rect2(159.,200.,22.,15.)
}


static func on(history,key: Vector3i) -> Array:
	if not history.city.grown.active: return []
	return _spots(history.city.plan.volume.data.world_seed,history.built_roads.global_key(key))


static func _spots(value: int,key: Vector3i) -> Array: return SPOTS.get(key,[]) if value==SEED else []


## The same as rectangles, metres from the corner of the bay. `key` is that of
## the world, not of the window.
static func areas(value: int,key: Vector3i) -> Array: return _spots(value,key).map(func(kind: int) -> Rect2: return AREAS[kind])


static func corner(key: Vector3i) -> Vector3: return Vector3(key.x*256.,key.y,key.z*256.)


## Openings in the upper skin of a deck.
static func holes(history,key: Vector3i) -> Array[Rect2]:
	var rows: Array[Rect2] = []
	if YARD in on(history,key): rows.append(Rect2(Vector2(key.x,key.z)*256.+YARD_AT-HALF,HALF*2.))
	return rows
