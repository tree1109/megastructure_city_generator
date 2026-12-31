extends SceneTree
## Sealed districts: same walls from every window, closed streets, open
## checkpoints, and nothing built across the wall.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const V := Arrival.Volume
const SITES := [Vector2i(2357248,-178176),Vector2i(2365440,-223232),Vector2i(2355776,-142784),Vector2i(2340864,-182272)]
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)
var failures := 0
var gates := 0
var sealed := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


# Is anything solid between two points at chest height?
func blocked(parts: Array,a: Vector3,b: Vector3) -> bool:
	for part in parts:
		if not part.solid: continue
		var t: Transform3D = part.frame*Transform3D(Basis.from_scale(part.size),Vector3.ZERO)
		var inv := t.affine_inverse()
		if UNIT.intersects_segment(inv*a,inv*b)!=null: return true
	return false


func _initialize() -> void:
	var known := {}
	var shared := 0
	var bays := 0
	for at: Vector2i in SITES:
		for shift: Vector2i in [Vector2i.ZERO,Vector2i(1024,-512)]:
			var h: Arrival.History = Arrival.generate(61223,at.x+shift.x,at.y+shift.y).history
			var city := h.city
			var v := city.plan.volume
			var low := Vector2i((v.x>>8)-(V.SIDE>>1),(v.z>>8)-(V.SIDE>>1))
			for key: Vector3i in city.quarantine.faces:
				bays += 1
				var form := Terrace.new(city,key,h)
				if key.x>1 and key.z>1 and key.x<14 and key.z<14:
					var world := Vector3i(key.x+low.x,key.y,key.z+low.y)
					var sign: Array = city.quarantine.standing(key,form,true,false).map(func(p): return [(p.frame.origin-Vector3(key.x,0,key.z)*256.+Vector3.ONE*.0137).snappedf(.05),p.size.snappedf(.01),p.ink])
					if known.has(world):
						shared += 1
						check(known[world]==sign,"Same wall from another window %s"%world)
					known[world] = sign
				_wall(city,key,form)
			for key: Vector3i in city.plan.parcels:
				if city.quarantine.faces.has(key): check(city.plan.parcels[key].light<.28 and not v.is_partial(key),"Deep whole bays only %s"%key)
	check(shared>8,"Windows share sealed bays")
	check(gates>3 and sealed>gates,"A few checkpoints, most streets closed")
	print("Sealed bays ",bays," shared ",shared," streets closed ",sealed," checkpoints ",gates)
	print("Quarantine failures: ",failures)
	quit(int(failures>0))


func _wall(city,key: Vector3i,form) -> void:
	var middle: Vector3 = city.built_networks[city.Net.ROAD].position(key)
	var built: Array = city.quarantine.standing(key,form,false,false)
	var far: Array = city.quarantine.standing(key,form,false,true)
	check(far.size()<=built.size() and far.size()<90,"Light walls across the city")
	for face in city.quarantine.faces[key]:
		var out := Vector3(face.side)
		if form.broken: continue
		check(not city.quarantine.faces.has(key+face.side),"No wall inside the district")
		var a := middle+out*100.+Vector3.UP*1.7
		var b := middle+out*127.9+Vector3.UP*1.7
		var along := Vector3(face.side.z,0,-face.side.x)
		for x: float in [-100.,-60.,60.,100.]: check(blocked(built,a+along*x,b+along*x),"Closed wall %s"%key)
		if face.opening==0.: check(blocked(built,a,b),"Closed wall %s"%key)
		elif face.gate:
			gates += 1
			for x: float in [-.5,0.,.5]: check(not blocked(built,a+along*x,b+along*x),"A person passes the checkpoint %s"%key)
		else:
			sealed += 1
			check(blocked(built,a,b),"Closed street %s"%key)
	for part in built+far:
		var box: AABB = part.frame*AABB(-part.size*.5,part.size)
		var area := Rect2(box.position.x,box.position.z,box.size.x,box.size.z)
		check(city.viaducts.ceiling(area,key.y)>=box.end.y-key.y,"Below the viaducts %s"%key)
		for site in city.sites_at.get(key,[]): check(not site.bounds.intersects(box),"Clear of buildings %s"%key)
		for lot in city.special.get(key,[]): check(not lot.area.intersects(area),"Clear of special lots %s"%key)
