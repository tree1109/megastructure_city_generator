extends SceneTree

const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Plan := preload("res://scripts/world/ring/district_plan.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func compare(a: Plan, b: Plan, delta: Vector2i) -> void:
	for key in a.parcels:
		var other := key-Vector3i(delta.x,0,delta.y)
		if other.x<0 or other.x>=Volume.SIDE or other.z<0 or other.z>=Volume.SIDE: continue
		check(b.parcels.has(other) and a.parcels[key].kind==b.parcels[other].kind,"Overlapping decks")
		if b.parcels.has(other):
			var src := a.parcels[key]
			var dst := b.parcels[other]
			check(src.uses==dst.uses and src.shares==dst.shares,"Mixed use at %s"%key)
	for key in a.land:
		var other := key-delta
		if other.x<0 or other.x>=Volume.SIDE or other.y<0 or other.y>=Volume.SIDE: continue
		check(b.land.has(other),"Ground continuity")


func validate(a: Plan) -> void:
	check(a.parcels.size()==a.volume.deck_count,"Every deck assigned")
	var hubs: Array[Vector2i] = []
	for key in a.parcels:
		var parcel := a.parcels[key]
		var cell := a.volume.cell_at(key.x,key.z)
		check(not cell.shaft and cell.floors.has(key.y),"No use in empty space")
		var total := 0
		var prior := 100
		check(parcel.uses.size() in [1,2,3] and parcel.uses[0]==parcel.primary,"Primary first")
		for percent in parcel.shares:
			check(percent>0 and percent<=prior,"Ordered uses")
			total += percent
			prior = percent
		check(total==100 and parcel.uses.size()==parcel.shares.size(),"Shares sum to 100")
		if parcel.kind in [Plan.NATURE,Plan.RESERVE] or parcel.automatic:
			check(parcel.primary==parcel.kind and parcel.shares[0]==100,"No development across protected sites")
		if parcel.kind==Plan.HUB:
			check(parcel.core and parcel.links>=3 and parcel.floors>=3,"Transfer capacity")
			for other in hubs:
				check(Vector2i(key.x,key.z).distance_squared_to(other)>2,"Adjacent hubs")
			hubs.append(Vector2i(key.x,key.z))
		if parcel.kind==Plan.HOME: check(parcel.light>=.28 and parcel.links>0,"Housing access")
	for key in a.land:
		var cell := a.volume.cell_at(key.x,key.y)
		check(a.land[key].kind==Plan.NATURE and cell.floors.is_empty() and cell.terrain>0,"Open land")


func _initialize() -> void:
	var current := Ring.new(Ring.DEFAULT_SEED)
	var city := Plan.new(Volume.new(current,-104448,59392))
	validate(city)
	print("Default seed ",Ring.DEFAULT_SEED," primary uses ",city.use_counts)
	for n in city.use_counts: check(n>0,"All uses in the reference city")
	compare(city,Plan.new(Volume.new(current,-104192,59392)),Vector2i.RIGHT)
	var ring := Ring.new(61223)
	var a := Plan.new(Volume.new(ring,96000,-106496))
	print("Default ",a.counts," land ",a.land.size())
	for kind in [Plan.HOME,Plan.INDUSTRY,Plan.HUB,Plan.NATURE]:
		check(a.counts[kind]>0,"Reference site missing use "+str(kind))
	validate(a)
	compare(a,Plan.new(Volume.new(ring,96256,-106496)),Vector2i.RIGHT)
	compare(a,Plan.new(Volume.new(ring,96000,-106752)),Vector2i.UP)
	# Keep the exact same floors, then change only the macro climate.
	var site := a.volume
	for cell in site.bays:
		cell.environment[1] = -38.
		cell.environment[2] = 2.
	var frozen := Plan.new(site)
	check(frozen.counts[Plan.HOME]<a.counts[Plan.HOME],"Cold dry climate affects site choice")
	check(frozen.counts[Plan.HUB]==a.counts[Plan.HUB],"Climate change preserves structural candidates")
	check(frozen.parcels.size()==a.parcels.size(),"Zoning leaves floor area intact")
	var ocean := Plan.new(Volume.new(ring,1760000,-2045952))
	check(ocean.parcels.is_empty() and ocean.land.is_empty(),"Deep sea")
	for value in [0,61223,2147483647]:
		var data := Ring.new(value)
		for z in range(-1400000,1400000,24000):
			if data.sample_at(0,z)[3]<70.: continue
			var left := Plan.new(Volume.new(data,-256,z))
			var right := Plan.new(Volume.new(data,256,z))
			validate(left)
			compare(left,right,Vector2i(2,0))
			print("Seam ",value," ",left.counts)
			break
	print("District plan failures: ",failures)
	quit(failures)
