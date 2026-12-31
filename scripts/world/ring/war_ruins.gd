extends RefCounted
## Small towns that stood where a front went over them. Like the craters they
## follow from the place alone. How much is left depends on the distance to the
## nearest large crater: footings, a skeleton or a bare concrete shell.
const Field := preload("res://scripts/world/ring/battlefield.gd")
const UP := Vector3.UP
const BLOCK := 1150. # Side of the square that holds one town at most.
const SHARE := .72
const REACH := 190. # Of the largest town, from its middle.
# Distance to the middle of a crater, in radii, up to which only footings or only
# skeletons are left.
const FLAT := 3.1
const BARE := 7.
enum { STUMP, FRAME, SHELL } # What is left.
const LEFT := ["柱腳和矮牆","骨架","水泥外殼"]
enum { HOUSE, HALL, STACK, TANK, TOWER }
const STOREY := 4. # Of a tall building.
enum { STONE, STEEL }
const CONCRETE := ["8d8b84","99968c","7f7f79","a19c90","88857a"]
const RUST := ["7a4327","8f5136","643f2b","9a5a35"]
const REBAR := "5e3521"
const RISE := 3.3
const WALL := .34


class Ruin:
	var at: Vector2 # Middle, in metres of the plan.
	var turn: float
	var size: Vector2 # Along the street and away from it.
	var storeys: int
	var kind: int
	var left: int
	var away: Vector2 # From the blast, in metres of the plan.
	var id: int
	var base := NAN # Height of its ground floor, if not that of the ground.
	var bodies: Array[AABB] = [] # Of a tall building, in metres of the plan.

	func corners() -> PackedVector2Array:
		var u := Vector2.from_angle(turn)*size.x*.5
		var v := Vector2.from_angle(turn).orthogonal()*size.y*.5
		return PackedVector2Array([at-u-v,at+u-v,at+u+v,at-u+v])

	# How far a point lies outside its walls.
	func distance(p: Vector2) -> float:
		var q := (p-at).rotated(-turn).abs()-size*.5
		return Vector2(maxf(q.x,0.),maxf(q.y,0.)).length()


# One body of a ruin, in the metres of the plan.
class Part:
	var t: Transform3D
	var ink: String
	var finish: int
	var solid: bool
	var drum := false
	var coarse: bool # Also drawn by distant pages.
	var fine: bool # Only next to the traveller.


# A broken slab of a street.
class Slab:
	var at: Vector2
	var turn: float
	var size: Vector2
	var id: int


# Towns whose ruins may touch `area`, all in metres of the field.
static func towns(field: Field, area: Rect2) -> PackedVector4Array:
	var found := PackedVector4Array() # Middle, half length and direction.
	var wide := area.grow(REACH)
	# People lived all round the place that the largest bomb was meant for.
	for n in field.great.size():
		for k in 3:
			var p: Vector2 = field.great[n]+Vector2.from_angle(TAU*(k+.7*field._part(n,k,1201))/3.)*[560.,860.,1500.][k]
			if wide.has_point(p): found.append(Vector4(p.x,p.y,lerpf(130.,170.,field._part(n,k,1202)),field._part(n,k,1203)*TAU))
	var low := (wide.position/BLOCK).floor()
	var high := (wide.end/BLOCK).floor()
	for j in range(int(low.y),int(high.y)+1):
		for i in range(int(low.x),int(high.x)+1):
			if field._part(i,j,1211)>=(.5 if field.crater else SHARE): continue
			var p := Vector2(i+.2+.6*field._part(i,j,1212),j+.2+.6*field._part(i,j,1213))*BLOCK
			if not wide.has_point(p) or field.heat(p.x,p.y)<(.03 if not field.crater else .001): continue
			# Some of what stood on the shore lies in the water now.
			if field.crater and (field.blown(p.x,p.y)<Field.NOTHING+170. or field.land(p)<-3.): continue
			if Array(field.great).any(func(g: Vector2) -> bool: return g.distance_to(p)<1900.): continue
			found.append(Vector4(p.x,p.y,lerpf(80.,165.,field._part(i,j,1214)),field._part(i,j,1215)*TAU))
	return found


## Ruins with their middle in `area` of the field. `origin` is the corner of the
## plan that `site` belongs to.
static func find(field: Field, area: Rect2, origin: Vector2i, site: Field.Site) -> Array[Ruin]:
	var found: Array[Ruin] = []
	var shift := Vector2(origin)
	var blasts := field.craters(area.grow(500.),origin,site,Field.NUKE)
	for town in towns(field,area):
		var middle := Vector2(town.x,town.y)
		var along := Vector2.from_angle(town.w)
		var across := along.orthogonal()
		var rng := RandomNumberGenerator.new()
		rng.seed = field._roll(int(town.x),int(town.y),1221)
		for street: float in [-62.,0.,62.]:
			var half := sqrt(maxf(0.,1.-pow(street/115.,2.)))*town.z
			for side: float in [-1.,1.]:
				var u := -half+rng.randf_range(0.,9.)
				while u<half:
					var made := _lot(rng,1.-absf(u)/town.z)
					# Every roll happens, whatever comes of this one.
					var set_back := rng.randf_range(0.,1.6)
					var gone := rng.randf()<.16
					var gap := rng.randf_range(2.5,9.)
					u += made.size.x*.5
					var p: Vector2 = middle+along*u+across*(street+side*(8.+made.size.y*.5+set_back))
					u += made.size.x*.5+gap
					if gone or not area.has_point(p): continue
					made.turn = town.w+(PI if side<0. else 0.)
					made.at = p-shift
					if _settle(field,site,blasts,made,p,shift): found.append(made)
	return found


