extends RefCounted
## Boxes of the elevated trunks, listed by bay so that streaming can replace
## them. Detail 0 is walkable, 1 is seen from nearby, 2 is the skyline.
const Site := preload("res://scripts/world/ring/trunk_site.gd")
const Plan := Site.Plan
const Train := preload("res://scripts/world/view/trunk_train.gd")
const Service := preload("res://scripts/world/ring/express_service.gd")
const Power := preload("res://scripts/world/ring/express_power.gd")
const Gate := preload("res://scripts/world/ring/freight_gate.gd")
const Cut := preload("res://scripts/world/view/station_cut.gd")
const UP := Vector3.UP
const STONE := "8f938d"
const PALE := "a3a69e"
const STEEL := "6d6a62"
const DARK := "474e50"
const CABLE := "4a5250"
const TARMAC := "3c4247"
const PAINT := "c9c4b2"
const RUST := "7a4a30"
const WEED := "39443a"
enum { CONCRETE, METAL, ASPHALT, WINDOW, COLOR, GLOW = -1 }


class Part:
	var t: Transform3D
	var ink: String
	var finish: int
	var solid: bool


var parts: Array[Part] = []
var _after: bool
var _detail: int
var _bay: Rect2
var _site: Site


func _init(volume,bay: Vector2i,after: bool,detail: int) -> void:
	_after = after
	_detail = detail
	_bay = Rect2(bay*256,Vector2.ONE*256.)
	var site: Site = volume.trunks
	_site = site
	if site.sections.is_empty(): return
	for section in site.sections:
		for run in section.line.passes: if run.station>=0. and not section.line.link: _hall(section,run)
		for n in range(section.first,section.last):
			var a := section.line.points[n]+section.shift
			var b := section.line.points[n+1]+section.shift
			var m := (a+b)*.5
			if not _bay.has_point(Vector2(m.x,m.z)): continue
			if after and section.lost((n+.5)*section.line.step):
				_wreck(section,n)
				continue
			var s := n*section.line.step
			if s>=section.line.tube.x and s<section.line.tube.y: _tube(section,n)
			if section.line.link:
				if section.line.foot<0. or s<section.line.foot: _slip(section,n)
			elif section.line.road: _deck(section,n)
			else: _railway(section,n)
	for post in site.posts():
		if not _bay.has_point(post.p): continue
		var kept = Gate.pier(volume,post) if volume is Gate.V else post
		if kept: _pier(kept)
	if detail==2: return
	for stand in site.stands(): # Lifts go up inside its middle pier.
		if not stand.hall and _bay.grow(48.).has_point(stand.lifts()): parts.assign(Cut.fit(parts,stand.frame.translated_local(Vector3(0,0,stand.slide)),stand.frame.origin.y-stand.foot))


func _add(a: Vector3,b: Vector3,width: float,high: float,ink: String,finish := CONCRETE,solid := false) -> void:
	var d := (b-a).normalized()
	_box((a+b)*.5,Vector3(width,high,a.distance_to(b)),ink,finish,solid,Basis.looking_at(b-a,UP if absf(d.y)<.99 else Vector3.RIGHT))


func _box(at: Vector3,size: Vector3,ink: String,finish := CONCRETE,solid := false,turn := Basis.IDENTITY) -> void:
	var part := Part.new()
	part.t = Transform3D(turn*Basis.from_scale(size),at)
	part.ink = ink
	part.finish = finish
	part.solid = solid and _detail==0
	parts.append(part)


static func _span_at(line: Plan.Line,s: float) -> Plan.Span:
	for span in line.spans: if s<span.to: return span
	return line.spans[-1]


# One surveyed step of the carriageway, with the railway hung below it.
func _deck(section: Site.Section,n: int) -> void:
	var line := section.line
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var kind := _span_at(line,s0+16.).kind
	var at := func(s: float,side: float,y: float) -> Vector3: return section.at(s,side)+UP*y
	var half := Plan.HALF
	if kind==Plan.DEEP: _sweep(section,n)
	_add(at.call(s0,0.,-.8),at.call(s1,0.,-.8),half*2.,1.6,STONE,CONCRETE,true)
	var deep: float = [3.2,6.,4.2,1.8,0.,4.2,0.][kind]
	if kind==Plan.STREET: _add(at.call(s0,0.,-2.2),at.call(s1,0.,-2.2),20.,1.4,STONE)
	elif not (line.rail and kind in [Plan.TALL,Plan.CABLE,Plan.DEEP]):
		for side: float in ([-7.,7.] if _detail<2 else [0.]):
			_add(at.call(s0,side,-1.6-deep*.5),at.call(s1,side,-1.6-deep*.5),6. if _detail<2 else 18.,deep,STONE)
	if _detail==2:
		_add(at.call(s0,0.,.1),at.call(s1,0.,.1),27.6,.3,TARMAC,ASPHALT)
		if line.rail: _add(at.call(s0,0.,-Plan.RAIL-1.4),at.call(s1,0.,-Plan.RAIL-1.4),12.,2.8,STONE)
		if line.rail and kind in [Plan.TALL,Plan.CABLE,Plan.DEEP]:
			var m := s0+16.
			for side: float in [-13.4,13.4]:
				_add(at.call(s0,side,-Plan.RAIL-1.),at.call(m,side,-1.),1.,1.2,STEEL,METAL)
				_add(at.call(m,side,-1.),at.call(s1,side,-Plan.RAIL-1.),1.,1.2,STEEL,METAL)
		return
	for side: float in [-7.6,7.6]: _add(at.call(s0,side,.03),at.call(s1,side,.03),12.6,.08,TARMAC,ASPHALT)
	var kerbs := []
	for side: float in [-1.,1.]: if not _site.joins(at.call(s0+16.,side*half,0.),section): kerbs.append(side)
	for side: float in kerbs: _add(at.call(s0,side*(half-.35),.6),at.call(s1,side*(half-.35),.6),.5,1.2,PALE,CONCRETE,true)
	for side: float in [-.75,.75]: _add(at.call(s0,side,.45),at.call(s1,side,.45),.35,.9,PALE,CONCRETE,true)
	for side: float in [-1.,1.]:
		for lane: float in [1.7,13.4]: _add(at.call(s0,side*lane,.075),at.call(s1,side*lane,.075),.2,.02,PAINT,COLOR)
		for lane: float in [5.6,9.5]:
			for k in 2: _add(at.call(s0+k*16.,side*lane,.075),at.call(s0+k*16.+7.,side*lane,.075),.18,.02,PAINT,COLOR)
	for side: float in kerbs: # Barrier rail above the kerb.
		_add(at.call(s0,side*(half-.35),1.6),at.call(s1,side*(half-.35),1.6),.14,.14,STEEL,METAL)
		if _detail==0: for k in 4: _box(at.call(s0+k*8.,side*(half-.35),1.35),Vector3(.12,.4,.12),STEEL,METAL)
	var way := line.along(s0+16.)
	var across := Vector3(-way.z,0,way.x).normalized()
	if n%2==0:
		var foot: Vector3 = at.call(s0,0.,0.)
		_add(foot,foot+UP*10.5,.3,.3,DARK,METAL)
		for side: float in [-1.,1.]:
			var tip := foot+across*side*4.6+UP*11.2
			_add(foot+UP*10.3,tip,.2,.2,DARK,METAL)
			_box(tip,Vector3(.5,.18,1.5),"ffc98c" if line.alive else DARK,GLOW if line.alive else METAL,false,Basis.looking_at(way,UP))
	if (n+line.id)%60==0: _gantry(section,s0,across,way)
	elif _after and _detail==0 and not section.lost(s0-1.) and not section.lost(s1+1.): _abandoned(section,n,across,way)
	if line.rail: _track(section,n,kind,at)


