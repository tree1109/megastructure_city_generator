extends "res://scripts/world/ring/solid_loft.gd"
## Lofted column inside the surveyed square of a structural post. The shaft
## never leaves that square at walking level. Only the capital under a deck
## spreads, except towards the corner that carries the lift. Every part is a
## closed solid. Lost floors tear concrete off the shaft or break it.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Damage := preload("res://scripts/world/ring/column_damage.gd")
const UP := Vector3.UP
const SEAT_INK := Color("525e62")
const RUST := "643f2b"
const CROWN := 17. # Height taken by the jagged end of a broken shaft.
var bars: Array[Transform3D] = [] # Bare reinforcement.
var cracks: Array[Transform3D] = []
const CRACK := "3c4142"
var _axis: Transform3D
var _lift: Vector2
var _reach: float
var _half: float
var _fine: bool
var _close := true # Near enough for the grain of a fracture.
var _damage: Damage
var _gouges: Array[Gouge] = []


class Gouge:
	var low: float
	var high: float
	var angle: float
	var width: float # Half the angle it can reach.
	var depth: float # Metres at the deepest.
	var salt: int
	var steel := true # Deep enough to show the cage.
	# Overlapping patches: offset along the face and up, then their radii.
	var lobes: Array[Vector4] = []


# Unit cross-sections with a half width of one, counter-clockwise from +X.
static func section(kind: int, fine: bool) -> PackedVector2Array:
	var p := PackedVector2Array()
	match kind:
		V.ROUND:
			var n := 32 if fine else 12
			for i in n: p.append(Vector2.from_angle(TAU*i/n))
		V.OCTAGON:
			for i in 8: p.append(Vector2.from_angle(TAU*(i+.5)/8)/cos(PI/8))
		_:
			# Rounded square. Each face carries one shallow recess.
			var r := .42
			var n := 7 if fine else 2
			for side in 4:
				var turn := side*PI*.5
				if fine:
					for q: Vector2 in [Vector2(1,-.27),Vector2(.925,-.23),Vector2(.925,.23),Vector2(1,.27)]: p.append(q.rotated(turn))
				for i in n+1:
					p.append((Vector2.ONE*(1.-r)+Vector2.from_angle(PI*.5*i/n)*r).rotated(turn))
	return p


# A fracture needs more points than a flat face has.
static func _divided(p: PackedVector2Array,limit: float) -> PackedVector2Array:
	var r := PackedVector2Array()
	for i in p.size():
		var q := p[(i+1)%p.size()]
		var n := maxi(1,ceili(p[i].distance_to(q)/limit))
		for j in n: r.append(p[i].lerp(q,float(j)/n))
	return r


# The plate and the loft use the same survey dimension in both LODs.
static func bearing_radius(post: V.Member) -> float:
	return maxf(post.box.size.x*.5+5.,22.)


