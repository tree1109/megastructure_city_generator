extends SceneTree
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const Space := Routes.Space
const History := Space.History
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func _initialize() -> void:
	var plan := History.Plan.new(Space.Volume.new(Space.Volume.Ring.new(61223),96256,-106752))
	var nets := {}
	for i in 4: nets[i] = Space.Net.new(plan,i)
	var history := History.new(Space.City.new(plan,nets),nets)
	var bridges := 0
	var towers := 0
	var lost := 0
	var paths := {}
	var connected := 0
	for p in plan.parcels:
		var deck := Space.new(history,p)
		var routes := Routes.new(deck)
		if (routes.bridges.size()>0 and bridges==0) or (routes.towers.size()>0 and towers==0):
			print("Sample ",p," buildings ",deck.plots.size()," bridges ",routes.bridges.size()," towers ",routes.towers.size())
		for link in routes.bridges:
			bridges += 1
			check(link.grade<=Routes.MAX_GRADE and link.span<=Routes.MAX_SPAN,"Grade or length")
			var a := routes.bridge_route(link,0,false)
			var b := routes.bridge_route(link,0,false,true)
			check(a.reason=="" and b.reason=="","Bridge inaccessible")
			if a.reason!="": continue
			b.path.reverse()
			check(a.path==b.path and a.path[0]==deck.plots[link.a.plot].site.entry and a.path[-1]==deck.plots[link.b.plot].site.entry,"Bridge endpoints")
			check((routes.bridge_route(link,0,true).reason!="")==bool(deck.record.broken),"Bridge history")
		for t in routes.towers:
			towers += 1
			var other := t.other(p)
			var route := routes.tower_route(t,false)
			check(route.path[0]==nets[0].position(p) and route.path[-1]==nets[0].position(other),"Tower endpoints")
			if paths.has(t.lo):
				route.path.reverse()
				check(paths[t.lo]==route.path,"Reverse from adjacent deck")
			else: paths[t.lo] = route.path
			if not deck.plots.is_empty():
				var next := Space.new(history,other)
				if not next.plots.is_empty():
					connected += 1
					var start := deck.plots[0]
					var finish := next.plots[0]
					var full := routes.tower_route(t,false,start,finish)
					check(full.path[0]==start.site.entry and full.path[-1]==finish.site.entry,"Tower connects both entrances")
					var broken := start.road_cut or finish.road_cut or t.damaged
					check((routes.tower_route(t,true,start,finish).reason!="")==broken,"Access status")
			check(t.pads.size()==t.flights.size()+1,"Landing count")
			for i in t.flights.size():
				var f := t.flights[i]
				check(t.pads[i].grow(.001).has_point(f.start) and t.pads[i+1].grow(.001).has_point(f.finish),"Landing support")
				check((f.finish.y-f.start.y)/f.steps<=.1805 and 8./f.steps>=.26,"Stair dimensions")
			check((routes.tower_route(t,true).reason!="")==t.damaged,"Tower history")
			if t.damaged: lost += 1
	print("Building-to-building tower journeys ",connected)
	print("Bridges ",bridges," towers ",paths.size()," vs risers ",nets[0].vertical," lost ends ",lost)
	check(bridges>0 and towers==paths.size()*2 and paths.size()==nets[0].vertical and connected>0,"Coverage")
	print("Deck routes failures: ",failures)
	quit(int(failures>0))