# A railway on its own: two tracks between parapets on one box girder.
func _railway(section: Site.Section,n: int) -> void:
	var line := section.line
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var kind := _span_at(line,s0+16.).kind
	var at := func(s: float,side: float,y: float) -> Vector3: return section.at(s,side)+UP*y
	if kind==Plan.DEEP: _sweep(section,n)
	if kind!=Plan.STREET: _add(at.call(s0,0.,-4.2),at.call(s1,0.,-4.2),5. if kind==Plan.PLAIN else 8.4,2.6,STONE)
	if _detail==2:
		_add(at.call(s0,0.,-1.2),at.call(s1,0.,-1.2),line.half*2.,2.6,PALE)
		return
	_track(section,n,kind,at)


# Troughs, screens past the houses, drains and boxes beside the rails.
func _trackside(section: Site.Section,n: int,kind: int,at: Callable,hall: bool) -> void:
	var line := section.line
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var way := line.along(s0+16.)
	var b := Basis.looking_at(Vector3(way.x,0,way.z),UP)
	var roll := absi(hash(Vector2i(line.id,n)))
	if not _crossed(line,s0): _add(at.call(s0,0.,-.1),at.call(s1,0.,-.1),1.1,.5,PALE)
	for k in 13: for lane: float in [-2.6,2.6]: _box(at.call(s0+1.2+k*2.46,lane,-.06),Vector3(2.5,.14,.3),"8b8a82",CONCRETE,false,b)
	if kind==Plan.HALT or hall: return
	for side: float in [-1.,1.]:
		_add(at.call(s0,side*5.,-.05),at.call(s1,side*5.,-.05),.7,.5,"77766f")
		_add(at.call(s0,side*6.4,1.3),at.call(s1,side*6.4,1.3),.1,.1,STEEL,METAL)
		if line.cover[n]<INF and kind==Plan.PLAIN and (roll>>4)%7:
			for k in 4:
				if _after and (roll>>(6+k+int(side)))%5==0: continue
				_box(at.call(s0+4.+k*8.,side*6.45,2.7),Vector3(.1,2.6,7.7),"5f7f88",WINDOW,true,b)
				_box(at.call(s0+k*8.,side*6.5,2.6),Vector3(.22,3.,.22),DARK,METAL,false,b)
		_box(at.call(s0+16.,side*7.02,-1.6),Vector3(.12,2.4,.5),RUST if (roll>>9)%3==0 else "6d7268",CONCRETE,false,b)
	if roll%9==0:
		_box(at.call(s0+9.,5.4,1.1),Vector3(.9,2.,1.6),"6b6f6c",METAL,true,b)
		_box(at.call(s0+20.,-5.4,2.6),Vector3(.2,5.,.2),DARK,METAL,false,b)
		_box(at.call(s0+20.,-5.2,4.6),Vector3(.5,1.4,.3),DARK,METAL,false,b)
		if line.alive: _box(at.call(s0+20.,-5.2,4.9),Vector3(.26,.26,.4),"57e08a",GLOW,false,b)


# Is there current in the station? What the traveller mends is lit by express_station.gd.
func _lit(line: Plan.Line) -> bool: return line.alive and not (_after and Power.dead(line.id))


# A station on the viaduct: a platform and a roof on either side.
func _platforms(section: Site.Section,n: int,at: Callable) -> void:
	var line := section.line
	var lit := _lit(line)
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var way := line.along(s0+16.)
	var b := Basis.looking_at(Vector3(way.x,0,way.z),UP)
	for side: float in [-1.,1.]:
		_add(at.call(s0,side*9.8,-.9),at.call(s1,side*9.8,-.9),9.2,1.6,STONE,CONCRETE,true)
		_add(at.call(s0,side*9.8,.5),at.call(s1,side*9.8,.5),9.2,1.2,"9c988c",CONCRETE,true)
		_add(at.call(s0,side*5.7,1.12),at.call(s1,side*5.7,1.12),.4,.05,"d6a23c",COLOR)
		_add(at.call(s0,side*14.2,2.4),at.call(s1,side*14.2,2.4),.24,2.6,"2b3438",WINDOW,true)
		_add(at.call(s0,side*14.2,3.9),at.call(s1,side*14.2,3.9),.4,.4,STEEL,METAL)
		_add(at.call(s0,side*8.9,8.4),at.call(s1,side*8.9,8.4),11.6,.4,"7f8a86",METAL)
		_add(at.call(s0,side*3.2,8.),at.call(s1,side*3.2,8.),.3,1.1,"8a4f34",METAL)
		_add(at.call(s0+3.,side*8.,7.9),at.call(s1-3.,side*8.,7.9),.5,.2,"ffd9a8" if lit else DARK,GLOW if lit else METAL)
		for k in 2:
			var s := s0+8.+k*16.
			_add(at.call(s,side*11.4,1.),at.call(s,side*11.4,8.3),.45,.45,DARK,METAL)
			_add(at.call(s,side*11.4,6.6),at.call(s,side*5.,8.2),.25,.3,DARK,METAL)
		if posmod(n-floori(line.halt/Plan.STEP),2): # Nothing in front of the lifts.
			_box(at.call(s0+16.,side*11.4,1.6),Vector3(.8,.9,5.),"8a4f34",METAL,true,b)
			_box(at.call(s0+16.,side*9.4,5.9),Vector3(.3,1.3,5.6),"2f5a4c",COLOR,false,b)


# Lifts and stairs in two shafts, with a hall at their feet.
func _access(post: Site.Post,leg: Callable,beam: Callable,low: float) -> void:
	var b := Basis.looking_at(Vector3(post.way.x,0,post.way.y),UP)
	var top := post.road
	for side: float in [-8.,8.]:
		var p := post.side(side)
		leg.call(side,low,top-1.6,Vector2(6.4,9.))
		_box(Vector3(p.x,top+3.4,p.y),Vector3(2.6,4.8,8.),"2b3438",WINDOW,true,b)
		_box(Vector3(p.x,(post.foot+top)*.5,p.y),Vector3(6.8,maxf(1.,top-post.foot-14.),2.2),"2b3438",WINDOW,false,b)
	beam.call(10.,top-3.,3.,7.)
	if absf(post.s-post.section.line.halt)<60.: return # Here is the way in, see express_station.gd.
	if post.foot>1.:
		_box(Vector3(post.p.x,post.foot+3.4,post.p.y),Vector3(27.,7.6,15.),PALE,CONCRETE,true,b)
		_box(Vector3(post.p.x,post.foot+7.8,post.p.y),Vector3(31.,.8,19.),STEEL,METAL,true,b)
		_box(Vector3(post.p.x,post.foot+3.2,post.p.y),Vector3(27.3,3.4,11.),"2b3438",WINDOW,false,b)