func _init(post: V.Member, fine: bool, damage: Damage = null, far := false, first := 0, close := true) -> void:
	_close = close
	var kind := post.style
	_axis = Transform3D(Basis.IDENTITY,post.box.get_center()*Vector3(1,0,1))
	_half = post.box.size.x*.5
	_lift = Vector2(post.lift_face.x,post.lift_face.z)
	_reach = post.lift_reach-1.5
	_fine = fine
	lean = not fine and far
	base = first
	_damage = damage if damage else Damage.new()
	var low := post.box.position.y
	var ground := low+26.
	var main := post.kind==V.PRIMARY
	var bundle := kind==V.BUNDLE
	var unit := section(V.SOFT_SQUARE if bundle else kind,fine)
	if _damage.grade!=Damage.SOUND and not fine: unit = _divided(unit,1.2 if lean else .8)
	var shaft := .93
	var spread := bearing_radius(post)
	var rise := 15. if main else 20.
	_wounds(post,rise)
	var from := low
	var sleeve := _ring(unit,shaft)
	# A plain shaft is one solid from its foot to the last floor.
	var rings := []
	if not bundle: rings = [[low,_ring(unit,1.)],[ground+2.6,_ring(unit,1.)],[ground+3.6,_ring(unit,shaft)]]
	for y in post.stops:
		var beam := float(y-V.UNDERSIDE)
		# The deck wraps the terminal capital. Keep the cap for collapsed decks.
		var terminal := y==post.stops[-1]
		var top := beam+.75 if terminal else y-V.DECK_DEPTH+.5
		var foot := (ground if from==low else from)
		if beam-foot<rise+12.:
			if bundle: _solid([[from,sleeve],[top,sleeve]])
			elif terminal: rings.append([top,sleeve])
			from = y-V.DECK_DEPTH
			continue
		var neck := beam-rise-3.
		if bundle:
			# Plinth at street level.
			_solid([[from,_ring(unit,1.)],[foot+2.6,_ring(unit,1.)],[foot+3.6,sleeve]])
			var small := section(V.ROUND,fine)
			for q: Vector2 in [Vector2(1,1),Vector2(-1,1),Vector2(-1,-1),Vector2(1,-1)]:
				var pipe := PackedVector2Array()
				for p in small: pipe.append((p*.40+q*.53)*_half)
				_pipe(foot+3.5,neck+1.,pipe,q)
			_solid([[foot+3.5,_ring(section(V.OCTAGON,fine),.5)],[neck+1.,_ring(section(V.OCTAGON,fine),.5)]])
			var gaps := maxi(1,roundi((neck-foot)/56.))
			for i in range(1,gaps):
				var h := lerpf(foot,neck,float(i)/gaps)
				var tie := _ring(unit,.97)
				_solid([[h-2.5,tie],[h+2.5,tie]])
			rings = [[neck,sleeve]]
		else: rings.append([neck,sleeve])
		# A continuous flare with a short, straight bearing against the flat
		# soffit of the box deck.
		var steps := 7 if fine else (1 if lean else 2)
		for i in range(1,steps+1):
			var t := float(i)/steps
			var grow := 1.-cos(t*PI*.5)
			if kind==V.OCTAGON: grow = t
			rings.append([neck+rise*t,_seat(unit,shaft,spread,grow)])
		rings.append([top,_seat(unit,shaft,spread,1.)])
		if bundle: _solid(rings)
		elif not terminal: rings.append([top,sleeve])
		from = y-V.DECK_DEPTH
	if not bundle: _solid(rings,true)


const STAIN := 2


func tint(i: int,base: Color) -> Color:
	if raw[i]==STAIN: return Color(base.lerp(Color(RUST),.42),base.a)
	if raw[i]: return Color(base.darkened(.27),base.a)
	if lean: return base
	return Color(SEAT_INK,base.a) if normals[i].y>.99 else base


# Slabs scrape the shaft on their way down and pull concrete out below the
# floors they tore away from.
func _wounds(post: V.Member,rise: float) -> void:
	var foot := post.box.position.y+26.
	for y in post.stops:
		var gone := _damage.lost_at(y)
		var clear := float(y-V.UNDERSIDE)-rise-3.-foot
		var from := foot
		foot = y-V.DECK_DEPTH
		if not gone or clear<60.: continue
		var salt := hash(Vector2i(_damage.salt,y))
		var angles := PackedFloat32Array()
		for bit in 4:
			if gone&(1<<bit): angles.append([PI*.25,PI*.75,-PI*.25,-PI*.75][bit])
		var bottom := from+7.
		var room := clear-9.
		var large := 2 if grain(salt,7)<.45 and room>90. else 1
		var small := 1+hash(Vector2i(salt,71))%3 if _close and _fine else 0
		for j in large+small:
			var g := Gouge.new()
			g.salt = hash(Vector2i(salt,j+500))
			g.steel = j<large
			var share := room/large
			var tall := lerpf(16.,minf(64.,share*.7),pow(grain(salt,j*9+1),1.4)) if g.steel else lerpf(5.,13.,grain(salt,j*9+1))
			var wide := lerpf(.5,1.35,grain(salt,j*9+4))*_half*.62 if g.steel else tall*lerpf(.3,.6,grain(salt,j*9+4))
			g.low = bottom+(share*j if g.steel else 0.)+grain(salt,j*9+2)*maxf(0.,(share if g.steel else room)-tall)
			g.high = g.low+tall
			g.angle = angles[hash(Vector2i(salt,j))%angles.size()]+lerpf(-.6,.6,grain(salt,j*9+3))*(1. if g.steel else 1.8)
			g.depth = _half*lerpf(.1,.25,grain(salt,j*9+5)) if g.steel else lerpf(.7,1.5,grain(salt,j*9+5))
			var count := 3+hash(Vector2i(salt,j+80))%3 if g.steel else 2
			for n in count:
				var way := Vector2(lerpf(-.62,.62,grain(g.salt,n*4)),lerpf(-.62,.62,(n+grain(g.salt,n*4+1))/count))
				var size := Vector2(lerpf(.3,.72,grain(g.salt,n*4+2)),lerpf(.2,.4,grain(g.salt,n*4+3)))
				g.lobes.append(Vector4(way.x*wide,way.y*tall*.5,size.x*wide,size.y*tall))
				g.width = maxf(g.width,(absf(way.x)+size.x*1.25)*wide/_half)
			if g.high>_damage.cut-CROWN-4.: continue
			_gouges.append(g)


