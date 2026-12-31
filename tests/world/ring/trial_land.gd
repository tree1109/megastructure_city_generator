extends SceneTree
## The trial land: a second world beside the real one, which stays as it was.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Shore := preload("res://scripts/world/ring/shore_relief.gd")
const Flora := preload("res://scripts/world/ring/flora.gd")
const Trial := Ring.Trial
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


# The height before the trial land, written out once more.
func _formula(world: Ring, x: int, z: int) -> float:
	var land := world._field(x,z,1024000,1)
	var ridge := maxf(0.,.45-absf(world._field(x,z,256000,2)))
	return clampf(350.+land*5300.+ridge*3400.*smoothstep(-.1,.4,land)+world._field(x,z,128000,3)*650.,-3000.,5000.)


# Water runs downhill between banks, over beds that near and far pages share.
func _rivers(trial: Ring, key: int) -> void:
	var land := trial.land
	var runs := land.runs
	var count := runs.size()/Trial.RUN
	var up := 0
	var dry := 0
	var flooded := 0
	var walls := 0
	for i in range(0,count,7):
		var n := i*Trial.RUN
		up += int(runs[n+5]>runs[n+4]+.001)
		var a := Vector2(runs[n],runs[n+1])
		var b := Vector2(runs[n+2],runs[n+3])
		var p := (a+b)*.5
		var x := Trial.X+roundi(p.x)
		var z := Trial.Z+roundi(p.y)
		if trial.height_at(x,z)<1.: continue # Tidal mouth.
		var r := land.river(x,z)
		if r.x>-r.z*.5 or r.y<runs[n+5]-60.: continue # In the bed of a larger one.
		check(land.flows(x,z),"Known bay")
		dry += int(land.dig(trial.height_at(x,z)+Terrain.bumps(trial,x,z+Ring.HALF,key),x,z)>r.y-1.)
		if runs[n+14]>Trial.FALL: continue
		check(land.deck(x,z)>=r.y+5.,"A road clears the water")
		if a.distance_to(b)<60.: continue
		for side: float in [-1.,1.]:
			var q := p+(b-a).normalized().orthogonal()*side*(r.z+16.)
			var bx := Trial.X+roundi(q.x)
			var bz := Trial.Z+roundi(q.y)
			var bank := land.river(bx,bz)
			if bank.x<14.: continue
			flooded += int(land.dig(trial.height_at(bx,bz)+Terrain.bumps(trial,bx,bz+Ring.HALF,key),bx,bz)<bank.y+.2)
	print("rivers: %d pieces, uphill %d, dry %d, over their banks %d, falls %d"%[count,up,dry,flooded,land.falls.size()])
	check(count>10000 and up==0,"Water falls all the way")
	check(dry==0,"Beds hold water")
	check(flooded*100<count/7,"Banks hold it")
	# Pages without their exact terrain stay closed around the river bays.
	var chunk := Ring.Chunk.new(trial.world_seed,-1960320,-1225600,4096)
	var corner := func(x: int, z: int) -> float: return trial.ground_at(chunk.start_x+x*256,chunk.start_z+z*256)
	var shore := Shore.new(trial,chunk.start_x,chunk.start_z,corner,8)
	var gap := 0.
	for bay: Vector2i in shore.bays:
		for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
			if shore.bays.has(bay+d) or not Rect2i(0,0,16,16).has_point(bay+d): continue
			walls += 1
			for i in 9:
				var at := Vector2i(i,8 if d.y>0 else 0) if d.y else Vector2i(8 if d.x>0 else 0,i)
				var from := bay+(Vector2i(0,int(d.y>0)) if d.y else Vector2i(int(d.x>0),0))
				var to := from+(Vector2i.RIGHT if d.y else Vector2i.DOWN)
				gap = maxf(gap,absf(shore.bays[bay][at.y*9+at.x]-lerpf(corner.call(from.x,from.y),corner.call(to.x,to.y),i/8.)))
	print("river page: %d fine bays, %d borders, widest gap %.4f m"%[shore.bays.size(),walls,gap])
	check(shore.bays.size()>10 and walls>5 and gap<.001,"No gap beside river bays")
	check(land.water_mesh(chunk.start_x,chunk.start_z)!=null,"Water to draw")


# Lakes lie in hollows with firm shores, and falls end where the river goes on.
func _lakes(trial: Ring, key: int) -> void:
	var land := trial.land
	var leaks := 0
	var deep := 0.
	for bay in land.lakes:
		var level: float = land.lakes[bay]
		@warning_ignore("integer_division")
		var at := Vector2i(bay%Trial.CELLS,bay/Trial.CELLS)
		for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
			if land.lakes.has((at.y+d.y)*Trial.CELLS+at.x+d.x): continue
			# Along the whole border to a bay without water.
			var from := at+Vector2i(int(d.x>0),int(d.y>0))
			for i in 9:
				var x := Trial.X+from.x*256+(i*32 if d.y else 0)
				var z := Trial.Z+from.y*256+(i*32 if d.x else 0)
				if land.river(x,z).x<Trial.BANK: continue
				leaks += int(trial.height_at(x,z)+Terrain.bumps(trial,x,z+Ring.HALF,key)<level)
		deep = maxf(deep,level-trial.height_at(Trial.X+at.x*256,Trial.Z+at.y*256))
	print("lakes: %d bays, open borders %d, deepest %.0f m"%[land.lakes.size(),leaks,deep])
	check(land.lakes.size()>1000 and leaks==0,"Lakes are closed")
	var highest := 0.
	var over := 0
	for n in land.falls:
		var foot := land.runs[n+5]
		highest = maxf(highest,land.runs[n+4]-foot)
		over += int(land.runs[n+Trial.RUN]!=land.runs[n+2] or land.runs[n+Trial.RUN+4]!=foot)
	print("falls: %d, highest %.0f m"%[land.falls.size(),highest])
	check(land.falls.size()>100 and highest>60. and over==0,"Falls end in their river")
	# One hears a fall from afar, and nothing in the desert.
	var n := land.falls[0]
	var x := Trial.X+roundi(land.runs[n+2])
	var z := Trial.Z+roundi(land.runs[n+3])
	check(land.murmur(x,land.runs[n+5],z).z>land.murmur(x+900,land.runs[n+5],z).z and land.murmur(x+900,land.runs[n+5],z).z>0.,"A fall fades away")
	check(land.murmur(Trial.X-5000,0.,Trial.Z)==Vector3.ZERO,"Silence elsewhere")
	var corner := Vector2i(floori(land.runs[n]/4096.),floori(land.runs[n+1]/4096.))*4096+Vector2i(Trial.X,Trial.Z)
	check(not land.plunges(corner.x,corner.y).is_empty(),"Spray")
	var ground := preload("res://scripts/world/view/river_view.gd").ground(trial,corner.x,corner.y)
	check(land.water_mesh(corner.x,corner.y,ground).get_aabb().size.y>20.,"A drop to draw")