# Main cables of a floating bridge hang from tower to tower, lowest half way.
func _sweep(section: Site.Section,n: int) -> void:
	var line := section.line
	var span := _span_at(line,(n+.5)*Plan.STEP)
	var high := _tower(span)
	var hang := func(s: float) -> float:
		var away := INF
		for post in span.posts: away = minf(away,absf(s-post))
		return 5.+(high-5.)*pow(1.-minf(1.,away/span.reach),2.)
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var out := line.half+1.2
	for side: float in [-out,out]:
		var a := section.at(s0,side)
		_add(a+UP*hang.call(s0),section.at(s1,side)+UP*hang.call(s1),1.7,1.7,CABLE,METAL)
		if _detail<2: _add(a-UP*.6,a+UP*hang.call(s0),.3,.3,CABLE,METAL)
		elif n%4==0: _add(a-UP*.6,a+UP*hang.call(s0),.8,.8,CABLE,METAL)
		if _detail: continue
		var c := section.at(s1,side)
		var turn := Basis.looking_at(c-a,UP)
		var high_: float = hang.call(s0)
		_box(a+UP*high_,Vector3(2.3,2.3,1.5),STEEL,METAL,false,turn) # Clamp,
		_box(a+UP*(high_-1.7),Vector3(.5,1.8,.9),DARK,METAL,false,turn)
		_box(a+UP*.5,Vector3(.8,1.7,.8),STEEL,METAL,false,turn) # and socket.
		if n%3==0: _box(a-UP*.8,Vector3(1.3,1.1,1.6),RUST,METAL,false,turn)
		# A walk for the riggers outside the cable.
		var walk := side+signf(side)*1.5
		var p := section.at(s0,walk)
		var q := section.at(s1,walk)
		_add(p-UP*.9,q-UP*.9,1.9,.14,DARK,METAL,true)
		for k in 2: _add(p+section.at(s0,walk+signf(side)*.9)-p-UP*(.3-k*.5),q+section.at(s1,walk+signf(side)*.9)-q-UP*(.3-k*.5),.07,.07,STEEL,METAL,k==1)
		for k in 8:
			var foot := section.at(s0+k*4.,walk+signf(side)*.9)
			_add(foot-UP*.9,foot+UP*.2,.08,.08,STEEL,METAL)


static func _tower(span: Plan.Span) -> float: return clampf(span.reach*.23,90.,250.)


# Slip roads are light: one box girder, two lanes and kerbs open at the merge.
func _slip(section: Site.Section,n: int) -> void:
	var line := section.line
	var s0 := n*line.step
	var s1 := s0+line.step
	var half := line.half
	var a := section.at(s0)
	var b := section.at(s1)
	_add(a-UP*.65,b-UP*.65,half*2.,1.2,STONE,CONCRETE,true)
	if line.at(s0).y-line.ground[n]>5.: _add(a-UP*2.,b-UP*2.,4.6 if _detail<2 else 6.,1.7,STONE)
	if line.hub!=Vector2.INF: _hub(section,n)
	if _detail==2:
		_add(a+UP*.1,b+UP*.1,half*2.-1.,.3,TARMAC,ASPHALT)
		return
	_add(a+UP*.03,b+UP*.03,half*2.-1.,.08,TARMAC,ASPHALT)
	if n%2==0: _add(a+UP*.08,b+UP*.08,.16,.02,PAINT,COLOR)
	for side: float in [-half+.25,half-.25]:
		var p := section.at(s0,side)
		var q := section.at(s1,side)
		if _site.joins((p+q)*.5,section): continue
		_add(p+UP*.5,q+UP*.5,.4,1.1,PALE,CONCRETE,true)
		if n%5==0 and side>0.: 
			_add(p,p+UP*8.,.22,.22,DARK,METAL)
			_add(p+UP*8.,section.at(s0,side*.6)+UP*8.,.14,.14,DARK,METAL)
			_box(p+UP*8.+(section.at(s0,side*.6)-p),Vector3(.9,.16,.9),DARK,METAL)


# Brackets reach from a spiral to the drum or column in its middle.
func _hub(section: Site.Section,n: int) -> void:
	var line := section.line
	var s := n*line.step
	var top := line.at(line.held.x).y
	var c := Vector3(line.hub.x,0,line.hub.y)+section.shift
	if n==ceili(line.held.x/line.step): _box(Vector3(c.x,(top+line.base)*.5+2.,c.z),Vector3(17.,top-line.base+8.,17.),STONE,CONCRETE,true)
	if s<line.held.x or s>line.held.y or n%6: return
	var p := section.at(s)
	if p.y-line.base<9.: return
	_add(p-UP*2.6,Vector3(c.x,p.y-6.,c.z),1.6,2.6,STONE)


func _track(section: Site.Section,n: int,kind: int,at: Callable) -> void:
	var line := section.line
	var s0 := n*Plan.STEP
	var s1 := s0+Plan.STEP
	var y := -line.drop()
	_add(at.call(s0,0.,y-.9),at.call(s1,0.,y-.9),12.4,1.2,PALE,CONCRETE,true)
	_add(at.call(s0,0.,y-2.7),at.call(s1,0.,y-2.7),6.4,2.6,STONE)
	var hall := false
	for run in line.passes: hall = hall or run.station>=0. and absf(s0+16.-run.station)<Plan.HALL
	# Where two railways part, nothing of one stands on the tracks of the other.
	var shared := _site.tracks(at.call(s0,0.,y),at.call(s1,0.,y),section,14.)
	var taken := func(side: float) -> bool: return shared and _site.tracks(at.call(s0,side,y),at.call(s1,side,y),section)
	if kind==Plan.HALT:
		_platforms(section,n,at)
	elif not hall:
		for side: float in [-6.4,6.4]:
			var m: Vector3 = at.call(s0+16.,side,0.)
			if not line.road and _site.joins(m,section) or taken.call(side): continue
			_add(at.call(s0,side,y+.4),at.call(s1,side,y+.4),.35,1.5,PALE,CONCRETE,true)
	if line.alive and (line.ends.x and s0<368. or line.ends.y and line.length-s1<368.): _shed(at,s0,s1,line.drop())
	if line.alive and _detail<2: _switch(line,at,s0,y)
	_stranded(section,s0,s1)
	for lane: float in [-2.6,2.6]:
		_add(at.call(s0,lane,y-.18),at.call(s1,lane,y-.18),2.7,.24,"77766f")
		for rail: float in [-.72,.72]: _add(at.call(s0,lane+rail,y),at.call(s1,lane+rail,y),.09,.18,"b3aea2" if line.alive else "7c5a45",METAL)
		# Contact wire below the carriageway.
		_add(at.call(s0,lane,y+5.4),at.call(s1,lane,y+5.4),.07,.07,CABLE,METAL)
	if not line.road:
		if _detail==0 and not shared: _trackside(section,n,kind,at,hall)
		if posmod(n-floori(line.halt/Plan.STEP),2)==0: return
		if hall: # One mast between the tracks leaves the platforms free.
			_add(at.call(s0,0.,y),at.call(s0,0.,y+6.6),.3,.3,DARK,METAL)
			for side: float in [-1.,1.]: _add(at.call(s0,0.,y+6.3),at.call(s0,side*2.6,y+5.5),.14,.14,DARK,METAL)
			return
		for side: float in [-1.,1.]:
			if taken.call(side*5.4): continue
			_add(at.call(s0,side*5.4,y),at.call(s0,side*5.4,y+7.6),.32,.32,DARK,METAL)
			_add(at.call(s0,side*5.4,y+6.9),at.call(s0,side*2.6,y+5.5),.14,.14,DARK,METAL)
		return
	_add(at.call(s0,-2.6,y+5.4),at.call(s0,-2.6,-2.),.18,.18,DARK,METAL)
	_add(at.call(s0,2.6,y+5.4),at.call(s0,2.6,-2.),.18,.18,DARK,METAL)
	if kind in [Plan.TALL,Plan.CABLE,Plan.DEEP]:
		# Both decks act as the chords of one deep truss.
		var m := s0+16.
		for side: float in [-13.4,13.4]:
			_add(at.call(s0,side,y-1.),at.call(s1,side,y-1.),1.1,1.4,STEEL,METAL)
			_add(at.call(s0,side,y-1.),at.call(m,side,-1.2),.8,1.,STEEL,METAL)
			_add(at.call(m,side,-1.2),at.call(s1,side,y-1.),.8,1.,STEEL,METAL)
			_add(at.call(m,side,-1.2),at.call(m,side,y-1.),.45,.6,STEEL,METAL)
		_add(at.call(s0,-13.4,y-1.9),at.call(s0,13.4,y-1.9),1.,1.6,STEEL,METAL)


