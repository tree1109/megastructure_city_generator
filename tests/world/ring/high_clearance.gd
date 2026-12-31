extends SceneTree
## Reproduce the empty industrial decks on both sides of the A09 seam.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const City := Arrival.Space.City
const Infill := preload("res://scripts/world/ring/street_infill.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	if failures<6: push_error(label)


func _initialize() -> void:
	var reserved := 0
	for cx in [2304000,2308096]:
		var history: Arrival.History = Arrival.generate(61223,cx,-706560).history
		var city := history.city
		var volume := city.plan.volume
		var key := Vector3i(15,1536,7) if cx==2304000 else Vector3i(0,1536,8)
		var cell := volume.cell_at(key.x,key.z)
		check(cell.floors.has(1904) and city.plan.parcels[key].kind==City.Plan.INDUSTRY,"Tall industrial bay")
		check(city.street_arms.has(key) and city._headroom(key)>0,"Served double-height street must be usable")
		var deck := Arrival.Space.new(history,key)
		var works := 0
		for plot in deck.plots:
			if plot.site.kind==City.WORKS: works += 1
			check(plot.site.bounds.end.y<=1904-volume.UNDERSIDE-8,"Keep girder clearance")
		check(works>0,"Missing industrial works at %s"%key)
		var streets := Infill.new(Arrival.Routes.new(deck),false)
		check(not streets.blocks.is_empty(),"Missing industrial infill at %s"%key)
		print("Industrial ",cx," ",key," works ",works," infill ",streets.blocks.size())
		for space in volume.voids:
			if space.kind!=volume.VOID: continue
			var at := Vector3i(space.box.get_center()/volume.BAY)
			at.y = roundi(space.box.position.y)
			if not city.plan.parcels.has(at): continue
			reserved += 1
			check(not city.sites_at.has(at) and city._headroom(at)==0,"Keep designated atria clear")
	check(reserved>0,"Retain some tall atria above decks")
	print("Reserved atria ",reserved," high clearance failures: ",failures)
	quit(failures)