# One pipe of a bundle. A gouge facing it takes out a whole length.
func _pipe(low: float,high: float,pipe: PackedVector2Array,q: Vector2) -> void:
	for g in _gouges:
		if not g.steel or g.low<low or g.high>high or absf(angle_difference(q.angle(),g.angle))>PI*.25: continue
		_solid([[low,pipe],[g.low,pipe]],false,g.low)
		_solid([[g.high,pipe],[high,pipe]],false,INF,g.high)
		_cage(pipe,g.low-3.,g.high+3.,hash(Vector2i(_damage.salt,roundi(g.low))))
		low = g.high
		return
	_solid([[low,pipe],[high,pipe]])


# Reinforcement across a missing length, hooped, with some bars torn.
func _cage(pipe: PackedVector2Array,low: float,high: float,salt: int) -> void:
	if lean: return
	var c := Vector2.ZERO
	for p in pipe: c += p/pipe.size()
	var last := PackedVector3Array()
	var n := 10 if _fine else 5
	for i in n+1:
		var p := c+(pipe[(i%n)*pipe.size()/n]-c)*.84
		var a := _axis*Vector3(p.x,low,p.y)
		var b := _axis*Vector3(p.x,high,p.y)
		var hoops := PackedVector3Array()
		for h: float in [.3,.5,.7]: hoops.append(a.lerp(b,h))
		if i<n:
			if grain(salt,i)<.3:
				var out := Vector3(p.x-c.x,0,p.y-c.y).normalized()
				_hook(a,a.lerp(b,.45),out*5.)
				_hook(b,b.lerp(a,.3),out*4.)
			else: bars.append(rod(a,b,.75))
		if _fine:
			for m in last.size(): bars.append(rod(last[m],hoops[m],.45))
		last = hoops


func _hook(root: Vector3,tip: Vector3,bend: Vector3) -> void:
	bars.append(rod(root,tip,.75))
	bars.append(rod(tip,tip+(tip-root)*.45+bend,.75))


func _ring(unit: PackedVector2Array,k: float) -> PackedVector2Array:
	var r := PackedVector2Array()
	for p in unit: r.append(p*k*_half)
	return r


func _seat(unit: PackedVector2Array,k: float,half: float,t: float) -> PackedVector2Array:
	var r := PackedVector2Array()
	for p in unit:
		var q := p*half
		var at := (p*k*_half).lerp(q,t)
		var over := at.dot(_lift)-_reach
		if over>0.: at -= _lift*over
		r.append(at)
	return r


static func _between(profile: Array,y: float) -> PackedVector2Array:
	for i in range(1,profile.size()):
		var a: float = profile[i-1][0]
		var b: float = profile[i][0]
		if y>b or a==b: continue
		var r := PackedVector2Array()
		for n in profile[i][1].size(): r.append(profile[i-1][1][n].lerp(profile[i][1][n],(y-a)/(b-a)))
		return r
	return profile[-1][1]


# Closed solid through [elevation, outline] rings, ending where the shaft or
# this member broke. `under` is the broken lower end of a hanging length.
func _solid(profile: Array,shaft := false,over := INF,under := -INF) -> void:
	var foot: float = profile[0][0]
	var roof: float = profile[-1][0]
	var cut := minf(over,_damage.cut)
	if cut<=foot+CROWN: return
	var snapped := cut<roof+(.01 if over<INF else 0.)
	var levels := {}
	var stop := cut-CROWN if snapped else roof
	var start := under+CROWN*.6 if under>-INF else foot
	var list := []
	for entry in profile:
		if entry[0]>=start and entry[0]<=stop: list.append(entry)
	if list.is_empty() or list[0][0]>start: list.push_front([start,_between(profile,start)])
	if list[-1][0]<stop: list.append([stop,_between(profile,stop)])
	if shaft:
		for g in _gouges:
			var tall := g.high-g.low
			var steps := maxi(3,ceili(tall/(2.2 if _close else 4.4))) if _fine else (2 if lean else 3)
			var added: Array[float] = []
			if _fine and g.steel: added.assign([-14.,-8.,-3.])
			for n in steps+1: added.append(tall*n/steps)
			for h in added:
				var y := g.low+h
				for i in range(1,list.size()):
					if list[i][0]<=y+.3 or list[i-1][0]>=y-.3: continue
					list.insert(i,[y,_between(list,y)])
					break
	if not _fine:
		_band(list,shaft,snapped,under>-INF)
		return
	# Only the torn lengths are cut fine. The outline stays the same, so the
	# pieces meet flush on hidden caps.
	if under>-INF: _band(_cut([list[0]]),false,false,true)
	var from := 0
	for k in range(1,list.size()):
		var torn := shaft and _torn(list[k-1][0],list[k][0])
		if k+1<list.size() and (shaft and _torn(list[k][0],list[k+1][0]))==torn: continue
		var rows := list.slice(from,k+1)
		from = k
		_band(_cut(rows) if torn else rows,torn)
	if snapped: _band(_cut([list[-1]]),false,true)
	if shaft: for g in _gouges: if g.steel: _rebar(g,_between(list,g.low))


