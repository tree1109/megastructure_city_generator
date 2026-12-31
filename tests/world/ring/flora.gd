extends SceneTree
## Vegetation zones, seams and forest clearance, without a renderer.
const Flora := preload("res://scripts/world/ring/flora.gd")
const V := preload("res://scripts/world/ring/structure_volume.gd")
const R := V.Routes
const FloraMesh := preload("res://scripts/world/view/flora_mesh.gd")
const SITES := [[-662090,-1664077,Flora.CONIFER],[-1813886,-524436,Flora.EMERGENT],[2693082,-451914,Flora.UMBRELLA],[-2744226,-1527727,Flora.BROADLEAF]]
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	if failures<9: printerr(label)


func _initialize() -> void:
	for t in range(-40,41):
		var last := PackedFloat32Array()
		for m in range(0,101,2):
			var w := Flora.weights(t,m)
			var sum := 0.
			for v in w:
				sum += v
				check(v> -.0001,"Negative share")
			check(absf(sum-1.)<.001,"Shares at %d C %d %%"%[t,m])
			if not last.is_empty():
				for i in w.size(): check(absf(w[i]-last[i])<.45,"Hard border")
			last = w
	var samples := [[-20,50,Flora.ICE],[-7,50,Flora.TUNDRA],[2,60,Flora.TAIGA],[2,30,Flora.COLD_STEPPE],[12,60,Flora.TEMPERATE],
		[12,30,Flora.GRASSLAND],[26,85,Flora.RAINFOREST],[26,58,Flora.MONSOON],[26,38,Flora.SAVANNA],[26,10,Flora.DESERT]]
	for s in samples: check(Flora.zone(s[0],s[1])==s[2],"Zone "+Flora.TITLES[s[2]])
	var world := V.Ring.new(61223)
	var monsoon_tile := Vector4(16,16,14,Flora.DRYLEAF)
	Flora.Pools.apply("monsoon",[100,0])
	var bamboo := Flora.expand(world,monsoon_tile,0,0)
	Flora.Pools.apply("monsoon",[0,100])
	var dry := Flora.expand(world,monsoon_tile,0,0)
	Flora.Pools.apply("monsoon",Flora.Pools.POOLS.monsoon.weights)
	check(bamboo.trees.size()>0 and bamboo.trees.size()==dry.trees.size(),"Monsoon trail clearance")
	for i in mini(bamboo.trees.size(),dry.trees.size()):
		check(bamboo.kinds[i]==Flora.BAMBOO and dry.kinds[i]==Flora.DRYLEAF,"Monsoon weights")
		check(bamboo.trees[i].x==dry.trees[i].x and bamboo.trees[i].z==dry.trees[i].z,"Trunk shifted")
	for site in SITES:
		var began := Time.get_ticks_msec()
		var v := V.new(world,site[0],site[1])
		var next := V.new(world,v.x+V.SPAN,v.z)
		for i in 2:
			check(is_equal_approx(v.routes.climate[i].y,next.routes.climate[i].x) and is_equal_approx(v.routes.climate[i].w,next.routes.climate[i].z),"Climate seam")
		var kinds := {}
		var tiles := 0
		var dense := 0
		var again := V.new(world,site[0],site[1])
		for n in v.bays.size():
			var cell := v.bays[n]
			var growth := cell.growth
			check(growth.trees==again.bays[n].growth.trees and growth.canopy==again.bays[n].growth.canopy,"Reproducible")
			if not cell.floors.is_empty(): check(growth.trees.is_empty() and growth.canopy.is_empty(),"Forest under a deck")
			for kind in growth.kinds: kinds[kind] = kinds.get(kind,0)+1
			tiles += growth.canopy.size()
			dense = maxi(dense,growth.canopy.size())
			for tile in growth.canopy:
				var p := Vector2(tile.x,tile.y)
				check(Rect2(n%16*256,n/16*256,256,256).has_point(p),"Tile inside its bay")
				check(R.distance_sq(p,v.routes.highways)>=48.*48. and R.distance_sq(p,v.routes.lanes)>=74.*74. and R.distance_sq(p,v.routes.works.lines)>=42.*42.,"Forest on road")
				for post: V.Member in v.posts.values():
					var at := post.box.get_center()
					check(maxf(absf(at.x-p.x),absf(at.z-p.y))>post.box.size.x*.5+8.,"Forest in a column")
		if tiles:
			var tile: Vector4 = v.bays.filter(func(b): return not b.growth.canopy.is_empty())[0].growth.canopy[0]
			var trees := Flora.expand(world,tile,v.x-V.HALF,v.z-V.HALF)
			check(trees.trees==Flora.expand(world,tile,v.x-V.HALF,v.z-V.HALF).trees,"Reproducible trees")
			for t in trees.trees: check(maxf(absf(t.x-tile.x),absf(t.z-tile.y))<=16.,"Tree inside its tile")
		check(kinds.has(site[2]),"Characteristic tree")
		check((tiles>2000)==(site[2]!=Flora.UMBRELLA),"Closed forest")
		print(site," loose ",kinds," canopy tiles ",tiles," most ",dense,"  ",Time.get_ticks_msec()-began," ms for three plans")
	for kind in Flora.LEAF.size():
		var fine := FloraMesh.of(kind,true).surface_get_array_index_len(0)/3
		var plain := FloraMesh.of(kind,false).surface_get_array_index_len(0)/3
		var box := FloraMesh.of(kind,true).get_aabb()
		check(box.end.y>.8 and box.end.y<1.08 and box.position.y<0.,"Unit height")
		print("Kind ",kind," triangles near ",fine," middle ",plain)
	for day in 120:
		var a := Flora.season(day*86400.)
		check(a.distance_to(Flora.season((day+1)*86400.))<.25,"Seasons change slowly")
	check(Flora.season(75.*86400.).is_zero_approx() and Flora.season(110.*86400.).x>.99,"Green summer, coloured autumn")
	_hand_over()
	_close()
	print("Flora failures: ",failures)
	quit(int(failures>0))


