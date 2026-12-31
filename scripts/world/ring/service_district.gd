extends "res://scripts/assets/environment_assets.gd".Yard
## Fixed 1024 m districts share a feeder. A road lies 64 m off the column
## lattice, leaving 32 m between the centreline and the widest pillar.
const BAY := 256
const OFFSET := 64
const REACH := 2816.
const PLAN := Rect2(0,0,4096,4096)
const MARGIN := Rect2(-1120,-1120,6336,6336)
const EMPTY := Vector4(512,-512,512,-512)
const Sewage := preload("res://scripts/world/ring/sewage_plan.gd")
var sewage: Sewage

class Yard:
	var cell: Vector2i
	var kind: int
	var seed_id: int
	var height: float
	var front: bool
	var unit: Sewage.Unit # Of a treatment plant.

var yards: Array[Yard] = []
var lines := PackedVector4Array()
var exits := PackedVector2Array()
var gates := PackedVector2Array()
# Local start and end along X then Z, one pair per bay. Roads on the same
# axis meet at the same offset node, so the shader cost is independent of density.
var strips := PackedVector4Array()
var paved := PackedFloat32Array()
var _seen := {}


func _init(v, network, sampler) -> void:
	strips.resize(256)
	strips.fill(EMPTY)
	paved.resize(256)
	var ix: int = (v.x-2048)>>8
	var iz: int = (v.z-2048)>>8
	var wall: int = v.wall_x
	var local := MARGIN.grow(3*BAY)
	# Intersect each highway once with the possible collector axes.
	var cuts := [{},{}]
	for line in network.highways:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		for axis in 2:
			if a[axis]==b[axis]: continue
			var bias := 576-posmod(ix if axis==0 else iz,4)*BAY
			var lo := ceili((minf(a[axis],b[axis])-bias)/1024.)
			var hi := floori((maxf(a[axis],b[axis])-bias)/1024.)
			for n in range(lo,hi+1):
				var at := n*1024+bias
				var cross := a.lerp(b,(at-a[axis])/(b[axis]-a[axis]))
				cross[axis] = at
				if not cuts[axis].has(at): cuts[axis][at] = []
				cuts[axis][at].append(cross)
	for j in range(-posmod(iz,4)-16,32,4):
		for i in range(-posmod(ix,4)-16,32,4):
			var hub := Vector2(i+2,j+2)*BAY+Vector2.ONE*OFFSET
			if absf(v.z-2048+hub.y)>v.Ring.HALF: continue
			if not MARGIN.grow(REACH).has_point(hub): continue
			if not local.has_point(hub) and (hub.x<MARGIN.position.x or hub.x>MARGIN.end.x) and (hub.y<MARGIN.position.y or hub.y>MARGIN.end.y): continue
			var candidates: Array[Vector2i] = []
			for dz in 4:
				for dx in 4:
					if v.has_riser(i+dx,j+dz): candidates.append(Vector2i(i+dx,j+dz))
			if candidates.is_empty(): continue
			var exit := _exit(hub,cuts,network.lanes,wall,v.z-2048,v.Ring.HALF)
			if not exit.is_finite() or not _touches(hub,exit) and not local.has_point(hub): continue
			var active := false
			for corner in candidates:
				var gate := Vector2(corner*BAY)+Vector2.ONE*OFFSET
				if (gate.x<wall)!=(hub.x<wall) or absf(v.z-2048+gate.y)>=v.Ring.HALF: continue
				if not _loaded(v,sampler,ix,iz,corner): continue
				if PLAN.has_point(gate): gates.append(gate)
				# First reach the shared axis, then follow it toward the highway.
				var elbow := Vector2(gate.x,hub.y) if exit.y==hub.y else Vector2(hub.x,gate.y)
				_link(gate,elbow)
				_link(elbow,hub)
				active = true
				var low := gate-Vector2.ONE*BAY
				if low.x<wall and gate.x>=wall or v.z-2048+low.y< -v.Ring.HALF: continue
				if network.near_distance(gate)<415.*415.: continue
				_link(low,gate-Vector2.DOWN*BAY)
				_link(low,gate-Vector2.RIGHT*BAY)
				_link(gate-Vector2.DOWN*BAY,gate)
				_link(gate-Vector2.RIGHT*BAY,gate)
			if active:
				_link(hub,exit)
				if PLAN.has_point(exit) and not exits.has(exit): exits.append(exit)
	for z in 16:
		for x in 16:
			var s := strips[z*16+x]
			if maxf(s.y,s.w)<152.: continue
			var bay = v.cell_at(x,z)
			if bay.floors.is_empty() or bay.terrain<16.: continue
			if v.data.land and v.data.land.flows(v.x-2048+x*BAY,v.z-2048+z*BAY): continue
			# Decks may cross a highway. Its verge and villages stay open.
			if network.near_distance(Vector2(x+.5,z+.5)*BAY)<380.*380.: continue
			var y := Yard.new()
			y.cell = Vector2i(x,z)
			y.seed_id = hash(Vector3i(posmod(ix+x,v.PERIOD),iz+z,v.data.sub_seed(457,BAY)))
			y.front = s.y>=152.
			var damage: float = bay.environment[5]*.01
			var roll := (y.seed_id%100)*.01
			y.kind = Kind.RUINS if roll<.15+damage*.32 else (Kind.TANKS if roll<.68 else Kind.DEPOT)
			# Respect the lowest girders and the local terrain envelope.
			var top := maxf(maxf(v.height_at(x,z),v.height_at(x+1,z)),maxf(v.height_at(x,z+1),v.height_at(x+1,z+1)))
			y.height = minf(bay.floors[0]-top-v.RELIEF-v.UNDERSIDE-6.,76.+(y.seed_id>>8)%52)
			if y.height>=38.:
				yards.append(y)
				paved[z*16+x] = 1.
	sewage = Sewage.new(v,network,sampler)
	_treat(ix,iz,v)


