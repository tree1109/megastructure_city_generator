extends SceneTree
const CloudLOD := preload("res://scripts/world/view/cloud_lod.gd")
const NearView := preload("res://scripts/world/view/cloud_view.gd")
const X := 2014701
const Z := -490500
const T := 6504084.
const Ring := CloudLOD.Ring
var sky := CloudLOD.new(114514)
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	push_error(label)
	failures += 1


func settle(x: int, z: int, seconds: float) -> void:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec()-start<20000:
		sky.track(x,z,seconds,.05)
		if sky.layers.all(func(l): return l.active and l.task<0 and l.blend==1.):
			print("Cloud maps ready in ",Time.get_ticks_msec()-start," ms")
			return
		await process_frame
	check(false,"Cloud map timeout")


func _initialize() -> void:
	await process_frame
	sky.track(X,Z,T,.1)
	check(sky.layers.all(func(l): return l.task>=0 and not l.active),"No synchronous first build")
	await settle(X,Z,T)
	var near := sky.layers[0]
	var first := near.active
	var image := first.heads.get_image()
	var source := CloudLOD.Region.new(114514)
	var belt := sky.layers[CloudLOD.BELT]
	var page := belt.active
	var strip := page.sheet.get_image()
	check(strip.get_size()==CloudLOD.BELT_SIZE and page.z==0,"One strip across both walls")
	check(page.span>=48000000,"Weather extends along the ring well beyond 6200 km")
	for j: int in [0,strip.get_height()>>1,strip.get_height()-1]:
		var z := j*belt.pitch-Ring.HALF
		var sample_x := page.x+32*belt.pitch
		var sample := source.column(T,sample_x,z,belt.pitch)
		var cell := strip.get_pixel((strip.get_width()>>1)+32,j)
		check(absf(sample.r-cell.r)<.001 and absf(sample.a-cell.a)<.001,"Orbital strip at Z="+str(z))
	belt.track(X,Ring.HALF,T,.05)
	check(belt.task<0 and belt.active==page,"Cross-ring motion reuses the same orbital strip")
	var sunny := T+678.*3600.
	var fair := source.field.clouds.sample(sunny,X,Z)
	check(maxf(fair.low,maxf(fair.mid,fair.high))<.01,"Clear at every altitude")
	check(source.storms(sunny,X,Z,42000.).is_empty(),"No storm above the clear site")
	for pitch in CloudLOD.PITCH:
		var open := source.column(sunny,X,Z,pitch)
		check(open.r<.01 and open.a<.01,"Same clearing across resolutions")
	var wide := 0
	for i in range(-15,16):
		var clear := true
		for j in 5:
			var column := source.column(T,X+(i+j)*32768,Z,32768)
			clear = clear and column.r<.03 and column.a<.03
		if clear: wide += 1
	check(wide>0,"At least 128 km of clear sky beside the storm belt")
	var towers := 0
	for s in source.storms(T,X,Z,128000.):
		var distance := s.offset(X,Z).length()
		if distance<40000. or s.strength<.5: continue
		var uv := s.offset(first.x,first.z)/float(first.span)+Vector2(.5,.5)
		var p := Vector2i(uv*CloudLOD.TOWER_SIDE)
		var texel := image.get_pixelv(p)
		check(texel.r>.1 and texel.g>texel.a and texel.g<17.*(texel.r+texel.b),"Tower and cloud base at "+str(p))
		towers += 1
	check(towers>0,"Distant storm fixture")
	print("Distant storm centres ",towers)
	var step := near.pitch*8
	await settle(X+step,Z,T)
	check(near.active!=first and sky.layers[1].launched==1,"Only local weather needs to move")
	await settle(X,Z,T)
	check(near.active==first and near.hits==1,"Immediate return uses same textures")
	sky.track(X,Z,T+86400.,.1)
	await settle(X,Z,T)
	check(near.active==first,"A cancelled jump cannot replace the current sky")
	var peak := 0
	for i in 180:
		var before := Time.get_ticks_usec()
		sky.track(X,Z,T+i*60.,1./60.)
		peak = maxi(peak,Time.get_ticks_usec()-before)
		OS.delay_msec(16)
	print("x3600 peak distant track %.3f ms"%(peak*.001))
	await settle(X,Z,T+180*60.)
	for layer in sky.layers:
		check(absf(layer.active.seconds-T-180*60.)<CloudLOD.INTERVAL[layer.index],"Caught up after playback")
		check(layer.cache.size()<=CloudLOD.CACHE_SIZE,"Cache capacity")
	var edge := CloudLOD.Page.new()
	edge.x = Ring.X_LIMIT-10
	edge.z = Ring.HALF
	check(edge.offset(-Ring.X_LIMIT+5,Ring.HALF)==Vector2(15,0),"64 bit ring seam")
	var origin := NearView.Origin.new(-Ring.X_LIMIT+5,0)
	check(NearView._distance(origin,Ring.X_LIMIT-10,0)==10,"Near volume shares the distant seam")
	sky.close()
	print("Cloud LOD failures: ",failures)
	quit(failures)
