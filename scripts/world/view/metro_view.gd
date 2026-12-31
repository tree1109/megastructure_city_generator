extends RefCounted
## Boxes of the underground, listed by bay. Close by there are tracks, stairs
## and signs. Further off only the shells stay, and from afar what shows from
## outside: bridges over openings and the entrances on the pavement.
const Metro := preload("res://scripts/world/ring/metro.gd")
const Power := preload("res://scripts/world/ring/metro_power.gd")
const V := Metro.V
const UP := Vector3.UP
const STONE := "7f8480"
const PALE := "a7a898"
const DARK := "2b3234"
const FLOOR := "6a6d69"
const TILE := "b9b8a8"
const STEEL := "5d6a68"
const RUST := "71503c"
const AMBER := "d49234"
const SIGN := "23404a"
const LAMP := "ffe0ad"
const BANDS := ["b5523f","3f7d8c","c08f3a","5a7f4d","7a5c86","4c6a9b"]
const GRAIN := 4. # Metres of track that share a fate.
const DEEP := 20. # Height of the girders below a bridge,
const SPREAD := 4.4 # and half the distance between the two.
enum Tier { NEAR, MID, FAR }
var add: Callable # a, b, width, height, ink, finish, solid
var _metro: Metro
var _after: bool
var _tier: int
var _slabs: Dictionary


## `slabs` has the outline that is left of every deck of this bay, by height.
func _init(metro: Metro,bay: Vector2i,after: bool,tier: int,slabs: Dictionary,target: Callable) -> void:
	_metro = metro
	_after = after
	_tier = tier
	_slabs = slabs
	add = target
	for piece: Metro.Piece in metro.pieces(bay): _track(piece)
	for s in metro.on_deck(bay): if not (after and metro.fallen.has(s.key())): _station(s)
	add = Callable() # It holds the owner.


static func roll(id: int,n: int) -> int: return absi(hash(Vector2i(id,n)))


# --- Tracks -----------------------------------------------------------------

func _state(p: Vector3,level: int,d: Vector3) -> int:
	return _metro.state(p,level,d,_slabs.get(level,PackedVector2Array()),_after)


# The next bay has a slab of its own, which is not known here.
func _beyond(p: Vector3,level: int,d: Vector3,home: Vector2i) -> int:
	var bay := Metro._bay(p)
	if bay==home: return _state(p,level,d)
	if _after and _metro.fallen.has(Vector3i(bay.x,level,bay.y)): return Metro.LOST
	var shape := _metro._volume.outline_at(Vector3i(bay.x,level,bay.y)) if Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay) else PackedVector2Array(V.Plate.FULL)
	return _metro.state(p,level,d,Transform2D(0.,Vector2(bay)*V.BAY)*shape,_after)


func _track(piece: Metro.Piece) -> void:
	var a := piece.a
	var b := piece.b
	var s := _metro.station(Vector3i(Metro._bay((a+b)*.5).x,piece.level,Metro._bay((a+b)*.5).y))
	var way := b-a
	var flat := (way*Vector3(1.,0.,1.)).normalized()
	if s:
		var d := (a+b)*.5-s.at
		if absf(d.dot(s.along))<Metro.BOX and absf(d.dot(s.side()))<1. and maxf(a.y,b.y)-s.level>Metro.BED-1.: return
	var count := maxi(1,ceili(way.length()/GRAIN))
	var row := PackedInt32Array()
	for n in count: row.append(_state(a.lerp(b,(n+.5)/count),piece.level,way))
	var home := Metro._bay((a+b)*.5)
	var before := _beyond(a-flat*2.,piece.level,way,home) if not piece.ends.x else row[0]
	var after := _beyond(b+flat*2.,piece.level,way,home) if not piece.ends.y else row[-1]
	var from := 0
	for n in range(1,count+1):
		if n<count and row[n]==row[from]: continue
		var p := a.lerp(b,from/float(count))
		var q := a.lerp(b,n/float(count))
		if row[from]!=Metro.LOST:
			_shell(piece,p,q,row[from])
			var first := row[from-1] if from else before
			var next := row[n] if n<count else after
			_mouth(piece,p,-flat,row[from],first)
			_mouth(piece,q,flat,row[from],next)
		from = n
	if row[0]!=Metro.LOST and piece.ends.x: _end(a,-flat)
	if row[-1]!=Metro.LOST and piece.ends.y: _end(b,flat)


