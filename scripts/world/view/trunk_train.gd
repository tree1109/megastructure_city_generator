extends Node3D
## Driverless trains on the lines that still have power, for as long as nobody
## can come close to them: express_line.gd has the ones that people ride on.
## Their places follow from the clock of that railway alone.
const Prop := preload("res://scripts/world/view/prop_material.gd")
const Site := preload("res://scripts/world/ring/trunk_site.gd")
const Plan := Site.Plan
const UP := Vector3.UP
const CARS := 12
const CAR := 25.6
const SPEED := Plan.TOP
const PUSH := .7
const EVERY := Plan.INTERVAL/SPEED # Seconds between two trains of one direction.
const BRAKE := SPEED*SPEED/PUSH*.5 # Metres to come to rest,
const SLOW := SPEED/PUSH # and seconds.
# A stop costs exactly one interval. Beyond it the trains therefore run as if
# there were none, and every line of a route can be timed on its own.
const DWELL := EVERY-SLOW
const LANE := 2.6
const SIGHT := preload("res://scripts/world/view/lod.gd").SKYLINE
const STORE := Plan.SHED # Middle of a train waiting in the shed at either end.
enum { METAL = 1, WINDOW = 3, PAINT = 4, GLOW = -1 }
static var _bodies: Array[ArrayMesh] = []
var clock := 0.
var others := {} # Lines whose trains somebody else shows, by key.
var _stream
var _fleet: Array[MultiMeshInstance3D] = []


# Boxes of a car around the middle of the track, nose towards -Z.
static func car(nose: bool,alive: bool) -> Array:
	var body := "d9d6c8" if alive else "7d776a"
	var finish := PAINT if alive else METAL
	var size := 15. if nose else 24.8
	var c := Vector3(0,0,4.9 if nose else 0.)
	var list := [[c+UP*2.25,Vector3(3.4,3.2,size),body,finish],[c+UP*.75,Vector3(3.2,.7,size),"4b5659",METAL],[c+UP*3.95,Vector3(2.7,.5,size),body,finish],
		[c+UP*1.45,Vector3(3.46,.34,size),"a5472c",PAINT],[c+UP*2.75,Vector3(3.46,.75,size*.92),"ffd9a0" if alive else "1f2a2e",GLOW if alive else WINDOW]]
	if nose:
		for n in 5:
			var high := 1.-n*.16
			list.append([Vector3(0,.5+1.75*high,-3.6-n*2.),Vector3(3.4*(1.-n*.13),3.5*high,2.1),body,finish])
		if alive: list.append([Vector3(0,1.3,-12.7),Vector3(1.4,.35,.3),"fff0cf",GLOW])
	return list


func setup(stream) -> void:
	_stream = stream
	if _bodies.is_empty(): for nose: bool in [false,true]: _bodies.append(_mesh(car(nose,true)))
	for body in _bodies:
		var row := MultiMeshInstance3D.new()
		row.multimesh = MultiMesh.new()
		row.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		row.multimesh.mesh = body
		row.custom_aabb = AABB(Vector3(-2e4,-1e3,-2e4),Vector3(4e4,8e3,4e4))
		add_child(row)
		_fleet.append(row)


