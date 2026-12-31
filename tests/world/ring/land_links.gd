extends SceneTree
## Every settlement of a landmass is on one road network, and a road is the
## same whichever window it is planned from. Pass --seeds=1,2 for other
## worlds, or --seeds=7 --at=6272,120 for one place in kilometres.
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Land := preload("res://scripts/world/ring/land_links.gd")
const Urban := Routes.Urban
const STEP := 2048 # Finer than the lattice the roads are planned on.
const SPAN := 524288
const PAD := 262144
var failures := 0


func check(ok: bool, message: String) -> void:
	if ok: return
	push_error(message)
	failures += 1


func _initialize() -> void:
	var seeds := [114514]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="): seeds = Array(arg.trim_prefix("--seeds=").split(",")).map(func(v): return int(v))
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--at="): continue
		# One place of the first world, in kilometres.
		var at := arg.trim_prefix("--at=").split(",")
		_test_network(seeds[0],int(at[0])*1000>>14<<14,int(at[1])*1000>>14<<14)
		seeds = []
	for seed_id: int in seeds:
		var x := 2752512 if seed_id==114514 else (hash(seed_id)%30000)*Urban.TILE
		var z := -655360 if seed_id==114514 else (hash(seed_id+1)%160-96)*Urban.TILE
		_test_network(seed_id,x,z)
	if 114514 in seeds:
		_test_windows()
		_test_wall()
	print("Land link failures: ",failures)
	quit(failures)


static func top(parent: Dictionary, p: Vector2) -> Vector2:
	if not parent.has(p): parent[p] = p
	while parent[p]!=p:
		parent[p] = parent[parent[p]]
		p = parent[p]
	return p


func _test_network(seed_id: int, x: int, z: int) -> void:
	var ring := Routes.Ring.new(seed_id)
	z = clampi(z,-Routes.Ring.HALF,Routes.Ring.HALF-SPAN)
	# Settlements in view can be joined by a road round the outside.
	var start := Time.get_ticks_msec()
	var map := Routes.new(ring,x-PAD,z-PAD,false,false,null,SPAN+PAD*2,true)
	var took := Time.get_ticks_msec()-start
	var parent := {}
	for line in map.intercity: parent[top(parent,Vector2(line.x,line.y))] = top(parent,Vector2(line.z,line.w))
	# Paint the land in view and compare. The sea is sampled anew here.
	var side := SPAN/STEP
	var dry := PackedByteArray()
	for j in side:
		for i in side: dry.append(int(ring.height_at(Routes.Ring.along(x+i*STEP+1024),z+j*STEP+1024)>0.))
	var masses := 0
	var total := 0
	for first in dry.size():
		if dry[first]!=1: continue
		dry[first] = 2
		var line := PackedInt32Array([first])
		var networks := {}
		var n := 0
		while n<line.size():
			var i := line[n]%side
			var j := line[n]/side
			n += 1
			var site := map.region.site((x+i*STEP)>>14,(z+j*STEP)>>14)
			if site.tier and (site.x-x)/STEP==i and (site.z-z)/STEP==j:
				var root := top(parent,Vector2(site.x-x+PAD,site.z-z+PAD))
				networks[root] = networks.get(root,0)+1
				total += 1
			for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var p := Vector2i(i,j)+d
				if p.x<0 or p.y<0 or p.x>=side or p.y>=side or dry[p.y*side+p.x]!=1: continue
				dry[p.y*side+p.x] = 2
				line.append(p.y*side+p.x)
		if networks.is_empty(): continue
		masses += 1
		if networks.size()>1: print("  parted near ",x/1000," ",z/1000," ",networks)
		check(networks.size()==1,"Landmass with separate networks")
	print("Seed ",seed_id," at ",x/1000,", ",z/1000," km: ",total," settlements on ",masses," landmasses, ",took," ms")


# Country roads seen from the map, from fresh small windows and one turn of the
# ring further on.
func _test_windows() -> void:
	var ring := Routes.Ring.new(114514)
	var x := 2883584
	var z := -458752
	var span := 262144
	var map := Routes.new(ring,x,z,false,false,null,span,true)
	var points := PackedVector2Array()
	var land := Land.shared(ring)
	for j in span>>14:
		for i in span>>14:
			for course: Array in land.courses(map,Vector2i((x>>14)+i,(z>>14)+j)):
				check(course[0].distance_to(course[1])<20000. and course[1].distance_to(course[2])<20000.,"Short courses")
				points.append(Vector2(i,j)*Urban.TILE+course[1])
	print("Country roads in 262 km: ",points.size())
	check(points.size()>20,"Expected country roads")
	for n in range(0,points.size(),maxi(1,points.size()/6)):
		var corner := (points[n]/4096.).floor()*4096.
		for turn in 2:
			Land._worlds.clear()
			var near := Routes.new(ring,x+int(corner.x)+turn*Routes.Ring.LENGTH,z+int(corner.y),false,false)
			check(Routes.distance_sq(points[n]-corner,near.intercity)<1.,"Country road missing in a small window")
			for k in 25:
				var p := Vector2(k%5,k/5)*1024.
				check(is_equal_approx(Routes.distance_sq(corner+p,map.intercity,1048576.),Routes.distance_sq(p,near.intercity,1048576.)),"Same roads in both windows")


# No road passes the dividing wall.
func _test_wall() -> void:
	for seed_id in [114514,7]:
		var ring := Routes.Ring.new(seed_id)
		var map := Routes.new(ring,Routes.Ring.X_LIMIT-131072,0,false,false,null,262144,true)
		for line in map.intercity: check((line.x<131072.)==(line.z<131072.),"Road through the dividing wall")
