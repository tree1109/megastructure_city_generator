extends "res://tests/world/ring/core_ramps.gd"
const Grid := Stage.Services
const LiftDrive := preload("res://scripts/world/ring/lift_drive.gd")
const C := Vector2i(2,2)


func run() -> void:
	var h := Arrival.new(61223,2355776,-142784).history
	var fresh := Grid.new(h,false,{})
	check(fresh.damaged[Grid.W].is_empty() and fresh.damaged[Grid.E].is_empty(),"No damage before ageing")
	check(fresh.island.size()==fresh.power.toward.size(),"Reachability matches original local sources")
	var changes := {}
	var grid := Grid.new(h,true,changes)
	var key := grid.feeds[C]
	var tap := grid.tap(C,592)
	check(grid.broken(Grid.E,key) and grid.broken(Grid.W,tap),"Deterministic outage site")
	check(grid.tap(C,215)==Grid.NONE,"No tap on the bare ground")
	check(not grid.fault(Grid.W,Grid.NONE,false),"Cannot restore imaginary junction")
	grid.switch_feed(C)
	check(grid.mains(C) and grid.broken(Grid.W,tap),"Power repair independent of pipe break")
	var id := grid.island[key]
	var budget := grid.spare[id]
	grid.motor(C,true)
	check(grid.spare[id]==budget-Grid.LIFT_KW,"Motor demand")
	grid.motor(C,false)
	check(grid.spare[id]==budget,"Demand released on stop")
	grid.fault(Grid.W,tap,false)
	check(grid.flow(tap)>0. and grid.pressure[tap]<420.,"Hydraulic loss")
	grid.draw(tap,0.,func(): return "無空位")
	check(not changes.has("refill"),"Inventory rejection must not drain the tap")
	grid.draw(tap,0.,func(): return "")
	check(changes.refill[tap]>0.,"Only an accepted transfer starts refill")
	grid.switch_feed(C)
	check(not grid.mains(C) and grid.live(key),"Local breaker does not shut off upstream feed")
	grid.switch_feed(C)
	check(grid.mains(C),"Close local breaker")
	# Knock out every substation. Even an intact pipe now has no pressure.
	for p in grid.power.sources: grid.fault(Grid.E,p,true)
	check(grid.island.is_empty() and grid.pressure.is_empty(),"No phantom sources on plan boundaries")
	check(grid.activate(C) and not grid.activate(C),"Backup cannot be stacked")
	grid.consume(C,3.)
	var restored := Grid.new(h,true,changes)
	check(restored.reserve(C)==42. and restored.flow(tap)==0. and not restored.mains(C),"Reserve survives streaming, does not feed pumps")
	for p in restored.power.sources: restored.fault(Grid.E,p,false)
	check(restored.mains(C) and restored.flow(tap)>0.,"Upstream recovery")
	for p in restored.water.sources: restored.fault(Grid.W,p,true)
	check(restored.pressure.is_empty() and restored.mains(C),"Separately sever water sources")
	check(not Grid.new(h,false,{}).broken(Grid.E,key),"Runtime damage never mutates generator")
	for p in h.fallen:
		check(not grid.fault(Grid.W,p,false) and not grid.fault(Grid.E,p,false),"Rubble cannot be repaired as a pipe")
	var drive := LiftDrive.new(PackedFloat32Array([1.,100.,240.,400.]))
	drive.request(3)
	while drive.height<150.: drive.advance(.1)
	while drive.moving(): drive.advance(.1,false)
	check(drive.floor_index==1,"Blackout stops at nearest lower landing, not trip origin")
	print("Service grid failures: ",failures)
	quit(int(failures>0))
