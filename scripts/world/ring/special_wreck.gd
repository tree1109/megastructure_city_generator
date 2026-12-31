extends RefCounted
## What happened to one quadrant of a special bay, and what it did to the
## works on it. TORN: the next bay fell and took their edge along. STRUCK: a
## storey above came down on them. SLUMPED: they gave way on a tired deck.
## special_works.gd builds them whole first, break_up() then takes the pieces
## apart, so every use breaks in its own shapes. Plan-local metres.
const Deck := preload("res://scripts/world/ring/special_deck.gd")
const Part := preload("res://scripts/world/ring/industrial_yard.gd").Part
enum { TORN, STRUCK, SLUMPED }
const UP := Vector3.UP
const TIRED := .62 # Stress from which works give way by themselves.
const LAST := .77
const CORE := .3 # Share of the reach that is flattened.
# Loose pieces of every use: size, ink, finish.
const LOOSE := [
	[[Vector3(6.4,1.3,3.),"8a8f8a",0],[Vector3(3.2,2.4,2.6),"7c817c",0],[Vector3(8.,.5,5.),"5c5646",0]],
	[[Vector3(8.5,.6,6.),"7f8583",1],[Vector3(5.,1.1,3.4),"5f7d3c",0],[Vector3(.8,.8,7.5),"6c7779",1]],
	[[Vector3(1.4,1.4,11.),"8a4f38",1],[Vector3(8.,.4,6.),"8f948e",0],[Vector3(2.,2.,6.5),"8a8f8a",0]],
	[[Vector3(9.,.4,5.),"747a76",1],[Vector3(5.4,3.3,3.7),"6d4a38",0],[Vector3(6.,.4,4.),"8a4f38",1]],
	[[Vector3(2.2,4.4,7.2),"4c565a",1],[Vector3(8.,.7,5.),"6d777c",1],[Vector3(5.5,1.2,4.),"59636a",0]],
	[[Vector3(1.7,1.6,.45),"7d817e",0],[Vector3(4.2,1.1,2.4),"a5a69d",0],[Vector3(2.6,.7,1.8),"5b6162",0]]]

var cause: int
var at: Vector2 # Middle of the damage.
var reach: float
var area: Rect2
var level: float
var kind: int
var storeys := 0
var _torn := PackedVector2Array() # Pairs along the broken edge.
var _plan := PackedVector2Array()
var _lead := 0.
var _salt: int
var _rng := RandomNumberGenerator.new()


## The damage of a quadrant, or null. `form` is the deck as it stands today.
static func of(history,key: Vector3i,form,lot: Deck.Lot):
	var record = history.decks.get(key)
	if not record: return null
	var salt := hash([lot.seed_id,"wreck"])
	var w = new()
	w.area = lot.area
	w.level = key.y
	w.kind = lot.kind
	w._salt = salt
	var room := minf(lot.area.size.x,lot.area.size.y)
	if form and form.broken:
		var near := INF
		for i in range(0,form.fractures.size(),2):
			var a := Vector2(form.fractures[i].x,form.fractures[i].z)
			var b := Vector2(form.fractures[i+1].x,form.fractures[i+1].z)
			var d := _gap(lot.area,a,b)
			if d>30.: continue
			w._torn.append(a)
			w._torn.append(b)
			if d<near:
				near = d
				w.at = ((a+b)*.5).clamp(lot.area.position,lot.area.end)
		w.reach = lerpf(26.,40.,_roll(salt,1))
		if near<30.:
			w.cause = TORN
			# The works begin some way behind the edge.
			w._lead = near*.75
			w._plan = form.plan
			return w
	# What came down lies on the quadrant that also has the heap of the bay, or
	# on two of them.
	var turn := int(lot.corner.x>0.)+2*int(lot.corner.y>0.)
	if record.debris and posmod(turn+hash(key),4)<mini(3,1+record.debris):
		w.cause = STRUCK
		w.storeys = record.debris
		w.reach = minf(room*.46,lerpf(24.,36.,_roll(salt,2)))
	elif _roll(salt,3)<lerpf(.12,.55,smoothstep(TIRED,LAST,record.stress)) and record.stress>=TIRED:
		w.cause = SLUMPED
		w.reach = minf(room*.42,lerpf(17.,29.,_roll(salt,4)))
	else: return null
	var play: Vector2 = (lot.area.size*.5-Vector2.ONE*w.reach*.8).max(Vector2.ZERO)
	w.at = lot.area.get_center()+Vector2(_roll(salt,5)*2.-1.,_roll(salt,6)*2.-1.)*play
	return w


static func _roll(salt: int,n: int) -> float: return (hash(Vector2i(salt,n))&0xffffff)/16777216.


static func _gap(r: Rect2,a: Vector2,b: Vector2) -> float:
	var best := INF
	for i in 5:
		var p := a.lerp(b,i/4.)
		best = minf(best,p.distance_to(p.clamp(r.position,r.end)))
	return best


