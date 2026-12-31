extends RefCounted
## Frames, mains and plant between the axis of a core and its shell.
## Plan-local metres. Four quarters of the well have one trade each, centred on
## the grid lines. The diagonals belong to the piers, portals, mains of the
## sewer and branches of the networks. Nothing here changes what the core bears.
##
## From the axis: sewer 7.2, racks 8..15, cable shaft 15..21, risers of the
## networks 22..26, ring trusses 27, gallery 30..34, road 47..61, wall 62..65.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
const Ramp := V.Ramp
const UP := Vector3.UP
enum { HEAT, WATER, VENT, POWER } # Quarters towards +X, +Z, -X and -Z.
const LINING := 65.5 # Inner face of the shell.
const WALL := 62.9 # Axis of the mains on it.
const RING := 27.4
const TRUSS := 3.
# Reserved for high voltage from the ground to the last storey. Its outer row of
# saddles is empty, so that later circuits need no new way through the well.
const CABLES := Rect2(-3.4,15.,6.8,6.) # Across the quarter, then outwards.
const PHASES := 3
const STEEL := "4b5454"
const PALE := "8f978f"
const DARK := "30373a"
const BRACE := "6d5344"
const GRATE := "555d5b"
const RUST := "75503f"
const BLUE := "4b6673"
const FOUL := "6b4a34"
const LAGGED := "9c998d"
const GAS := "8c774b"
const CABLE := "292c30"
const AMBER := "b78a49"
# Side, distance, diameter and ink of every riser beside the sewer.
const RACKS := [
	[[-1.45,9.7,2.2,LAGGED],[1.45,9.7,2.2,LAGGED],[-4.6,12.8,1.1,GAS],[-2.7,12.8,1.5,RUST],[-.4,12.9,1.6,LAGGED],[1.7,12.8,.9,PALE],[3.,12.8,.7,PALE],[4.6,12.8,1.3,RUST]],
	[[-1.35,9.7,2.2,BLUE],[1.4,9.6,1.9,BLUE],[-4.7,12.8,1.,PALE],[-3.2,12.8,1.,PALE],[-1.4,12.9,1.6,BLUE],[.8,12.8,.9,PALE],[2.3,12.8,1.1,RUST],[4.4,12.8,1.5,BLUE]],
	[[-3.7,9.2,.5,FOUL],[3.7,9.2,.5,FOUL],[-5.1,12.,1.,FOUL],[5.1,12.,1.,RUST]],
	[[-1.5,9.4,1.5,PALE],[.5,9.4,1.3,RUST],[2.2,9.4,.9,PALE],[-4.7,12.7,.8,CABLE],[-3.6,12.7,.8,CABLE],[4.,12.7,.8,CABLE],[5.1,12.7,.6,CABLE]],
]
# Mains on the wall. The first two or three continue the crossing pipes.
const WALLS := [
	[[-10.4,.5,PALE],[-9.2,.9,RUST],[-6.6,1.7,LAGGED],[-4.4,1.7,LAGGED],[3.8,1.2,GAS],[5.5,.8,PALE],[8.2,1.6,RUST],[10.4,.6,PALE]],
	[[-1.6,1.5,BLUE],[.6,.9,PALE],[1.9,.5,RUST],[-10.2,.7,PALE],[-8.8,.7,PALE],[-6.4,1.8,BLUE],[4.6,1.2,RUST],[6.3,1.2,BLUE],[9.7,.8,PALE]],
	[[-1.6,1.4,FOUL],[.6,1.,RUST],[2.,.6,FOUL],[-9.8,1.3,FOUL],[-7.9,.7,PALE],[5.2,1.7,FOUL],[7.4,.8,RUST],[10.,.8,PALE]],
	[[-1.7,.5,CABLE],[-.9,.5,CABLE],[-.1,.5,CABLE],[1.,.5,CABLE],[1.8,.5,CABLE],[-9.6,.9,PALE],[-6.8,1.5,RUST],[6.,1.2,PALE],[9.2,1.2,RUST]],
]
const LINKS := [0,3,3,5] # Of those, the ones that cross the well.