func _gantry(section: Site.Section,s: float,across: Vector3,way: Vector3) -> void:
	var p := section.at(s)
	var b := Basis.looking_at(way,UP)
	for side: float in [-Plan.HALF+.4,Plan.HALF-.4]: _add(p+across*side,p+across*side+UP*8.6,.5,.5,DARK,METAL)
	_add(p-across*Plan.HALF+UP*8.4,p+across*Plan.HALF+UP*8.4,.6,.9,DARK,METAL)
	for side: float in [-8.,8.]:
		_box(p+across*side+UP*7.1-way*.42*signf(side),Vector3(8.4,3.4,.25),"2c5a4c",COLOR,false,b)
		_box(p+across*side+UP*7.7-way*.56*signf(side),Vector3(5.6,.4,.04),"d9dccf",COLOR,false,b)
		_box(p+across*side+UP*6.6-way*.56*signf(side),Vector3(6.6,.4,.04),"d9dccf",COLOR,false,b)


# Vehicles left on the carriageway, thinning out away from the cities.
func _abandoned(section: Site.Section,n: int,across: Vector3,way: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(section.line.id,n))
	if rng.randf()>(.2 if section.line.cover[n]<INF else .08): return
	for k in rng.randi_range(1,2):
		var side: float = (1. if rng.randf()<.5 else -1.)*[3.6,7.5,11.5][rng.randi()%3]
		var p := section.at((n+rng.randf())*Plan.STEP,side)
		var b := Basis.looking_at(way,UP)*Basis(UP,rng.randfn(0.,.12))
		if rng.randf()<.25:
			_box(p+UP*1.88,Vector3(2.6,3.6,9.),["7b7f77","6f5a48","59676b"][rng.randi()%3],METAL,true,b)
			_box(p+b*Vector3(0,1.4,-5.6),Vector3(2.5,2.6,2.3),["8a5a3c","49616a"][rng.randi()%2],METAL,true,b)
		else:
			var ink: String = ["6b6f6c","7a5a48","4f626b","8b8574"][rng.randi()%4]
			_box(p+UP*.62,Vector3(1.9,1.1,4.4),ink,METAL,true,b)
			_box(p+UP*1.4+b*Vector3(0,0,.3),Vector3(1.6,.6,2.3),"2b3438",WINDOW,false,b)


func _pier(post: Site.Post) -> void:
	var line := post.section.line
	var kind := post.span.kind
	var top := post.road
	var low := post.foot-(0. if post.deck>=0 else 26.)
	var b := Basis.looking_at(Vector3(post.way.x,0,post.way.y),UP)
	var leg := func(side: float,y0: float,y1: float,size: Vector2,solid := true) -> void:
		var p := post.side(side)
		_box(Vector3(p.x,(y0+y1)*.5,p.y),Vector3(size.x,y1-y0,size.y),STONE,CONCRETE,solid,b)
	var beam := func(half: float,y: float,high: float,deep: float) -> void:
		_box(Vector3(post.p.x,y,post.p.y),Vector3(half*2.,high,deep),STONE,CONCRETE,false,b)
	if post.wide:
		for side: float in [-post.wide,post.wide]: leg.call(side,low,top-line.depth()+1.,Vector2(4.6,5.2))
		beam.call(post.wide+2.3,top-line.depth()-1.2,4.2,5.4) # Above the wire of a railway below.
		return
	if not line.road and not kind in [Plan.CABLE,Plan.DEEP]:
		_stilt(post,leg,beam,low)
		return
	match kind:
		Plan.DEEP: _float(post,b,leg,beam)
		Plan.SLIP:
			if top-post.foot<4.: return
			var y := top-2.8
			var width := 2.6
			while y>low: # Stouter with every stage.
				var next := y-46. if y-low>66. else low
				leg.call(0.,next,y,Vector2(width,width*.85))
				if next>low: beam.call(width*.5+.6,next,1.4,width*.85+1.2)
				width += .9
				y = next
			beam.call(3.8,top-3.4,1.4,2.2)
		Plan.STREET:
			for side: float in [-14.3,14.3]: leg.call(side,low,top-1.6,Vector2(2.2,3.))
			beam.call(15.4,top-2.9,2.6,3.)
			if line.rail: beam.call(14.,top-Plan.RAIL-5.2,2.6,2.6)
		Plan.CABLE: _pylon(post,b,leg,beam,low)
		Plan.TALL:
			# Stiff frames reach the valley floor.
			var under := top-(Plan.RAIL+2.6 if line.rail else 7.6)
			for side: float in [-10.5,10.5]:
				leg.call(side,low,lerpf(low,under,.5),Vector2(6.4,8.4))
				leg.call(side,lerpf(low,under,.5),under,Vector2(5.,6.8))
			beam.call(13.6,under-1.2,2.6,7.)
			var y := under-72.
			while y>post.foot+34.:
				beam.call(10.5,y,4.2,4.6)
				y -= 72.
		_:
			if line.rail:
				for side: float in [-10.6,10.6]: leg.call(side,low,top-4.8,Vector2(3.6,4.6))
				beam.call(14.6,top-6.4,3.2,4.4)
				beam.call(12.4,top-Plan.RAIL-5.4,3.,4.)
			else:
				leg.call(0.,low,top-8.,Vector2(8.6,4.6))
				beam.call(8.4,top-8.,2.6,4.8)
				beam.call(13.4,top-5.9,2.4,4.8)


