extends RefCounted
## Ground that belongs to the great freight line, as far as it is surveyed. The
## line came before the works below the cities, so none of them was built where
## a yard would reach into it. Asked from the threads that draw the city.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const CELL := 256 # Metres, 1<<8.
const EVERY := 32. # Metres between two points.
const ROOM := 104. # From the middle of a yard to the axis of a line.
static var _door := Mutex.new()
static var _known := {} # Of one world: keys of lines,
static var _points := {} # and points along them.
static var _seed := 0


# The ring is too long for the numbers of a vector.
static func _cell(x: int,z: int) -> Vector2i: return Vector2i(posmod(x,Ring.LENGTH)>>8,z>>8)


## True if the line was new.
static func tell(world_seed: int,line) -> bool:
	_door.lock()
	if world_seed!=_seed:
		_seed = world_seed
		_known = {}
		_points = {}
	var fresh := not _known.has(line.key)
	if fresh:
		_known[line.key] = true
		for n in range(0,line.points.size(),maxi(1,floori(EVERY/line.step))):
			var x: int = line.x+roundi(line.points[n].x)
			var z: int = line.z+roundi(line.points[n].z)
			var on: Vector3 = line.points[mini(n+1,line.points.size()-1)]-line.points[maxi(n-1,0)]
			var at := _cell(x,z)
			if not _points.has(at): _points[at] = []
			_points[at].append([x,z,line.points[n].y,Vector2(on.x,on.z).normalized()])
	_door.unlock()
	return fresh


## Whether a line takes a site in this world, around a middle in world metres.
static func takes(world_seed: int,x: int,z: int,room := ROOM) -> bool:
	var found := false
	_door.lock()
	if world_seed==_seed:
		for k in range(-1,2): for i in range(-1,2):
			if found: break
			for p: Array in _points.get(_cell(x+i*CELL,z+k*CELL),[]):
				if Vector2(Ring.along(p[0]-x),p[1]-z).length()<room:
					found = true
					break
	_door.unlock()
	return found


## The line next to a place in world metres: its `way`, how far `off` to the right
## of it the place is, and how `high` the rail. Nothing where none is close.
static func beside(world_seed: int,x: int,z: int) -> Dictionary:
	var best: Array = []
	var least := ROOM
	_door.lock()
	if world_seed==_seed:
		for k in range(-1,2): for i in range(-1,2): for p: Array in _points.get(_cell(x+i*CELL,z+k*CELL),[]):
			var away := Vector2(Ring.along(p[0]-x),p[1]-z).length()
			if away>=least: continue
			least = away
			best = p
	_door.unlock()
	if best.is_empty(): return {}
	var way: Vector2 = best[3]
	return {"way":way,"off":Vector2(Ring.along(x-best[0]),z-best[1]).dot(Vector2(-way.y,way.x)),"high":best[2]}
