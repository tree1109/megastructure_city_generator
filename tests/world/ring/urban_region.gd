extends SceneTree

const Urban := preload("res://scripts/world/ring/urban_region.gd")
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if ok: return
	push_error(message)
	failures += 1


func _initialize() -> void:
	var ring := Urban.Ring.new(61223)
	var region := Urban.new(ring)
	_test_routes(region)
	_test_feeders()
	_test_wild(region)
	_test_footprint(region)
	_test_sample()
	print("Urban region failures: ",failures)
	quit(failures)


func _test_footprint(region: Urban) -> void:
	var site := Urban.Site.new()
	site.radius = 100.
	check(site.footprint(Vector2(99,0))<1. and site.footprint(Vector2(101,0))>1.,"Straight perimeter")
	check(site.footprint(Vector2(95,-95))>1.,"Chamfer")
	site.extension = Vector2(.71,.79)
	check(site.footprint(Vector2(95,-95))<1.,"Later wing reconnects to original parcel")
	var hits := 0
	var lost := 0
	var other := Urban.new(Urban.Ring.new(61223))
	for j in 64:
		for i in 64:
			var x := 786432+4096*i
			var z := -262144+4096*j
			var m := region.world.sample_at(x,z)
			var c := region.sample(x,z,m)
			check(c==other.sample(x+Urban.Ring.LENGTH,z,m),"Repeatable, even after a full revolution")
			if c.x>0.: hits += 1
			if c.z>0.: lost += 1
			check(c.x>0. or c.z==0.,"No breaches outside planned construction")
	check(lost>0 and lost<hits,"Separate original land and breaches")


func _test_routes(region: Urban) -> void:
	var x := 786432
	var z := -262144
	var atlas := Routes.new(region.world,x,z,false,false,region,262144)
	var count := 0
	for line in atlas.intercity:
		var p := Vector2(line.x+line.z,line.y+line.w)*.5
		if not Rect2(0,0,262144,262144).has_point(p): continue
		var origin := (p/4096.).floor()*4096.
		var local := Routes.new(region.world,x+int(origin.x),z+int(origin.y),false,false,region)
		check(Routes.distance_sq(p-origin,local.intercity)<.01,"Intercity road missing in local window")
		count += 1
	print("Road segments checked: ",count)
	check(count>10,"Expected intercity roads")


# Lone towns, detached projects and the flanks of large bodies.
func _test_feeders() -> void:
	var whole := 0
	var parts := 0
	for seed_id: int in [61223,7]:
		var ring := Urban.Ring.new(seed_id)
		var region := Urban.new(ring)
		var planner := Routes.new(ring,0,0,false,false,region)
		for n in 900:
			var i := n%30+400*(seed_id%5)
			@warning_ignore("integer_division")
			var j := n/30*7-105
			var site := region.site(i,j)
			var roads := planner._lifeline(Vector2i(i,j))
			if site.tier>=Urban.TOWN: roads += planner._feeders(i,j)
			var partner := planner._partner(Vector2i(i,j))
			if site.tier and partner!=Vector2i(i,j):
				whole += 1
				var at := Routes.new(ring,site.x-2048,site.z-2048,false,false,region)
				check(Routes.distance_sq(Vector2(2048,2048),at.highways)<1.,"Lone settlement still has no road")
			if roads.is_empty() or parts>=24: continue
			parts += 1
			for t: Routes.Trunk in roads.slice(0,2):
				var x := i*Urban.TILE+roundi(t.a.x)
				var z := j*Urban.TILE+roundi(t.a.y)
				var a := Routes.new(ring,x-2048,z-2048,false,false,region)
				check(Routes.distance_sq(Vector2(2048,2048),a.highways)<1.,"Feeder start")
				for bay in 256:
					@warning_ignore("integer_division")
					var bounds := Rect2(bay%16*256,bay/16*256,256,256)
					check(Routes.within(a.highways,bounds,22.).size()<=6,"Instance capacity")
				check(Routes.within(a.highways,Rect2(0,0,4096,4096),22.).size()+Routes.within(a.lanes,Rect2(0,0,4096,4096),12.).size()<=64,"Page capacity")
				# A fresh region planned from another window agrees.
				for d: Vector2i in [[Vector2i(256,-256),Vector2i(3840,0),Vector2i(0,3840)][posmod(x>>8,3)]]:
					var b := Routes.new(ring,x-2048+d.x+Urban.Ring.LENGTH,z-2048+d.y,false,false)
					for k in 9:
						var p := Vector2(d)+Vector2(k%3,k/3)*(4096.-Vector2(d).abs()[Vector2(d).abs().max_axis_index()])*.5
						if not Rect2(0,0,4096,4096).has_point(p): continue
						check(is_equal_approx(Routes.distance_sq(p,a.highways,1048576.),Routes.distance_sq(p-Vector2(d),b.highways,1048576.)),"Feeder moves with the window")
	print("Lone settlements ",whole," tiles with feeders ",parts)
	check(whole>0 and parts>10,"Expected feeders")


func _test_wild(region: Urban) -> void:
	for j in range(-31,32):
		for i in range(-20,20):
			var x := i*65536+2048
			var z := j*65536+2048
			var m := region.world.sample_at(x,z)
			if m[0]<200. or Urban.development(m)>.10: continue
			var volume := Volume.new(region.world,x,z)
			if not volume.routes.highways.is_empty(): continue
			print("Wilderness: ",x," ",z)
			check(volume.deck_count==0 and volume.routes.works.lines.is_empty(),"Empty land still has infrastructure")
			check(volume.routes.lanes.is_empty() and volume.routes.towns.is_empty(),"Unserved roadside village")
			return
	check(false,"No roadless wilderness")


func _test_sample() -> void:
	var total := 0
	var hits := 0
	var bins := [0,0,0,0,0]
	for seed_id: int in [61223,7,1223,875]:
		var region := Urban.new(Urban.Ring.new(seed_id))
		for i in 64:
			for j in 64:
				var x := i*65536+seed_id*131071+hash(Vector3i(i,j,44))%65536
				var z := j*65536+hash(Vector3i(i,j,33))%65536-2097152
				var m := region.world.sample_at(x,z)
				if m[0]<=0.: continue
				var c := region.sample(x,z,m)
				bins[int(c.y)] += 1
				total += 1
				if c.x>0.: hits += 1
	print("Urban land samples ",hits," / ",total," by class ",bins)
	check(total>9000 and hits>=total*.30 and hits<=total*.50,"Land-weighted calibration")
	check(not bins.has(0),"Missing city size")
