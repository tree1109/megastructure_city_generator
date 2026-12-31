extends SceneTree
## Treatment plants: same sites from every window, on level and dry ground,
## clear of roads, posts and cores, with one unbroken main from the core.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Industry := preload("res://scripts/world/ring/industrial_yard.gd")
const V := Arrival.Volume
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


func _initialize() -> void:
	var known := {}
	var total := 0
	var units := 0
	var shared := 0
	for at: Array in [[2361344,-129024],[2362368,-128000],[2363392,-129024],[2204908,-262744],[2206956,-262744],[2355776,-142784],[2354752,-141760]]:
		var a := Arrival.new(61223,at[0],at[1])
		var v := a.history.city.plan.volume
		var works := v.routes.works
		var plan := works.sewage
		for k in range(1,V.SIDE):
			for i in range(1,V.SIDE): check(plan.core(plan._low+Vector2i(i,k))==v.cores.has(Vector2i(i,k)),"Same cores as the structure")
		for plant in plan.plants:
			total += 1
			var name := plan._low+plant.core
			var signature := [plant.cells.map(func(c): return c+plan._low),snappedf(plant.relief,.01),plant.conduits.size(),snappedf(plant.units[3].level,.01)]
			if known.has(name):
				shared += 1
				check(known[name]==signature,"Plant moved with the window %s"%name)
			known[name] = signature
			check(plant.cells.size()==6 and plant.relief<=40.,"Six units on level ground")
			check(plan.at(plant.cells[2])==plant,"Query by bay")
			for i in range(1,plant.conduits.size()):
				check(plant.conduits[i-1].b.distance_to(plant.conduits[i].a)<.1,"Unbroken main")
			for run in plant.conduits:
				if not Rect2i(0,0,16,16).has_point(run.cell): continue
				var middle := (run.a+run.b)*.5
				var ground: float = a.terrain.height(middle.x,middle.z)
				check(middle.y-ground>4.5,"Main above ground %.1f"%(middle.y-ground))
				var p := Vector2(run.a.x,run.a.z)
				if run.post:
					check(V.Routes.distance_sq(p,works.lines)>12.*12.,"Trestle beside the road %s"%p)
				for c in v.posts:
					if v.posts[c].kind==V.CORE: continue
					var away := (Vector2(middle.x,middle.z)-Vector2(c)*256.).abs()
					check(maxf(away.x,away.y)>v.posts[c].box.size.x*.5+3.4 or middle.distance_to(run.a)<1.,"Main through a post")
			for unit in plant.units:
				if not Rect2i(0,0,16,16).has_point(unit.cell): continue
				units += 1
				check(works.yards.filter(func(y): return y.cell==unit.cell).size()==1,"One works on each bay")
				check(not v.corner_core(unit.cell),"Unit under a core")
				var pad := Rect2(Vector2(unit.cell)*256.+Vector2.ONE*82.,Vector2.ONE*140.)
				for q: Vector2 in [pad.position,pad.end,pad.get_center(),pad.position+Vector2(140,0),pad.position+Vector2(0,140)]:
					check(a.terrain.height(q.x,q.y)<unit.level+.05,"Ground above the pad")
					check(V.Routes.distance_sq(q,v.routes.highways)>60.*60.,"Pad on a highway")
				for yard in works.yards:
					if yard.cell!=unit.cell: continue
					for evolved: bool in [false,true]:
						var parts := Industry.new(yard,0.,evolved,true).parts
						check(parts.size()>20,"Unit has a structure")
						for part in parts:
							check(part.frame.is_finite() and part.size.x>0. and part.size.y>0. and part.size.z>0.,"Valid part")
	check(shared>=2 and units>=12,"Windows overlap")
	print("Plants ",total," seen twice ",shared," units ",units)
	print("Sewage plan failures: ",failures)
	quit(int(failures>0))
