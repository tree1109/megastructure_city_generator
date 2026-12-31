extends SceneTree
const Pools := preload("res://scripts/assets/asset_pools.gd")
const Registry := Pools.Registry
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const City := Arrival.Space.City
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<8: printerr(label)
	failures += 1


func _initialize() -> void:
	var ids := {}
	for family in Registry.FAMILIES:
		check(family.IDS.size()==family.NAMES.size(),"Mismatched definitions")
		for id: String in family.IDS:
			var data := Registry.lookup(id)
			check(not ids.has(id) and data.kind==family.IDS.find(id),"Invalid ID "+id)
			check(data.size[data.size.min_axis_index()]>0. or not data.rule.is_empty(),id)
			check(FileAccess.file_exists("res://"+data.source),"Source "+id)
			ids[id] = true
	check(Registry.lookup("unknown").is_empty(),"Unknown asset")
	var defaults: Pools = Pools.snapshot()
	var rng := RandomNumberGenerator.new()
	var reference := RandomNumberGenerator.new()
	var trial := RandomNumberGenerator.new()
	rng.seed = 114514
	reference.seed = rng.seed
	for key: String in Pools.POOLS:
		var p: Dictionary = Pools.POOLS[key]
		check(Pools.names(key).size()==p.weights.size(),key)
		if p.has("kinds"):
			for kind in p.kinds:
				if kind!=Pools.NONE: check(key in Pools.for_asset(p.family.IDS[kind]),key)
		for i in 512:
			var old: int
			match key:
				"traffic","freight": old = Pools.S.VAN if reference.randf()<(.3 if key=="traffic" else .63) else Pools.S.CAR
				"lane","stop": old = reference.randi_range(Pools.S.BENCH,Pools.S.HYDRANT if key=="lane" else Pools.S.BINS)
				"industrial","domestic": old = p.kinds[reference.randi()%3]
				"monsoon": old = Pools.Trees.BAMBOO if reference.randf()<.42 else Pools.Trees.DRYLEAF
				_:
					if p.family==Pools.Stock:
						var ticket: float = minf(reference.randf()*100.,99.99999)
						var slot := 0
						while ticket>=p.weights[slot]:
							ticket -= p.weights[slot]
							slot += 1
						old = p.kinds[slot]
					else: old = reference.randi_range(0,3 if key in ["tint","factory"] or p.family==Pools.House else 4)
			check(defaults.pick(key,rng)==old and reference.state==rng.state,"Seed drift "+key)
		var values: Array = p.weights.duplicate()
		values.fill(0)
		check(not Pools.apply(key,values),"All-zero profile")
		values[-1] = 1
		check(Pools.apply(key,values),"Override "+key)
		values.fill(100)
		var edited: Pools = Pools.snapshot()
		check(defaults.weights(key)==p.weights and edited.weights(key)[-1]==1 and edited.weights(key).is_read_only(),"Snapshot isolation")
		for i in 50:
			check(edited.pick(key,trial)==(p.kinds[-1] if p.has("kinds") else p.weights.size()-1),"Forced candidate")
		check(Pools.apply(key,p.weights),"Restore")
	for bad in [[-1,3],[1,101],[true,0],[1],[1,2,3]]: check(not Pools.apply("traffic",bad),"Invalid weight")
	check(not Pools.apply("missing",[1]),"Unknown context")
	_buildings()
	for key in ["loose_daily","home_food","home_drink","works_extra"]:
		check(Pools.POOLS[key].weights.reduce(func(a,b): return a+b)==100,"Percent table "+key)
	print("Assets ",ids.size()," pools ",Pools.POOLS.size()," failures ",failures)
	quit(int(failures>0))


func _buildings() -> void:
	var history: Arrival.History = Arrival.generate(61223,2361344,-129024).history
	var base := history.city
	for key in City.IDS: check(Pools.apply(key,[0,0,0,0,1]),key)
	var forced := City.new(base.plan,base.built_networks)
	for key in City.IDS: Pools.apply(key,Pools.POOLS[key].weights)
	check(not forced.counts.has(0) and forced.counts.size()==City.IDS.size(),"Every building role")
	for site in forced.sites:
		check(site.variant==4,"Forced facade "+City.IDS[site.kind])
		if site.kind==City.PUMP: check(bool(site.services & City.WATER),"Water service")
		if site.kind==City.SUBSTATION: check(bool(site.services & City.POWER),"Power service")
	check(base.sites.any(func(site): return site.variant!=4),"Previously built city unchanged")
