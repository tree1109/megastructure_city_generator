extends SceneTree
const History := preload("res://scripts/world/ring/site_history.gd")
const Net := History.Net
const Volume := History.Volume
const Ring := Volume.Ring
var failures := 0


func check(ok: bool, message: String) -> void:
	if ok: return
	if failures<6: push_error(message)
	failures += 1


func generate(seed_value: int, x: int, z: int, verify := false) -> Dictionary:
	var volume := Volume.new(Ring.new(seed_value),x,z)
	var plan := History.Plan.new(volume)
	var nets := {}
	for i in 4: nets[i] = Net.new(plan,i)
	var blocks := History.City.new(plan,nets)
	var start := Time.get_ticks_msec()
	var history := History.new(blocks,nets)
	var result := {}
	var roof := 0
	var dark := 0
	var green := 0
	var wet := 0
	var wear := Vector2.ZERO
	var road: Net = nets[0]
	for p in plan.parcels:
		var r := history.decks[p]
		var s := r.after
		var prev := 0
		for event in r.events:
			check(event.year>=prev and event.year<=History.PRESENT,"Chronology")
			prev = event.year
		result[road.global_key(p)] = [r.events,r.broken,r.debris,r.before.depth,s.depth,s.light,s.rain,s.leak,s.wear,s.green]
		if r.broken: continue
		for value in [s.light,s.rain,s.leak,s.wear,s.green]:
			check(value>=0. and value<=1.,"Normalized")
		check(s.depth<=r.before.depth and s.light>=r.before.light,"Opening never adds shelter")
		if s.depth==0.:
			roof += 1
			wear.x += s.wear
			check(s.light==1. and is_equal_approx(s.rain,plan.parcels[p].moisture*.01),"Open sky")
		if s.green>.08: green += 1
		if s.light==0.:
			dark += 1
			wear.y += s.wear
			check(s.green==0.,"No sun, no vegetation")
			if s.leak>0.: wet += 1
		if s.depth<r.before.depth and s.depth==0.:
			check(r.debris>0 and s.rain>=r.before.rain,"Fallen roof")
	for i in 4:
		var net := history.networks[i]
		var original: Net = nets[i]
		var count := 0
		for link in original.edges:
			if history.fallen.has(link.a) or history.fallen.has(link.b): count += 1
		check(count==history.severed[i] and net.edges.size()+count==original.edges.size(),"Cut edges")
		for link in net.edges+net.ports:
			check(not history.fallen.has(link.a) and not history.fallen.has(link.b),"No broken endpoint")
		for p in net.adjacency:
			check(not history.fallen.has(p),"Removed vertex")
			for q in net.adjacency[p]: check(net.adjacency[q].has(p),"Symmetric")
		for p in net.toward: check(net.adjacency.has(p),"No phantom flow")
	print("Seed ",seed_value," decks ",plan.parcels.size()," lost ",history.breaches," new sky ",history.exposed," links ",history.severed," sites ",history.lost_sites," open ",roof," dark ",dark," green ",green," wet dark ",wet," wear ",wear/Vector2(maxi(roof,1),maxi(dark,1))," ms incl checks ",Time.get_ticks_msec()-start)
	check(volume.deck_count==plan.parcels.size() and history.decks.size()==volume.deck_count+plan.rim.size(),"Unmodified layout")
	if verify:
		check(history.breaches>0 and history.lost_sites>0 and history.exposed>0,"Destruction and openings")
		check(roof>0 and dark>0 and wet>0 and green>0,"Different climates")
		check(wear.x/maxi(roof,1)>wear.y/maxi(dark,1),"Outer layer more weathered")
	return result


func _initialize() -> void:
	var base := generate(61223,96000,-106496,true)
	check(base==generate(61223,Ring.LENGTH+96000,-106496),"Wrapped seed")
	var world := Ring.new(61223)
	var tested_seam := false
	for z in range(-1200000,1200000,32000):
		if world.sample_at(0,z)[3]<85.: continue
		var left := generate(61223,-256,z)
		var right := generate(61223,256,z)
		var shared := 0
		for p in left:
			if p.x>=-7:
				check(right.get(p)==left[p],"Seam")
				shared += 1
		tested_seam = shared>0
		break
	check(tested_seam,"Check occupied seam")
	var shifted := generate(61223,96256,-106496)
	for p in base:
		if p.x>367: check(shifted.get(p)==base[p],"Stable overlap "+str(p))
	check(generate(101,96000,-106496)!=base,"Seed")
	check(generate(61223,1760000,-2045952).is_empty(),"Ocean")
	print("Site history failures: ",failures)
	quit(failures)