# Slender legs of a railway on its own.
func _stilt(post: Site.Post,leg: Callable,beam: Callable,low: float) -> void:
	var top := post.road
	match post.span.kind:
		Plan.HALT: _access(post,leg,beam,low)
		Plan.STREET:
			for side: float in [-9.,9.]: leg.call(side,low,top-3.6,Vector2(2.,2.6))
			beam.call(10.2,top-4.6,2.4,2.8)
		Plan.TALL:
			var y := top-9.
			var width := 7.6
			while y>low: # Wider with every stage towards the valley floor.
				var next := maxf(low,y-46.)
				leg.call(0.,next,y,Vector2(width,width*.62))
				beam.call(width*.5+.5,next,1.6,width*.62+1.)
				width += 1.7
				y = next
			beam.call(5.4,top-7.4,3.6,5.4)
		_:
			leg.call(0.,low,top-7.4,Vector2(5.2,3.4))
			beam.call(4.4,top-6.6,2.2,4.2)
			if _detail: return
			var b := Basis.looking_at(Vector3(post.way.x,0,post.way.y),UP)
			for side: float in [-1.8,1.8]: _box(Vector3(post.side(side).x,top-5.45,post.side(side).y),Vector3(1.,.35,1.4),DARK,METAL,false,b)
			var pipe := post.side(2.75)
			_box(Vector3(pipe.x,(low+top-6.)*.5,pipe.y),Vector3(.3,top-6.-low,.3),RUST,METAL,false,b)
			beam.call(2.75,post.foot+1.2,2.4,3.7) # Kerb against vehicles.
			if absi(hash(post.p))%4==0: # Ladder to the bearings.
				for k in int((top-post.foot-9.)/1.2):
					var p := post.side(-2.75)
					_box(Vector3(p.x,post.foot+2.6+k*1.2,p.y),Vector3(.35,.07,.7),STEEL,METAL,false,b)


# Where no foundation reaches the bottom a tower stands on a moored hull.
func _float(post: Site.Post,b: Basis,leg: Callable,beam: Callable) -> void:
	var line := post.section.line
	var top := post.road
	var high := _tower(post.span)
	var out := line.half+5.
	var keel := maxf(post.foot,-64.)
	var at := func(x: float,y: float,z: float) -> Vector3: return Vector3(post.p.x,y,post.p.y)+b*Vector3(x,0,z)
	for n in 4: # Crossed blocks as wide as one side make an octagon.
		var turn := b*Basis(UP,PI*.25*n)
		_box(at.call(0.,(keel+9.)*.5,0.),Vector3(118.,9.-keel,48.9),STONE,CONCRETE,true,turn)
		_box(at.call(0.,3.,0.),Vector3(122.,4.,50.5),STEEL,METAL,true,turn)
		_box(at.call(0.,14.,0.),Vector3(78.,10.,32.3),PALE,CONCRETE,true,turn)
	for side: float in [-out,out]:
		leg.call(side,18.,top-line.depth()-6.,Vector2(13.,19.))
		leg.call(side,top-line.depth()-6.,top+high*.5,Vector2(9.,14.))
		leg.call(side,top+high*.5,top+high+5.,Vector2(7.,10.))
	beam.call(out,top-line.depth()-3.,7.,13.)
	for part: float in [.34,.67,1.]: beam.call(out,top+high*part-3.,7.,8.)
	# Tethers held taut by the lift of the hull.
	if post.foot<keel-20.:
		for k in 8:
			var way := Vector2.from_angle(TAU*(k+.5)/8.)
			_add(at.call(way.x*56.,keel+4.,way.y*56.),at.call(way.x*92.,post.foot-6.,way.y*92.),1.8,1.8,DARK,METAL)
	if _detail==2: return
	for x: float in [-30.,30.]:
		_box(at.call(x,22.5,0.),Vector3(7.,7.,34.),"8a4f34",METAL,true,b)
		_box(at.call(x+3.6*signf(x),23.5,0.),Vector3(.3,2.,30.),"2b3438",WINDOW,false,b)
	for k in 16: # Fenders around the waterline.
		var way := Vector2.from_angle(TAU*k/16.)*(1. if k%2==0 else 1.07)
		_box(at.call(way.x*60.5,1.5,way.y*60.5),Vector3(3.,9.,3.),"33302b",METAL,false,b)
	if _detail==0: _rig(post,b,out,high,keel)
	# Beacons have cells of their own.
	for side: float in [-out,out]: for part: float in [.5,1.]: _box(at.call(side,top+high*part+7.*part,0.),Vector3(9.6,1.2,1.6),"ff5a3c",GLOW,false,b)