func _torn(low: float,high: float) -> bool:
	for g in _gouges: if low>g.low-(14.4 if g.steel else .4) and high<g.high+.4: return true
	return false


# The same outline with points close enough for a ragged edge.
# All rows follow the count of the first, whatever their own size.
func _cut(rows: Array) -> Array:
	var parts := PackedInt32Array()
	var first: PackedVector2Array = rows[0][1]
	for i in first.size(): parts.append(maxi(1,ceili(first[i].distance_to(first[(i+1)%first.size()])/((.11 if _close else .24)*_half))))
	var out := []
	for row: Array in rows:
		var line := PackedVector2Array()
		for i in first.size():
			for j in parts[i]: line.append(row[1][i].lerp(row[1][(i+1)%first.size()],float(j)/parts[i]))
		out.append([row[0],line])
	return out


# One closed length. `top` and `bottom` finish it with a broken end.
func _band(list: Array,shaft: bool,top := false,bottom := false) -> void:
	var rings: Array[PackedVector3Array] = []
	var marks := PackedByteArray()
	if bottom: _crown(list[0][1],list[0][0],-1.,rings,marks)
	var worn := PackedByteArray()
	worn.resize(rings.size()*list[0][1].size())
	for row in list.size():
		var entry: Array = list[row]
		var y: float = entry[0]
		var slack := minf(y-list[row-1][0],list[row+1][0]-y)*.43 if row>0 and row+1<list.size() else 0.
		var ring := flat_ring(entry[1],y)
		if shaft and not _gouges.is_empty():
			var near: Array[Gouge] = []
			for g in _gouges: if y>g.low-15. and y<g.high: near.append(g)
			var line: PackedVector2Array = entry[1]
			for i in ring.size():
				var mark := 0
				if not near.is_empty():
					var p := line[i]
					var angle := p.angle()
					if _fine and _touched(near,angle,y):
						# Slide along the face, so the rim follows no grid.
						var slip := grain(_damage.salt+roundi(y*8.),i)-.5
						p = p.lerp(line[(i+(1 if slip>0. else line.size()-1))%line.size()],absf(slip)*.8)
						angle = p.angle()
						y += (grain(_damage.salt+roundi(y*8.)+1,i)*2.-1.)*slack
						ring[i] = Vector3(p.x,y,p.y)
					var bite := _bite(near,angle,y)
					if bite>.04:
						p *= 1.-bite/p.length()
						ring[i] = Vector3(p.x,y,p.y)
						mark = 1
					elif _fine and _streak(near,angle,y): mark = STAIN
				worn.append(mark)
				y = entry[0]
		rings.append(ring)
		marks.append(0)
	if top: _crown(list[-1][1],list[-1][0],1.,rings,marks)
	var first := vertices.size()
	loft(rings,_axis,marks)
	if shaft and not _gouges.is_empty():
		# Mark what broke away and the rust washed down from the cage.
		var n: int = rings[0].size()
		for at in worn.size():
			var mark := worn[at]
			if not mark: continue
			if lean:
				raw[first+at] = 1
				continue
			var k := at/n
			var i := at%n
			if k<rings.size()-1:
				raw[first+at*4] = mark
				raw[first+(k*n+posmod(i-1,n))*4+1] = mark
			if k>0:
				raw[first+((k-1)*n+i)*4+3] = mark
				raw[first+((k-1)*n+posmod(i-1,n))*4+2] = mark
		if not _fine: for g in _gouges: if g.steel: _rebar(g,_between(list,g.low))


