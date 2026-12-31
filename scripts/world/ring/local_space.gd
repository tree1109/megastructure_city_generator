extends RefCounted
## One structural deck, in the parent volume's X/Z metres and absolute Y.
## Never convert global ring metres to floats. A plot is identified by its
## quadrant within the global bay, not by its index in a preview window.
const History := preload("res://scripts/world/ring/site_history.gd")
const City := History.City
const Volume := History.Volume
const Net := History.Net
const Facade := preload("res://scripts/world/ring/facade.gd")
const Layout := Facade.Layout
const VERSION := 2
const SLAB := .4
var key: Vector3i
var global_key: Vector3i
var id: String
var history: History
var record: History.Record
var plots: Array[Plot] = []
var hulks: Array = [] # Ruins of buildings that burnt out in the war.
var roads: Array[Dictionary] = []
var reason := ""


class Floor:
	var outline: Rect2
	var y: float
	var rise: float
	var clearance: float
	var kind: int
	var part: int # Of the site, and the storey counted within it.
	var storey: int
	var entry := Vector3.INF
	var width: float
	var routes: Array[Rect2] = []
	var shaft: Rect2
	var equipment: Rect2
	var service: Rect2
	var debris: Rect2

	func category(point: Vector2, after: bool) -> String:
		if not outline.has_point(point): return "室外"
		if shaft.has_point(point): return "井道"
		if equipment.has_point(point): return "設備"
		if service.has_point(point): return "維修縫"
		if after and debris.has_point(point): return "落石"
		for path in routes:
			if path.has_point(point): return "主通道"
		return "室內"


class Plot:
	var id: String
	var site: City.Site
	var floors: Array[Floor] = []
	var approach: Rect2
	var street_start := NAN # Without a street of the plan in front.
	var direction: Vector2
	var across: Vector2
	var entrance: Vector2
	var road_cut := false
	var collapsed := false

	# In the street-facing basis the door is at (0,0), the rear at negative depth.
	func project(r: Rect2) -> Rect2:
		var a := entrance+across*r.position.x+direction*r.position.y
		var b := entrance+across*r.end.x+direction*r.end.y
		return Rect2(a,b-a).abs()

	func footprint(box: AABB) -> Rect2:
		var a := Vector2(box.position.x,box.position.z)-entrance
		var b := Vector2(box.end.x,box.end.z)-entrance
		var delta := b-a
		return Rect2(a.dot(across),a.dot(direction),delta.dot(across),delta.dot(direction)).abs()


func _init(data: History, p: Vector3i) -> void:
	history = data
	key = p
	var net := data.networks[Net.ROAD]
	global_key = net.global_key(p)
	var volume := data.city.plan.volume
	id = "%d/%d/%s"%[volume.data.world_seed,VERSION,global_key]
	record = data.decks.get(p)
	if not record or not data.city.plan.parcels.has(p):
		reason = "此處沒有結構樓板"
		return
	var lot := data.city.plan.parcels[p]
	var center := net.position(p)
	# Roads shared by two bays have one canonical ID and the same midpoint.
	for d: Vector3i in Net.DIR:
		var q := p+d
		var end := center+Vector3(d)*City.HALF
		var found := false
		for road in data.city.streets:
			if road.get_center()==(center+end)*.5:
				found = true
				break
		if not found: continue
		var other := net.global_key(q)
		var pair := [global_key,other]
		pair.sort()
		roads.append({"id":"%d/%d/%s/%s"%[volume.data.world_seed,VERSION,pair[0],pair[1]],
			"end":end,"direction":d,"broken":data.fallen.has(p) or data.fallen.has(q)})
	for site in data.city.sites:
		if site.key!=p: continue
		if data.gutted.has(site):
			hulks.append(data.gutted[site])
			continue
		var plot := Plot.new()
		plot.site = site
		plot.collapsed = record.broken!=0
		var delta := site.bounds.get_center()-center
		plot.id = id+"/%d"%[int(delta.x>0)+2*int(delta.z>0)]
		plot.entrance = Vector2(site.entry.x,site.entry.z)
		plot.direction = Vector2(site.tap.x-site.entry.x,site.tap.z-site.entry.z).normalized()
		plot.across = Vector2(plot.direction.y,-plot.direction.x)
		for road in roads:
			if (site.tap-center).normalized()!=Vector3(road.direction): continue
			plot.road_cut = road.broken
			var a := Vector2(center.x,center.z)-plot.entrance
			var b := Vector2(road.end.x,road.end.z)-plot.entrance
			plot.street_start = minf(plot.across.dot(a),plot.across.dot(b))
		subdivide(plot,record.debris!=0)
		plots.append(plot)
	if plots.is_empty():
		reason = "自然區保留空地" if lot.kind==History.Plan.NATURE else "缺少臨路用地或上方淨空"
		if lot.kind==History.Plan.RESERVE: reason = "保留地 · "+lot.reason


func empty_reason(after: bool) -> String:
	if after and record and record.broken: return "樓板於第 %d 年坍塌，建築失去支撐"%record.broken
	return reason


func floors_at(index: int, after: bool) -> Array[Floor]:
	if index<0 or index>=plots.size() or not empty_reason(after).is_empty(): return []
	return plots[index].floors


static func subdivide(plot: Plot, debris: bool) -> void:
	var site := plot.site
	for index in site.interior_count():
		if not Layout.habitable(site.parts[index]): continue
		var part := site.parts[index]
		var plan := Layout.new(site,index)
		var r := plan.outline
		var w := plan.width
		for i in plan.count:
			var f := Floor.new()
			f.kind = plan.kind
			f.part = index
			f.storey = i
			f.y = part.position.y+i*plan.rise
			f.rise = plan.rise
			f.clearance = plan.rise-SLAB
			f.width = w
			f.outline = plot.project(r)
			f.shaft = plot.project(plan.shaft)
			f.routes.assign([plot.project(plan.hall),plot.project(plan.cross),plot.project(plan.bridge)])
			if plan.ground and i==0:
				f.entry = site.entry
				plot.approach = plot.project(Rect2(-w*.5,0,w,City.ACCESS))
			f.service = plot.project(Rect2(r.position,Vector2(r.size.x,1.)))
			f.equipment = plot.project(Rect2(r.position+Vector2(1,1),Vector2(3,3)))
			if debris and i==0 and plan.ground:
				f.debris = plot.project(Rect2(r.end-Vector2(5,5),Vector2(4,4)))
			plot.floors.append(f)