# A treatment plant takes the place of any smaller works on its site.
func _treat(ix: int,iz: int,v) -> void:
	for plant in sewage.plants:
		yards = yards.filter(func(y: Yard) -> bool: return not y.cell in plant.cells)
		for unit in plant.units:
			var c := unit.cell
			if c.x<0 or c.y<0 or c.x>15 or c.y>15: continue
			var y := Yard.new()
			y.cell = c
			y.kind = Kind.SEWAGE
			y.unit = unit
			y.front = true
			y.seed_id = hash(Vector3i(posmod(ix+c.x,v.PERIOD),iz+c.y,v.data.sub_seed(457,BAY)))
			y.height = Sewage.ROOM
			yards.append(y)
			paved[c.y*16+c.x] = 1.


func _loaded(v,sampler,ix: int,iz: int,c: Vector2i) -> bool:
	for z in [c.y,c.y-1]:
		for x in [c.x,c.x-1]:
			var inside: bool = x>=0 and z>=0 and x<16 and z<16
			var bay = v.cell_at(x,z) if inside else sampler.cell_at(ix+x,iz+z,true)
			if not bay.floors.is_empty() and bay.terrain>0.: return true
	return false


func _exit(hub: Vector2, cuts: Array, lanes: PackedVector4Array, wall: int, origin_z: int, half: int) -> Vector2:
	var best := Vector2.INF
	var cost := REACH
	for axis in 2:
		for p: Vector2 in cuts[axis].get(int(hub[axis]),[]):
			var d := hub.distance_to(p)
			if d>=cost or d<1. or (hub.x<wall)!=(p.x<wall) or absf(p.y+origin_z)>half-12.: continue
			var blocked := false
			var area := Rect2(hub,Vector2.ZERO).expand(p).grow(55.)
			for lane in lanes:
				if not area.intersects(Rect2(Vector2(lane.x,lane.y),Vector2.ZERO).expand(Vector2(lane.z,lane.w))): continue
				var pair := Geometry2D.get_closest_points_between_segments(hub,p,Vector2(lane.x,lane.y),Vector2(lane.z,lane.w))
				if pair[0].distance_squared_to(pair[1])<55.*55.:
					blocked = true
					break
			if blocked: continue
			cost = d
			best = p
	return best


func _touches(a: Vector2,b: Vector2) -> bool:
	return Rect2(a,Vector2.ZERO).expand(b).grow(1.).intersects(MARGIN)


func _link(a: Vector2,b: Vector2) -> void:
	if a==b or not _touches(a,b): return
	var lo := a.min(b)
	var hi := a.max(b)
	var edge := Vector4(lo.x,lo.y,hi.x,hi.y)
	if _seen.has(edge): return
	lines.append(edge)
	_seen[edge] = true
	var first := Vector2i((lo/BAY).floor()).max(Vector2i.ZERO)
	var last := Vector2i((hi/BAY).floor()).min(Vector2i(15,15))
	for z in range(first.y,last.y+1):
		for x in range(first.x,last.x+1):
			var n := z*16+x
			var s := strips[n]
			if a.y==b.y:
				s.x = minf(s.x,lo.x-x*BAY)
				s.y = maxf(s.y,hi.x-x*BAY)
			else:
				s.z = minf(s.z,lo.y-z*BAY)
				s.w = maxf(s.w,hi.y-z*BAY)
			strips[n] = s
