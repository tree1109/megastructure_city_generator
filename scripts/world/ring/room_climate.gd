extends RefCounted
## Air inside one storey of a ring building. Openings come from the finished
## plan and the facade, from which InteriorView builds the walls. No nodes, no
## state.
const Plan := preload("res://scripts/world/ring/interior_plan.gd")
const History := Plan.Space.History
const City := Plan.City
const Facade := Plan.Space.Facade
const HALL := "通道"
enum Repair { DOOR = 1, WINDOWS = 2, LEAK = 4 }

class Zone:
	var id: String # Room key, or the storey key for its passages.
	var frame: Transform3D
	var area: Rect2
	var height: float
	var openings: Array[Vector3] = [] # Outward X, Z and square metres.
	# Street and bridge portals come first in openings. Only the remaining
	# bays can be boarded. Their boxes are in the same frame as area.
	var windows: Array[AABB] = []
	var door := "" # Fixture that separates this room from the passage.
	var leak := 0.
	var passage := false

	func has(local: Vector3) -> bool:
		var p := frame.affine_inverse()*local
		return p.y>-.4 and p.y<height and area.has_point(Vector2(p.x,p.z))

	func gap() -> float:
		var sum := 0.
		for o in openings: sum += o.z
		return sum


static func zones(plan: Plan, frame: Transform3D, wear := 0.) -> Array[Zone]:
	var result: Array[Zone] = []
	var base := "%s/%d"%[plan.plot.id,plan.index]
	var r := plan.local
	# Works and low buildings have solid walls.
	var wall := plan.wall()
	var tall: float = wall.head_height()-wall.sill_height() if wall else 0.
	# Wall runs in plan metres: outward normal, fixed coordinate, from, to.
	var gaps := []
	var ports := plan.gates()
	for portal in plan.portals:
		var out := Vector2(portal.normal.dot(frame.basis.x),portal.normal.dot(frame.basis.z)).round()
		var at := frame.affine_inverse()*portal.door
		ports.append([out,at.x if out.x==0. else at.z,Plan.Routes.WIDTH])
	for out: Vector2 in [Vector2(0,1),Vector2(0,-1),Vector2(1,0),Vector2(-1,0)]:
		var low := r.position.x if out.x==0. else r.position.y
		var high := r.end.x if out.x==0. else r.end.y
		var cut := []
		for port in ports:
			if port[0]==out: cut = port
		var runs := [[low,high]]
		if cut:
			runs = [[low,cut[1]-cut[2]*.5],[cut[1]+cut[2]*.5,high]]
			gaps.append([out,cut[1]-cut[2]*.5,cut[1]+cut[2]*.5,minf(3.15,plan.floor_data.clearance-.12)])
		if not wall or plan.floor_data.storey<wall.blank(): continue
		# Openings run from the middle of a side along UP x normal.
		var way := out.y if out.x==0. else -out.x
		var mid := (low+high)*.5
		var windows: PackedVector2Array = wall.openings(plan.aspect(frame.basis*Vector3(out.x,0,out.y)),high-low)
		for run in runs:
			var a: float = (run[0]-mid)*way
			var b: float = (run[1]-mid)*way
			for bay in Facade.between(windows,minf(a,b),maxf(a,b)):
				var at := mid+way*bay.x
				gaps.append([out,at-bay.y*.5,at+bay.y*.5,tall,wall.sill_height()])
	for i in plan.rooms.size():
		var room := plan.rooms[i]
		var zone := _zone("%s/%d"%[base,i],room.area,frame,plan,gaps)
		if room.width>0.: zone.door = zone.id+"/door"
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([zone.id,"leak"])
		# Worn storeys have the most cracks, the top one also the roof.
		var odds := clampf(wear*.7+(.2 if plan.index==plan.plot.floors.size()-1 else 0.),0.,.8)
		if rng.randf()<odds: zone.leak = rng.randf_range(.2,.7)
		result.append(zone)
	var hall := _zone(base,r,frame,plan,gaps)
	hall.passage = true
	result.append(hall)
	return result


