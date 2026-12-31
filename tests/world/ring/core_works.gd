extends SceneTree
## Frames and mains in the well keep out of everything that moves or walks in
## it: galleries, bridges, lift, road and portals, and out of the bore.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Works := preload("res://scripts/world/ring/core_works.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const V := Arrival.Volume
const UP := Vector3.UP
var failures := 0
var seen := {}


func check(ok: bool,label: String) -> void:
	if ok: return
	var kind := label.get_slice("(",0)
	seen[kind] = seen.get(kind,0)+1
	if seen[kind]<=6: printerr(label)
	failures += 1


func _initialize() -> void:
	var roads := 0
	var plain := 0
	for at: Vector2i in [Vector2i(2355712,-142848),Vector2i(2362112,-129536)]:
		var h: Arrival.History = Arrival.generate(61223,at.x,at.y).history
		var picked := {}
		for cell in h.city.sewer.trunks:
			var trunk := h.city.sewer.trunks[cell]
			var road := trunk.ramp!=null
			picked[road] = picked.get(road,0)+1
			if picked[road]>2: continue
			for present: bool in [true,false]:
				var fallen: Dictionary = h.fallen if present else {}
				var works := Works.new(h.city.plan.volume,trunk,fallen,present)
				check(works.parts.size()>4000,"Bare well at %s"%cell)
				survey(h,trunk,works,fallen)
			if trunk.ramp: roads += 1
			else: plain += 1
	check(roads>0 and plain>0,"Wells with and without a road")
	repeat()
	print(seen)
	print("Core works failures: ",failures)
	quit(int(failures>0))


# Same well from the same place in the world, whatever was built before it.
func repeat() -> void:
	var h: Arrival.History = Arrival.generate(61223,2355712,-142848).history
	var trunk := h.city.sewer.trunks[Vector2i(8,8)]
	var a := Works.new(h.city.plan.volume,trunk,h.fallen,true)
	var other: Arrival.History = Arrival.generate(61223,2355712+512,-142848).history
	var moved := other.city.sewer.trunks[Vector2i(6,8)]
	var b := Works.new(other.city.plan.volume,moved,other.fallen,true)
	check(a.parts.size()==b.parts.size(),"Another window, another well")
	if a.parts.size()!=b.parts.size(): return
	for i in a.parts.size(): check((a.parts[i].t.origin-a.center).distance_to(b.parts[i].t.origin-b.center)<.05,"Part %d moved with the window"%i)


func survey(h: Arrival.History,trunk,works: Works,fallen: Dictionary) -> void:
	var post: V.Core = trunk.post
	var c := post.center
	var live: Array[Vector3i] = []
	if trunk.ramp: live = trunk.ramp.active(h.city,fallen)
	var access := Supports.CoreAccess.new(post,fallen,trunk.ramp,live)
	# Every bridge as [from, to, half its clear width].
	var ways: Array[Array] = []
	for n in access.levels.size():
		var path := access.bridge(n)
		for i in range(1,path.size()): ways.append([path[i-1],path[i],1.5])
	for gate in trunk.gates(access): ways.append([gate.path[0],gate.path[-1],1.4])
	# Height of the road past each of its 32 steps round the well.
	var turns := {}
	if not live.is_empty():
		for i in range(0,trunk.ramp.stations[live[-1]]+1): turns.get_or_add(i%32,PackedFloat32Array()).append(trunk.ramp.path[i].y)
	var first := 0.
	if trunk.ramp and not trunk.ramp.path.is_empty(): first = trunk.ramp.radial(trunk.ramp.path[0]).signed_angle_to(Vector3.RIGHT,UP)
	for part in works.parts:
		var size := part.t.basis.get_scale().abs()
		var long := size.max_axis_index()
		var axis := part.t.basis[long]
		var half := (size.length_squared()-size[long]*size[long])**.5*.5
		if part.round_body: half = size.x*.5
		var steps := maxi(1,ceili(size[long]/1.2))
		for i in steps+1:
			var p := part.t.origin+axis*(float(i)/steps-.5)
			var o := p-c
			var r := Vector2(o.x,o.z).length()
			check(r>6.45,"Part in the bore of the sewer %s"%o)
			check(r<67.,"Part outside the shell %s"%o)
			var over := INF # Above the closest gallery or landing.
			for y in access.levels:
				if p.y>y-.2 and p.y<y+2.3: over = p.y-y
			if over<INF:
				check(r+half<30.1 or r-half>33.9 or access.levels.size()<2,"Part on the gallery %s"%o)
				for way in ways:
					if absf(way[0].y-p.y+over)>.1: continue
					var near := Geometry3D.get_closest_point_to_segment(p,way[0],way[1])
					check(Vector2(near.x-p.x,near.z-p.z).length()>way[2]+minf(half,.6)*.7,"Part on a bridge %s"%o)
			if o.x+half>34.4 and o.x-half<41.6 and absf(o.z)-half<3. and p.y<access.levels[-1]+5.: check(false,"Part in the lift shaft %s"%o)
			if r+half>47.2 and r-half<60.8 and not turns.is_empty():
				var turn := fposmod(Vector3.RIGHT.signed_angle_to(Vector3(o.x,0,o.z),UP)+first,TAU)/TAU*32.
				for y: float in turns.get(roundi(turn)%32,PackedFloat32Array()): check(p.y+half<y-1.9 or p.y-half>y+5.5,"Part across the road %s"%o)
			# Road portals lie on the diagonals, 18 m wide.
			if r+half<61.5: continue
			for y in access.portals:
				if p.y<y-1. or p.y>y+13.: continue
				var d: Vector3 = access.portals[y]
				if o.dot(d)>0.: check(absf(o.dot(UP.cross(d)))-half>9.,"Part in a portal %s"%o)