func _shell(piece: Metro.Piece,p: Vector3,q: Vector3,state: int) -> void:
	var d := (q-p).normalized()
	var side := Vector3(-d.z,0.,d.x).normalized()
	# Pieces of a curve reach into each other on the outside.
	var lap := d*(.35 if piece.curved else 0.)
	var lift := UP*(piece.line%7)*.006
	var open := state==Metro.OPEN
	if open or _tier!=Tier.FAR: add.call(p-lap-UP*.3+lift,q+lap-UP*.3+lift,Metro.HALF*2.+(2.4 if open else 1.2),.6,STONE if open else FLOOR,0,true)
	if open:
		for u: float in [-1.,1.]: _runs(piece,p,q,u,func(x: Vector3,y: Vector3):
			add.call(x+side*u*(Metro.HALF+.7)+UP*.55,y+side*u*(Metro.HALF+.7)+UP*.55,.4,1.1,PALE,0,true)
			if _tier==Tier.NEAR: add.call(x+side*u*(Metro.HALF+.7)+UP*1.4,y+side*u*(Metro.HALF+.7)+UP*1.4,.12,.12,RUST,1,false))
		_girder(p,q,side,not _metro._plan.towns.whole(Metro._bay((p+q)*.5)+_metro._origin,piece.level))
	elif _tier!=Tier.FAR:
		add.call(p-lap+UP*(Metro.TALL+.25)-lift,q+lap+UP*(Metro.TALL+.25)-lift,Metro.HALF*2.+1.2,.5,STONE,0,true)
		for u: float in [-1.,1.]: _runs(piece,p,q,u,func(x: Vector3,y: Vector3):
			add.call(x-lap+side*u*(Metro.HALF+.3)+UP*Metro.TALL*.5,y+lap+side*u*(Metro.HALF+.3)+UP*Metro.TALL*.5,.6,Metro.TALL+.2,STONE,0,true)
			if _tier!=Tier.NEAR: return
			# Cables, and a ledge to walk on.
			add.call(x+side*u*(Metro.HALF-.12)+UP*2.9,y+side*u*(Metro.HALF-.12)+UP*2.9,.14,.34,DARK,1,false)
			add.call(x+side*u*(Metro.HALF-.1)+UP*3.5,y+side*u*(Metro.HALF-.1)+UP*3.5,.1,.1,RUST,1,false))
	if _tier!=Tier.NEAR: return
	for u: float in [-Metro.TRACK,Metro.TRACK]:
		for v: float in [-.72,.72]: add.call(p+side*(u+v)+UP*.1+lift,q+side*(u+v)+UP*.1+lift,.09,.18,RUST,1,false)
		var long := p.distance_to(q)
		for n in ceili(long/2.):
			var at := p+d*(n+.5)*2.
			if (n+.5)*2.<long: add.call(at+side*(u-1.15)+UP*.035,at+side*(u+1.15)+UP*.035,.5,.07,DARK,0,false)
	if open: return
	# A lamp every other stretch, few of them still lit.
	var middle := (p+q)*.5
	var id := roundi(middle.x/4.)*73856093^roundi(middle.z/4.)*19349663^piece.level
	if p.distance_to(q)<12.: return
	var u := 1. if roll(id,1)&1 else -1.
	if _metro.inside(middle+side*u*(Metro.HALF-.3),piece): return
	var at := middle+side*u*(Metro.HALF-.1)+UP*4.1
	add.call(at-d*.6,at+d*.6,.16,.2,LAMP if not _after or roll(id,2)%5==0 else DARK,-1 if not _after or roll(id,2)%5==0 else 1,false)