func _initialize() -> void:
	var real := Ring.new(Trial.SEED)
	var trial := Ring.new(Trial.SEED | Ring.TRIAL)
	check(real.land==null and trial.land!=null,"Only the marked seed has the land")
	check(Ring.plain(trial.world_seed)==Trial.SEED and Ring.plain(real.world_seed)==Trial.SEED,"Plain seed")
	check(Ring.new(Trial.SEED | Ring.TRIAL).land==trial.land,"One shared copy")
	# The editor crashes on its preview of an image longer than a texture may be.
	for file in ResourceLoader.list_directory("res://assets/world"):
		var image := load("res://assets/world/"+file) as Image
		if image: check(maxi(image.get_width(),image.get_height())<=8192,"The editor can show %s"%file)
	for channel in [1,2,333,905]:
		check(real.sub_seed(channel,256)==trial.sub_seed(channel,256),"Same streams %d"%channel)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var differ := 0
	var inside := 0
	for i in 4000:
		var x := Trial.X+rng.randi_range(-200000,Trial.SPAN+200000)
		var z := Trial.Z+rng.randi_range(-200000,Trial.SPAN+200000)
		check(real.height_at(x,z)==_formula(real,x,z),"Real height")
		check(real._field(x,z,512000,4)==trial._field(x,z,512000,4),"Same fields")
		if trial.land.covers(x,z):
			inside += 1
			differ += int(absf(real.height_at(x,z)-trial.height_at(x,z))>50.)
		else: check(real.height_at(x,z)==trial.height_at(x,z),"Same land outside")
		check(trial.height_at(x+Ring.LENGTH,z)==trial.height_at(x,z),"Around the ring")
	print("changed by more than 50 m: %d of %d"%[differ,inside])
	check(differ*10>inside*7,"The region is another land")
	# The rim shares its corners with the formula. In between lie straight bays.
	for i in Trial.ROW:
		var x := Trial.X+i*Trial.STEP
		var z := Trial.Z+i*Trial.STEP
		check(absf(trial.height_at(x,Trial.Z)-real.height_at(x,Trial.Z))<.001 or i==Trial.CELLS,"Rim along")
		check(absf(trial.height_at(Trial.X,z)-real.height_at(Trial.X,z))<.001 or i==Trial.CELLS,"Rim across")
	var worst := 0.
	for i in 2000:
		var t := rng.randi_range(0,Trial.SPAN-1)
		for p: Array in [[Trial.X-1,Trial.Z+t,1,0],[Trial.X+Trial.SPAN,Trial.Z+t,-1,0],[Trial.X+t,Trial.Z-1,0,1],[Trial.X+t,Trial.Z+Trial.SPAN,0,-1]]:
			worst = maxf(worst,absf(trial.height_at(p[0],p[1])-trial.height_at(p[0]+p[2],p[1]+p[3])))
	print("step at the rim: %.3f m"%worst)
	check(worst<2.,"No step at the rim")
	# Beaches stay level, and local relief keeps within the piers everywhere.
	var key := Terrain.relief_key(trial)
	check(key==Terrain.relief_key(real),"Same local relief")
	var sand := 0.
	var count := 0
	for i in 60000:
		var x := Trial.X+rng.randi_range(0,Trial.SPAN-1)
		var z := Trial.Z+rng.randi_range(0,Trial.SPAN-1)
		if trial.land._channel(x,z,0)<.95 or trial.height_at(x,z)>8.: continue
		count += 1
		sand = maxf(sand,absf(Terrain.bumps(trial,x,z+Ring.HALF,key)))
	print("beach points ",count,", highest bump %.2f m"%sand)
	check(count>20 and sand<6.,"Beaches lie flat")
	_rivers(trial,key)
	_lakes(trial,key)
	var start := Time.get_ticks_usec()
	for i in 100000: real.height_at(Trial.X+i*7,Trial.Z+i*3)
	var old := Time.get_ticks_usec()-start
	start = Time.get_ticks_usec()
	for i in 100000: trial.height_at(Trial.X+i*2,Trial.Z+i*3)
	print("height %.2f us now, %.2f us in the trial land"%[old*.00001,(Time.get_ticks_usec()-start)*.00001])
	print("trial land failures ",failures)
	quit(mini(failures,1))