# Streamed trees and the skyline swap whole canopy tiles inside middle bays.
func _hand_over() -> void:
	const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
	const Page := preload("res://scripts/world/ring/skyline_page.gd")
	for z in 128:
		for x in 128:
			var d := Flora.reach(Vector2i(x,z))
			check(d>=400. and d<512.,"Hand-over inside middle bays")
	check(Flora.tile_at(Vector2(4095,31))==Vector2i(127,0) and Page._plot(Vector2(300,40))==Vector2(1.1875,.1875),"Tile in the fraction of the bay")
	var a := Page.Grid.Arrival.new(61223,SITES[0][0],SITES[0][1])
	var volume: V = a.history.city.plan.volume
	var pick: V.Cell
	for z in V.SIDE:
		for x in V.SIDE:
			var cell := volume.cell_at(x,z)
			if not pick or cell.growth.canopy.size()>pick.growth.canopy.size(): pick = cell
	var stand := Bay.Stand.new(a.terrain,volume,pick)
	stand.finish()
	var total := pick.growth.trees.size()
	for tile in pick.growth.canopy: total += Flora.expand(volume.data,tile,volume.x-V.HALF,volume.z-V.HALF).trees.size()
	check(stand.count>0 and stand.count<=total and stand.faces.size()==stand.count*12,"Whole stand with trunks")
	var drawn := 0
	for kind in stand.buffers: drawn += stand.buffers[kind].size()/Bay.Stand.STRIDE
	check(drawn==stand.count,"One instance per tree")
	check(stand.shape()==stand.shape() and stand.shape()!=null,"Trunk shape is built once")


# The close mesh replaces the fine one, tree by tree, around the viewer.
func _close() -> void:
	const Near := preload("res://scripts/world/view/forest_near.gd")
	const Meadow := preload("res://scripts/world/view/meadow.gd")
	for kind in Flora.LEAF.size():
		var began := Time.get_ticks_usec()
		var mesh := FloraMesh.close(kind)
		var spent := (Time.get_ticks_usec()-began)/1000.
		var triangles := mesh.surface_get_array_index_len(0)/3
		var box := mesh.get_aabb()
		var fine := FloraMesh.of(kind,true).get_aabb()
		check(box.end.y>.8 and box.end.y<1.1 and box.position.y<0.,"Unit height of close mesh %d"%kind)
		check(absf(box.size.x-fine.size.x)<.3*fine.size.x and absf(box.size.y-fine.size.y)<.2,"Close outline %d"%kind)
		check(triangles<3500,"Cost of close mesh %d"%kind)
		for n: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]: check(n.is_finite() and absf(n.length()-1.)<.01,"Normal of close mesh %d"%kind)
		print("Kind ",kind," close triangles ",triangles," built in ",spent," ms")
	var reach: float = Near.Lod.FADES.TREE_FADE.y
	check(Near.STEP<Near.MARGIN and reach+Near.MARGIN<Near.Lod.NEAR,"Close trees arrive before they show")
	var all := PackedFloat32Array()
	for i in 40: all.append_array(PackedFloat32Array([1,0,0,i*5.,0,1,0,3.,0,0,1,0,1,1,1,1,0,0,400,0]))
	var near := Near.gather(all,Vector3(50,3,0),21.)
	check(near.size()==9*Near.STRIDE and near[3]==30.,"Trees within reach")
	for i in range(0,near.size(),Near.STRIDE): check(near[i+19]==1. and near[i+18]==400.,"Close instances are marked")
	var ring := Near.new({Flora.CONIFER:all} as Dictionary[int,PackedFloat32Array])
	ring.fill(Vector3(50,3,0))
	check(ring.batches[Flora.CONIFER].instance_count==22 and ring.get_child_count()==1,"Close batch")
	ring.fill(Vector3(5000,3,0))
	check(ring.batches[Flora.CONIFER].visible_instance_count==0,"Close batch empties")
	ring.free()
	var weeds := 0
	for i in 4000: weeds += int(Meadow.is_weed(Vector2(fposmod(i*7.13,256.),fposmod(i*3.77,256.))))
	check(absf(weeds/4000.-Meadow.WEEDS)<.04,"Share of weeds")