static func _lot(rng: RandomNumberGenerator, core: float) -> Ruin:
	var r := Ruin.new()
	r.id = rng.randi()&0xffffff
	var roll := rng.randf()
	if roll<.15:
		r.kind = HALL
		r.size = Vector2(rng.randi_range(4,7)*6.,rng.randf_range(13.,17.))
		r.storeys = 2
	elif roll<.172:
		r.kind = STACK
		r.size = Vector2(5.,5.)
		r.storeys = rng.randi_range(5,10)
	elif roll<.195:
		r.kind = TANK
		r.size = Vector2(6.,6.)
		r.storeys = 4
	else:
		r.size = Vector2(rng.randi_range(3,6)*3.4+.9,rng.randf_range(10.,14.))
		r.storeys = clampi(roundi(rng.randf_range(1.6,4.)+core*rng.randf_range(0.,4.)),2,8)
	return r


# What the war left of it. False where nothing stands.
static func _settle(field: Field, site: Field.Site, blasts: Array, r: Ruin, p: Vector2, shift: Vector2) -> bool:
	if site.blocked(r.at,r.size.length()*.5+4.,field.crater!=null): return false
	var heat := field.heat(p.x,p.y)
	var roll := (r.id%1000)/1000.
	r.left = STUMP if roll<.10+.14*heat else (FRAME if roll<.30+.25*heat else SHELL)
	r.away = Vector2.from_angle(r.id*.37)
	var near := INF
	if field.crater:
		var far := field.blown(p.x,p.y)*(.88+.24*roll)
		r.away = (p-field.zero).normalized()
		if far<Field.FOOTINGS: r.left = STUMP
		elif far<Field.SKELETONS: r.left = mini(r.left,FRAME)
	for c in blasts:
		if c.kind==Field.HYDROGEN: continue
		var d := Vector2(c.x,c.z).distance_to(p)
		var t: float = d/c.radius
		if t<1.55+r.size.length()*.5/c.radius: return false
		if t>=near: continue
		near = t
		r.away = (p-Vector2(c.x,c.z))/d
		# No line round the crater looks drawn with a compass.
		t *= .85+.3*roll
		if t<FLAT: r.left = STUMP
		elif t<BARE: r.left = mini(r.left,FRAME) if roll<.2 else FRAME
	if r.kind==STACK and r.left==STUMP: r.storeys = 1
	return true


## Slabs of the streets, in metres of the plan.
static func paving(field: Field, area: Rect2, origin: Vector2i, site: Field.Site) -> Array[Slab]:
	var found: Array[Slab] = []
	for town in towns(field,area):
		var middle := Vector2(town.x,town.y)
		var along := Vector2.from_angle(town.w)
		var rng := RandomNumberGenerator.new()
		rng.seed = field._roll(int(town.x),int(town.y),1222)
		for street: float in [-62.,0.,62.]:
			var half := sqrt(maxf(0.,1.-pow(street/115.,2.)))*town.z
			for n in int(half*2./5.2):
				for lane: float in [-2.7,2.7]:
					var roll := rng.randf()
					var jag := Vector2(rng.randf_range(-.3,.3),rng.randf_range(-.3,.3))
					var salt := rng.randi()&0xffff
					var p: Vector2 = middle+along*(n*5.2-half)+along.orthogonal()*(street+lane)+jag
					if roll<.42 or not area.has_point(p) or site.blocked(p-Vector2(origin),4.,false): continue
					var s := Slab.new()
					s.at = p-Vector2(origin)
					s.turn = town.w+(roll-.7)*.2
					s.size = Vector2(4.9,5.1)*lerpf(.6,1.,fposmod(roll*7.,1.))
					s.id = salt
					found.append(s)
	return found


# --- One ruin ------------------------------------------------------------
var parts: Array[Part] = []
var flights: Array[PackedVector3Array] = [] # Stairs, from foot to head.
var green: Array[Transform3D] = [] # Tufts of leaves, a unit high, flat against what they climb.
var _t: Transform3D
var _rng := RandomNumberGenerator.new()
var _ink: String
var _ground: Callable
var _near: bool


## `ground` gives the height at a place of the plan.
func _init(r: Ruin, ground: Callable, near := true) -> void:
	_rng.seed = r.id
	_ground = ground
	_near = near
	_ink = CONCRETE[r.id%CONCRETE.size()]
	var high := -INF
	var low := INF
	for p in r.corners():
		var y: float = ground.call(p)
		high = maxf(high,y)
		low = minf(low,y)
	# Soil has drifted in on the side of the slope.
	var base := lerpf(low,high,.6)+.14 if is_nan(r.base) else r.base+.05
	_t = Transform3D(Basis(UP,-r.turn),Vector3(r.at.x,base,r.at.y))
	var deep := base-low+1.5
	# The corner that took the blast, seen from inside the house.
	var from := _t.basis.inverse()*Vector3(-r.away.x,0,-r.away.y)
	var hit := Vector2(signf(from.x+.001),signf(from.z+.001))
	match r.kind:
		HALL: _hall(r,deep,hit)
		STACK: _stack(r,deep)
		TANK: _tank(r,deep)
		TOWER: _tower(r,hit)
		_:
			if r.left==STUMP: _stump(r,deep,hit)
			else: _house(r,deep,hit)
	_rubble(r,hit)


func _box(at: Vector3, size: Vector3, ink: String, finish := STONE, solid := true, coarse := false, turn := Basis.IDENTITY, fine := false) -> void:
	if fine and not _near: return
	var part := Part.new()
	part.t = _t*Transform3D(turn*Basis.from_scale(size),at)
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.coarse = coarse
	part.fine = fine
	parts.append(part)


func _bar(a: Vector3, b: Vector3, wide: float, ink: String, finish := STEEL, solid := false, coarse := false, fine := false) -> void:
	var way := (b-a).normalized()
	_box((a+b)*.5,Vector3(wide,wide,a.distance_to(b)),ink,finish,solid,coarse,Basis.looking_at(way,UP if absf(way.y)<.98 else Vector3.RIGHT),fine)