## Metres from the flattened middle or the broken edge, negative beyond it.
func away(p: Vector2) -> float:
	if cause!=TORN:
		var v := p-at
		var a := v.angle()
		return v.length()/(1.+.16*sin(a*3.+_salt%7)+.1*sin(a*7.+_salt%11))-reach*CORE
	var d := INF
	for i in range(0,_torn.size(),2): d = minf(d,p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,_torn[i],_torn[i+1])))
	return sqrt(d) if Geometry2D.is_point_in_polygon(p,_plan) else -sqrt(d)


## 0 where nothing stands any more, 1 where it stands as before.
func share(p: Vector2) -> float: return (away(p)-_lead)/(reach if cause==TORN else reach*(1.-CORE))


## Height up to which something still stands.
func top(p: Vector2,k: float) -> float:
	if k>=1.: return INF
	if k<=0.: return .6
	var cell := (p/5.).floor()
	return lerpf(1.2,30.,pow(k,1.35))*lerpf(.55,1.3,_roll(_salt,hash(Vector2i(cell))&0xffff))


## Whether there is still a deck below.
func borne(p: Vector2) -> bool: return cause!=TORN or Geometry2D.is_point_in_polygon(p,_plan)


# --- Breaking ---------------------------------------------------------------

func break_up(parts: Array[Part],details: bool,room: float) -> Array[Part]:
	var kept: Array[Part] = []
	_rng.seed = _salt
	for part in parts:
		var p := Vector2(part.frame.origin.x,part.frame.origin.z)
		var wide := (part.frame.basis.x.abs()*part.size.x+part.frame.basis.y.abs()*part.size.y+part.frame.basis.z.abs()*part.size.z)*.5
		if away(p)>_lead+reach*1.3+Vector2(wide.x,wide.z).length(): kept.append(part)
		else: _break(part,kept,details)
	_litter(kept,details,room)
	return kept


func _break(part: Part,to: Array[Part],details: bool) -> void:
	var b := part.frame.basis
	var axis := 0
	for i in 3: if absf(b[i].y)>absf(b[axis].y): axis = i
	var upright := absf(b[axis].y)>.97
	var longest := part.size.max_axis_index()
	var step := 6.5 if details else 11.
	var n := Vector3i.ONE
	for i in 3:
		if part.size[i]<step*1.4 or (i==axis if upright else i!=longest): continue
		if part.round_body and i!=1: continue
		n[i] = ceili(part.size[i]/step)
	var bulk := upright and not part.round_body and part.size[axis]>6. and part.size[(axis+1)%3]>8. and part.size[(axis+2)%3]>8.
	var size := part.size/Vector3(n)
	var run: Array = [] # Whole pieces next to each other stay one.
	var u := 0 if n.x>=n.z and n.x>=n.y else (2 if n.z>=n.y else 1)
	var others := [(u+1)%3,(u+2)%3]
	for i in n[others[0]]:
		for j in n[others[1]]:
			run.clear()
			for k in n[u]+1:
				var cell := Vector3i.ZERO
				cell[u] = k
				cell[others[0]] = i
				cell[others[1]] = j
				var middle := part.frame*((Vector3(cell)+Vector3.ONE*.5)*size-part.size*.5) if k<n[u] else Vector3.ZERO
				var spot := Vector2(middle.x,middle.z)
				var q := share(spot) if k<n[u] else -1.
				if k<n[u] and q>=1. and borne(spot):
					run.append(cell)
					continue
				if not run.is_empty():
					var whole := size
					whole[u] *= run.size()
					var low := Vector3(run[0])*size-part.size*.5
					to.append(_piece(part,part.frame*Transform3D(Basis.IDENTITY,low+whole*.5),whole))
					run.clear()
				if k<n[u] and borne(spot): _ruin(part,middle,size,axis if upright else -1,bulk,q,to,details)


static func _piece(from: Part,frame: Transform3D,size: Vector3,ink := "") -> Part:
	var part := Part.new()
	part.frame = frame
	part.size = size
	part.ink = ink if ink else from.ink
	part.finish = from.finish
	part.solid = from.solid
	part.round_body = from.round_body
	return part