class Piece:
	var t: Transform3D # Round bodies lie along Z.
	var ink: String
	var round_body := false
	var solid := false
	var close := false # Small, and left out of the middle tier.

class Link:
	var side: int
	var y: float

var parts: Array[Piece] = []
var rings := PackedFloat32Array() # Middle of every ring truss.
var links: Array[Link] = []
var belts := PackedFloat32Array() # Mains that follow the wall.
var post: V.Core
var center: Vector3
var low: float
var high: float
var aged: bool
var _ramp: Ramp
var _drains := PackedFloat32Array()
var _luck := RandomNumberGenerator.new()


# `trunk` is the sewer of this core. `aged` breaks some of the pipes.
func _init(volume: V,trunk: Sewer.Trunk,fallen: Dictionary,years: bool) -> void:
	post = trunk.post
	center = post.center
	_ramp = trunk.ramp
	aged = years
	_luck.seed = hash([volume.data.world_seed,volume.data.along(volume.x+(post.cell.x*V.BAY)),volume.z+post.cell.y*V.BAY,"core_works"])
	low = center.y
	high = minf(post.stops[-1]+12.,post.shell_top-5.)
	for feed in trunk.feeds(fallen): _drains.append(feed.path[0].y)
	_plan()
	for y in rings: _truss(y)
	for side in 4: _rack(side)
	_cables()
	for link in links: _cross(link)
	for side in 4: _wall(side)
	for y in belts: _belt(y)
	_piers()


# Levels first, so that everything else can keep out of the way.
func _plan() -> void:
	var from := low
	for stop in post.stops:
		var y := from+(38. if from==low else 26.)
		while y<stop-44.:
			if _free(y,3.5):
				rings.append(y)
				y += 27.
			else: y += 1.
		if stop-from>90.: belts.append(lerpf(from+24.,stop-14.,.62))
		for side: int in [WATER,VENT,POWER]:
			for i in 60:
				# Each storey has its own way out for the cables, below the slab.
				var at := stop-16.-i if side==POWER else from+40.+side*7.+i
				if side!=POWER and at>stop-32.: break
				if not _free(at,2.5) or not _over_road(at,side) or not _apart(at,rings,-12.,6.) or not _apart(at,belts,-4.,4.): continue
				var link := Link.new()
				link.side = side
				link.y = at
				links.append(link)
				break
		from = stop


static func _apart(y: float,others: PackedFloat32Array,below: float,above: float) -> bool:
	for other in others: if y-other<-below and y-other>-above: return false
	return true


# Of the mains of the sewer and of the ties between the piers.
func _free(y: float,half: float) -> bool:
	for drain in _drains: if absf(drain-y)<half+3.4: return false
	if not _ramp: return true
	var tie := posmod(roundi(y-center.y-8.),52)
	return tie>half+2.6 and tie<52.-half-2.6


# The road winds past each quarter once in every turn.
func _over_road(y: float,side: int) -> bool:
	if not _ramp: return true
	var d := out(side)
	for p in _ramp.path:
		if _ramp.radial(p).dot(d)<.96: continue
		if y<p.y+9. and y>p.y-4.6: return false
	return true


static func out(side: int) -> Vector3:
	return Vector3.RIGHT.rotated(UP,-side*PI*.5)


func _at(side: int,across: float,r: float,y: float) -> Vector3:
	var d := out(side)
	return Vector3(center.x,y,center.z)+d*r+UP.cross(d)*across


# Follows the curve of the shell instead of a straight line across it.
func _on_wall(side: int,across: float,r: float,y: float) -> Vector3:
	return Vector3(center.x,y,center.z)+out(side).rotated(UP,asin(across/WALL))*r