# Bent bars that stick out of broken concrete.
func _rebar(at: Vector3, out: Vector3, count: int, spread: Vector3) -> void:
	for i in count:
		var from := at+spread*(_rng.randf()-.5)
		var tip := from+(out+Vector3(_rng.randf_range(-.35,.35),_rng.randf_range(-.2,.45),_rng.randf_range(-.35,.35))).normalized()*_rng.randf_range(.5,1.5)
		_bar(from-out*.2,tip,.045,REBAR,STEEL,false,false,true)


# Leaves on a wall or over an edge. `size` across, up and out, `at` its middle.
# Climbers narrow upwards, what hangs from an edge narrows towards the ground.
func _climb(at: Vector3, size: Vector3, turn := 0., hangs := false) -> void:
	var rows := maxi(1,roundi(size.y/1.15))
	for n in rows:
		var t := (n+.5)/rows
		var wide := size.x*lerpf(1.,.25,(1.-t) if hangs else t*t)
		for i in maxi(1,roundi(wide/1.25)):
			var tuft := _rng.randf_range(1.25,2.1)
			var p := Vector3((_rng.randf()-.5)*wide,(t-.5)*size.y-tuft*.5+_rng.randf_range(-.3,.3),_rng.randf_range(-.08,.08))
			green.append(_t*Transform3D(Basis(UP,turn),at)*Transform3D(Basis.from_scale(Vector3(tuft*1.15,tuft,minf(tuft*.62,size.z))),p))


# A bush that took root in the dirt of a floor.
func _tuft(at: Vector3, high: float) -> void:
	green.append(_t*Transform3D(Basis(UP,_rng.randf()*TAU)*Basis.from_scale(Vector3(high*1.35,high,high*1.35)),at))


func _shade(gain: float) -> String:
	var c := Color(_ink)
	return Color(minf(1.,c.r*gain),minf(1.,c.g*gain),minf(1.,c.b*gain)).to_html(false)


# Shell or skeleton. The blast bit off one upper corner: `_bite(y)` metres of it
# are missing at each height, for walls, columns and floors alike.
var _gone: float
var _full: float
func _bite(y: float) -> float: return _gone*pow(clampf(y/_full,0.,1.3),1.35)
func _stands(s: float) -> float: return _full*pow(maxf(s,0.)/_gone,1./1.35)


func _house(r: Ruin, deep: float, hit: Vector2) -> void:
	var w := r.size.x
	var d := r.size.y
	var shell := r.left==SHELL
	_full = r.storeys*RISE
	_gone = maxf(w,d)*(_rng.randf_range(.3,.95) if shell else _rng.randf_range(.8,1.5))
	_box(Vector3(0,-deep*.5,0),Vector3(w+.5,deep,d+.5),_shade(.82),STONE,true,true)
	# Stairs keep to the end that was spared.
	var strip := 2.7 if d>=10. else 0.
	var x0 := -hit.x*(w*.5-strip) # Edge between the stairs and the rooms.
	var x1 := hit.x*w*.5
	for n in range(1,r.storeys+1):
		var y := n*RISE
		var cut := _bite(y)
		if cut>w-strip-2.: break
		if n==r.storeys and shell and r.id%3==0: break # The roof fell in.
		if not shell and _rng.randf()<.16: continue
		var deep_cut := minf(_bite(y),d)
		var mid := x1-hit.x*cut
		_floor(x0,mid,-d*.5,d*.5,y,true)
		if cut>1.2 and deep_cut<d-2.4:
			_floor(mid,x1,-hit.y*d*.5,hit.y*(d*.5-deep_cut),y,false)
		if cut>.8:
			_rebar(Vector3(mid,y-.12,hit.y*(d*.5-deep_cut*.5)),Vector3(hit.x,-.25,0),5,Vector3(0,0,minf(deep_cut,d)))
			if _rng.randf()<.6: _climb(Vector3(mid,y-.9,hit.y*d*_rng.randf_range(0.,.35)),Vector3(_rng.randf_range(2.,4.5),_rng.randf_range(1.4,3.),1.),PI*.5,true)
		# A torn piece of the floor hangs down to the one below.
		if cut>3. and _rng.randf()<(.35 if shell else .55):
			var reach := minf(cut*.8,4.6)
			var fall := minf(RISE-.2,reach*.68)
			var a := Vector3(mid,y-.15,hit.y*d*.12)
			var b := a+Vector3(hit.x*sqrt(maxf(1.,reach*reach-fall*fall)),-fall,0)
			_box((a+b)*.5,Vector3(a.distance_to(b),.22,d*_rng.randf_range(.25,.5)),_shade(.9),STONE,true,true,Basis(Vector3.BACK,atan2(b.y-a.y,b.x-a.x) if hit.x>0. else atan2(a.y-b.y,a.x-b.x)))
	_ramp(r,w,d,deep)
	for i in 3+int(w/6.): _tuft(Vector3(_rng.randf_range(-.46,.46)*w,-.05,_rng.randf_range(-.46,.46)*d),_rng.randf_range(.5,1.3))
	if strip>0.: _stairs(r,-hit.x*(w*.5-strip*.5),strip,d)
	_shaft(r,w,d,hit,shell)


# A fallen slab leads up to the door from the street.
func _ramp(r: Ruin, w: float, d: float, deep: float) -> void:
	var count := maxi(2,roundi(w/3.4))
	var x := (r.id%count+.5-count*.5)*(w-.6)/count
	var foot := _t*Vector3(x,0,d*.5+2.6)
	var drop := clampf(_t.origin.y-float(_ground.call(Vector2(foot.x,foot.z))),-.6,1.9)
	if drop<.25: return
	var a := Vector3(x,.02,d*.5+.1)
	var b := Vector3(x,-drop-.12,d*.5+2.7)
	_box((a+b)*.5-UP*.12,Vector3(1.9,.26,a.distance_to(b)+.3),_shade(.9),STONE,true,false,Basis.looking_at(b-a,UP))


