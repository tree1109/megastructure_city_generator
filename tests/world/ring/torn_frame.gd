extends SceneTree
## The bare skeleton follows its setting: main trusses on the lines between the
## columns, secondary ones 64 m beside them, all of them tied to something that
## stands and clear of roads and tunnels. None before the collapse, and the same
## ones in every planning window.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Frames := preload("res://scripts/world/ring/torn_frame.gd")
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const View := preload("res://scripts/world/view/torn_frame_view.gd")
const Section := Frames.Section
const Form := Frames.Terrace
const V := Arrival.Volume
const BAY := 256.
var failures := 0
var count := {"kept":0,"bare":0,"whole":0,"second":0,"forks":0,"hubs":0,"braces":0,"scraps":0}


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


func _initialize() -> void:
	_world(Arrival.generate(61223,2359296,-131072).history)
	_world(Arrival.generate(114514,-97300,60400).history)
	print("Skeleton ",count)
	for kind: String in ["kept","bare","whole","second","forks","hubs","scraps"]: check(count[kind]>=20,"Coverage of "+kind)
	check(count.braces>0,"Coverage of braces")
	_window()
	_pieces()
	print("Torn frame failures: ",failures)
	quit(int(failures>0))


func _world(h: Arrival.History) -> void:
	var city := h.city
	var v := city.plan.volume
	var n := 0
	for key: Vector3i in city.plan.parcels:
		if h.fallen.has(key): continue
		n += 1
		if n%9==0: check(Frames.plan(city,key,Form.new(city,key,null)).is_empty(),"Frames before the collapse %s"%key)
		var form := Form.new(city,key,h)
		var found := Frames.plan(city,key,form)
		if form.lost.is_empty():
			check(found.is_empty(),"Frames at a sound deck %s"%key)
			continue
		var state := Frames.State.new(city,h,key.y)
		for frame in found:
			_setting(frame,state)
			if frame.form==Frames.Form.SECOND and frame.wide==Frames.SECOND.x:
				count.second += 1
				check(Geometry2D.is_point_in_polygon(_flat(frame.root),form.plan),"Secondary truss starts in the open %s"%frame.root)
				var tip := _flat(frame.at(frame.length))
				check(h.fallen.has(Vector3i(floori(tip.x/BAY),key.y,floori(tip.y/BAY))),"Secondary truss ends in a deck %s"%tip)
			elif frame.wide==Frames.MAIN.x: count.kept += 1
		# A lost neighbour leaves the truss that both sides shared.
		for face in 4:
			if not form.lost.has(key+Vector3i(V.SIDES[face])) or not form.openings.is_empty() or v.is_partial(key): continue
			var line := Frames.Line.new(city,key,face)
			if line.cut.has(true): continue
			var long := 0.
			for frame in found: if frame.wide!=Frames.SECOND.x and absf(frame.out.dot(Vector3(line.along.x,0.,line.along.y)))>.9 and absf((_flat(frame.root)-line.a).dot(line.inward))<30.: long += frame.length*(.5 if frame.wide==Frames.FORK else 1.)
			check(long>=line.ends[1]-line.ends[0]-2.,"Main truss is missing at %s, side %d: %.0f m"%[key,face,long])
	for z in V.SIDE: for x in V.SIDE:
		for frame in Frames.between(city,h,Vector2i(x,z)):
			var state := Frames.State.new(city,h,roundi(frame.level))
			_setting(frame,state)
			if frame.form==Frames.Form.HUB: count.hubs += 1
			elif absf(frame.out.x*frame.out.z)>.4: count.braces += 1
			elif frame.wide==Frames.MAIN.x:
				count.bare += 1
				count.whole += int(not frame.ragged and frame.length>=BAY)
	# What lies in the heaps is the only skeleton off its lines.
	for corner: Vector2i in v.posts:
		var damage = h.columns.get(corner)
		if not damage or damage.lost.is_empty(): continue
		var torn := Remains.new(v)
		torn.around(v.posts[corner],corner,damage)
		check(torn.frames.is_empty(),"Trusses at a column leave their lines")


static func _flat(p: Vector3) -> Vector2: return Vector2(p.x,p.z)


