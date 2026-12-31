extends SceneTree
const F := preload("res://scripts/world/ring/furnishing_plan.gd")
const Meshes := preload("res://scripts/world/view/furnishing_mesh.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
var failures := 0
var fixtures := 0
var debris := 0
var seen := {}


func check(ok: bool, message: String) -> void:
	if ok: return
	if failures<6: printerr(message)
	failures += 1


func verify(plan: F.Plan, record: Arrival.History.Record) -> void:
	var initial := F.new(plan,record,false)
	if fixtures==0 and initial.items:
		F.Pools.apply("tint",[0,0,100,0])
		var tinted := F.new(plan,record,false)
		check(tinted.items.all(func(item): return item.variant==2),"Fixture pool did not apply")
		F.Pools.apply("tint",F.Pools.POOLS.tint.weights)
	var aged := F.new(plan,record,true)
	var f := plan.floor_data
	var occupied: Array[Rect2] = []
	var i := 0
	for item in aged.items:
		var r := item.footprint
		var rect := plan.plot.project(r)
		var size: Vector3 = F.SIZES[item.kind]
		check(size.y<f.clearance and f.outline.encloses(rect),"Floor clearance")
		for path in f.routes:
			check(not rect.intersects(path),"Obstructed route")
		check(not rect.intersects(f.equipment) and not rect.intersects(f.shaft),"Service clearance")
		for edge: F.Plan.Vertical.Link in plan.climbs+plan.wells:
			check(not rect.intersects(edge.well),"Well obstruction")
		if item.room>=0:
			var room := plan.rooms[item.room]
			check(room.area.encloses(r),"Outside room")
			check(absf(room.door.x-r.get_center().x)-r.size.x*.5>=F.AISLE*.5-.001,"Blocked aisle")
		for other in occupied: check(not other.intersects(r),"Collision")
		occupied.append(r)
		seen[item.kind] = true
		if item.kind>=F.RUBBLE:
			debris += 1
			continue
		fixtures += 1
		var before := initial.items[i]
		check(item.kind==before.kind and item.footprint==before.footprint and item.variant==before.variant,"Changed original fixture")
		i += 1
	check(i==initial.items.size(),"Unstable fixture count")


func _initialize() -> void:
	for i in F.SIZES.size():
		var s: Vector3 = F.SIZES[i]
		var bounds := AABB(Vector3(-s.x*.5,0,-s.z*.5),s).grow(.002)
		check(bounds.encloses(Meshes.model(i).get_aabb()),"Mesh exceeds footprint "+str(i))
	var history: Arrival.History = Arrival.generate(61223,2361344,-129024).history
	var count := PackedInt32Array()
	count.resize(history.city.counts.size())
	for site in history.city.sites:
		if history.fallen.has(site.key) or count[site.kind]>=10: continue
		var net := F.Plan.Routes.new(F.Plan.Space.new(history,site.key))
		for i in net.deck.plots.size():
			var plot := net.deck.plots[i]
			if plot.site!=site: continue
			count[site.kind] += 1
			for level in mini(4,plot.floors.size()):
				verify(F.Plan.new(net,i,level,true),net.deck.record)
	for i in F.SIZES.size(): check(seen.has(i),"Missing type "+str(i))
	print("Buildings ",count," fixtures ",fixtures," waste ",debris," types ",seen.size()," failures ",failures)
	quit(int(failures>0))