# Stretches of a wall that no other tunnel opens.
func _runs(piece: Metro.Piece,p: Vector3,q: Vector3,u: float,draw: Callable) -> void:
	var d := q-p
	var side := Vector3(-d.z,0.,d.x).normalized()*u*(Metro.HALF+.3)
	var count := maxi(1,ceili(d.length()/2.))
	var from := -1
	for n in count+1:
		var free := n<count and not _metro.inside(p+d*((n+.5)/count)+side,piece,.0)
		if free and from<0: from = n
		elif not free and from>=0:
			draw.call(p+d*(from/float(count)),p+d*(n/float(count)))
			from = -1


# Two girders below a track in the open air, deep ones where nothing else is.
func _girder(p: Vector3,q: Vector3,side: Vector3,free: bool) -> void:
	var long := p.distance_to(q)
	if not free:
		for u: float in [-SPREAD,SPREAD]: add.call(p+side*u-UP*1.6,q+side*u-UP*1.6,.9,2.,STEEL,1,false)
		return
	var count := maxi(1,roundi(long/11.))
	for u: float in [-SPREAD,SPREAD]:
		var top := side*u-UP*1.
		var low := side*u-UP*DEEP
		add.call(p+top,q+top,1.1,.9,STEEL,1,false)
		add.call(p+low,q+low,1.3,1.3,STEEL,1,false)
		for n in count:
			var x := p.lerp(q,n/float(count))
			var y := p.lerp(q,(n+1.)/count)
			add.call(x+top,x+low,.7,.7,STEEL,1,false)
			add.call((x if n%2 else y)+top,(y if n%2 else x)+low,.6,.6,RUST,1,false)
	if _tier!=Tier.FAR: for n in count:
		var x := p.lerp(q,n/float(count))
		add.call(x-side*SPREAD-UP*DEEP,x+side*SPREAD-UP*DEEP,.6,.6,STEEL,1,false)


# Where a tunnel meets the open air, or the place where it broke off.
func _mouth(piece: Metro.Piece,p: Vector3,out: Vector3,here: int,there: int) -> void:
	if there==here: return
	var side := Vector3(-out.z,0.,out.x)
	if here==Metro.TUNNEL:
		for u: float in [-1.,1.]: add.call(p+side*u*(Metro.HALF+.75)-UP*.6,p+side*u*(Metro.HALF+.75)+UP*(Metro.TALL+.9),1.5,1.1,PALE,0,true)
		add.call(p-side*(Metro.HALF+1.5)+UP*(Metro.TALL+.75),p+side*(Metro.HALF+1.5)+UP*(Metro.TALL+.75),1.1,1.5,PALE,0,false)
	if there!=Metro.LOST or _tier==Tier.FAR: return
	# Somebody closed the way with blocks and boards.
	var row := p-out*3.6
	for n in 4:
		var c := row+side*(-3.3+n*2.2)
		add.call(c-side*.72+UP*.45,c+side*.72+UP*.45,.6,.9,PALE,0,true)
		if n%2==0: continue
		add.call(c-side*.66+UP*1.25,c+side*.66+UP*1.25,.06,.3,AMBER,4,false)
		add.call(c+UP*.9,c+UP*1.4,.08,.08,DARK,1,false)
	if _tier!=Tier.NEAR: return
	var id := roundi(p.x)*31^roundi(p.z)*17^piece.level
	for n in 9:
		var c := p-out*(roll(id,n)%26*.1)+side*(roll(id,n+20)%84*.1-4.2)
		var size := .3+roll(id,n+40)%8*.1
		var lean := Vector3(sin(n*2.1),.5,cos(n*1.7)).normalized()*size
		add.call(c-lean*.5+UP*size*.3,c+lean*.5+UP*size*.3,size*.9,size*.7,STONE,0,false)
	for n in 5:
		var root := p+side*(roll(id,n+60)%80*.1-4.)-UP*.3
		add.call(root,root+out*(.8+roll(id,n+70)%14*.1)-UP*(roll(id,n+80)%9*.1),.07,.07,RUST,1,false)