func _face(side: int) -> Basis:
	return Basis.looking_at(-out(side),UP)


func _add(t: Transform3D,ink: String,close: bool,solid: bool) -> Piece:
	var part := Piece.new()
	part.t = t
	part.ink = ink
	part.close = close
	part.solid = solid
	parts.append(part)
	return part


func _box(p: Vector3,size: Vector3,ink: String,b: Basis,close := false,solid := false) -> Piece:
	return _add(Transform3D(b*Basis.from_scale(size),p),ink,close,solid)


func _bar(a: Vector3,b: Vector3,width: float,depth: float,ink: String,close := false,solid := false) -> void:
	var d := b-a
	_box((a+b)*.5,Vector3(width,depth,d.length()),ink,Basis.looking_at(d,Vector3.RIGHT if absf(d.normalized().y)>.99 else UP),close,solid)


func _pipe(a: Vector3,b: Vector3,width: float,ink: String,close := false,solid := false) -> void:
	var d := b-a
	if d.length()<.01: return
	_add(Transform3D(Basis.looking_at(d,Vector3.RIGHT if absf(d.normalized().y)>.99 else UP)*Basis.from_scale(Vector3(width,width,d.length())),(a+b)*.5),ink,close,solid).round_body = true


# A main in lengths of 24 m. An old one has lost some of them, and the ends
# that are left stand open.
func _riser(foot: Vector3,top: float,width: float,ink: String,solid := false) -> void:
	const LENGTH := 24.
	var start := foot
	var y := foot.y
	var clamp := width+maxf(.22,width*.16)
	while y<top-1.:
		var end := minf(y+LENGTH,top)
		var lost := aged and _luck.randf()<.035 and end<top and y>foot.y
		if lost:
			var stub := Vector3(foot.x,y+_luck.randf_range(1.,5.),foot.z)
			_pipe(start,stub,width,ink,false,solid)
			_pipe(stub-UP*.1,stub+UP*.03,width*.84,"171a17",true)
			start = Vector3(foot.x,end-_luck.randf_range(1.,5.),foot.z)
			_pipe(start-UP*.03,start+UP*.1,width*.84,"171a17",true)
		elif y>foot.y:
			var joint := Vector3(foot.x,y,foot.z)
			_pipe(joint-UP*.16,joint+UP*.16,clamp,DARK if ink!=CABLE else AMBER,width<1.)
			if ink==LAGGED:
				for h: float in [8.,16.]: _pipe(joint+UP*h,joint+UP*(h+.24),width+.08,PALE,true)
		y = end
	_pipe(start,Vector3(foot.x,top,foot.z),width,ink,false,solid)


# A stop valve with its wheel towards the outside.
func _valve(side: int,p: Vector3,width: float) -> void:
	var d := out(side)
	_pipe(p-UP*width*.7,p+UP*width*.7,width*1.45,STEEL,true)
	_pipe(p,p+d*(width*.5+.95),width*.34,DARK,true)
	_pipe(p+d*(width*.5+.9),p+d*(width*.5+1.),clampf(width*.8,.6,1.5),"9c3f2c",true)


