extends SceneTree

const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Ring := Routes.Ring
var failures := 0


func check(ok: bool,message: String) -> void:
	if ok: return
	push_error(message)
	failures += 1


func _initialize() -> void:
	var ring := Ring.new(61223)
	var x := 917504
	var z := -131072
	var span := 131072
	var low := Vector2i(x>>14,z>>14)
	var high := low+Vector2i.ONE*(span>>14)
	var full := Routes.new(ring,x,z,false,false,null,span)
	# Use a fresh region and leave town generation enabled on purpose.
	var stop := Semaphore.new()
	stop.post()
	var skipped := Routes.new(ring,x,z,false,false,null,span,false,stop.try_wait)
	check(skipped.interrupted and skipped.highways.is_empty(),"Abandon obsolete routes before planning streets")
	var regional := Routes.new(ring,x,z,true,false,null,span,true)
	check(not full.intercity.is_empty() and full.highways.size()>full.intercity.size(),"Exercise both road scales")
	check(regional.intercity==full.intercity,"Intercity segments match the full plan in order")
	check(regional.highways==full.intercity,"Only intercity segments appear in the regional plan")
	check(regional.towns.is_empty() and regional.lanes.is_empty() and regional.houses.is_empty(),"No roadside settlements")
	check(regional.minor[0].is_empty() and regional.minor[1].is_empty(),"No local roads")
	var region := regional.region
	check(region.arterials.is_empty() and region.shores.is_empty() and region.rings.is_empty() and region.feeders.is_empty(),"No detailed road caches")
	var main := regional.spines(low,high)
	check(not main.is_empty() and main==full.spines(low,high),"Same metropolitan axes")
	print("Regional segments ",regional.intercity.size()," / ",full.highways.size(),", axes ",main.size())
	if "--wide" in OS.get_cmdline_user_args():
		var start := Time.get_ticks_msec()
		var atlas := Routes.new(ring,0,-1048576,false,false,null,1048576,true)
		var built := Time.get_ticks_msec()
		var axes := atlas.spines(Vector2i(0,-64),Vector2i(64,0))
		print("1048.576 km: ",atlas.intercity.size()," segments in ",built-start," ms, ",axes.size()," axes in ",Time.get_ticks_msec()-built," ms")
	print("Regional route failures: ",failures)
	quit(failures)