# What a crew needs on a floating tower, and what the sea has done to it.
func _rig(post: Site.Post,b: Basis,out: float,high: float,keel: float) -> void:
	var line := post.section.line
	var top := post.road
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(line.id,int(post.s)))
	var at := func(x: float,y: float,z: float) -> Vector3: return Vector3(post.p.x,y,post.p.y)+b*Vector3(x,0,z)
	var put := func(x: float,y: float,z: float,size: Vector3,ink: String,finish := METAL,solid := false) -> void: _box(at.call(x,y,z),size,ink,finish,solid,b)
	# Weed below the tide, a pale crust above it, rust from every fender.
	for n in 8:
		var turn := Basis(UP,PI*.25*n)
		for band: Array in [[-1.6,4.2,WEED],[1.25,.7,"5d6455"],[6.1,.5,"b6b4a6"]]: _box(at.call(0,band[0],0)+b*turn*Vector3(0,0,61.1 if band[0]>1. and band[0]<5. else 59.1),Vector3(48.5,band[1],.35),band[2],CONCRETE,false,b*turn)
		for k in 5:
			var x := rng.randf_range(-22.,22.)
			var long := rng.randf_range(1.5,4.5)
			_box(at.call(0,8.9-long*.5,0)+b*turn*Vector3(x,0,59.12),Vector3(rng.randf_range(.3,1.4),long,.1),RUST,CONCRETE,false,b*turn)
		# Rail and bollards along the rim.
		for y: float in [9.7,10.2]: _box(at.call(0,y,0)+b*turn*Vector3(0,0,57.6),Vector3(47.6,.08,.08),STEEL,METAL,y>10.,b*turn)
		for k in 9: _box(at.call(0,9.6,0)+b*turn*Vector3(-23.+k*5.75,0,57.6),Vector3(.1,1.3,.1),STEEL,METAL,false,b*turn)
		for k: float in [-14.,14.]: _box(at.call(0,9.6,0)+b*turn*Vector3(k,0,55.2),Vector3(1.9,1.2,1.),DARK,METAL,true,b*turn)
		# Winches keep the tethers taut.
		var winch := b*Basis(UP,PI*.25*(n+.5))
		_box(at.call(0,10.6,0)+winch*Vector3(0,0,49.),Vector3(4.6,3.2,3.4),"8a4f34",METAL,true,winch)
		_box(at.call(0,11.,0)+winch*Vector3(0,0,52.),Vector3(3.2,2.4,2.4),CABLE,METAL,true,winch)
	# Draught marks beside a boat landing.
	for k in 6: put.call(-59.2,1.+k*1.2,18.,Vector3(.15,.5,1.2 if k%2 else 2.2),PAINT,COLOR)
	put.call(-63.5,2.4,0.,Vector3(9.,.5,20.),DARK,METAL,true)
	_add(at.call(-66.,2.4,-13.),at.call(-56.5,9.,-13.),2.2,.4,STEEL,METAL,true)
	# Stairs from the hull to the carriageway, in a frame beside one leg.
	var foot := 9.
	var x0 := -out-12.
	var count := maxi(2,ceili((top-foot)/7.))
	var rise := (top-foot)/count
	for n in count:
		var from := foot+n*rise
		var z0 := -7. if n%2==0 else 7.
		_add(at.call(x0+(-1.3 if n%2==0 else 1.3),from,z0),at.call(x0+(-1.3 if n%2==0 else 1.3),from+rise,-z0),2.2,.3,STEEL,METAL,true)
		put.call(x0,from+rise-.1,-z0-signf(-z0)*-1.4,Vector3(5.4,.3,3.),DARK,METAL,true)
		for side: float in [-2.7,2.7]: _add(at.call(x0+side,from+1.1,z0),at.call(x0+side,from+rise+1.1,-z0),.08,.08,STEEL,METAL)
	for x: float in [-2.9,2.9]: for z: float in [-10.,10.]: _add(at.call(x0+x,foot,z),at.call(x0+x,top+1.2,z),.4,.4,STEEL,METAL,true)
	put.call(x0+(out-line.half+12.)*.5,top-.15,-9. if count%2 else 9.,Vector3(out-line.half+14.,.3,3.),DARK,METAL,true)
	# Galleries with a rail around both legs, a caged ladder between them.
	for side: float in [-out,out]:
		for y: float in [top+high*.34,top+high*.67,top+high]:
			var wide := 11.4 if y<top+high*.5 else 9.4
			var deep := 16.6 if y<top+high*.5 else 12.6
			put.call(side,y+1.,0.,Vector3(wide,.25,deep),DARK,METAL,true)
			for z: float in [-deep*.5,deep*.5]: put.call(side,y+2.2,z,Vector3(wide,.08,.08),STEEL)
			for x: float in [-wide*.5,wide*.5]: put.call(side+x,y+2.2,0.,Vector3(.08,.08,deep),STEEL)
		var face := signf(side)*4.8
		for x: float in [-.35,.35]: _add(at.call(side+x,top+1.,-7.4),at.call(side+x,top+high*.5,-7.4),.09,.09,STEEL,METAL)
		for x: float in [-.35,.35]: _add(at.call(side+x,top+high*.5,-5.4),at.call(side+x,top+high,-5.4),.09,.09,STEEL,METAL)
		for k in int(high/3.):
			var z := -7.8 if k*3.<high*.5 else -5.8
			put.call(side,top+1.+k*3.,z,Vector3(1.1,.08,.9),STEEL)
		# Saddle, striped head, drains and what they left behind.
		put.call(side,top+high+7.4,0.,Vector3(4.2,4.4,12.),STEEL)
		for k in 3: put.call(side,top+high*(.86+.04*k),0.,Vector3(7.3,high*.02,10.3),"a5472c",COLOR)
		for k in 7:
			var long := rng.randf_range(6.,30.)
			put.call(side+rng.randf_range(-3.,3.),top+high*(.34 if k%2 else .67)-long*.5-4.,(7.06 if k%2 else 5.06)*(1. if k%3 else -1.),Vector3(rng.randf_range(.2,.7),long,.06),RUST if k%2 else "6d7268",CONCRETE)
		put.call(side-face*1.02,top+2.2,0.,Vector3(.25,2.6,1.5),"8a4f34") # Door from the carriageway.
	# Joint in the carriageway, and cabinets on the hull.
	for z: float in [-.7,0.,.7]: put.call(0.,top+.1,z,Vector3(line.half*2.-1.,.06,.35),STEEL)
	for k in 5: put.call(rng.randf_range(-24.,24.),20.4,rng.randf_range(20.,30.)*(1. if k%2 else -1.),Vector3(rng.randf_range(1.5,4.),2.8,2.2),["6b6f6c","7a5a48","4f626b"][k%3],METAL,true)


# Tall towers carry the deck over water and between cities.
func _pylon(post: Site.Post,b: Basis,leg: Callable,beam: Callable,low: float) -> void:
	var line := post.section.line
	var reach := post.span.reach
	var high := clampf(reach*.46,46.,150.)
	var top := post.road
	var out := line.half+3.4
	for side: float in [-out,out]:
		leg.call(side,low,top-24.,Vector2(7.6,10.))
		leg.call(side,top-24.,top+high*.55,Vector2(5.4,7.4))
		leg.call(side,top+high*.55,top+high+7.,Vector2(4.4,6.))
	beam.call(out,top-line.depth()-1.,5.,6.4)
	beam.call(out,top+high*.55,4.4,4.6)
	beam.call(out,top+high,5.,4.6)
	var y := top-110.
	while y>post.foot+30.:
		beam.call(out,y,5.4,5.6)
		y -= 96.
	var step := 32. if _detail<2 else 64.
	for side: float in [-1.,1.]:
		for toward: float in [-1.,1.]:
			var count := floori((reach-6.)/step)
			for i in range(1,count+1):
				var s := post.s+toward*i*step
				if s<post.span.from-20. or s>post.span.to+20.: continue
				var p := post.side(side*(out-1.2))
				var head := Vector3(p.x,top+lerpf(high*.62,high+3.,float(i)/count),p.y)
				_add(head,post.section.at(s,side*(line.half-.2))+UP*.4,.42 if _detail<2 else .8,.42 if _detail<2 else .8,CABLE,METAL)
	if line.alive and _detail<2:
		for side: float in [-out,out]:
			var p := post.side(side)
			_box(Vector3(p.x,top+high+8.,p.y),Vector3(1.4,1.4,1.4),"ff5a3c",GLOW,false,b)


# What fell lies in tilted pieces below its place.
func _wreck(section: Site.Section,n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(section.line.id,n,5))
	var s := (n+.5)*Plan.STEP
	var p := section.at(s,rng.randf_range(-5.,5.))
	var way := section.line.along(s)
	var ground := section.line.ground[n]
	if ground<-20.: return
	var b := Basis.looking_at(Vector3(way.x,0,way.z),UP)*Basis(UP,rng.randf_range(-.35,.35))*Basis(Vector3.RIGHT,rng.randf_range(-.28,.28))*Basis(Vector3.BACK,rng.randf_range(-.22,.22))
	_box(Vector3(p.x,ground+rng.randf_range(3.,7.),p.z),Vector3(rng.randf_range(20.,31.)*section.line.half/Plan.HALF,3.4,29.),STONE,CONCRETE,true,b)
	if _detail==2: return
	if section.line.road: _box(Vector3(p.x,ground+5.6,p.z)+b*Vector3(6.,1.7,0),Vector3(11.,.2,27.),TARMAC,ASPHALT,false,b)
	if section.line.rail:
		var q := p+Vector3(rng.randf_range(-9.,9.),0,rng.randf_range(-9.,9.))
		_box(Vector3(q.x,ground+2.,q.z),Vector3(12.,3.,26.),PALE,CONCRETE,true,b*Basis(UP,.4))