# A floor between two lines along X and Z, in any order.
func _floor(xa: float, xb: float, za: float, zb: float, y: float, coarse: bool) -> void:
	if absf(xa-xb)<.5 or absf(za-zb)<.5: return
	_box(Vector3((xa+xb)*.5,y-.14,(za+zb)*.5),Vector3(absf(xa-xb),.28,absf(za-zb)),_shade(.93),STONE,true,coarse)


func _stairs(r: Ruin, x: float, wide: float, d: float) -> void:
	var run := 4.7
	for n in r.storeys:
		var y := (n+1)*RISE
		var way := 1. if n%2==0 else -1.
		# The last flights went with the roof.
		if (n==r.storeys-1 and r.id%2) or _bite(y)>r.size.x-wide-2.: break
		var lane := x+(wide*.24 if way>0. else -wide*.24)
		var a := Vector3(lane,n*RISE,-way*run*.5)
		var b := Vector3(lane,y,way*run*.5)
		_box((a+b)*.5-UP*.16,Vector3(wide*.46,.2,a.distance_to(b)),_shade(.86),STONE,true,false,Basis.looking_at(b-a,UP))
		flights.append(PackedVector3Array([_t*a,_t*b]))
		for k in 11: _box(a.lerp(b,(k+.5)/11.)-UP*.07,Vector3(wide*.46,.16,run/11.),_shade(.96),STONE,false,false,Basis.IDENTITY,true)
		var end := d*.5-.2
		_floor(x-wide*.5,x+wide*.5,way*run*.5,way*end,y,false)


# Walls and columns up to the line of the break.
func _shaft(r: Ruin, w: float, d: float, hit: Vector2, shell: bool) -> void:
	var foot := -.1
	for side in 4:
		var long := w if side<2 else d
		var out := (1. if side%2==0 else -1.)
		var count := maxi(2,roundi(long/3.4))
		if not shell: count = maxi(1,roundi(long/5.2))
		var pitch := (long-.6)/count
		var tops := PackedFloat32Array()
		for i in count+1:
			var u := (i-count*.5)*pitch
			var p := Vector2(u,out*(d*.5-.2)) if side<2 else Vector2(out*(w*.5-.2),u)
			var away := maxf(absf(hit.x*w*.5-p.x),absf(hit.y*d*.5-p.y))
			var top := minf(_full+(.5 if shell else .1),_stands(away)+_rng.randf_range(-.6,.9))
			top = maxf(top,_rng.randf_range(.8,2.4))
			tops.append(top)
			if side>=2 and (i==0 or i==count): continue # The other walls hold the corners.
			var thick := Vector3(.95 if shell else .46,top-foot,WALL if shell else .46)
			if side>=2: thick = Vector3(thick.z,thick.y,thick.x)
			_box(Vector3(p.x,(top+foot)*.5,p.y),thick,_shade(.98+.06*(i%2)),STONE,true,shell==false or i%2==0 or i==count)
			if top<_full-.3: _rebar(Vector3(p.x,top,p.y),UP,3 if shell else 4,thick*Vector3(.8,0,.8))
		if shell: _bands(r,side,out,count,pitch,tops,w,d)
	# Columns between the rooms.
	var nx := maxi(1,roundi(w/5.4))
	for i in range(1,nx):
		var x := (i-nx*.5)*w/nx
		var away := maxf(absf(hit.x*w*.5-x),d*.5)
		var top := minf(_full,_stands(away))
		if top<.8: continue
		_box(Vector3(x,top*.5,0),Vector3(.44,top,.44),_shade(.9),STONE,true,not shell)
		if shell: # A wall across the house, with a way through.
			var from := (.8 if i%2 else -d*.5+.3)
			for n in r.storeys:
				if (n+1)*RISE>top or _rng.randf()<.35: continue
				_box(Vector3(x,(n+.5)*RISE-.14,from+(d*.5-1.1)*.5),Vector3(.16,RISE-.28,d*.5-1.1),_shade(1.06),STONE)


# Walls below and above the windows, one long body for each unbroken run.
func _bands(r: Ruin, side: int, out: float, count: int, pitch: float, tops: PackedFloat32Array, w: float, d: float) -> void:
	var door := r.id%count
	for n in r.storeys+1:
		var y := n*RISE
		var low := y-.5 if n else -.1
		var high := y+(.95 if n<r.storeys else .5)
		var from := -1
		for i in count+1:
			var whole := i<count and minf(tops[i],tops[i+1])>=high-.4 and not (n==0 and side==0 and i==door)
			# Shells went through here and there.
			if whole and _rng.randf()<.07: whole = false
			if whole and from<0: from = i
			if whole or from<0: continue
			var u := ((from+i)*.5-count*.5)*pitch
			var long := (i-from)*pitch
			var at := Vector3(u,(low+high)*.5,out*(d*.5-.2)) if side<2 else Vector3(out*(w*.5-.2),(low+high)*.5,u)
			var size := Vector3(long,high-low,WALL-.06) if side<2 else Vector3(WALL-.06,high-low,long)
			_box(at,size,_shade(.94),STONE,true,long>pitch*1.5 or n==0)
			from = -1
	# Some windows were walled up for the fighting. Shots chipped the plaster.
	var normal := Vector3(0,0,out) if side<2 else Vector3(out,0,0)
	var face := out*((d if side<2 else w)*.5-.2+WALL*.5)
	for i in count:
		var u := (i+.5-count*.5)*pitch
		var room := minf(tops[i],tops[i+1])
		for n in r.storeys:
			if (n+1)*RISE>room or _rng.randf()>=.13 or (n==0 and side==0 and i==door): continue
			var at := Vector3(u,(n+.5)*RISE+.22,out*(d*.5-.2)) if side<2 else Vector3(out*(w*.5-.2),(n+.5)*RISE+.22,u)
			_box(at,Vector3(pitch-.9,RISE-1.4,.2) if side<2 else Vector3(.2,RISE-1.4,pitch-.9),_shade(.8),STONE)
		if _near: for k in 2:
			var h := _rng.randf()*maxf(1.,room-.6)
			var wide := _rng.randf_range(.1,.34)
			# Only where a pier stands behind it.
			var v := (i-count*.5)*pitch+_rng.randf_range(-.25,.25)
			var at := Vector3(v,h,face) if side<2 else Vector3(face,h,v)
			_box(at,normal.abs()*.03+(Vector3.ONE-normal.abs())*wide,_shade(.42) if k else _shade(.6),STONE,false,false,Basis(normal,_rng.randf()*TAU) if absf(normal.x+normal.z)>.9 else Basis.IDENTITY,true)
	var tall := tops[count/2]
	if _rng.randf()<.8 and tall>2.5:
		var high := minf(tall,_rng.randf_range(3.,9.))
		var wide := _rng.randf_range(3.,minf(8.,(w if side<2 else d)*.6))
		var u := _rng.randf_range(-.25,.25)*(w if side<2 else d)
		_climb(Vector3(u,high*.5,face+out*.05) if side<2 else Vector3(face+out*.05,high*.5,u),Vector3(wide,high,.7),0. if side<2 else PI*.5)


