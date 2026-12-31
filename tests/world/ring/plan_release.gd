extends SceneTree
## A plan that nobody holds any more is freed whole, and so is what a page of
## the skyline laid out for itself. Parts of a city that point back at their
## owner with a strong reference would keep all of it for good.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const AT := Vector2i(2365440,-129024)
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	push_error(label)
	failures += 1


func objects() -> int: return int(Performance.get_monitor(Performance.OBJECT_COUNT))


# Weak references to a plan and the parts that know their owner.
func plan() -> Dictionary:
	var made := Arrival.generate(61223,AT.x,AT.y)
	var city: Arrival.Space.City = made.history.city
	var v := city.plan.volume
	return {"history":weakref(made.history),"terrain":weakref(made.terrain),"city":weakref(city),"quarantine":weakref(city.quarantine),"grown":weakref(city.grown),
		"volume":weakref(v),"routes":weakref(v.routes),"factories":weakref(v.factories),"trunks":weakref(v.trunks),"sewage":weakref(v.routes.works.sewage)}


func page() -> void:
	var made := Page.new()
	made.build(Arrival.Ring.Chunk.new(61223,AT.x,AT.y,Arrival.Volume.SPAN),{},true)


func _initialize() -> void:
	# What cities share, such as regional roads, is remembered from the first.
	plan()
	page()
	var before := objects()
	var parts := plan()
	for part: String in parts: check(parts[part].get_ref()==null,"Nobody frees the %s of a plan"%part)
	parts.clear()
	check(objects()-before<50,"A plan leaves %d objects behind"%(objects()-before))
	before = objects()
	page()
	check(objects()-before<50,"A page of the skyline leaves %d objects behind"%(objects()-before))
	print("Plan release: ","ok" if failures==0 else "%d failures"%failures)
	quit(1 if failures else 0)