static func _zone(id: String, area: Rect2, frame: Transform3D, plan: Plan, gaps: Array) -> Zone:
	var zone := Zone.new()
	zone.id = id
	zone.area = area
	zone.frame = frame
	zone.height = plan.floor_data.clearance
	var r := plan.local
	var reach := Plan.DEPTH+.05
	for g in gaps:
		var out: Vector2 = g[0]
		var face := {Vector2(0,1):r.end.y-area.end.y,Vector2(0,-1):area.position.y-r.position.y,
			Vector2(1,0):r.end.x-area.end.x,Vector2(-1,0):area.position.x-r.position.x}
		if face[out]>reach: continue
		var low := area.position.x if out.x==0. else area.position.y
		var high := area.end.x if out.x==0. else area.end.y
		var width := minf(high,g[2])-maxf(low,g[1])
		if width<=0.: continue
		var normal := plan.compass(frame.basis*Vector3(out.x,0.,out.y))
		zone.openings.append(Vector3(normal.x,normal.z,width*g[3]))
		if g.size()==5:
			var along := maxf(low,g[1])
			var depth := Plan.DEPTH
			if out.x==0.:
				var z := r.end.y-depth if out.y>0. else r.position.y+depth
				zone.windows.append(AABB(Vector3(along,g[4],z),Vector3(width,g[3],0)))
			else:
				var x := r.end.x-depth if out.x>0. else r.position.x+depth
				zone.windows.append(AABB(Vector3(x,g[4],along),Vector3(0,g[3],width)))
	return zone


# Share of the outside air that reaches the room, 0 sealed to 1 open.
static func draught(zone: Zone, wind: Vector3, door_open: bool, repairs := 0) -> float:
	var size := maxf(12.,zone.area.get_area())
	var flow := Vector2(wind.x,wind.z)
	var facing := flow.normalized() if flow.length()>.1 else Vector2.ZERO
	var share := .04
	var ports := zone.openings.size()-zone.windows.size()
	for i in zone.openings.size():
		var o := zone.openings[i]
		if i>=ports and repairs & Repair.WINDOWS: continue
		share += o.z/size*(1.1+1.7*maxf(0.,-facing.dot(Vector2(o.x,o.y))))
	if zone.passage: share += .14
	else:
		if door_open: share += .10
		elif repairs & Repair.DOOR: share -= .025
		if not (repairs & Repair.LEAK): share += zone.leak*.04
	return clampf(share,0.,.85)


static func sample(zone: Zone, outside: Dictionary, mean: float, door_open := false, repairs := 0) -> Dictionary:
	var air := outside.duplicate()
	var share := draught(zone,outside.wind,door_open,repairs)
	# Concrete follows the average of the day, so sealed rooms stay milder at
	# night and cooler at noon.
	var walls := lerpf(outside.temperature,mean+2.5,.62)
	var exchange := lerpf(share,smoothstep(.015,.65,share),.65)
	air.temperature = lerpf(walls,outside.temperature,exchange)
	air.wind = outside.wind*share
	air.humidity = lerpf(minf(outside.humidity,.62),outside.humidity,exchange)
	# Vertical rain reaches cracks. Only the component blowing in through
	# an exposed window adds driven rain, independently of the roof.
	air.leak = 0. if repairs & Repair.LEAK else zone.leak
	var driven := 0.
	var wet: bool = outside.temperature>.5
	if wet and outside.precipitation>0. and not zone.passage and not (repairs & Repair.WINDOWS):
		for i in range(zone.openings.size()-zone.windows.size(),zone.openings.size()):
			var o := zone.openings[i]
			var inward := -Vector2(outside.wind.x,outside.wind.z).dot(Vector2(o.x,o.y))
			driven += o.z*smoothstep(.5,9.,inward)
		driven = minf(.65,driven*3./maxf(12.,zone.area.get_area()))
	air.precipitation = outside.precipitation*minf(1.,air.leak+driven) if wet else 0.
	if air.precipitation<.03: air.precipitation = 0.
	air.kind = "rain" if air.precipitation>0. else "clear"
	air.room = zone.id
	air.share = share
	air.driven = driven
	air.passage = zone.passage
	return air


## Air in the car of a train. `share` of it comes from outside.
static func cabin(outside: Dictionary, warmth: float, share: float) -> Dictionary:
	var air := outside.duplicate()
	air.merge({"temperature":lerpf(maxf(warmth,outside.temperature),outside.temperature,share),"wind":outside.wind*share,
		"humidity":lerpf(minf(outside.humidity,.55),outside.humidity,share),"precipitation":0.,"leak":0.,"driven":0.,
		"kind":"clear","room":"","share":share,"passage":false,"title":"車廂"},true)
	return air


static func describe(air: Dictionary) -> String:
	if air.passage: return HALL+"  ·  通風"
	var text := "密閉" if air.share<.09 else ("微風" if air.share<.22 else ("透風" if air.share<.45 else "幾乎沒有遮擋"))
	if air.precipitation>0.:
		if air.leak>0.: text += "  ·  漏水"
		if air.get("driven",0.)>0.: text += "  ·  飄雨"
	return air.get("title","室內")+"  ·  "+text