# One piece within the damage. `axis` points up in it, or is -1 on a slope.
func _ruin(part: Part,middle: Vector3,size: Vector3,axis: int,bulk: bool,k: float,to: Array[Part],details: bool) -> void:
	var b := part.frame.basis
	var spot := Vector2(middle.x,middle.z)
	var tall := size[axis] if axis>=0 else (b.x.abs()*size.x+b.y.abs()*size.y+b.z.abs()*size.z).y
	var foot := middle.y-tall*.5-level
	var limit := top(spot,k)
	# Paving, mud and water lie where they were.
	if foot+tall<.7:
		to.append(_piece(part,Transform3D(b,middle),size))
		return
	if foot>=limit-.4: return
	var small := maxf(size.x,maxf(size.y,size.z))<9. and foot<1.4
	if small and axis>=0 and _rng.randf()>k*1.1:
		# Knocked over and pushed off.
		if _rng.randf()<lerpf(.75,.15,clampf(k*2.,0.,1.)): return
		var turn := Basis.from_euler(Vector3(_rng.randf_range(-1.4,1.4),_rng.randf_range(-.6,.6),_rng.randf_range(-.5,.5)))*b
		to.append(_lying(part,spot,turn,size))
		return
	if axis<0:
		if foot+tall>limit*1.6: return
		to.append(_piece(part,Transform3D(b,middle),size))
		return
	if foot+tall<=limit:
		to.append(_piece(part,Transform3D(b,middle),size))
		return
	var high := limit-foot
	var short := size
	short[axis] = high
	middle.y = level+foot+high*.5
	if not bulk or high<5.:
		to.append(_piece(part,Transform3D(b,middle),short))
	else:
		# Its storeys lie open.
		var core := short
		core[(axis+1)%3] -= 1.4
		core[(axis+2)%3] -= 1.4
		core[axis] -= .8
		to.append(_piece(part,Transform3D(b,middle-UP*.4),core,Color(part.ink).darkened(.45).to_html(false)))
		var floors := maxi(1,floori(high/4.6))
		for i in floors:
			var slab := short
			slab[axis] = .6
			to.append(_piece(part,Transform3D(b,Vector3(middle.x,level+foot+high*(i+1)/floors-.3,middle.z)),slab))
	if not details or part.finish!=0 or minf(size[(axis+1)%3],size[(axis+2)%3])<1.2: return
	for i in 2:
		var bar := Part.new()
		var tip := Basis.from_euler(Vector3(_rng.randf_range(-.5,.5),0,_rng.randf_range(-.5,.5)))
		var out := Vector3(_rng.randf_range(-.35,.35),0,_rng.randf_range(-.35,.35))*Vector3(minf(size.x,6.),0,minf(size.z,6.))
		bar.frame = Transform3D(tip,Vector3(middle.x,level+foot+high+.7,middle.z)+b*out)
		bar.size = Vector3(.12,2.2,.12)
		bar.ink = "7a4327"
		bar.finish = 1
		to.append(bar)


# On the deck with its lowest corner a little in it.
func _lying(part: Part,spot: Vector2,turn: Basis,size: Vector3) -> Part:
	var rise := (turn.x.abs()*size.x+turn.y.abs()*size.y+turn.z.abs()*size.z).y*.5
	return _piece(part,Transform3D(turn,Vector3(spot.x,level+rise*.86,spot.y)),size)


# --- What lies about --------------------------------------------------------

func _litter(to: Array[Part],details: bool,room: float) -> void:
	var from := Part.new()
	from.solid = true
	var list: Array = LOOSE[kind]
	for n in (26 if details else 9):
		var p := Vector2.INF
		for i in 10:
			var q := at+Vector2.from_angle(_rng.randf()*TAU)*reach*sqrt(_rng.randf())*1.1
			if cause==TORN:
				var e := _rng.randi_range(0,_torn.size()/2-1)*2
				q = _torn[e].lerp(_torn[e+1],_rng.randf())+Vector2.from_angle(_rng.randf()*TAU)*(_lead+reach)*_rng.randf()
			if area.grow(-4.).has_point(q) and share(q)<.95 and borne(q) and (cause!=TORN or away(q)>4.):
				p = q
				break
		if p==Vector2.INF: continue
		var pick: Array = list[_rng.randi()%list.size()]
		var size: Vector3 = pick[0]*_rng.randf_range(.6,1.15)
		from.ink = pick[1]
		from.finish = pick[2]
		var flat := .42 if size.y<1. else .9
		to.append(_lying(from,p,Basis.from_euler(Vector3(_rng.randf_range(-flat,flat),_rng.randf()*TAU,_rng.randf_range(-flat,flat)*.6)),size))
	if cause!=STRUCK: return
	# Slabs of the storey above, on edge or flat on the heap, and a girder.
	from.finish = 0
	for n in 3+mini(3,storeys):
		var way := Vector2.from_angle(n*2.4+_roll(_salt,20)*TAU)
		var p := at+way*reach*(0. if n==0 else lerpf(.2,.55,_rng.randf()))
		p = p.clamp(area.position+Vector2.ONE*6.,area.end-Vector2.ONE*6.)
		var size := Vector3(_rng.randf_range(9.,16.),5.,_rng.randf_range(8.,13.))*(1.25 if n==0 else _rng.randf_range(.6,.95))
		var tilt := _rng.randf_range(.5,.95) if n<2 else _rng.randf_range(.1,.45)
		var turn := Basis(Vector3(way.y,0,-way.x),tilt)*Basis(UP,_rng.randf()*TAU)
		from.ink = ["6f7a79","66706f","7a827f"][n%3]
		var part := _lying(from,p,turn,size)
		if part.frame.origin.y-level+size.length()*.5<room: to.append(part)
	from.finish = 1
	from.ink = "43565b"
	for n in 2:
		var turn := Basis(UP,_rng.randf()*TAU)*Basis(Vector3.RIGHT,_rng.randf_range(.1,.4))
		to.append(_lying(from,at.clamp(area.position+Vector2.ONE*10.,area.end-Vector2.ONE*10.),turn,Vector3(1.6,2.6,_rng.randf_range(15.,20.))))