func _end(p: Vector3,out: Vector3) -> void:
	if _tier==Tier.FAR: return
	var side := Vector3(-out.z,0.,out.x)
	add.call(p-side*(Metro.HALF+.6)+UP*Metro.TALL*.5,p+side*(Metro.HALF+.6)+UP*Metro.TALL*.5,.6,Metro.TALL+.2,STONE,0,true)
	for u: float in [-Metro.TRACK,Metro.TRACK]: add.call(p-out*2.4+side*(u-1.)+UP*.8,p-out*2.4+side*(u+1.)+UP*.8,.5,.5,AMBER,4,true)


# --- Stations ---------------------------------------------------------------

static func band(s: Metro.Station) -> String: return BANDS[absi(s.id)%BANDS.size()]


static func shut(s: Metro.Station,n: int,after: bool) -> bool: return after and n in [1,2] and roll(s.id,n)%5<2


func _station(s: Metro.Station) -> void:
	for n in 4: _hut(s,s.exits()[n],n)
	if _tier==Tier.FAR: return
	var wall := Metro.WIDE+.4
	var high := Metro.ROOF-Metro.PLATFORM
	add.call(s.to(-Metro.BOX,0.,Metro.BED-.3),s.to(Metro.BOX,0.,Metro.BED-.3),Metro.STAIR.x*2.+.2,.6,FLOOR,0,true)
	add.call(s.to(-Metro.BOX-.8,0.,Metro.ROOF+.3),s.to(Metro.BOX+.8,0.,Metro.ROOF+.3),Metro.WIDE*2.+1.6,.6,PALE,0,true)
	for u: float in [-1.,1.]:
		var under := (Metro.PLATFORM+Metro.BED-.6)*.5
		var tall := Metro.PLATFORM-Metro.BED+.6
		var end := Metro.BOX-Metro.STAIR.y
		add.call(s.to(-Metro.BOX,u*(Metro.STAIR.x+Metro.WIDE)*.5,under),s.to(Metro.BOX,u*(Metro.STAIR.x+Metro.WIDE)*.5,under),Metro.WIDE-Metro.STAIR.x,tall,FLOOR,0,true)
		var strip := u*(Metro.EDGE+Metro.STAIR.x)*.5
		add.call(s.to(-end,strip,under),s.to(end,strip,under),Metro.STAIR.x-Metro.EDGE,tall,FLOOR,0,true)
		for t: float in [-1.,1.]: add.call(s.to(t*(end-.05),strip,Metro.PLATFORM-.21),s.to(t*(Metro.BOX-.5),strip,Metro.BED-.18),Metro.STAIR.x-Metro.EDGE,.4,STONE,0,true)
		# Walls, open where the stairs begin.
		var row := [-Metro.BOX,-Metro.DOOR.y,-Metro.DOOR.x,Metro.DOOR.x,Metro.DOOR.y,Metro.BOX]
		for i in 5:
			if i%2==0:
				add.call(s.to(row[i],u*wall,Metro.PLATFORM+high*.5-.3),s.to(row[i+1],u*wall,Metro.PLATFORM+high*.5-.3),.8,high+.6,TILE,0,true)
				add.call(s.to(row[i],u*(Metro.WIDE-.01),Metro.PLATFORM+3.3),s.to(row[i+1],u*(Metro.WIDE-.01),Metro.PLATFORM+3.3),.06,.5,band(s),4,false)
			else: add.call(s.to(row[i],u*wall,(Metro.PLATFORM+2.8+Metro.ROOF)*.5),s.to(row[i+1],u*wall,(Metro.PLATFORM+2.8+Metro.ROOF)*.5),.8,high-2.8,TILE,0,true)
		for t: float in [-1.,1.]:
			var x := t*(Metro.BOX+.4)
			add.call(s.to(x,u*Metro.HALF,(Metro.BED+Metro.ROOF)*.5),s.to(x,u*(Metro.WIDE+.8),(Metro.BED+Metro.ROOF)*.5),.8,Metro.ROOF-Metro.BED,TILE,0,true)
	for t: float in [-1.,1.]:
		var x := t*(Metro.BOX+.4)
		add.call(s.to(x,-Metro.HALF,(Metro.BED+Metro.TALL+Metro.ROOF)*.5),s.to(x,Metro.HALF,(Metro.BED+Metro.TALL+Metro.ROOF)*.5),.8,Metro.ROOF-Metro.BED-Metro.TALL,TILE,0,true)
	for n in 4: _way_out(s,s.exits()[n],n)
	if _tier==Tier.NEAR: _platforms(s)


