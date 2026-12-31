extends SceneTree
## Damage of parks and special bays: every kind appears, stays clear of what
## has to go on working, is the same for slab, soil and trees, and leaves
## nothing standing where the deck is gone.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Plan := preload("res://scripts/world/ring/park_plan.gd")
const Works := preload("res://scripts/world/ring/special_works.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Grass := preload("res://scripts/world/view/park_grass.gd")
const Site := Plan.Site
const Wounds := Plan.Wounds
const Wreck := Works.Wreck
const WINDOWS := [[114514,-96256,59392],[61223,2361344,-131072],[114514,2004992,-489472]]
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


func _initialize() -> void:
	var only := OS.get_cmdline_user_args() # Numbers of windows.
	var soil := [0,0,0]
	var works := {}
	check(not Site.of(0).has("wounds"),"The first park stays as it was designed")
	for n in WINDOWS.size():
		if not only.is_empty() and str(n) not in only: continue
		var w: Array = WINDOWS[n]
		var chunk := Arrival.Ring.Chunk.new(w[0],w[1],w[2],Arrival.Volume.SPAN)
		var data := Arrival.generate(w[0],chunk.center_x(),chunk.center_z())
		var h: Arrival.History = data.history
		_parks(h,soil)
		_faces(data)
		_special(h,works)
	if only.is_empty():
		check(soil.min()>4,"Every kind of damage appears in parks")
		check(works.size()>12,"Every use breaks in several ways")
	print("Park wounds ",soil," works ",works)
	print("Wounds failures: ",failures)
	quit(int(failures>0))


func _parks(h: Arrival.History,count: Array) -> void:
	var v := h.city.plan.volume
	for key: Vector3i in v.parks:
		var i: int = v.parks[key]
		var cell := Site.cell(v,key,i)
		var list := Wounds.of(Site.of(i),cell)
		var form := Terrace.new(h.city,key,h)
		var whole := Terrace.new(h.city,key,null)
		check(whole.shafts.is_empty() and not whole.broken,"A park was whole before %s"%key)
		check(form.shafts.size()==list.filter(func(w: Dictionary) -> bool: return w.kind==Wounds.HOLE).size(),"A hole in soil and slab %s"%key)
		check(form.broken==list.any(func(w: Dictionary) -> bool: return w.kind==Wounds.BITE),"A torn edge in soil and slab %s"%key)
		if list.is_empty(): continue
		var plan: Plan = Plan.of(i)
		var before: Plan = Plan.whole(i)
		check(before.wounds.is_empty(),"The plan as built has no wounds")
		var bay := Rect2(Vector2(cell)*256.,Vector2.ONE*256.)
		var ground := plan.ground(cell)
		var shift := (Vector2(key.x,key.z)-Vector2(cell))*256.
		for w: Dictionary in list:
			count[w.kind] += 1
			# Its slope never reaches a joint with another bay of the park.
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
				if not plan.cells.has(cell+d): continue
				var from := (bay.position if d.x+d.y<0 else bay.end)
				for s in 65:
					var p := Vector2(from.x,bay.position.y+s*4.) if d.x else Vector2(bay.position.x+s*4.,from.y)
					check(Wounds.share(w,p)>=1.,"A slope over a joint %s"%key)
			for place in plan.places: check(not Wounds.hurt([w],place.at,3.),"%s gave way %s"%[place.kind,key])
			for post in plan.posts: check(not Wounds.hurt([w],Vector2(post.x,post.y),1.5),"The switch of a pump gave way %s"%key)
			for core: Vector2 in plan.site.cores: check(not Wounds.hurt([w],core,Plan.COLLAR),"A bearing gave way %s"%key)
			for way in plan.ways: for p in way.p: check(not Wounds.hurt([w],p),"A way into a gap %s"%key)
			for s in plan.streams: for p in s.p: check(not Wounds.hurt([w],p,2.),"A stream into a gap %s"%key)
			for thing in ground.stands: check(not Wounds.hurt([w],Vector2(thing.x,thing.y)),"A house over a gap %s"%key)
			if w.kind==Wounds.SINK: continue
			var gone := 0
			for z in range(2,256,4):
				for x in range(2,256,4):
					var p := bay.position+Vector2(x,z)
					if Wounds.away(w,p)>-.05: continue # On the very edge.
					if not Wounds.gone(w,p): continue
					gone += 1
					check(is_nan(Plan.floor_at(v,key,Vector3(p.x+shift.x,key.y,p.y+shift.y))),"A floor over a gap %s"%key)
					var deck := Geometry2D.is_point_in_polygon(p+shift,form.plan)
					for shaft in form.shafts: deck = deck and not Geometry2D.is_point_in_polygon(p+shift,shaft)
					check(not deck,"Slab below a gap %s"%key)
			check(gone>4,"A gap of %d places %s"%[gone,key])
			for tree in ground.grove: check(not Wounds.gone(w,Vector2(tree[0],tree[1])),"A tree over a gap %s"%key)


# What lies in the trough does not show through the wall that is left of it.
func _faces(data: Dictionary) -> void:
	var v = data.history.city.plan.volume
	var built := false
	for key: Vector3i in v.parks:
		var plan: Plan = Plan.of(v.parks[key])
		var cell := Site.cell(v,key,v.parks[key])
		for w: Dictionary in plan.wounds.get(cell,[]):
			if w.kind!=Wounds.BITE: continue
			var a: Vector2 = w.line[0]
			var along: Vector2 = (w.line[-1]-a).normalized()
			var inward: Vector2 = (a-w.ring[-1]).normalized()
			var wide: float = a.distance_to(w.line[-1])
			for tree in plan.ground(cell).grove:
				if tree.size()<6: continue
				var tip := Vector2(tree[0],tree[1])+Vector2.from_angle(tree[6])*tree[3]*sin(tree[5])
				var s := (tip-a).dot(along)
				var crown := tree[3]*.3
				if s<0. or s>wide: check((tip-a).dot(inward)>crown,"A crown through the wall %s"%key)
			if built: continue
			built = true
			var grass := Grass.new(plan,cell,Vector3.ZERO)
			WorkerThreadPool.wait_for_task_completion(grass.task)
			grass.task = -1
			var tufts := 0
			for buffer in grass.buffers:
				for i in range(0,buffer.size(),16):
					var p := Vector2(buffer[i+3],buffer[i+11])
					if not w.box.has_point(p): continue
					tufts += 1
					check(Wounds.away(w,p)>.7,"Grass over the gap %s"%key)
			check(tufts>20,"Grass around the gap %s"%key)
			grass.free()
			var bay := Bay.new()
			var ground := Bay.Deck.Ground.new()
			ground.update_patch(data.terrain,Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.))
			bay.build_patch(data.history,ground,null,true,key.y)
			ground.free()
			var soils := 0
			var shift := (Vector2(key.x,key.z)-Vector2(cell))*256.
			for node in bay.find_children("*","MeshInstance3D",true,false):
				var mat := node.material_override as ShaderMaterial
				if not mat or mat.shader!=Bay.ParkView._ground_shader: continue
				soils += 1
				for p: Vector3 in node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					var q := Vector2(p.x,p.z)-shift-a
					var s := q.dot(along)
					if s<-.1 or s>wide+.1: check(q.dot(inward)>.5,"Soil in the face of the wall %s at %s"%[key,q])
			check(soils==1,"The soil of %s"%key)
			bay.free()
	check(built,"A torn park to look at")


