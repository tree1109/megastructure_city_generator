extends SceneTree
## Automated works: sizes, near-blind walls, siting, bearing and seams.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Lots := V.Factories
const Form := Lots.Form
const SITES := [Vector2i(2410496,-116736),Vector2i(2410496,-174080),Vector2i(2377728,-157696),Vector2i(2385920,-124928),Vector2i(2353152,-161792)]
var failures := 0


func check(value: bool,message: String) -> void:
	if value: return
	failures += 1
	if failures<30: push_error("FAILED "+message)


func _initialize() -> void:
	_forms()
	var count := {}
	for at in SITES: _site(at,count)
	_seams()
	check(count.get("deck",0)>0 and count.get("land",0)>0,"Works on decks and in the country")
	print(count," failures ",failures)
	quit(1 if failures else 0)


func _forms() -> void:
	var numbers := {}
	var silent := 0
	for id in range(1,81):
		var shape: Vector2i = Lots.SHAPES[id%Lots.SHAPES.size()]
		check(shape.x*shape.y>=2 and shape.x*shape.y<=8,"Two to eight blocks")
		var form := Form.new(shape,id%4,id)
		var panes := 0
		for part in form.parts:
			var b := part.t.basis
			check(b.is_finite() and b.determinant()>.001,"Closed part")
			if part.finish==Form.GLASS: panes += 1
		check(panes<=(24 if id%4==Form.Style.TWIN else 12),"A handful of windows")
		var twice := Form.new(shape,id%4,id)
		check(form.parts.size()==twice.parts.size() and form.number==twice.number and form.top==twice.top,"Same seed, same works")
		if form.marks.is_empty(): silent += 1
		else: numbers[form.number] = true
	check(silent>16 and silent<60 and numbers.size()>15,"Some works carry no number and the others differ")


func _site(at: Vector2i,count: Dictionary) -> void:
	var chunk := V.Ring.Chunk.new(61223,at.x,at.y,4096)
	var history: Arrival.History = Arrival.generate(61223,chunk.center_x(),chunk.center_z()).history
	var v := history.city.plan.volume
	if not count.has("override") and v.factories.lots:
		Lots.Pools.apply("factory",[0,1,0,0])
		var forced := V.new(V.Ring.new(61223),chunk.center_x(),chunk.center_z())
		Lots.Pools.apply("factory",Lots.Pools.POOLS.factory.weights)
		check(forced.factories.lots.size()==v.factories.lots.size(),"Factory count changed")
		for i in mini(v.factories.lots.size(),forced.factories.lots.size()):
			var work := forced.factories.lots[i]
			check(work.style==Form.Style.COOLING and work.rect==v.factories.lots[i].rect,"Cooling towers on the same footprint")
		count.override = true
	for lot in v.factories.lots:
		var kind := "deck" if lot.deck else "land"
		count[kind] = count.get(kind,0)+1
		var body: Rect2 = lot.body()
		for corner in v.cores:
			var core: V.Core = v.cores[corner]
			var c := Vector2(core.center.x,core.center.z)
			var gap := c.distance_to(c.clamp(body.position,body.end))-core.OUTER
			check(gap>=20.,"Room around a core at %s"%corner)
			count.core_gap = minf(count.get("core_gap",INF),gap)
		for house in v.routes.houses: check(not body.has_point(house.point),"No house in a yard")
		if lot.deck:
			for corner in v.posts:
				var box: AABB = v.posts[corner].box
				if box.end.y>lot.y+1.: check(not body.intersects(Rect2(box.position.x,box.position.z,box.size.x,box.size.z)),"No column through the works")
			for k in lot.blocks.y+1:
				for i in lot.blocks.x+1:
					var bay: Vector2i = lot.cell+Vector2i(i,k)
					if not Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay): continue
					var key := Vector3i(bay.x,int(lot.y),bay.y)
					check(history.decks.has(key) and not history.fallen.has(key),"Deck %s holds"%key)
			for k in range(1,lot.blocks.y+1):
				for i in range(1,lot.blocks.x+1):
					var post: V.Member = v.posts.get(lot.cell+Vector2i(i,k))
					if post: check(post.kind==V.PRIMARY,"Main columns below the walls")
		else: check(V.Routes.within(v.routes.highways,lot.rect,10.).is_empty(),"Highway clear of the yard")
	for net: Arrival.History.Net in history.networks.values() if history.networks is Dictionary else history.networks:
		for edge in net.edges:
			if edge.a.y!=edge.b.y: continue
			for i in edge.points.size()-1:
				var mid: Vector3 = (edge.points[i]+edge.points[i+1])*.5
				for lot in v.factories.lots:
					if lot.deck and absf(mid.y-lot.y)<8.: check(not lot.body().has_point(Vector2(mid.x,mid.z)),"No street through the works")


# Neighbouring windows agree on every shared works.
func _seams() -> void:
	var a := _lots(2410496,-116736)
	for step in [Vector2i(4096,0),Vector2i(0,2048),Vector2i(1280,-2304)]:
		var b := _lots(2410496+step.x,-116736+step.y)
		for cell in a.lots:
			if not Rect2i(cell,a.lots[cell][0]).intersects(b.window): continue
			check(b.lots.get(cell)==a.lots[cell],"Same works at %s from another window"%cell)


func _lots(x: int,z: int) -> Dictionary:
	var v := V.new(V.Ring.new(61223),x,z)
	var origin := Vector2i((v.x>>8)-(V.SIDE>>1),(v.z>>8)-(V.SIDE>>1))
	var found := {}
	for lot in v.factories.lots: found[lot.cell+origin] = [lot.blocks,lot.deck,lot.y,lot.style,lot.id,lot.marks.size()]
	return {"lots":found,"window":Rect2i(origin,Vector2i.ONE*V.SIDE)}
