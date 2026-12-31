extends "res://tests/world/ring/park_walk.gd"
## The same walk through parks that park_survey.gd has drawn: a small one with a
## pond, one with a brook and a core, and a larger one with a lake.
const SITES := [[114514,-96256,59392,1536,Vector2i(3,7)],[61223,2358656,-131200,1136,Vector2i(14,15)],[114514,2004992,-489472,992,Vector2i(0,6)]]
var parcels


func run() -> void:
	var only := OS.get_cmdline_user_args()
	for n in SITES.size():
		if not only.is_empty() and str(n) not in only: continue
		var s: Array = SITES[n]
		level = s[3]
		var chunk := Stage.Grid.Ring.Chunk.new(s[0],s[1],s[2],4096)
		var a := Stage.Grid.Arrival.new(s[0],chunk.start_x+s[4].x*256+128,chunk.start_z+s[4].y*256+128)
		parcels = a.history.city.plan.parcels
		plan = Plan.of(a.history.city.plan.volume.parks[Vector3i(s[4].x,level,s[4].y)])
		print(plan.site.name," ",plan.cells.size())
		var bays: Array[Vector2i] = []
		for c in plan.cells:
			for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]: if c+d not in bays: bays.append(c+d)
		if stage.get_parent():
			body.free()
			body = CharacterBody3D.new()
			stage.free()
			stage = Stage.new()
		build(a,bays)
		await walk(a.history)
	print("PARKS WALK ","FAIL %d"%failures if failures else "OK")
	quit(1 if failures else 0)


func beyond(gate) -> bool:
	var c := plan.bay_at(gate.at-gate.dir*3.)
	return parcels.has(Vector3i(c.x,level,c.y))


func dry_places() -> Array[Vector2]:
	var found: Array[Vector2] = []
	for way in plan.ways:
		var p := way.p[way.p.size()/2]
		if found.size()<4 and way.spans.is_empty(): found.append(p)
	return found
