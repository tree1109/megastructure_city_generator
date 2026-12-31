extends RefCounted
## The underside of a box deck is smooth cladding. On some worn decks a few
## sheets of it warped, came loose or fell, and show what they covered. Adds to
## the faces and parts of a section. Any other deck keeps the plain solid.
const Section := preload("res://scripts/world/ring/deck_section.gd")
const Terrace := Section.Terrace
const V := Section.V
const DEPTH := Section.DEPTH
const CELL := 8. # Side of a sheet.
const THICK := .35
const VOID := 39.6 # Ceiling behind the sheets, below the pavement.
const LOWEST := 48. # Towers may end eight metres under a deck.
const HOLLOW := Section.FLOORS[1]+Section.THICK # Ceiling of the storey above.
const MARGIN := 22. # Solid deck between an open storey and the outline.
const SHEET := Color("7b7e74")
const DIM := Color("38403f")
enum Sheet { SOUND, WARPED, LOOSE, LOST }

# Sheets in rows and columns, sound ones along the rim included.
class Patch:
	var box: Rect2 # Local to the bay.
	var size: Vector2i
	var sheets := PackedByteArray()
	var hinges := PackedByteArray() # Side that still holds, as in WAYS.
	var drops := PackedVector2Array() # Of the two free corners.
	var hole := PackedVector2Array() # Through to the storey above.
	var salt: int

	func at(x: int,y: int) -> int: return y*size.x+x
	func cell(x: int,y: int) -> Rect2: return Rect2(box.position+Vector2(x,y)*CELL,Vector2.ONE*CELL)

const WAYS := [Vector2(1,0),Vector2(0,1),Vector2(-1,0),Vector2(0,-1)]


# The same from every planning window.
static func _salt(v: V,key: Vector3i) -> int:
	var world := Vector2i(v.x-V.HALF,v.z-V.HALF)+Vector2i(key.x,key.z)*V.BAY
	return hash([posmod(world.x,V.Ring.LENGTH),world.y,key.y,"soffit"])


static func patches(v: V,key: Vector3i,form: Terrace,stress: float) -> Array[Patch]:
	var found: Array[Patch] = []
	# A deck with a shaft right through it draws its own surroundings.
	if stress<.56 or form.plan.size()<3 or form.get("shafts") or form.craters: return found
	var rng := RandomNumberGenerator.new()
	rng.seed = _salt(v,key)
	if rng.randf()>minf(.7,.1+(stress-.56)*2.2): return found
	var ring := PackedVector2Array()
	var origin := Vector2(key.x,key.z)*V.BAY
	for p in form.plan: ring.append(p-origin)
	for n in 1+int(rng.randf()<stress-.3)+int(rng.randf()<stress-.5):
		for attempt in 4:
			var patch := Patch.new()
			patch.size = Vector2i(rng.randi_range(5,9),rng.randi_range(4,7))
			var room := Vector2i.ONE*roundi(V.BAY/CELL)-patch.size
			patch.box = Rect2(Vector2(rng.randi_range(1,room.x-1),rng.randi_range(1,room.y-1))*CELL,Vector2(patch.size)*CELL)
			patch.salt = rng.randi()
			if found.any(func(other): return other.box.grow(CELL).intersects(patch.box)) or not _fits(v,key,patch.box,ring): continue
			_wear(patch,ring,stress)
			found.append(patch)
			break
	return found


static func _fits(v: V,key: Vector3i,box: Rect2,ring: PackedVector2Array) -> bool:
	for c in V.CORNERS:
		var post: V.Member = v.posts.get(Vector2i(key.x,key.z)+c)
		var at := Vector2(c)*V.BAY
		if post and at.distance_to(at.clamp(box.position,box.end))<Section.Column.bearing_radius(post)*1.3+6.: return false
	var wide := box.grow(5.)
	return Geometry2D.clip_polygons(Section._rect(wide.position,wide.end),ring).is_empty()