static func _mesh(boxes: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var groups := {}
	for box in boxes: groups.get_or_add([box[2],box[3]],[]).append(box)
	for look in groups:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for box in groups[look]: tool.append_from(BoxMesh.new(),0,Transform3D(Basis.from_scale(box[1]),box[0]))
		var paint := Prop.solid(Color(look[0]),.45,.5 if look[1]==METAL else 0.)
		if look[1]==GLOW:
			paint.set_shader_parameter("glow",Color(look[0]))
			paint.set_shader_parameter("glow_energy",1.6)
		tool.set_material(paint)
		tool.commit(mesh)
	return mesh


# Stops on the way of the trains, which may run against the line.
static func _stops(line: Plan.Line) -> PackedFloat32Array:
	var stops := PackedFloat32Array()
	if line.ends.x: stops.append(STORE)
	for run in line.passes: if run.station>=0.: stops.append(run.station)
	if line.halt>=0.: stops.append(line.halt)
	if line.ends.y: stops.append(line.length-STORE)
	for n in stops.size(): stops[n] = line.way_to(stops[n]) if line.pace>0. else line.way[-1]-line.way_to(stops[n])
	if line.pace<0.: stops.reverse()
	return stops


# Way made some seconds after the brakes were first applied before a stop.
static func _through(t: float) -> float:
	if t<SLOW: return SPEED*t-.5*PUSH*t*t
	t -= SLOW+DWELL
	return BRAKE if t<0. else BRAKE+.5*PUSH*t*t


# Middles of all trains bound one way along the ring, metres along the line.
static func places(line: Plan.Line,forward: bool,now: float) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	var gap := SPEED*EVERY
	var length := line.way[-1]
	var start := minf(line.start,line.start+line.length*line.pace)
	var ends := line.ends if line.pace>0. else Vector2i(line.ends.y,line.ends.x)
	# Everything is reckoned in the direction of travel, from the first point.
	var stops := PackedFloat32Array()
	for s in _stops(line): stops.append(s if forward else length-s)
	if not forward: stops.reverse()
	var first := ends.x if forward else ends.y
	var last := ends.y if forward else ends.x
	var phase := fposmod(start,gap)
	var lead := SPEED*fposmod(now,EVERY)
	# Place on the first point's own scale of a train that never stops.
	var origin := fposmod(lead-phase,gap) if forward else fposmod(lead+EVERY*.5*SPEED+phase+length,gap)
	var free := origin
	while free<length:
		var clear := true
		for stop in stops: clear = clear and absf(free-stop)>=BRAKE
		if clear and (not first or free>stops[0]) and (not last or free<stops[-1]): found.append(free)
		free += gap
	for n in stops.size():
		# Seconds since a train applied its brakes, for each one still held up.
		var t := fposmod(origin-stops[n]+BRAKE,gap)/SPEED
		while t<2.*SLOW+DWELL:
			var s := stops[n]-BRAKE+_through(t)
			t += EVERY
			if n==0 and first and s<stops[0]-.01: continue # They all start here,
			if n==stops.size()-1 and last and s>stops[-1]+.01: continue # or end here.
			if s>=0. and s<=length: found.append(s)
	for n in found.size():
		if not forward: found[n] = length-found[n]
		found[n] = line.place_of(found[n] if line.pace>0. else length-found[n])
	return found


func _process(_delta: float) -> void:
	if not _stream or not _stream.grid: return
	var rows: Array = [[],[]]
	var seen := {}
	var center: Vector2 = Vector2(_stream.grid.center-_stream.grid.base*16)*256.
	for id: Vector2i in _stream.grid.plans:
		var trunks: Site = _stream.grid.plans[id].history.city.plan.volume.trunks
		for section in trunks.sections:
			var line := section.line
			if not line.alive or seen.has(line.key) or others.has(line.key): continue
			seen[line.key] = true
			_run(section,_stream.grid.local_offset(id),center,rows)
	for n in 2:
		var many: MultiMesh = _fleet[n].multimesh
		if many.instance_count<rows[n].size(): many.instance_count = rows[n].size()+24
		many.visible_instance_count = rows[n].size()
		for i in rows[n].size(): many.set_instance_transform(i,rows[n][i])


func _run(section: Site.Section,offset: Vector3,center: Vector2,rows: Array) -> void:
	for forward: bool in [true,false]:
		var sign_ := 1. if forward==(section.line.pace>0.) else -1.
		for middle in places(section.line,forward,clock):
			var p := section.at(middle)+offset
			if Vector2(p.x,p.z).distance_to(center)>SIGHT: continue
			for i in CARS:
				var s := middle+(i-(CARS-1)*.5)*CAR
				var a := section.at(s-8.,sign_*LANE)
				var b := section.at(s+8.,sign_*LANE)
				var way := b-a
				if way.is_zero_approx(): continue # Past the end of the line, where both ends fall on one point.
				if i==0: way = -way
				rows[1 if i in [0,CARS-1] else 0].append(Transform3D(Basis.looking_at(way,UP),(a+b)*.5+offset-UP*(section.line.drop()-.1)))