func _truss(y: float) -> void:
	var c := Vector3(center.x,y,center.z)
	const N := 24
	for i in N:
		var a := Vector3.RIGHT.rotated(UP,TAU*(i+.5)/N)*RING
		var b := Vector3.RIGHT.rotated(UP,TAU*(i+1.5)/N)*RING
		for k: float in [-.5,.5]: _bar(c+a+UP*k*TRUSS,c+b+UP*k*TRUSS,.7,.55,BRACE)
		var turn := -.5 if i%2 else .5
		_bar(c+a+UP*turn*TRUSS,c+b-UP*turn*TRUSS,.28,.28,STEEL,true)
		_bar(c+a-UP*TRUSS*.5,c+a+UP*TRUSS*.5,.34,.34,STEEL,true)
	# Spokes on the diagonals brace the piers against the sewer.
	for i in 4:
		var d := Vector3(1,0,1).normalized().rotated(UP,i*PI*.5)
		for k: float in [-.5,.5]: _bar(c+d*7.+UP*k*TRUSS,c+d*34.8+UP*k*TRUSS,.8,.7,BRACE,false,k>0.)
		for j in 7:
			var from := 8.+j*3.8
			var turn := -.5 if j%2 else .5
			_bar(c+d*from+UP*turn*TRUSS,c+d*(from+3.8)-UP*turn*TRUSS,.32,.32,STEEL,true)
	# A stiff ring takes the thrust of the four spokes round the barrel.
	for i in 24:
		var b := Basis(UP,TAU*(i+.5)/24)
		_box(c+b.z*7.05,Vector3(1.88,TRUSS+1.,.9),STEEL,b)
	var rank := rings.find(y)
	if rank%2==0: _plant(HEAT if rank%4 else WATER,y)


# Tanks and pumps on a grating between the racks and the ring.
func _plant(side: int,y: float) -> void:
	var b := _face(side)
	var floor_y := y+TRUSS*.5+.4
	_box(_at(side,0,20.9,floor_y-.15),Vector3(13.,.3,12.6),GRATE,b,false,true)
	for across: float in [-6.2,0.,6.2]: _bar(_at(side,across,14.4,floor_y-.6),_at(side,across,RING,floor_y-.6),.4,.6,BRACE)
	for across: float in [-6.4,6.4]:
		for h: float in [.55,1.1]: _bar(_at(side,across,14.8,floor_y+h),_at(side,across,27.,floor_y+h),.09,.09,AMBER,true)
	for h: float in [.55,1.1]: _bar(_at(side,-6.4,27.,floor_y+h),_at(side,6.4,27.,floor_y+h),.09,.09,AMBER,true)
	for i in 6: for r: float in ([27.] if i%5 else [14.8,18.8,22.8,27.]): _bar(_at(side,-6.4+i*2.56,r,floor_y),_at(side,-6.4+i*2.56,r,floor_y+1.1),.09,.09,AMBER,true)
	if side==WATER:
		for across: float in [-3.3,2.6]:
			var foot := _at(side,across,21.6,floor_y)
			_pipe(foot+UP*.7,foot+UP*6.4,4.6,BLUE if across<0. else PALE,false,true)
			_pipe(foot+UP*6.4,foot+UP*7.,3.6,STEEL)
			for h: float in [1.6,3.5,5.4]: _pipe(foot+UP*h,foot+UP*(h+.25),4.8,STEEL,true)
			for i in 4: _bar(foot+Basis(UP,i*PI*.5+.4).z*1.8,foot+Basis(UP,i*PI*.5+.4).z*1.8+UP*.8,.5,.5,DARK,true)
			# Out of the rack, over the top and down again.
			var tap := _at(side,-1.4 if across<0. else 4.4,12.9,floor_y+8.2)
			_pipe(tap,Vector3(foot.x,tap.y,foot.z)+out(side)*.4,.8,BLUE)
			_pipe(Vector3(foot.x,tap.y+.4,foot.z),foot+UP*6.6,.8,BLUE)
	else:
		for across: float in [-3.7,.3]:
			for r: float in [17.6,24.2]: _box(_at(side,across,r,floor_y+.7),Vector3(2.4,1.4,.6),DARK,b,true)
			var a := _at(side,across,16.4,floor_y+2.3)
			var z := _at(side,across,25.6,floor_y+2.3)
			_pipe(a,z,2.5,LAGGED,false,true)
			for t: float in [0.,.33,.66,1.]: _pipe(a.lerp(z,t)-out(side)*.12,a.lerp(z,t)+out(side)*.12,2.75,STEEL,true)
			_pipe(a+UP+out(side)*.6,_at(side,across,17.,floor_y+5.85),.7,LAGGED)
			_pipe(_at(side,across,17.35,floor_y+5.5),_at(side,-.4,12.9,floor_y+5.5) if across<0. else _at(side,1.45,10.2,floor_y+5.5),.7,LAGGED)
	for i in 2:
		var p := _at(side,4.8 if side==HEAT else 0.,17.+i*4.4,floor_y)
		_box(p+UP*.2,Vector3(1.9,.4,3.),DARK,b,true)
		_pipe(p+UP*1.1-out(side)*1.2,p+UP*1.1+out(side)*.5,1.2,"4c6a62",true)
		_pipe(p+UP*1.1+out(side)*.5,p+UP*1.1+out(side)*1.1,1.5,RUST,true)