func _platforms(s: Metro.Station) -> void:
	var end := Metro.BOX-Metro.STAIR.y
	for u: float in [-1.,1.]:
		add.call(s.to(-end,u*(Metro.EDGE+.7),Metro.PLATFORM+.012),s.to(end,u*(Metro.EDGE+.7),Metro.PLATFORM+.012),.35,.024,AMBER,4,false)
		add.call(s.to(-end,u*(Metro.EDGE+.1),Metro.PLATFORM+.012),s.to(end,u*(Metro.EDGE+.1),Metro.PLATFORM+.012),.2,.03,PALE,0,false)
		for v: float in [-.72,.72]:
			var x := u*Metro.TRACK+v
			add.call(s.to(-Metro.BOX,x,Metro.BED+.1),s.to(Metro.BOX,x,Metro.BED+.1),.09,.18,RUST,1,false)
		for n in 65: add.call(s.to(-Metro.BOX+n*2.+1.,u*Metro.TRACK-1.15,Metro.BED+.035),s.to(-Metro.BOX+n*2.+1.,u*Metro.TRACK+1.15,Metro.BED+.035),.5,.07,DARK,0,false)
		for n in 10:
			var t := -58.5+n*13.
			add.call(s.to(t,u*8.6,Metro.PLATFORM),s.to(t,u*8.6,Metro.ROOF),1.,1.,TILE,0,true)
			add.call(s.to(t,u*8.6,Metro.PLATFORM+3.05),s.to(t,u*8.6,Metro.PLATFORM+3.55),1.06,1.06,band(s),4,false)
			# A bench on every other column, some of them gone.
			if n%2 and not (_after and roll(s.id,n+int(u)*30+60)%3==0):
				add.call(s.to(t+1.2,u*8.6,Metro.PLATFORM+.45),s.to(t+3.6,u*8.6,Metro.PLATFORM+.45),.5,.08,RUST,1,true)
				for x: float in [1.5,3.3]: add.call(s.to(t+x,u*8.6,Metro.PLATFORM),s.to(t+x,u*8.6,Metro.PLATFORM+.42),.1,.4,DARK,1,false)
			var on := lit(s,n,int(u),_after)
			for x: float in [6.2,11.2]: add.call(s.to(t+4.,u*x,Metro.ROOF-.12),s.to(t+9.,u*x,Metro.ROOF-.12),.3,.14,LAMP if on else DARK,-1 if on else 1,false)
	if not _after: return
	# Ceiling panels that came down.
	for n in 14:
		var t := roll(s.id,n+100)%1240*.1-62.
		var u := (Metro.EDGE+1.+roll(s.id,n+120)%70*.1)*(1. if n%2 else -1.)
		var d := s.along.rotated(UP,roll(s.id,n+140)%60*.1)
		var c := s.to(t,u,Metro.PLATFORM+.06)
		add.call(c-d*.6,c+d*.6+UP*(n%3)*.12,.9,.05,PALE,0,false)


static func lit(s: Metro.Station,n: int,u: int,after: bool) -> bool: return not after or not Power.faulty(s.id) and roll(s.id,n+u*20+40)%4==0