# Trains turn back inside a closed shed below the carriageway.
func _shed(at: Callable,s0: float,s1: float,drop: float) -> void:
	var y := -drop
	for side: float in [-1.,1.]:
		_add(at.call(s0,side*6.7,y+1.3),at.call(s1,side*6.7,y+1.3),.5,3.4,PALE)
		_add(at.call(s0,side*6.7,y+4.1),at.call(s1,side*6.7,y+4.1),.3,2.2,"2b3438",WINDOW)
		_add(at.call(s0,side*6.7,y+6.),at.call(s1,side*6.7,y+6.),.5,1.6,"8a4f34",METAL)
		_add(at.call(s0,side*6.9,y+.2),at.call(s0,side*6.9,y+7.),.7,.9,STEEL,METAL)
	_add(at.call(s0,0.,y+7.),at.call(s1,0.,y+7.),14.,.5,STEEL,METAL)


# Where trains that turned back in a shed cross to the other track.
func _switch(line: Plan.Line,at: Callable,s0: float,y: float) -> void:
	for far in 2:
		if not line.ends[far]: continue
		for k in 4:
			var piece := []
			for s: float in [s0+k*8.,s0+k*8.+8.]:
				var d: float = (line.length-s if far else s)-Plan.SHED
				piece.append([s,(1. if far else -1.)*(1.-2.*smoothstep(Service.SWITCH.x,Service.SWITCH.y,d))*Service.LANE,d])
			if maxf(piece[0][2],piece[1][2])<=Service.SWITCH.x or minf(piece[0][2],piece[1][2])>=Service.SWITCH.y: continue
			for rail: float in [-.72,.72]: _add(at.call(piece[0][0],piece[0][1]+rail,y+.02),at.call(piece[1][0],piece[1][1]+rail,y+.02),.09,.18,"b3aea2",METAL)


# Is there no room for the kerb between the tracks?
func _crossed(line: Plan.Line,s0: float) -> bool:
	for far in 2:
		if not line.alive or not line.ends[far]: continue
		var d := (line.length-s0-Plan.STEP if far else s0)-Plan.SHED
		if d+Plan.STEP>Service.SWITCH.x and d<Service.SWITCH.y: return true
	return false


func _train_box(box: Array,t: Transform3D) -> void:
	_box(t*box[0],box[1],box[2],box[3],box[1].y>3.,t.basis)


func _stranded(section: Site.Section,s0: float,s1: float) -> void:
	if section.line.stranded<0. or not _after: return
	for i in 10:
		var s := section.line.stranded+i*Train.CAR
		if s<s0 or s>=s1: continue
		if section.lost(s-14.) or section.lost(s+14.): continue
		var a := section.at(s-8.,-Train.LANE)
		var b := section.at(s+8.,-Train.LANE)
		var way := b-a if i==9 else a-b
		var t := Transform3D(Basis.looking_at(way,UP),(a+b)*.5-UP*(section.line.drop()-.1))
		for box in Train.car(i in [0,9],false): _train_box(box,t)


# A sealed line older than the trunk, on slender legs of its own.
func _tube(section: Site.Section,n: int) -> void:
	var rng := RandomNumberGenerator.new()
	var s0 := n*Plan.STEP
	var line := section.line
	var side := -1. if line.id&64 else 1.
	var broken := absi(hash(Vector3i(line.id,n>>2,9)))%11==0
	for lane: float in [40.,51.]:
		var gone := broken and lane<45. and _after
		if _detail==2:
			if not gone: _add(section.at(s0,side*lane)-UP*20.,section.at(s0+Plan.STEP,side*lane)-UP*20.,8.4,8.4,"66777b",METAL)
			continue
		for k in 4:
			var a := section.at(s0+k*8.,side*lane)-UP*20.
			var b := section.at(s0+k*8.+8.,side*lane)-UP*20.
			var way := Basis.looking_at(b-a,UP)
			rng.seed = hash([line.id,n,k,lane])
			_add(a-UP*4.6,b-UP*4.6,4.4,1.2,STONE,CONCRETE,true)
			for j in 12:
				var turn := TAU*(j+.5)/12.
				var out := way*Vector3(cos(turn),sin(turn),0)
				var frame := Basis(way*Vector3(-sin(turn),cos(turn),0),out,way.z)
				if k%2==0 and not (gone and sin(turn)>-.3 and rng.randf()<.7): _box(a+out*4.5,Vector3(2.5,.5,.7),STEEL,METAL,false,frame)
				if gone: continue
				if j in [7,8,9,10]: _box((a+b)*.5+out*4.35,Vector3(2.4,.3,7.7),PALE,CONCRETE,false,frame)
				elif rng.randf()>.03: _box((a+b)*.5+out*4.35,Vector3(2.35,.14,7.6),"3f565c",WINDOW,false,frame)
	if n%2==0:
		var way := line.along(s0)
		var b := Basis.looking_at(Vector3(way.x,0,way.z),UP)
		var low := line.ground[n]-8.
		var top := line.points[n].y-26.
		if top<low+12.: return
		for lane: float in [40.,51.]:
			var p := section.at(s0,side*lane)
			_box(Vector3(p.x,(low+top)*.5,p.z),Vector3(2.6,top-low,3.2),STONE,CONCRETE,true,b)
		var p := section.at(s0,side*45.5)
		_box(Vector3(p.x,top,p.z),Vector3(19.,2.2,3.6),STONE,CONCRETE,false,b)