# Value noise over the face, both coordinates in cells.
static func _noise(salt: int,x: float,y: float) -> float:
	var i := floori(x)
	var j := floori(y)
	var u := smoothstep(0.,1.,x-i)
	var v := smoothstep(0.,1.,y-j)
	var a := lerpf(grain(salt,i*733+j),grain(salt,(i+1)*733+j),u)
	return lerpf(a,lerpf(grain(salt,i*733+j+1),grain(salt,(i+1)*733+j+1),u),v)


# Metres of concrete lost at a point. Ragged patches overlap, the cover comes
# off in thin scales round a deeper pocket.
func _bite(near: Array[Gouge],angle: float,y: float) -> float:
	var most := 0.
	for g in near:
		if y<=g.low+.01 or y>=g.high-.01: continue
		var s := angle_difference(g.angle,angle)*_half
		if absf(s)>g.width*_half: continue
		var up := y-(g.low+g.high)*.5
		var f := -1.
		for q in g.lobes: f = maxf(f,1.-Vector2((s-q.x)/q.z,(up-q.y)/q.w).length())
		# Fade out before the outermost rings, which run level round the shaft.
		f -= maxf(0.,absf(up)/(g.high-g.low)-lerpf(.08,.33,_noise(g.salt+4,s*.35,signf(up)*3.)))*14.
		if f<-.3: continue
		f += (_noise(g.salt,s*.3,up*.22)-.5)*.62+(_noise(g.salt+1,s*.8,up*.7)-.5)*.22
		if f<=0.: continue
		var lumps := .55+.75*_noise(g.salt+2,s*.45,up*.35)
		most = maxf(most,minf(f*9.,1.)*.55+smoothstep(.14,.52,f)*g.depth*lumps)
	return most


# Well inside the reach of a wound, where rings may leave their level.
func _touched(near: Array[Gouge],angle: float,y: float) -> bool:
	for g in near: if y>g.low+1.5 and y<g.high-1.5 and absf(angle_difference(g.angle,angle))<g.width: return true
	return false


func _streak(near: Array[Gouge],angle: float,y: float) -> bool:
	for g in near:
		if not g.steel or y>g.low+(g.high-g.low)*.5: continue
		var s := angle_difference(g.angle,angle)*_half
		if absf(s)>g.width*_half*.7: continue
		if _noise(g.salt+3,s*.55,0.)*18.-4.>g.low+4.-y: return true
	return false


# The cage follows the face at the depth of its cover. It only comes to light
# where the concrete in front of it is gone.
func _rebar(g: Gouge,ring: PackedVector2Array) -> void:
	if lean: return # Thinner than a pixel beyond a kilometre.
	var near: Array[Gouge] = [g]
	var step := 6. if not _fine else (2.3 if _close else 3.6)
	var across := ceili(g.width*_half/step)
	var up := ceili((g.high-g.low)/2.)
	var cover := .055*_half
	var face: Array[Vector2] = []
	var open: Array[PackedByteArray] = []
	for i in range(-across,across+1):
		var angle := g.angle+i*step/_half
		var p := _on(ring,angle)
		face.append(p*(1.-cover/p.length()))
		var row := PackedByteArray()
		for j in up+1: row.append(int(_bite(near,angle,g.low+2.*j)>cover+.25))
		open.append(row)
	for i in face.size():
		var p := face[i]
		var from := -1
		for j in up+1:
			if open[i][j]:
				if from<0: from = j
				if j<up: continue
			if from<0: continue
			var a := _axis*Vector3(p.x,g.low+2.*from-1.6,p.y)
			var b := _axis*Vector3(p.x,g.low+2.*j-.4,p.y)
			from = -1
			var out := Vector3(p.x,0,p.y).normalized()
			if a.distance_to(b)>7. and grain(g.salt,i*7+j)<.34:
				_hook(a,a.lerp(b,lerpf(.2,.45,grain(g.salt,i*7+j+90))),out*lerpf(1.5,5.,grain(g.salt,i*7+j+91)))
				_hook(b,b.lerp(a,lerpf(.15,.35,grain(g.salt,i*7+j+92))),out*lerpf(1.,4.,grain(g.salt,i*7+j+93)))
			else: bars.append(rod(a,b,.7))
	if not _close: return
	for i in range(1,face.size()):
		for j in range(1,up,2):
			if not (open[i][j] and open[i-1][j]) or grain(g.salt,i*31+j+200)<.16: continue
			var y := g.low+2.*j
			bars.append(rod(_axis*Vector3(face[i-1].x,y,face[i-1].y),_axis*Vector3(face[i].x,y,face[i].y),.42))
	_split(g,ring)