func _stump(r: Ruin, deep: float, hit: Vector2) -> void:
	var w := r.size.x
	var d := r.size.y
	_box(Vector3(0,-deep*.5,0),Vector3(w+.5,deep,d+.5),_shade(.84),STONE,true,true)
	var nx := maxi(2,roundi(w/5.2))
	for i in nx+1:
		for z: float in [-1.,0.,1.]:
			var p := Vector3((i/float(nx)-.5)*(w-.6),0,z*(d*.5-.25))
			var near := absf(hit.x*w*.5-p.x)+absf(hit.y*d*.5-p.z)
			var top := lerpf(.25,1.9,_rng.randf())*clampf(near/w,.35,1.4)
			_box(p+UP*top*.5,Vector3(.46,top,.46),_shade(.96),STONE,true,top>1.2)
			_rebar(p+UP*top,UP+Vector3(-hit.x,0,-hit.y)*.6,4,Vector3(.35,0,.35))
	for side in 4: # Low walls on the lee side.
		var out := 1. if side%2==0 else -1.
		var long := w if side<2 else d
		var u := -long*.5
		while u<long*.5-1.:
			var run := minf(_rng.randf_range(1.4,4.5),long*.5-u)
			var high := _rng.randf_range(-.6,1.5)*(1.25 if (side<2 and out!=hit.y) or (side>=2 and out!=hit.x) else .7)
			if high>.2:
				_box(Vector3(u+run*.5,high*.5,out*(d*.5-.2)) if side<2 else Vector3(out*(w*.5-.2),high*.5,u+run*.5),Vector3(run,high,WALL) if side<2 else Vector3(WALL,high,run),_shade(_rng.randf_range(.88,1.05)),STONE,true,high>1. and run>2.5)
			u += run
	if d>=10.: # Half a flight of stairs that leads nowhere.
		var x := -hit.x*(w*.5-1.4)
		var a := Vector3(x,0,-2.3)
		var b := Vector3(x,1.75,.2)
		_box((a+b)*.5-UP*.14,Vector3(1.2,.24,a.distance_to(b)),_shade(.9),STONE,true,false,Basis.looking_at(b-a,UP))
		for k in 6: _box(a.lerp(b,(k+.5)/6.),Vector3(1.2,.24,.42),_shade(.98),STONE,false,false,Basis.IDENTITY,true)
	for i in 7: _tuft(Vector3(_rng.randf_range(-.48,.48)*w,-.05,_rng.randf_range(-.48,.48)*d),_rng.randf_range(.5,1.7))


