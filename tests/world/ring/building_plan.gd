extends SceneTree
const Buildings := preload("res://scripts/world/ring/city_blocks.gd")
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func generate(seed_value: int, x: int, z: int, verify := false) -> Dictionary:
	var volume := Volume.new(Ring.new(seed_value),x,z)
	var plan := Plan.new(volume)
	var nets := {}
	for i in 4: nets[i] = Net.new(plan,i)
	var road: Net = nets[Net.ROAD]
	var blocks := Buildings.new(plan,nets)
	print("Buildings ",x," ",z," ",blocks.counts," levels ",blocks.levels)
	var result := {}
	var nearby := {}
	for site in blocks.sites:
		var p := site.key
		var key := road.global_key(p)
		if not result.has(key): result[key] = []
		var shape := []
		for part in site.parts: shape.append(AABB(part.position-road.position(p),part.size))
		result[key].append([site.kind,site.frontage,site.services,site.entry-road.position(p),shape])
		if not verify: continue
		var box := site.bounds
		check(box.position.y==p.y and volume.cell_at(p.x,p.z).floors.has(p.y),"Anchored to deck")
		check(plan.parcels[p].kind in [Plan.HOME,Plan.INDUSTRY,Plan.HUB],"Buildable zone")
		if site.kind not in [Buildings.PUMP,Buildings.SUBSTATION]:
			check(plan.parcels[p].uses.has(site.kind),"Matching planned uses")
		if site.kind==Buildings.PUMP: check(nets[Net.WATER].sources.has(p),"Water source")
		if site.kind==Buildings.SUBSTATION: check(nets[Net.POWER].sources.has(p),"Power source")
		for part in site.parts:
			check(box.grow(.01).encloses(part) and part.has_volume(),"Solid within bounds")
		if not nearby.has(p): nearby[p] = []
		for other in nearby[p]: check(not box.intersects(other),"No overlap")
		nearby[p].append(box)
		for member in volume.pieces: check(not box.intersects(member.box),"No structural collision")
		for void_space in volume.voids: check(not box.intersects(void_space.box),"No blocked voids")
		var mask := 0
		for net: Net in nets.values():
			for link in net.edges+net.ports:
				if p!=link.a and p!=link.b: continue
				for j in link.points.size()-1:
					var a := link.points[j]
					var b := link.points[j+1]
					check(box.grow(6.).intersects_segment(a,b)==null,"Clear trunk and core")
					if Geometry3D.get_closest_point_to_segment(site.tap,a,b)==site.tap: mask |= 1<<net.kind
		check(mask==site.frontage and (mask & Buildings.ROAD)!=0,"Real road frontage and taps")
	if verify:
		for key in blocks.sites_at:
			var lot := plan.parcels[key]
			var totals := {}
			var occupied := 0
			for site in blocks.sites_at[key]:
				if site.kind in [Buildings.PUMP,Buildings.SUBSTATION]: continue
				if occupied==0: check(site.kind==lot.primary,"First free plot matches dominant use")
				occupied += 1
				totals[site.kind] = totals.get(site.kind,0)+1
			for i in lot.uses.size():
				var residual := absf(totals.get(lot.uses[i],0)-occupied*lot.shares[i]*.01)
				check(residual<1.,"Parcel quota off by a whole building")
		for n in blocks.counts: check(n>0,"Each use represented")
		var no_road := Net.new(plan,Net.ROAD)
		no_road.edges.clear()
		no_road.ports.clear()
		nets[Net.ROAD] = no_road
		check(Buildings.new(plan,nets).sites.is_empty(),"No roads, no frontage")
	return result


# Where the plan put things. Old quarters take some of it away again, and only
# in windows that sit where the game puts them. See old_quarter.gd.
func _initialize() -> void:
	Buildings.Grown.enable(false)
	var base := generate(61223,96000,-106496,true)
	check(base.size()>20 and generate(61223,96000,-106496)==base,"Repeatable")
	check(generate(101,96000,-106496)!=base,"Seed variation")
	var shifted := generate(61223,96000+256,-106496)
	for p in base:
		if p.x>367: check(shifted.get(p)==base[p],"Shifted origin and ports")
	check(generate(61223,Ring.LENGTH+96000,-106496)==base,"Periodic")
	check(generate(61223,1760000,-2045952).is_empty(),"Ocean")
	print("Building plan failures: ",failures)
	quit(failures)