# From the platform to the pavement: a passage in the wall and one flight.
func _way_out(s: Metro.Station,way: Vector2,n: int) -> void:
	var to := func(t: float,u: float,y: float) -> Vector3: return s.to(t*way.x,u*way.y,y)
	var low := Metro.PLATFORM
	var a := Metro.DOOR.x
	var b := Metro.DOOR.y
	var from := Metro.WIDE
	var far := Metro.SHAFT.y
	var near := Metro.SHAFT.x
	var middle := (near+far)*.5
	var wide := far-near
	add.call(to.call(a-.3,(from+far)*.5,low-.3),to.call(b,(from+far)*.5,low-.3),far-from+.6,.6,FLOOR,0,true)
	add.call(to.call(a-.3,(from+far)*.5,low+3.),to.call(b+.4,(from+far)*.5,low+3.),far-from+.6,.4,PALE,0,true)
	add.call(to.call(a-.15,from+.8,low+1.4),to.call(a-.15,far+.3,low+1.4),.3,2.8,TILE,0,true)
	add.call(to.call(a-.3,far+.15,low+1.4),to.call(b,far+.15,low+1.4),.3,2.8,TILE,0,true)
	add.call(to.call(b+.15,from+.7,low+1.4),to.call(b+.15,near,low+1.4),.3,2.8,TILE,0,true)
	# The flight, a slope to walk on with treads over it.
	var foot: Vector3 = to.call(b,middle,low)
	var head: Vector3 = to.call(Metro.TOP,middle,0.)
	var d := (head-foot).normalized()
	var over := (s.along*way.x*-d.y+UP*Vector2(d.x,d.z).length()).normalized()
	add.call(foot-over*.2,head-over*.2,wide,.4,FLOOR,0,true)
	var bend := (Metro.HOLE-b)/(Metro.TOP-b)
	var stop := foot.lerp(head,bend)
	add.call(foot+UP*3.+over*.15,stop+UP*3.+over*.15,wide+.6,.3,PALE,0,true)
	for u: float in [near-.15,far+.15]:
		var shift: Vector3 = to.call(0.,u-middle,0.)-s.at
		add.call(foot+shift+UP*1.4,stop+shift+UP*1.4,.3,3.4,TILE,0,true)
		# The end of a slanted wall leaves a wedge open.
		add.call(to.call(b,u,low+1.9),to.call(b+2.4,u,low+1.9),.3,4.4,TILE,0,true)
		add.call(to.call(Metro.HOLE-1.2,u,-1.75),to.call(Metro.TOP,u,-1.75),.3,3.5,TILE,0,true)
	add.call(to.call(Metro.HOLE-.2,near-.3,-.35),to.call(Metro.HOLE-.2,far+.3,-.35),.4,.66,PALE,0,true)
	if _tier==Tier.NEAR:
		for i in 64:
			var p := foot.lerp(head,(i+.5)/64.)-UP*.06
			var side: Vector3 = s.side()*wide*.5
			add.call(p-side,p+side,.34,.16,STONE,0,false)
		for u: float in [near+.12,far-.12]:
			var shift: Vector3 = to.call(0.,u-middle,0.)-s.at
			add.call(foot+shift+UP*.95,head+shift+UP*.95,.07,.07,RUST,1,false)
	if not shut(s,n,_after): return
	# The slab above the landing gave way.
	for i in 16:
		var p: Vector3 = to.call(lerpf(a+.3,b+3.,roll(s.id,i+n*50+200)%100*.01),lerpf(from+.7,far-.5,roll(s.id,i+n*50+220)%100*.01),low+i*.14)
		var size := .8+roll(s.id,i+n*50+240)%9*.1
		var lean := Vector3(sin(i*2.3),.4,cos(i*1.9)).normalized()*size
		add.call(p-lean*.5,p+lean*.5,size,size*.7,STONE,0,true)