# Steel frames of a workshop. Those next to the blast lie flat or lean.
func _hall(r: Ruin, deep: float, hit: Vector2) -> void:
	var w := r.size.x
	var d := r.size.y
	_box(Vector3(0,-deep*.5,0),Vector3(w+.4,deep,d+.4),_shade(.8),STONE,true,true)
	var frames := int(w/6.)
	var eave := 6.2
	var ridge := 8.4
	var down: float = [2.,.55,.25][r.left]*frames
	var last := {}
	var lee := _t.basis.inverse()*Vector3(r.away.x,0,r.away.y)
	for i in frames+1:
		var x := (i-frames*.5)*6.
		var rank := (frames*.5-i*hit.x+frames*.5*hit.x) if hit.x>0. else float(i)
		if hit.x>0.: rank = frames-i
		var ink: String = RUST[(r.id+i)%RUST.size()]
		if r.left==STUMP or rank<down-1.:
			for s: float in [-1.,1.]: # Cut off above the footing, the rest beside it.
				var h := _rng.randf_range(.4,2.2)
				_bar(Vector3(x,0,s*(d*.5-.3)),Vector3(x,h,s*(d*.5-.3))+lee*h*.35,.3,ink,STEEL,true)
			if _rng.randf()<.55:
				var at := Vector3(x+lee.x*3.,.25,lee.z*2.)
				_bar(at-Vector3(1.4,0,d*.42),at+Vector3(1.4,.9,d*.42),.28,ink,STEEL,true,true)
			continue
		var lean := lee*clampf(1.25-(rank-down)*.45,0.,1.)*1.9
		var top := UP*ridge+lean*1.25
		for s: float in [-1.,1.]:
			var foot := Vector3(x,0,s*(d*.5-.3))
			var head := foot+UP*eave+lean
			_bar(foot,head,.32,ink,STEEL,true,true)
			_bar(head,Vector3(x,0,0)+top,.28,ink,STEEL,false,true)
			if last.has(s): # Purlins hold what still stands together.
				for q: float in [0.,.5,1.]:
					if _rng.randf()<.22: continue
					_bar(last[s].lerp(last[0.],q),head.lerp(Vector3(x,0,0)+top,q),.14,RUST[(r.id+i+int(q*2.))%RUST.size()],STEEL,false,q==0.)
				var before: Vector3 = last[s]
				if _rng.randf()<.45: # A sheet of the wall that did not come off.
					var low := _rng.randf_range(1.,3.2)
					var mid := (before+head)*.5
					_box(Vector3(mid.x,(low+eave)*.5,mid.z+s*.2),Vector3(5.6,eave-low,.07),RUST[_rng.randi()%RUST.size()],STEEL,true,true,Basis(Vector3.RIGHT,_rng.randf_range(-.06,.06)))
				if _rng.randf()<.4:
					var a := before.lerp(last[0.],.5)
					var b := head.lerp(Vector3(x,0,0)+top,.5)
					var slope := atan2(ridge-eave,d*.5)
					_box((a+b)*.5+UP*.16,Vector3(5.8,.07,d*.42),RUST[_rng.randi()%RUST.size()],STEEL,false,true,Basis(Vector3.RIGHT,s*slope))
			last[s] = head
		last[0.] = Vector3(x,0,0)+top
	for s: float in [-1.,1.]:
		if _rng.randf()<.75: _box(Vector3(_rng.randf_range(-.1,.1)*w,.45,s*(d*.5-.1)),Vector3(w*_rng.randf_range(.4,.75),.95,.26),_shade(.95),STONE,true,true)
	for i in 4:
		var at := Vector3(_rng.randf_range(-.4,.4)*w,.14,_rng.randf_range(-.35,.35)*d)
		_box(at,Vector3(_rng.randf_range(1.6,3.4),.06,_rng.randf_range(.9,1.6)),RUST[_rng.randi()%RUST.size()],STEEL,false,false,Basis.from_euler(Vector3(_rng.randf_range(-.18,.18),_rng.randf()*TAU,_rng.randf_range(-.12,.12))))
		_tuft(at+Vector3(1.,-.15,.6),_rng.randf_range(.6,1.5))
	if r.left!=STUMP:
		for i in 3: _climb(Vector3((_rng.randi_range(0,frames)-frames*.5)*6.,2.6,(d*.5-.2)*(1. if i%2 else -1.)),Vector3(2.4,5.2,1.1))


func _stack(r: Ruin, deep: float) -> void:
	_box(Vector3(0,.3-deep*.5,0),Vector3(4.6,deep+.6,4.6),_shade(.85),STONE,true,true)
	var high := r.storeys*3.4
	for n in r.storeys:
		var wide := lerpf(2.9,1.9,n/10.)
		var part := Part.new()
		part.t = _t*Transform3D(Basis.from_scale(Vector3(wide,3.44,wide)),UP*(.6+(n+.5)*3.4))
		part.ink = "8a5f4c" if n%3 else "7a5444"
		part.finish = STONE
		part.solid = true
		part.drum = true
		part.coarse = true
		parts.append(part)
	for i in 5: # A ragged end.
		var a := i*TAU/5.
		var h := _rng.randf_range(.4,1.8)
		_box(Vector3(cos(a)*.75,.6+high+h*.5,sin(a)*.75),Vector3(.75,h,.4),"7a5444",STONE,false,false,Basis(UP,-a+PI*.5))
	_climb(Vector3(0,high*.22,1.3),Vector3(2.6,high*.44,.8))


# A water tower. Its tank came down where the blast was strong.
func _tank(r: Ruin, deep: float) -> void:
	_box(Vector3(0,-deep*.5,0),Vector3(6.4,deep,6.4),_shade(.8),STONE,true,true)
	var stands := r.left==SHELL
	var high := 11. if stands else 4.5
	var lee := _t.basis.inverse()*Vector3(r.away.x,0,r.away.y)
	var feet := [Vector3(-2.4,0,-2.4),Vector3(2.4,0,-2.4),Vector3(2.4,0,2.4),Vector3(-2.4,0,2.4)]
	var heads := []
	for i in 4:
		var h: float = high if stands else high*_rng.randf_range(.35,1.)
		var head: Vector3 = feet[i]*(.72 if stands else .9)+UP*h+lee*(.4 if stands else h*.3)
		heads.append(head)
		_bar(feet[i],head,.26,RUST[i],STEEL,true,true)
	for i in 4:
		for q: float in [.33,.66]:
			if _rng.randf()<.25: continue
			_bar(feet[i].lerp(heads[i],q),feet[(i+1)%4].lerp(heads[(i+1)%4],q),.1,REBAR,STEEL,false,false)
	var tank := Part.new()
	var at := UP*(high+1.7)+lee*.4 if stands else lee*6.+UP*(1.5-deep*.3)
	var lying := Basis(lee.cross(UP).normalized(),-1.35) if not stands else Basis(Vector3.RIGHT,.05)
	tank.t = _t*Transform3D(lying*Basis.from_scale(Vector3(4.6,3.5,4.6)),at)
	tank.ink = "7d4a2e"
	tank.finish = STEEL
	tank.solid = true
	tank.drum = true
	tank.coarse = true
	parts.append(tank)
	if stands: _climb(feet[2]+Vector3(-.3,2.6,-.3),Vector3(1.6,5.2,1.2))


