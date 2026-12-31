extends SceneTree
const Ring := preload("res://scripts/world/ring/ring_world.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func _chunks() -> void:
	var t := Ring.Chunk.new(61223,-1,-1,256)
	check(t.ix==-1 and t.start_x==-256 and t.start_z==-256,"Signed bay under zero")
	check(Ring.along(-1)==-1 and Ring.along(Ring.LENGTH-1)==-1,"Negative X")
	check(Ring.along(Ring.X_LIMIT)==-Ring.X_LIMIT and Ring.along(-Ring.X_LIMIT-1)==Ring.X_LIMIT-1,"Antipode")
	check(Ring.wall_offset(0)==-Ring.X_LIMIT and Ring.wall_offset(Ring.X_LIMIT-1)==1,"Only antipode has wall")
	check(t.neighbour(Vector2i.RIGHT).ix==0 and t.neighbour(Vector2i.UP).iz==t.iz-1,"Wrapping")
	check(t.key==Ring.Chunk.new(61223,Ring.LENGTH-256,-256,256).key,"Half-open bounds")
	check(t.key!=Ring.Chunk.new(8123,-1,-1,256).key,"Separate seeds")
	for level in range(14,-1,-1):
		var span := Ring.WIDTH>>level
		check(t.level==level and t.span==span and t.start_x%span==0,"Level and X")
		check((t.start_z+Ring.HALF)%span==0 and (level==0 or t.start_z%span==0),"Z origin")
		var north := Ring.Chunk.new(61223,0,Ring.HALF,span)
		var south := Ring.Chunk.new(61223,0,-Ring.HALF,span)
		check(north.neighbour(Vector2i.DOWN)==null and south.neighbour(Vector2i.UP)==null,"Stop at rims")
		check(north.start_z+span==Ring.HALF and south.start_z==-Ring.HALF,"Exact edge")
		var east := Ring.Chunk.new(61223,Ring.X_LIMIT-1,0,span)
		var west := east.neighbour(Vector2i.RIGHT)
		check(west.start_x==-Ring.X_LIMIT and west.neighbour(Vector2i.LEFT).key==east.key,"Signed seam neighbours")
		var children := t.children()
		check(children.size()==4,"Quadtree")
		for j in 4:
			var c := children[j]
			check(c.ix==t.ix*2+(j&1) and c.iz==t.iz*2+(j>>1),"Child IDs")
			check(c.parent().key==t.key,"Parent")
		t = t.parent()
	check(t==null,"Stop at root")


func _initialize() -> void:
	_chunks()
	check(Ring.WIDTH==4194304 and Ring.SECTIONS==256000 and Ring.WIDTH*Ring.SECTIONS==Ring.LENGTH,"Ring scale")
	for value in [0,61223,2147483647]:
		var data := Ring.new(value)
		var other := Ring.new(value)
		for z in [-Ring.HALF,-183064,0,355200,Ring.HALF]:
			check(data.sample_at(-31,z)==other.sample_at(Ring.LENGTH-31,z),"Signed wrap")
			check(data.sample_at(0,z)==other.sample_at(Ring.LENGTH,z),"Ring closure")
			check(data.sample_at(735003010211,z)==other.sample_at(735003010211+Ring.LENGTH,z),"Far coordinates")
			var a := data.sample_at(-1,z)
			var b := data.sample_at(1,z)
			for i in a.size():
				check(absf(a[i]-b[i])/(Ring.HIGH[i]-Ring.LOW[i])<.001,"Seam continuity")
		check(data.sample_at(0,Ring.HALF+1)==data.sample_at(0,Ring.HALF),"Edge clamp")
		check(data.sample_at(0,-Ring.HALF)!=data.sample_at(0,Ring.HALF),"No transverse wrap")
	var start := Time.get_ticks_msec()
	var plan := Ring.new(61223)
	var lows := Ring.HIGH.duplicate()
	var highs := Ring.LOW.duplicate()
	for u in 129:
		for v in 129:
			var values := plan.sample_at(u*32768,v*32768-Ring.HALF)
			for i in values.size():
				lows[i] = minf(lows[i],values[i])
				highs[i] = maxf(highs[i],values[i])
	var different := Ring.new(8187)
	for i in lows.size():
		check(lows[i]>=Ring.LOW[i] and highs[i]<=Ring.HIGH[i] and highs[i]>lows[i],"Range "+str(i))
		check(plan.sample_at(0,0)[i]!=different.sample_at(0,0)[i] or plan.sample_at(800000,0)[i]!=different.sample_at(800000,0)[i],"Seed "+str(i))
	print("Ring samples ",Time.get_ticks_msec()-start," ms ",lows," / ",highs," failures ",failures)
	quit(failures)