# Every rule that one frame can be asked for by itself.
func _setting(frame: Frames.Frame,state: Frames.State) -> void:
	var name := "%s at %s, %.0f m"%[Frames.Form.keys()[frame.form],frame.root,frame.length]
	var v := state.v
	var city := state.city
	var a := _flat(frame.root)
	var b := _flat(frame.at(frame.length))
	var deep := frame.level-frame.root.y
	check(absf(frame.out.length()-1.)<.001 and absf(frame.out.y)<.001,"Level "+name)
	check(deep-frame.high>Section.SKIN and deep+frame.high<Section.SOLE,"Between the skins "+name)
	if frame.form==Frames.Form.HUB:
		var joint := Vector2i(((a+b)*.5/BAY).round())
		check(((a+b)*.5).distance_to(Vector2(joint)*BAY)<.1 and not state.column(joint),"Joint "+name)
		return
	var across := a.y if absf(frame.out.x)>.9 else a.x
	if frame.wide==Frames.SECOND.x: check(posmod(roundi(across),256) in [64,192] and absf(across-roundf(across))<.01,"Secondary line "+name)
	elif frame.wide==Frames.FORK:
		count.forks += 1
		var core := Vector2i((a/BAY).round())
		check(v.cores.has(core) and absf(a.distance_to(Vector2(core)*BAY)-Vector2(Frames.SHELL,Frames.CORBEL).length())<.1,"Fork at a core "+name)
	else:
		var held := false
		for p: Vector2 in [a,b]:
			var c := Vector2i((p/BAY).round())
			held = held or p.distance_to(Vector2(c)*BAY)<129. and state.holds(c)
		if absf(frame.out.x*frame.out.z)>.4: check(state.column(Vector2i((b/BAY).round())) and a.distance_to((a/BAY).round()*BAY)<.1,"Diagonal ends "+name)
		else: check(absf(across-roundf(across/BAY)*BAY)<.01 and fposmod(a.x+a.y,64.)<.01,"Main line "+name)
		# The middle of a truss next to a road that cut it holds on to its deck.
		var along := V.SIDES[1] if absf(frame.out.x)>.9 else V.SIDES[2]
		var bay := Vector2i((((a+b)*.5-_flat(Vector3(along))*8.)/BAY).floor())
		held = held or state.stands(bay) or state.stands(bay-Vector2i(along.z,along.x))
		check(held or _double(frame,state),"Nothing holds "+name)
	var side := frame.side()
	var low := frame.root.y-frame.high+1.
	var high := frame.root.y+frame.high-1.
	var box := Rect2(a,Vector2.ZERO).expand(b).grow(frame.wide)
	var ways := v.trunks.parts(box,low,high,0.)+city.viaducts.ways.parts(box,low,high,0.)
	var tunnels := city.viaducts.metro.parts(box,low,high,0.)
	if not ways.is_empty() or not tunnels.is_empty():
		var s := frame.edge
		while s<=frame.length:
			for w: float in [-1.,0.,1.]:
				var p := _flat(frame.at(s,w*frame.wide))
				for way in ways: check(not Geometry2D.is_point_in_polygon(p,way),"In a road "+name)
				var u := fposmod(p.x if absf(frame.out.x)>.9 else p.y,BAY)
				for way in tunnels: check(frame.wide!=Frames.SECOND.x and absf(u-128.)<17. or not Geometry2D.is_point_in_polygon(p,way),"In a tunnel "+name)
			s += 4.
	for q in Frames.coarse(frame): for p in q:
		var d := p-frame.at(clampf((p-frame.root).dot(frame.out),0.,frame.length))
		check(absf(d.y)<frame.high+2. and absf(d.dot(side))<frame.wide+2.,"Strip off its frame")
	var parts: Array[Section.Piece] = []
	Frames.litter(frame,parts,true)
	count.scraps += parts.size()
	for part in parts:
		var t := part.t
		var half := (absf(t.basis.x.y)+absf(t.basis.y.y)+absf(t.basis.z.y))*.5
		check(t.is_finite() and absf(t.basis.determinant())>1e-4,"Broken part")
		check(frame.level-t.origin.y+half<Frames.LOWEST+2.,"Scrap hangs too low")


# A span of two bays that passes a joint which nothing holds.
func _double(frame: Frames.Frame,state: Frames.State) -> bool:
	var c := Vector2i((_flat(frame.root)/BAY).round())
	var d := Vector2i(_flat(frame.out).round())
	return state.holds(c-d) or state.holds(c+d*2)


func _window() -> void:
	var data := Arrival.generate(114514,-96256,59392)
	var other := Arrival.generate(114514,-96256+1024,59392)
	var city: Section.City = data.history.city
	var next: Section.City = other.history.city
	var bays := Vector3i(city.plan.volume.x-next.plan.volume.x,0,city.plan.volume.z-next.plan.volume.z)/V.BAY
	check(bays!=Vector3i.ZERO,"Different windows")
	var same := 0
	for z in range(5,11): for x in range(5,11):
		same += _compare(Frames.between(city,data.history,Vector2i(x,z)),Frames.between(next,other.history,Vector2i(x+bays.x,z+bays.z)),bays,"%d %d"%[x,z])
	for key: Vector3i in city.plan.parcels:
		var twin := key+bays
		if mini(key.x,key.z)<5 or maxi(key.x,key.z)>10 or not next.plan.parcels.has(twin): continue
		# A park belongs to the plan that drew it.
		if city.plan.volume.parks.has(key) or next.plan.volume.parks.has(twin): continue
		var a := Form.new(city,key,null)
		var b := Form.new(next,twin,null)
		for d: Vector3i in [Vector3i.RIGHT,Vector3i.BACK]: # As if these fell.
			a.lost[key+d] = true
			b.lost[twin+d] = true
		same += _compare(Frames.plan(city,key,a),Frames.plan(next,twin,b),bays,str(key))
	print("Compared frames ",same)
	check(same>60,"Windows overlap")


func _compare(one: Array[Frames.Frame],two: Array[Frames.Frame],bays: Vector3i,name: String) -> int:
	check(one.size()==two.size(),"Frames differ between windows %s: %d, %d"%[name,one.size(),two.size()])
	for i in mini(one.size(),two.size()):
		var a := one[i]
		var b := two[i]
		check(a.form==b.form and (a.root+Vector3(bays)*V.BAY).distance_to(b.root)<.05 and a.out.distance_to(b.out)<.001 and absf(a.length-b.length)<.05 and a.salt==b.salt,"Frame differs between windows "+name)
	return one.size()


# The shared pieces are closed off, sound, and lighter from the middle distance.
func _pieces() -> void:
	for kind in Frames.Form.size()*(View.ENDS+1):
		var near := View._piece(kind,true)
		var mid := View._piece(kind,false)
		check(near==View._piece(kind,true),"Piece made twice")
		check(mid.surface_get_array_len(0)<=near.surface_get_array_len(0),"Piece is heavier from afar")
		var box := near.get_aabb()
		check(box.size.z>.6 and box.size.z<1.25 and box.size.x<2.7 and box.size.y<2.7,"Size of a piece %s"%box)