func _rack(side: int) -> void:
	var b := _face(side)
	var top := high-2.
	for row: Array in RACKS[side]:
		_riser(_at(side,row[0],row[1],low),top,row[2],row[3],row[2]>1.4)
		for stop in post.stops:
			if row[2]>=.9 and row[3]!=CABLE and _luck.randf()<.55: _valve(side,_at(side,row[0],row[1],stop+_luck.randf_range(3.,9.)),row[2])
	# Each floor of the rack hangs on two brackets from the barrel.
	var y := low+9.
	while y<top:
		var clear := true
		for stop in post.stops:
			if y>stop-4. and y<stop+5.: clear = false
		for ring in rings:
			if absf(ring-y)<3.5: clear = false
		if clear or side!=VENT:
			var half := 5.8
			for across: float in ([-4.3,4.3] if side==VENT else [-3.,0.,3.]):
				_bar(_at(side,across,sqrt(6.62*6.62-across*across),y),_at(side,across,14.1,y),.34,.6,STEEL)
			if side==VENT:
				for k: float in [-1.,1.]: _box(_at(side,k*4.9,13.4,y),Vector3(2.6,.5,.4),STEEL,b)
			else:
				for r: float in [11.2,14.1]: _box(_at(side,0,r,y),Vector3(half*2.,.5,.34),BRACE,b,r<14.)
		y += 12.
	if side==VENT: return
	# Two posts and flat bracing tie the brackets into one lattice.
	for k: float in [-1.,1.]: _bar(_at(side,k*5.7,14.1,low),_at(side,k*5.7,14.1,top),.42,.42,BRACE)
	if side==POWER: return # Behind the cable shaft.
	for i in int((top-low-9.)/12.):
		var h := low+9.+i*12.
		_bar(_at(side,-5.7,14.4,h),_at(side,5.7,14.4,h+12.),.22,.12,STEEL,true)
		_bar(_at(side,5.7,14.5,h),_at(side,-5.7,14.5,h+12.),.22,.12,STEEL,true)


func _cables() -> void:
	var a := CABLES.position
	var z := CABLES.end
	var top := high-2.
	var corners := [Vector2(a.x,a.y),Vector2(z.x,a.y),z,Vector2(a.x,z.y)]
	for c: Vector2 in corners: _bar(_at(POWER,c.x,c.y,low),_at(POWER,c.x,c.y,top),.5,.5,BRACE,false,true)
	var count := int((top-low)/7.)
	for i in count:
		var y := low+3.+i*7.
		for j in 4:
			var p: Vector2 = corners[j]
			var q: Vector2 = corners[(j+1)%4]
			_bar(_at(POWER,p.x,p.y,y),_at(POWER,q.x,q.y,y),.26,.3,STEEL,i%2==1)
			if j==0 or i==count-1: continue # The rack closes the back.
			if (i+j)%2: _bar(_at(POWER,p.x,p.y,y),_at(POWER,q.x,q.y,y+7.),.16,.16,STEEL,true)
			else: _bar(_at(POWER,q.x,q.y,y),_at(POWER,p.x,p.y,y+7.),.16,.16,STEEL,true)
		# The inner row carries what is left of the old circuit, the outer is free.
		for r: float in [17.,19.4]: _box(_at(POWER,0,r,y),Vector3(CABLES.size.x,.22,.5),STEEL,_face(POWER),true)
		for phase in PHASES:
			var across := (phase-1)*2.1
			_box(_at(POWER,across,19.4,y+.25),Vector3(1.1,.3,.9),DARK,_face(POWER),true)
			_pipe(_at(POWER,across,17.,y),_at(POWER,across,17.,y+.5),1.05,["8f3b2d","a8813e","426985"][phase],true)
	for phase in PHASES: _riser(_at(POWER,(phase-1)*2.1,17.,low),top,.72,CABLE)