# Worst in the middle, where the sheets fell first. Their neighbours lost hold
# on that side and hang from the other.
static func _wear(patch: Patch,ring: PackedVector2Array,stress: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = patch.salt
	var half := Vector2(patch.size)*.5
	for y in patch.size.y: for x in patch.size.x:
		var d := Vector2(x+.5,y+.5)-half
		var far := (d/half).length()+rng.randf_range(-.22,.22)
		var kind := Sheet.SOUND
		var roll := rng.randf()
		if x in [0,patch.size.x-1] or y in [0,patch.size.y-1]: kind = Sheet.WARPED if roll<.16 else Sheet.SOUND
		elif far<.42: kind = Sheet.LOST if roll<.62 else Sheet.LOOSE
		elif far<.95: kind = Sheet.LOOSE if roll<.3 else (Sheet.WARPED if roll<.78 else Sheet.SOUND)
		patch.sheets.append(kind)
		var side := 0
		for i in 4: if d.dot(WAYS[i])+rng.randf_range(0.,.7)>d.dot(WAYS[side]): side = i
		patch.hinges.append(side)
		var drop := rng.randf_range(.5,2.2) if kind==Sheet.WARPED else rng.randf_range(2.6,5.2)
		patch.drops.append(Vector2(drop*rng.randf_range(.45,1.),drop*rng.randf_range(.45,1.)))
	if stress<.66 or rng.randf()<.4: return
	# The slab behind the sheets gave way as well.
	var wide := patch.box.grow(-CELL*.6)
	var room := wide.grow(MARGIN)
	if not Geometry2D.clip_polygons(Section._rect(room.position,room.end),ring).is_empty(): return
	var reach := (patch.box.size*.5-Vector2.ONE*CELL).clampf(4.,11.)
	var n := rng.randi_range(8,12)
	for i in n: patch.hole.append(patch.box.get_center()+Vector2.from_angle((i+rng.randf_range(-.3,.3))*TAU/n)*reach*rng.randf_range(.6,1.))


# For the tiers that keep the solid: quads of shade where sheets are gone, and
# the ones that hang low. Each comes with its ink, and faces down.
static func coarse(patch: Patch,key: Vector3i) -> Array[Array]:
	var found: Array[Array] = []
	var base := Vector3(key.x*V.BAY,key.y-DEPTH,key.z*V.BAY)
	for y in patch.size.y:
		var from := -1
		for x in patch.size.x+1:
			var open := x<patch.size.x and patch.sheets[patch.at(x,y)]>=Sheet.LOOSE
			if open and from<0: from = x
			elif not open and from>=0:
				var a := patch.cell(from,y).position
				var b := patch.cell(x-1,y).end
				var quad := PackedVector3Array()
				for p: Vector2 in [a,Vector2(a.x,b.y),b,Vector2(b.x,a.y)]: quad.append(base+Vector3(p.x,-.12,p.y))
				found.append([quad,Section.SHADE])
				from = -1
			if x<patch.size.x and patch.sheets[patch.at(x,y)]==Sheet.LOOSE:
				var quad := PackedVector3Array()
				for q: Vector2 in [Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)]:
					var p := _bent(patch,x,y,q.x,q.y)
					quad.append(base+Vector3(p.x,-p.z-.2,p.y))
				found.append([quad,SHEET])
	return found


# A point of a sheet: u from the side that holds to the free one, w across.
# Returns the plan position and how far it hangs below the others.
static func _bent(patch: Patch,x: int,y: int,u: float,w: float) -> Vector3:
	var i := patch.at(x,y)
	var out: Vector2 = WAYS[patch.hinges[i]]
	var drop := lerpf(patch.drops[i].x,patch.drops[i].y,w)
	var across := Vector2(-out.y,out.x)
	# What hangs is as long as before, so its free edge draws back.
	var run := u*CELL-drop*drop*.5/CELL*u*u
	var p := patch.cell(x,y).get_center()+out*(CELL*.5-run)+across*(w-.5)*(CELL-.16)
	return Vector3(p.x,p.y,drop*pow(u,1.7))


static func add(to: Section,v: V,key: Vector3i,form: Terrace,stress: float) -> void:
	var worn := patches(v,key,form,stress)
	if worn.is_empty(): return
	var low := key.y-DEPTH+.01
	for i in range(0,form.walls[0],3): if form.vertices[form.indices[i]].y<low: to.dropped[i] = true
	var whole := PackedVector2Array()
	for p in form.plan: whole.append(p-to._origin)
	var boxes: Array[PackedVector2Array] = []
	for patch in worn: boxes.append(Section._rect(patch.box.position,patch.box.end))
	for p in Section._minus([whole],boxes,.01): to._cap(p,DEPTH,false,Color(Section.CONCRETE))
	for patch in worn: _open(to,patch)