# Cracks run on from the corners of a wound across sound concrete.
func _split(g: Gouge,ring: PackedVector2Array) -> void:
	var near: Array[Gouge] = [g]
	var middle := (g.low+g.high)*.5
	var n := 4+hash(Vector2i(g.salt,9))%3
	for i in n:
		var heading := (i+lerpf(-.35,.35,grain(g.salt,i+600)))*TAU/n
		var at := Vector2(g.lobes[i%g.lobes.size()].x,g.lobes[i%g.lobes.size()].y)
		for step in 40:
			if _bite(near,g.angle+at.x/_half,middle+at.y)<=.04: break
			at += Vector2.from_angle(heading)*1.4
		var thick := lerpf(.3,.5,grain(g.salt,i+620))
		for k in 3+hash(Vector2i(g.salt,i+11))%4:
			var next := at+Vector2.from_angle(heading+lerpf(-.8,.8,grain(g.salt,i*9+k+640)))*lerpf(2.,5.5,grain(g.salt,i*9+k+700))
			if middle+next.y<g.low-13. or middle+next.y>g.high+9.: break
			var a := _on(ring,g.angle+at.x/_half)
			var b := _on(ring,g.angle+next.x/_half)
			cracks.append(rod(_axis*Vector3(a.x,middle+at.y,a.y),_axis*Vector3(b.x,middle+next.y,b.y),thick))
			thick *= .8
			at = next


# Where a ray from the axis leaves the outline.
static func _on(ring: PackedVector2Array,angle: float) -> Vector2:
	var d := Vector2.from_angle(angle)*1000.
	for i in ring.size():
		var hit = Geometry2D.segment_intersects_segment(Vector2.ZERO,d,ring[i],ring[(i+1)%ring.size()])
		if hit!=null: return hit
	return ring[0]


# Jagged end of a broken member. It leans one way like a real shear failure,
# with a rough core inside the cage.
func _crown(ring: PackedVector2Array,y: float,way: float,rings: Array[PackedVector3Array],marks: PackedByteArray) -> void:
	var salt := hash(Vector3i(_damage.salt,roundi(y),roundi(ring[0].x*8.)))
	var center := Vector2.ZERO
	var size := 0.
	for p in ring: center += p/ring.size()
	for p in ring: size = maxf(size,p.distance_to(center))
	var lean := grain(salt,1)*TAU
	var tall := minf(CROWN,size*.75)*(1. if way>0. else .6)
	var made: Array[PackedVector3Array] = []
	# A whole wedge usually shears off one side.
	var notch := grain(salt,2)*TAU
	var span := lerpf(.5,1.1,grain(salt,3))
	for scale: float in [1.,.9,.62,.28]:
		var step := made.size()
		var out := PackedVector3Array()
		for i in ring.size():
			var p := ring[i]-center
			var angle := p.angle()
			var arc := angle*size*scale
			var slope := .5+.34*cos(angle-lean)*scale
			var rough := _noise(salt+step,arc*.13+40.,0.)*.62+_noise(salt+step+7,arc*.42+90.,0.)*.3+grain(salt,step*97+i+10)*.08
			var gone := smoothstep(span,span*.55,absf(angle_difference(angle,notch)))*.4*scale
			var h := tall*clampf(slope*.6+(rough-.32)*(.95 if scale>.9 else .6)-gone,.03,1.)
			if step==1: h = lerpf(made[0][i].y*way-y*way,h,.45)+tall*.03
			p = center+p*scale
			out.append(Vector3(p.x,y+h*way,p.y))
		made.append(out)
	if way<0.: made.reverse()
	for i in made.size():
		rings.append(made[i])
		marks.append(1)
	var rim: PackedVector3Array = made[-1 if way<0. else 0]
	var n := 16 if _fine else 7
	if size<_half*.6: n = 9 if _fine else 4
	for i in n:
		var at := rim[(i*ring.size())/n]
		var side := Vector3(at.x-center.x,0,at.z-center.y)
		var root := Vector3(center.x,at.y-way*2.5,center.y)+side*.84
		var long := lerpf(6.,17.,grain(salt,i+400))
		var tip := root+Vector3(0,way*long,0)+side*lerpf(-.04,.1,grain(salt,i+430))
		var bend := side.normalized()*lerpf(-1.,7.,grain(salt,i+460))-UP*lerpf(0.,5.,grain(salt,i+490))
		_hook(_axis*root,_axis*tip,bend)