func _hut(s: Metro.Station,way: Vector2,n: int) -> void:
	var to := func(t: float,u: float,y: float) -> Vector3: return s.to(t*way.x,u*way.y,y)
	var near := Metro.SHAFT.x-.15
	var far := Metro.SHAFT.y+.15
	var back := Metro.HUT.x
	var front := Metro.HUT.y
	add.call(to.call(back-.5,(near+far)*.5,3.05),to.call(front+.5,(near+far)*.5,3.05),far-near+1.2,.3,PALE,0,true)
	add.call(to.call(back,near,1.45),to.call(back,far,1.45),.3,2.9,TILE,0,true)
	for u: float in [near,far]:
		add.call(to.call(back,u,.55),to.call(Metro.TOP,u,.55),.3,1.1,TILE,0,true)
		if _tier==Tier.FAR: continue
		for i in 3: add.call(to.call(lerpf(back+.2,front-.2,i*.5),u,1.),to.call(lerpf(back+.2,front-.2,i*.5),u,2.95),.16,.16,DARK,1,false)
	# The board above the way in, seen from the street and from ahead.
	add.call(to.call(front+.35,near-.4,3.55),to.call(front+.35,far+.4,3.55),.2,.8,SIGN,4,false)
	add.call(to.call(front+.35,near-.4,3.2),to.call(front+.35,far+.4,3.2),.24,.12,band(s),4,false)
	add.call(to.call(back,near-.45,3.55),to.call(front+.3,near-.45,3.55),.2,.8,SIGN,4,false)
	add.call(to.call(back,near-.45,3.2),to.call(front+.3,near-.45,3.2),.24,.12,band(s),4,false)
	if not shut(s,n,_after): return
	for y: float in [.7,1.5]: add.call(to.call(Metro.TOP+.2,near,y),to.call(Metro.TOP+.2,far,y+.25),.12,.3,AMBER,4,true)


## Lettering and light, which are no boxes.
static func furnish(target: Node3D,metro: Metro,bay: Vector2i,after: bool) -> void:
	for s in metro.on_deck(bay):
		if after and metro.fallen.has(s.key()): continue
		var name := title(s)
		for way: Vector2 in s.exits():
			_text(target,"地鐵  "+name,s.to((Metro.HUT.y+.47)*way.x,(Metro.SHAFT.x+Metro.SHAFT.y)*.5*way.y,3.55),s.along*way.x,.42,3.6)
			_text(target,"地鐵  "+name,s.to((Metro.HUT.x+Metro.HUT.y)*.5*way.x,(Metro.SHAFT.x-.72)*way.y,3.55),-s.side()*way.y,.5,6.5)
			_text(target,"出口",s.to((Metro.DOOR.x+Metro.DOOR.y)*.5*way.x,(Metro.WIDE-.06)*way.y,Metro.PLATFORM+3.3),-s.side()*way.y,.36,2.4)
		for u: float in [-1.,1.]:
			for t: float in [-45.,-26.,0.,26.,45.]: _text(target,name,s.to(t,(Metro.WIDE-.06)*u,Metro.PLATFORM+2.3),-s.side()*u,.7,6.)
			for n in 10:
				if not lit(s,n,int(u),after) or not after and n%3: continue
				var lamp := OmniLight3D.new()
				lamp.position = s.to(-52.+n*13.,8.6*u,Metro.ROOF-.7)
				lamp.light_color = Color("ffdfb0")
				lamp.light_energy = 1.5
				lamp.omni_range = 13.
				lamp.distance_fade_enabled = true
				lamp.distance_fade_begin = 90.
				lamp.distance_fade_length = 40.
				target.add_child(lamp)


static func title(s: Metro.Station) -> String:
	return "%s%02d 站"%[String.chr(65+posmod(s.key().x,V.SIDE)),posmod(s.key().z,V.SIDE)+1]


static func _text(target: Node3D,words: String,p: Vector3,out: Vector3,height: float,width: float) -> void:
	var text := Label3D.new()
	text.text = words
	text.font_size = 80
	text.pixel_size = minf(height/80.,width/(words.length()*62.))
	text.modulate = Color("e9e4d2")
	text.outline_size = 0
	text.double_sided = false
	text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	text.visibility_range_end = 120.
	text.transform = Transform3D(Basis(UP.cross(out),UP,out),p)
	target.add_child(text)