func _special(h: Arrival.History,count: Dictionary) -> void:
	for key: Vector3i in h.city.special:
		if h.fallen.has(key): continue
		var form := Terrace.new(h.city,key,h)
		for lot: Works.Deck.Lot in h.city.special[key]:
			var wreck: Wreck = Wreck.of(h,key,form,lot)
			var stress: float = h.decks[key].stress
			if not wreck:
				if h.decks[key].debris: check(h.city.special[key].any(func(l: Works.Deck.Lot) -> bool: return Wreck.of(h,key,form,l)!=null),"What fell on %s left no trace"%key)
				continue
			var name := "%s %s"%[Works.Deck.NAMES[lot.kind],["torn","struck","slumped"][wreck.cause]]
			count[name] = count.get(name,0)+1
			for details: bool in [true,false]:
				var parts := Works.new(lot,stress,true,details,wreck).parts
				var again := Works.new(lot,stress,true,details,Wreck.of(h,key,form,lot)).parts
				check(parts.size()==again.size() and parts[-1].frame==again[-1].frame,"Another damage the second time %s"%key)
				check(parts.size()<Works.new(lot,stress,true,details).parts.size()*2.6+260,"Too many pieces %s: %d"%[key,parts.size()])
				for part in parts:
					var p := Vector2(part.frame.origin.x,part.frame.origin.z)
					check(part.size.x>0. and part.size.y>0. and part.size.z>0.,"A piece without a body %s"%key)
					check(wreck.borne(p),"%s over the void %s at %s"%[name,key,p])
			var built := Works.new(lot,0.,false,true,wreck).parts.size()
			check(built==Works.new(lot,0.,false,true).parts.size(),"Damaged before anything fell %s"%key)