# The frame of a tall building. Fire took everything between the floors, and the
# blast the upper corner that faced it. `hit` is that corner.
func _tower(r: Ruin, hit: Vector2) -> void:
	var shell := r.left==SHELL
	var foot := _t.origin.y
	var tall := 0.
	for body in r.bodies: tall = maxf(tall,body.end.y-foot)
	_full = tall
	_gone = maxf(r.size.x,r.size.y)*(_rng.randf_range(.45,1.) if shell else _rng.randf_range(.9,1.5))
	var edge := hit*r.size*.5
	# Where the top of a frame came down altogether.
	var top := tall*(1. if shell else _rng.randf_range(.6,.92))
	for body in r.bodies:
		var a := Vector2(body.position.x-r.at.x,body.position.z-r.at.y)
		var b := a+Vector2(body.size.x,body.size.z)
		var low := maxf(0.,body.position.y-foot)
		var high := minf(top,body.end.y-foot)
		if high-low<2.: continue
		var count := maxi(1,roundi((body.end.y-foot-low)/STOREY))
		var rise := (body.end.y-foot-low)/count
		if low>0. or count==1: _slab(a,b,edge,hit,low,.4)
		for n in range(1,count+1):
			var y := low+n*rise
			if y>high+.1: break
			if n==count and shell and r.id%3==0: break
			if n<count and _rng.randf()<(.05 if shell else .13): continue # Fell onto the next.
			_slab(a,b,edge,hit,y,.42)
			if shell or n<3: _parapet(r,a,b,edge,y,n==count,shell)
		_posts(a,b,edge,low,high,rise,shell)
	# The shaft of the stairs and lifts is a box of thick walls.
	var main := r.bodies[0]
	var c := Vector2(main.get_center().x-r.at.x,main.get_center().z-r.at.y)
	var half := Vector2(main.size.x,main.size.z).min(Vector2(34.,34.))*.14+Vector2(1.6,1.6)
	var up := minf(top+(3. if shell else -1.),main.end.y-foot+3.)
	for side: float in [-1.,1.]:
		_box(Vector3(c.x,up*.5+1.6,c.y+side*half.y),Vector3(half.x*2.+.4,up-3.2,.4),_shade(.86),STONE,true,true)
		_box(Vector3(c.x+side*half.x,up*.5,c.y),Vector3(.4,up,half.y*2.),_shade(.82),STONE,true,true)
	for i in 5+int(r.size.x/6.):
		var side := i%4
		var high := _rng.randf_range(5.,18.)
		var u := _rng.randf_range(-.4,.4)
		var p := Vector3(u*r.size.x,high*.5,(1. if side else -1.)*r.size.y*.5) if side<2 else Vector3((1. if side==2 else -1.)*r.size.x*.5,high*.5,u*r.size.y)
		_climb(p,Vector3(_rng.randf_range(4.,9.),minf(high,tall*.6),1.2),0. if side<2 else PI*.5)


# One floor of a body, less the corner that is gone.
func _slab(a: Vector2, b: Vector2, edge: Vector2, hit: Vector2, y: float, thick: float) -> void:
	var cut := _bite(y)
	var line := edge-hit*cut
	var from := a
	var to := b
	if hit.x>0.: to.x = minf(b.x,maxf(a.x,line.x))
	else: from.x = maxf(a.x,minf(b.x,line.x))
	if to.x-from.x>1.: _box(Vector3((from.x+to.x)*.5,y-thick*.5,(a.y+b.y)*.5),Vector3(to.x-from.x,thick,b.y-a.y),_shade(.94),STONE,true,true)
	var rest_from := Vector2(to.x if hit.x>0. else a.x,a.y)
	var rest_to := Vector2(b.x if hit.x>0. else from.x,b.y)
	if hit.y>0.: rest_to.y = clampf(line.y,a.y,b.y)
	else: rest_from.y = clampf(line.y,a.y,b.y)
	if rest_to.x-rest_from.x>1. and rest_to.y-rest_from.y>1.:
		_box(Vector3((rest_from.x+rest_to.x)*.5,y-thick*.5,(rest_from.y+rest_to.y)*.5),Vector3(rest_to.x-rest_from.x,thick,rest_to.y-rest_from.y),_shade(.9),STONE,true,true)
	if cut<2. or line.x<=a.x or line.x>=b.x: return
	var z := clampf(line.y+hit.y*cut*.5,a.y,b.y)
	_rebar(Vector3(line.x,y-.2,z),Vector3(hit.x,-.3,0),6,Vector3(0,0,minf(cut,b.y-a.y)))
	if _rng.randf()<.4: _climb(Vector3(line.x,y-1.6,z),Vector3(_rng.randf_range(3.,7.),_rng.randf_range(2.5,5.),1.2),PI*.5,true)
	# A bay of the floor hangs by its steel.
	if cut>6. and _rng.randf()<.4:
		var reach := _rng.randf_range(3.5,6.)
		var p := Vector3(line.x,y-.2,z)
		var q := p+Vector3(hit.x*reach*.45,-reach*.85,0)
		_box((p+q)*.5,Vector3(reach,.3,_rng.randf_range(3.,7.)),_shade(.85),STONE,true,true,Basis(Vector3.BACK,atan2(q.y-p.y,q.x-p.x) if hit.x>0. else atan2(p.y-q.y,p.x-q.x)))


# Columns on a grid of about seven metres, up to the break.
func _posts(a: Vector2, b: Vector2, edge: Vector2, low: float, high: float, rise: float, shell: bool) -> void:
	var nx := maxi(1,roundi((b.x-a.x)/7.2))
	var nz := maxi(1,roundi((b.y-a.y)/7.2))
	for i in nx+1:
		for k in nz+1:
			var p := Vector2(lerpf(a.x+.35,b.x-.35,float(i)/nx),lerpf(a.y+.35,b.y-.35,float(k)/nz))
			var away := maxf(absf(edge.x-p.x),absf(edge.y-p.y))
			var stop := minf(high,_stands(away)+_rng.randf_range(-.5,.5)*rise)
			if not shell: stop = minf(stop,high-_rng.randf()*rise*1.4)
			if stop<low+1.: stop = low+_rng.randf_range(.8,3.)
			var outer := i==0 or k==0 or i==nx or k==nz
			_box(Vector3(p.x,(low+stop)*.5,p.y),Vector3(.8,stop-low,.8),_shade(.97+.05*((i+k)%2)),STONE,true,outer)
			if outer and stop<high-.5: _rebar(Vector3(p.x,stop,p.y),UP,4,Vector3(.6,0,.6))