# Pipes from the racks to the wall, on a light bridge above or below the road.
func _cross(link: Link) -> void:
	var side := link.side
	var y := link.y
	var from: float = {WATER:12.9,VENT:6.6,POWER:CABLES.end.y}[side]
	var rows: Array = WALLS[side].slice(0,LINKS[side])
	for row: Array in rows:
		var across: float = row[0]
		var end := _on_wall(side,across,WALL,y)
		_pipe(_at(side,across,from,y),end,row[1],row[2])
		if side==POWER: continue
		_pipe(end-UP*row[1]*.75,end+UP*row[1]*.75,row[1]*1.4,STEEL,true) # Tee
		for r in range(18,60,14): _pipe(_at(side,across,r-.15,y),_at(side,across,r+.15,y),row[1]*1.2,DARK,true)
	if side==POWER: _box(_at(side,0,(from+WALL)*.5,y-.4),Vector3(4.8,.16,WALL-from),STEEL,_face(side))
	const DEEP := 2.
	var bed := y-(.45 if side==POWER else .95)
	for k: float in [-1.,1.]:
		_bar(_at(side,k*2.6,14.6 if side!=POWER else from,bed),_at(side,k*2.6,LINING,bed),.34,.4,BRACE)
	_bar(_at(side,0,14.6 if side!=POWER else from,bed-DEEP),_at(side,0,LINING,bed-DEEP),.4,.4,BRACE)
	for i in 10:
		var r := 21.2+i*4.4
		_bar(_at(side,-2.6,r,bed),_at(side,2.6,r,bed),.24,.24,STEEL,true)
		for k: float in [-1.,1.]:
			_bar(_at(side,k*2.6,r,bed),_at(side,0,r+2.2,bed-DEEP),.18,.18,STEEL,true)
			_bar(_at(side,0,r+2.2,bed-DEEP),_at(side,k*2.6,minf(r+4.4,LINING),bed),.18,.18,STEEL,true)


func _wall(side: int) -> void:
	var foot := low+24. # Over the lintels of the tunnels.
	var top := high-3.
	for row: Array in WALLS[side]:
		var across: float = row[0]
		var start := foot
		var end := top
		# Some leave the shaft on the way. The ones that cross run all the way.
		if absf(across)>2.5:
			if _luck.randf()<.3: start = post.stops[_luck.randi_range(0,post.stops.size()-2)]+22.
			if _luck.randf()<.3: end = post.stops[-1-_luck.randi_range(0,1)]-14.
		if end-start<30.: continue
		_riser(_on_wall(side,across,WALL,start),end,row[1],row[2])
		for y: float in [start,end]:
			_pipe(_on_wall(side,across,WALL-row[1]*.1,y),_on_wall(side,across,LINING+.6,y),row[1]*1.08,row[2])
	var y := foot+5.
	while y<top:
		if _apart(y,belts,-1.5,1.5):
			for k: float in [-1.,1.]:
				# One bracket to a panel of the shell, which is flat.
				var turn := Basis(UP,-k*PI/32.)
				var b := turn*_face(side)
				_box(Vector3(center.x,y,center.z)+turn*out(side)*(LINING-1.1),Vector3(11.2,.36,.3),STEEL,b,true)
				for across: float in [-4.6,4.6]:
					_box(Vector3(center.x,y,center.z)+turn*out(side)*(LINING-.5)+b.x*across,Vector3(.3,.8,1.1),STEEL,b,true)
		y += 12.
	# Cable ladders beside the tall windows.
	for k: float in [-1.,1.]:
		var mid := out(side).rotated(UP,k*PI*.105)
		var b := Basis.looking_at(-mid,UP)
		var base := Vector3(center.x,0,center.z)+mid*(LINING-1.)
		for x: float in [-.9,.9]: _bar(base+b.x*x+UP*foot,base+b.x*x+UP*top,.14,.4,PALE)
		for x: float in [-.5,-.1,.35]: _pipe(base+b.x*x-mid*.1+UP*foot,base+b.x*x-mid*.1+UP*top,.24,CABLE)
		var rung := foot
		while rung<top:
			_box(base+UP*rung,Vector3(1.8,.12,.12),PALE,b,true)
			rung += 4.


