extends SceneTree
## Doors of a freight train and its platforms are on the right of the way it is
## laid. So lines only go on into others that run the same way, and where two
## leave a hub on one track the wrong way round, each has its own platform.
const Way := preload("res://scripts/world/ring/freight_way.gd")
const Plan := Way.Plan
# World and place: the quick start, a stretch elsewhere, and a hub that two
# lines leave side by side.
const AT := [[114514,2703637,-67202],[114514,2359296,-60000],[61223,3428352,159744]]
const REACH := 90000.
var failures := 0
var joints := 0
var across := 0
var lent := 0


func check(good: bool,title: String) -> void:
	if good: return
	failures += 1
	print(title)


func _initialize() -> void:
	for at: Array in AT: _around(Plan.new(Plan.Urban.new(Plan.Ring.new(at[0]))),at[1],at[2])
	print("Joints ",joints,", platforms across ",across,", shared ",lent)
	check(joints>10 and across>0 and lent>0,"Enough to look at")
	print("Freight way failures: ",failures)
	quit(failures)


func _around(plan: Plan,x: int,z: int) -> void:
	var strips := {}
	for plain in plan.net.near(x,z,Vector2(1.,1.),REACH): strips[plain.key] = Way.survey(plan,plain)
	for strip: Way.Strip in strips.values():
		for way: int in [-1,1]:
			var laid := Way.new(strip)
			var next := laid.beyond(way)
			if not next: continue
			if not strips.has(next.key): strips[next.key] = Way.survey(plan,next)
			var s := laid.last if way>0 else laid.first
			var before := laid.frame(s-way*20.)
			laid.extend(way,strips[next.key])
			var after := laid.frame(s+way*20.)
			check(before.origin.distance_to(after.origin)<44. and before.basis.x.dot(after.basis.x)>.999,"%s goes on into %s the same way, without a jolt: %.1f m, %.4f"%[strip.key,next.key,before.origin.distance_to(after.origin),before.basis.x.dot(after.basis.x)])
			joints += 1
	for strip: Way.Strip in strips.values():
		var own := Way.new(strip)
		for far in 2:
			var hub := _hub(strip,far)
			for item: Array in plan._along_with(strip.plain,far):
				if not hub: continue
				if not strips.has(item[0].key): strips[item[0].key] = Way.survey(plan,item[0])
				var beside: Way.Strip = strips[item[0].key]
				var other := _hub(beside,item[1])
				check(other!=null,"Both lines call at the hub")
				if not other: continue
				var there := Way.new(beside)
				there.lay(strip.line.x,strip.line.z)
				own.lay(strip.line.x,strip.line.z)
				var a := own.frame(hub.s)
				var b := there.frame(other.s)
				var same: bool = item[1]==far
				check(a.origin.distance_to(b.origin)<1.,"%s and %s stop at one place, %.1f m apart"%[strip.key,beside.key,a.origin.distance_to(b.origin)])
				check((a.basis.x.dot(b.basis.x)>0.)==same,"Which way they face")
				check(same or hub.across and other.across,"A platform on either side")
				check(not same or hub.lent!=other.lent,"One of two lines builds the platform")
				across += int(not same)
				lent += int(same)
		for stop in strip.stops:
			check(stop.hub or stop.s>strip.shared.x and stop.s<strip.line.length-strip.shared.y,"%s of %s has its own bridge"%[stop.title,strip.key])


func _hub(strip: Way.Strip,far: int) -> Way.Stop:
	for stop in strip.stops: if stop.hub and (stop.s>strip.line.length*.5)==(far==1): return stop
	return null