static func _open(to: Section,patch: Patch) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = patch.salt+1
	var a := patch.box.position
	var b := patch.box.end
	var shape := Section._rect(a,b)
	var skin := Color(Section.CONCRETE)
	if patch.hole.is_empty(): to._cap(shape,VOID,false,DIM)
	else:
		for p in Section._minus([shape],[patch.hole],.01): to._cap(p,VOID,false,DIM)
		_storey(to,patch,rng)
	for i in 4: to._wall(shape[i-1],shape[i],VOID,DEPTH,patch.box.get_center()-(shape[i-1]+shape[i])*.5,DIM)
	for y in patch.size.y: for x in patch.size.x:
		var kind := patch.sheets[patch.at(x,y)]
		var r := patch.cell(x,y)
		if kind==Sheet.SOUND:
			to._cap(Section._rect(r.position,r.end),DEPTH,false,skin)
			# Its edges, beside a gap.
			for way: Vector2 in WAYS:
				var next := Vector2i(x,y)+Vector2i(way)
				if not Rect2i(Vector2i.ZERO,patch.size).has_point(next) or patch.sheets[patch.at(next.x,next.y)]==Sheet.SOUND: continue
				var c := r.get_center()+way*CELL*.5
				var s := way.orthogonal()*CELL*.5
				to._wall(c-s,c+s,DEPTH-THICK,DEPTH,way,SHEET)
		elif kind!=Sheet.LOST: _sheet(to,patch,x,y,5 if to._close else 3)
	# Battens that carried the sheets, and what runs between them.
	for x in range(1,patch.size.x):
		var u := a.x+x*CELL
		to._bar(to._point(Vector2(u,a.y),VOID+.5),to._point(Vector2(u,b.y),VOID+.5),.45,1.,Section.STEEL)
		for y in patch.size.y:
			var p := Vector2(u,a.y+(y+rng.randf_range(.1,.9))*CELL)
			var state := patch.sheets[patch.at(x,y)]
			if state==Sheet.SOUND: continue
			var top := to._point(p,VOID+1.)
			# Hangers without their sheet.
			var tip := top+Vector3(rng.randf_range(-.4,.4),-rng.randf_range(1.2,3.2),rng.randf_range(-.4,.4))
			to._bar(top,tip,.14,.14,Section.RUST,Section.Finish.STEEL,false,true)
	for m: Array in [[.3,1.1,Section.WATER],[.62,.7,Section.RUST]]:
		var z := lerpf(a.y,b.y,m[0])
		to._pipe(to._point(Vector2(a.x,z),VOID+1.55),to._point(Vector2(b.x,z),VOID+1.55),m[1],m[2])


static func _sheet(to: Section,patch: Patch,x: int,y: int,steps: int) -> void:
	var rows: Array[PackedVector3Array] = [] # Lower left, lower right, upper left, upper right.
	for i in steps+1:
		var row := PackedVector3Array()
		for up: float in [0.,THICK]:
			for w: float in [0.,1.]:
				var p := _bent(patch,x,y,float(i)/steps,w)
				row.append(to._point(Vector2(p.x,p.y),DEPTH+p.z-up))
		rows.append(row)
	for i in steps:
		var p := rows[i]
		var q := rows[i+1]
		_quad(to,p[0],p[1],q[1],q[0])
		_quad(to,p[3],p[2],q[2],q[3])
		_quad(to,p[2],p[0],q[0],q[2])
		_quad(to,p[1],p[3],q[3],q[1])
	var end := rows[-1]
	_quad(to,end[0],end[1],end[3],end[2])


static func _quad(to: Section,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	to._triangle(a,c,b,SHEET)
	to._triangle(a,d,c,SHEET)


# Through a hole in the slab: the lowest storey, with its beams and a main.
static func _storey(to: Section,patch: Patch,rng: RandomNumberGenerator) -> void:
	var box := Rect2(patch.hole[0],Vector2.ZERO)
	var middle := Vector2.ZERO
	for p in patch.hole:
		box = box.expand(p)
		middle += p/patch.hole.size()
	box = box.grow(5.)
	var shape := Section._rect(box.position,box.end)
	to._cap(shape,HOLLOW,false,Color(Section.BACK))
	for i in 4: to._wall(shape[i-1],shape[i],HOLLOW,Section.SOLE,box.get_center()-(shape[i-1]+shape[i])*.5,Color(Section.INNER))
	for p in Section._minus([shape],[patch.hole],.01): to._cap(p,Section.SOLE,true,Color(Section.INNER))
	for i in patch.hole.size():
		var p := patch.hole[i-1]
		var q := patch.hole[i]
		var into := (middle-(p+q)*.5).normalized()
		to._wall(p,q,Section.SOLE,VOID,into,SHEET)
		# Reinforcement of the slab, bent down by its fall.
		for j in floori(p.distance_to(q)/1.6):
			if rng.randf()<.4: continue
			var root := p.lerp(q,(j+.5)*1.6/p.distance_to(q))
			to._bar(to._point(root-into*.6,Section.SOLE+.8),to._point(root+into*rng.randf_range(.6,2.2),Section.SOLE+rng.randf_range(1.6,4.6)),.2,.2,"643f2b",Section.Finish.STEEL,false,true)
	for i in 3:
		var u := lerpf(box.position.x,box.end.x,(i+.5)/3.)
		to._bar(to._point(Vector2(u,box.position.y),HOLLOW+.8),to._point(Vector2(u,box.end.y),HOLLOW+.8),1.,1.6)
	to._pipe(to._point(Vector2(box.position.x,middle.y),30.),to._point(Vector2(box.end.x,middle.y),30.),2.,Section.WATER)