# Two mains round the inside of the shell, behind the upright ones.
func _belt(y: float) -> void:
	const N := 32
	for i in N:
		var a := Vector3.BACK.rotated(UP,TAU*i/N)
		var b := Vector3.BACK.rotated(UP,TAU*(i+1)/N)
		var c := Vector3(center.x,y,center.z)
		_pipe(c+a*64.75,c+b*64.75,1.,BLUE)
		_pipe(c+a*64.85-UP*1.3,c+b*64.85-UP*1.3,.6,RUST)
		_pipe(c+a*64.75-(b-a)*.25,c+a*64.75+(b-a)*.25,1.2,DARK,true)


# Plates, lacing and small services on the four piers. The bridges to the
# road and the ties leave their faces free elsewhere.
func _piers() -> void:
	const HALF := 4.5
	const STEP := 9.
	var top := post.stops[-1]-3.
	for i in 4:
		var d := Vector3(1,0,1).normalized().rotated(UP,i*PI*.5)
		var b := Basis.looking_at(-d,UP)
		var foot := Vector3(center.x,0,center.z)+d*39.
		for x: float in [-1.,1.]:
			for z: float in [-1.,1.]:
				_box(foot+b.x*x*4.35+d*z*4.35+UP*(low+7.+top)*.5,Vector3(.56,top-low-7.,.56),BRACE,b)
			_riser(foot+b.x*x*4.95+d*.4+UP*(low+6.5),top,.5,PALE if x>0. else RUST)
			_riser(foot+b.x*x*4.85+d*1.3+UP*(low+6.5),top,.32,CABLE)
			_riser(foot+b.x*x*4.85+d*1.9+UP*(low+6.5),top,.32,CABLE)
			_riser(foot+b.x*x*3.7+d*5.1+UP*low,top,.75,GAS if x>0. else BLUE)
		for j in int((top-low-8.)/STEP):
			var y := low+8.+j*STEP
			_box(foot+UP*y,Vector3(9.3,.7,9.3),BRACE,b,j%2==1)
			var turn := -1. if j%2 else 1.
			for x: float in [-1.,1.]:
				var face := foot+b.x*x*(HALF+.06)
				_bar(face-d*3.9*turn+UP*y,face+d*3.9*turn+UP*(y+STEP),.14,.5,STEEL,true)
			for z: float in [-1.,1.]:
				var face := foot+d*z*(HALF+.06)
				_bar(face-b.x*3.9*turn+UP*y,face+b.x*3.9*turn+UP*(y+STEP),.5,.14,STEEL,true)


## What is left below the break of a core. Mains end at different heights.
func behead(cut: float) -> void:
	const Supports := preload("res://scripts/world/ring/support_frame.gd")
	var whole := parts
	parts = []
	for part in whole:
		var p := part.t.origin
		part.t = Supports.shorten(part.t,cut-26.+18.*sin(p.x*1.9+p.z*2.7))
		if part.t!=Transform3D(): parts.append(part)