# Low walls between the columns, below the windows.
func _parapet(r: Ruin, a: Vector2, b: Vector2, edge: Vector2, y: float, last: bool, shell: bool) -> void:
	var cut := _bite(y+1.)
	for side in 4:
		var along_x := side<2
		var out := 1. if side%2==0 else -1.
		var from := a.x if along_x else a.y
		var to := b.x if along_x else b.y
		var on := (b.y if out>0. else a.y) if along_x else (b.x if out>0. else a.x)
		var other := edge.y if along_x else edge.x
		var mine := edge.x if along_x else edge.y
		# The part of this side that the break took.
		if absf(on-other)<cut:
			if mine>0.: to = minf(to,mine-cut)
			else: from = maxf(from,mine+cut)
		if to-from<2. or _rng.randf()<(.08 if shell else .75): continue
		if _rng.randf()<.3: # Some of it came off.
			if _rng.randf()<.5: from = lerpf(from,to,_rng.randf_range(.1,.5))
			else: to = lerpf(from,to,_rng.randf_range(.5,.9))
		var high := .9 if last else 1.25
		var at := Vector3((from+to)*.5,y+high*.5-.3,on-out*.2)
		if not along_x: at = Vector3(on-out*.2,at.y,(from+to)*.5)
		_box(at,Vector3(to-from,high+.3,.3) if along_x else Vector3(.3,high+.3,to-from),_shade(1.02 if shell else .92),STONE,true,true)


# What came down lies on the lee side and in the breach.
func _rubble(r: Ruin, hit: Vector2) -> void:
	if r.kind==STACK or r.kind==TANK: return
	var home := _t
	var lee := Vector2(r.away)
	var count := mini(46,18+r.storeys*5) if r.kind!=TOWER else 40+int(r.size.x+r.size.y)/3
	for i in count:
		var inside := i%3==0
		var p: Vector2
		if inside: p = Vector2(hit.x*r.size.x*_rng.randf_range(.05,.5),hit.y*r.size.y*_rng.randf_range(.05,.5))
		else:
			var a := _rng.randf()*TAU
			p = Vector2(cos(a)*(r.size.x*.5+_rng.randf_range(.4,3.4)),sin(a)*(r.size.y*.5+_rng.randf_range(.4,3.)))
		var at := home*Vector3(p.x,0,p.y)
		if not inside:
			at += Vector3(lee.x,0,lee.y)*_rng.randf()*2.5
			at.y = _ground.call(Vector2(at.x,at.z))
		var wide := lerpf(.35,2.3 if r.kind!=TOWER else 4.5,pow(_rng.randf(),1.7))
		var size := Vector3(wide,lerpf(.2,.5,_rng.randf())*minf(wide,1.4)+.1,wide*_rng.randf_range(.45,1.))
		var turn := Basis.from_euler(Vector3(_rng.randf_range(-.5,.5),_rng.randf()*TAU,_rng.randf_range(-.4,.4)))
		_t = Transform3D(turn,at+UP*size.y*.22)
		_box(Vector3.ZERO,size,_shade(_rng.randf_range(.72,1.02)) if i%7 else "7d5a48",STONE,wide>.9,wide>1.7,Basis.IDENTITY,wide<.8)
		if wide>1.1: _rebar(Vector3(size.x*.5,0,0),Vector3.RIGHT,2,Vector3(0,0,size.z))
	_t = home


## A slab of the street, tilted by the ground under it.
static func lay(s: Slab, ground: Callable) -> Part:
	var along := Vector2.from_angle(s.turn)
	var across := along.orthogonal()
	var a: float = ground.call(s.at-along*s.size.x*.5)
	var b: float = ground.call(s.at+along*s.size.x*.5)
	var c: float = ground.call(s.at-across*s.size.y*.5)
	var d: float = ground.call(s.at+across*s.size.y*.5)
	var x := Vector3(along.x*s.size.x,b-a,along.y*s.size.x).normalized()
	var z := Vector3(across.x*s.size.y,d-c,across.y*s.size.y).normalized()
	var y := x.cross(z).normalized()
	var part := Part.new()
	part.t = Transform3D(Basis(x,y,x.cross(y))*Basis.from_scale(Vector3(s.size.x,.3,s.size.y)),Vector3(s.at.x,(a+b+c+d)*.25-.11,s.at.y))
	part.ink = ["4a4b49","53534f","5c5a54"][s.id%3]
	part.solid = true
	return part


## A burnt out car or lorry in the street.
static func hulk(s: Slab, ground: Callable) -> Array[Part]:
	var base := lay(s,ground)
	var home := Transform3D(base.t.basis.orthonormalized()*Basis(UP,(s.id%17)*.21-1.6),base.t.origin+base.t.basis.y.normalized()*.34)
	var lorry := s.id%5<2
	var long := 6.8 if lorry else 4.2
	var found: Array[Part] = []
	var bodies := [[Vector3(0,.42,0),Vector3(long,.42,1.8),0],[Vector3(-long*.5+1.,1.15,0),Vector3(1.8,1.3,1.75),1] if lorry else [Vector3(.15,.93,0),Vector3(1.9,.62,1.5),1],
		[Vector3(1.2,.85,.86),Vector3(4.,.5,.08),2] if lorry else [Vector3(1.55,.72,0),Vector3(1.1,.16,1.6),2],[Vector3(long*.33,.12,0),Vector3(.62,.5,1.86),3],[Vector3(-long*.33,.12,0),Vector3(.62,.5,1.86),3]]
	for body in bodies:
		var part := Part.new()
		part.t = home*Transform3D(Basis.from_scale(body[1]),body[0])
		part.ink = "3a2c25" if body[2]==3 else RUST[(s.id+body[2])%RUST.size()]
		part.finish = STEEL
		part.solid = body[2]<2
		found.append(part)
	return found
