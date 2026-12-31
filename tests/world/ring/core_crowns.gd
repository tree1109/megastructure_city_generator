extends SceneTree

const Frame := preload("res://scripts/world/ring/support_frame.gd")
const V := Frame.V
const Core := V.Core
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func inspect(post: Core, detailed: bool, fallen: Dictionary) -> void:
	var frame := Frame.new()
	frame.core(post,fallen,null,[],{},detailed)
	var peak := -INF
	var start := post.center+Vector3.RIGHT*20.
	start.y = post.shell_top+2.
	var end := start
	end.y = post.stops[-1]+10.
	var capped := false
	for part in frame.parts:
		peak = maxf(peak,(part.t*UNIT).end.y)
		if not part.solid or capped: continue
		var inv := part.t.affine_inverse()
		capped = UNIT.intersects_segment(inv*start,inv*end)!=null
	check(capped==(post.crown in [Core.Crown.FLAT,Core.Crown.TOWER]),"Roof collision "+post.crown_info())
	check(absf(peak-post.box.end.y)<.01,"Geometry peak %s vs %s"%[peak,post.crown_info()])


func _initialize() -> void:
	var world := V.Ring.new(114514)
	var v := V.new(world,-96256,59392)
	var next := V.new(world,-96256+V.BAY,59392)
	var seen := {}
	for post: Core in v.cores.values():
		var other: Core = next.cores.get(post.cell-Vector2i.RIGHT)
		check(other!=null and post.crown_info()==other.crown_info(),"Same corner across windows "+str(post.cell))
		var low := [20,64,128,18]
		var high := [32,192,512,24]
		check(post.projection>=low[post.crown] and post.projection<=high[post.crown],"Range "+post.crown_info())
		check(post.box.end.y<=v.top+.01 and absf(post.box.end.y-post.stops[-1]-post.projection)<.01,"Bounds "+post.crown_info())
		seen[post.crown] = true
		var levels := post.stops.duplicate()
		for detailed in [false,true]:
			inspect(post,detailed,{})
			inspect(post,detailed,post.seats.duplicate())
		check(levels==post.stops,"Service stops retained")
	check(seen.size()==4,"Missing crown type")
	print("Core crowns ",seen.size()," variants, ",v.cores.size()," columns, failures: ",failures)
	quit(failures)