# The central station fills three blocks above a street: platforms beside the
# rails, sidings and shops, all below one ribbed vault open to the trunk.
func _hall(section: Site.Section,run: Plan.Pass) -> void:
	var line := section.line
	var middle := section.at(run.station)
	if not _bay.grow(Plan.HALL+60.).has_point(Vector2(middle.x,middle.z)): return
	var way := line.along(run.station)
	way = Vector3(roundf(way.x),0,roundf(way.z))
	var b := Basis.looking_at(way,UP)
	var rail := middle.y-line.drop()
	var top := rail+1.1
	var count := int(Plan.HALL/12.)
	var near := func(i: int) -> bool: return absi(posmod(roundi((middle.x+way.x*i*24.)*way.x+(middle.z+way.z*i*24.)*way.z),256)-48)<13
	# Never two flights in a row, nor one that ends where the hall does.
	var climbs := func(i: int) -> bool: return i<count/2-1 and near.call(i) and not near.call(i-1)
	var spans := func(i: int) -> bool: return posmod(i,6)==2 and not climbs.call(i) or posmod(i,6)==3 and climbs.call(i-1)
	# One train between two bridges will not leave its siding.
	var tail := -1
	while not spans.call(tail-1): tail -= 1
	var head := 0
	while not spans.call(head+1): head += 1
	for i in range(-count/2,count/2+1):
		var c := Vector3(middle.x,0,middle.z)+way*i*24.
		if not _bay.has_point(Vector2(c.x,c.z)): continue
		var put := func(x: float,y: float,z: float,size: Vector3,ink: String,finish := CONCRETE,solid := false) -> void:
			_box(c+b*Vector3(x,0,z)+UP*y,size,ink,finish,solid,b)
		var end := i==count/2
		_ribs(c,b,top,end)
		if end: continue
		if _detail==2:
			put.call(0.,top-3.2,-12.,Vector3(98.,3.,24.),PALE)
			continue
		var steps: bool = climbs.call(i)
		var bridge: bool = spans.call(i)
		put.call(0.,top-4.2,-12.,Vector3(56.,2.,24.),PALE,CONCRETE,true)
		for side: float in [-1.,1.]:
			put.call(side*12.9,top-1.6,-12.,Vector3(16.,3.2,24.),"9c988c",CONCRETE,true)
			for edge: float in [5.6,20.2]: put.call(side*edge,top+.02,-12.,Vector3(.5,.06,24.),"d6a23c",COLOR)
			for bar: float in [22.9,24.4]: put.call(side*bar,top-1.6,-12.,Vector3(.14,.25,24.),"8d6a50",METAL)
			var fence := func(x0: float,x1: float,z0: float,z1: float) -> void: # Glass along an edge.
				var size := Vector3(maxf(absf(x1-x0),.08),1.,maxf(absf(z1-z0),.08))
				put.call(side*(x0+x1)*.5,top+.55,(z0+z1)*.5,size,"2b3438",WINDOW,true)
				if _detail==0: put.call(side*(x0+x1)*.5,top+1.1,(z0+z1)*.5,Vector3(maxf(size.x,.12),.1,maxf(size.z,.12)),STEEL,METAL)
			if steps: # Stairs from the street, one slab wide open above them.
				# Their surface meets the street and the slab.
				var sink := .35/cos(atan2(top-run.level,28.))
				var from := c+b*Vector3(side*33.,0,4.)+UP*(run.level-sink)
				var to := c+b*Vector3(side*33.,0,-24.)+UP*(top-sink)
				to += (to-from).normalized()*.35*(top-run.level)/28.
				_add(from,to,7.,.7,"9c988c",CONCRETE,true)
				for rim: float in [-3.4,3.4]: _add(from+b.x*rim+UP*1.,to+b.x*rim+UP*1.,.2,1.4,STEEL,METAL,true)
				put.call(side*43.,top-1.,-12.,Vector3(12.,2.,24.),"9c988c",CONCRETE,true)
				fence.call(37.1,37.1,0.,-24.)
				if i>-count/2: fence.call(26.1,37.1,.1,.1)
				fence.call(26.1,29.4,-24.1,-24.1)
				fence.call(36.6,37.1,-24.1,-24.1)
			else:
				put.call(side*37.6,top-1.,-12.,Vector3(23.,2.,24.),"9c988c",CONCRETE,true)
			for edge: float in ([20.8] if steps else [20.8,26.2]):
				if not bridge: fence.call(edge,edge,0.,-24.)
				else: for z: float in [0.,-14.5]: fence.call(edge,edge,z,z-9.5)
			fence.call(49.,49.,0.,-24.)
			for z: float in ([-.1] if i==-count/2 else ([-23.9] if i==count/2-1 else [])):
				fence.call(4.9,20.8,z,z)
				fence.call(37. if steps else 26.2,49.,z,z)
			# Bridges over the siding, a shop front, benches, boards and lamps.
			if bridge:
				put.call(side*23.5,top-.25,-12.,Vector3(5.2,.5,5.),PALE,CONCRETE,true)
				for z: float in [-9.55,-14.45]: fence.call(20.8,26.2,z,z)
			var kind := posmod(hash(Vector3i(line.id,i,int(side))),5)
			put.call(side*44.,top+3.2,-12.,Vector3(8.,6.4,21.),["a69f92","8c4a33","5f7f88","a4a59c","6b6f6c"][kind],CONCRETE,true)
			put.call(side*39.9,top+2.,-12.,Vector3(.3,3.2,18.),"2b3438",WINDOW)
			if _lit(line): put.call(side*39.7,top+4.6,-12.,Vector3(.3,.7,15.),"ffcf98",GLOW)
			put.call(side*11.,top+.5,-9.,Vector3(.8,.9,5.),"8a4f34",METAL,true)
			put.call(side*11.76,top+3.4,-12.,Vector3(.2,6.8,.2),DARK,METAL)
			put.call(side*11.1,top+6.74,-12.,Vector3(1.4,.12,.16),DARK,METAL)
			put.call(side*10.5,top+6.6,-12.,Vector3(.4,.18,10.),"ffd9a8" if _lit(line) else DARK,GLOW if _lit(line) else METAL)
			if i%2==0:
				put.call(side*12.,top+5.2,-14.,Vector3(.3,1.4,6.),"2f5a4c",COLOR)
				if _lit(line): put.call(side*12.,top+5.2,-14.,Vector3(.36,.3,4.6),"cfe8d8",GLOW)
				var foot := top-3.
				put.call(side*(28. if steps else 30.),(run.level+foot)*.5,0.,Vector3(2.4,foot-run.level,2.4),STONE,CONCRETE,true)
				put.call(side*47.,(run.level+foot)*.5,0.,Vector3(2.4,foot-run.level,2.4),STONE,CONCRETE,true)
				put.call(side*38.,top-3.2,0.,Vector3(21.,1.6,2.),STONE)
		if i>=tail and i<=head and _after:
			var a := section.at(run.station+i*24.+12.,-23.65)
			var t := Transform3D(b if i==head else b*Basis(UP,PI),Vector3(a.x,rail-.45,a.z))
			for box in Train.car(i in [tail,head],false): _train_box(box,t)


func _ribs(c: Vector3,b: Basis,top: float,end: bool) -> void:
	var last := Vector3.ZERO
	var count := 20 if _detail<2 else 8
	for j in count+1:
		var a := PI*j/count
		var v := c+b.x*cos(a)*Plan.VAULT+UP*(top-3.+sin(a)*78.)
		if j:
			_add(last,v,2.6,2.2,STEEL,METAL)
			if not end:
				var m := (last+v)*.5-b.z*12.
				var along := (v-last).normalized()
				var skin := Basis(along,along.cross(b.z).normalized()*-1.,b.z)
				var long := last.distance_to(v)
				var low := j<=count/7+1 or j>=count-count/7
				if low or j%4==1: _box(m,Vector3(long,1.2,24.),"7f8a86",METAL,false,skin)
				else: _box(m,Vector3(long,.22,.5),DARK,METAL,false,skin)
		last = v
	if _detail<2:
		for side: float in [-1.,1.]: _box(c+b.x*side*46.5+UP*(top+19.),Vector3(.8,5.,.9),"ffcf98",GLOW,false,b)
