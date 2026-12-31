extends RefCounted
## Boxes of the elevated roads between the towns, listed by bay. A far tier
## leaves out rails, paint and lamps and moves nothing.
const Ways := preload("res://scripts/world/ring/expressways.gd")
const V := Ways.V
const UP := Vector3.UP
const STONE := "8f9089"
const PALE := "a3a398"
const TARMAC := "454b4f"
const STEEL := "5d6a68"
const RUST := "71503c"
const DARK := "2f3a3e"
const EDGE := .35 # From the kerb to the middle of a parapet.
const MAST := 46.
var add: Callable # a, b, width, height, ink, finish, solid
var _ways: Ways
var _after: bool
var _detailed: bool


func _init(ways: Ways,bay: Vector2i,after: bool,detailed: bool,target: Callable) -> void:
	_ways = ways
	_after = after
	_detailed = detailed
	add = target
	for piece: Array in ways.pieces(bay):
		var way: Ways.Way = piece[0]
		var n: int = piece[1]
		var middle := way.points[n].lerp(way.points[n+1],.5)
		if floori(middle.x/V.BAY)!=bay.x or floori(middle.z/V.BAY)!=bay.y: continue
		if after and ways.lost(way,(way.run[n]+way.run[n+1])*.5): continue
		_deck(way,n)
	for post: Array in ways.posts(bay):
		if not after or not ways.lost(post[0],post[1]): _pier(post[0],post[1])
	add = Callable() # It holds the owner.


func _deck(way: Ways.Way,n: int) -> void:
	var s := way.run[n]
	var e := way.run[n+1]
	var a := way.points[n]
	var b := way.points[n+1]
	var high := minf(a.y,b.y)-way.level
	var half := way.half
	# Pieces of a curve reach into each other on the outside.
	var d := (b-a).normalized()
	var lap := d*(.0 if n==0 or n==way.points.size()-2 else minf(1.5,half*.09))
	var lift := UP*way.lift
	add.call(a-lap+lift-UP*.75,b+lap+lift-UP*.75,half*2.+1.4,1.5,STONE,0,true)
	add.call(a-lap+lift+UP*.02,b+lap+lift+UP*.02,half*2.,.04,TARMAC,2,true)
	if high>6.: add.call(a-UP*2.5,b-UP*2.5,half*1.1,2.,PALE,0,false)
	elif high>-1.: # Solid ground below the foot of a ramp.
		add.call(a-UP*(a.y-way.level+1.)*.5,b-UP*(b.y-way.level+1.)*.5,half*2.+1.,maxf(1.,high+.6),PALE,0,true)
	var span := e-s
	var count := maxi(1,ceili(span/8.))
	for side: float in [-1.,1.]:
		_runs(way,s,span,count,side*(half-.4),side*(half+EDGE),lift,func(from: Vector3,to: Vector3):
			if maxf(from.y,to.y)-way.level<.35: return
			add.call(from+UP*.5,to+UP*.5,.4,1.,STONE,0,true)
			if _detailed: add.call(from+UP*1.35,to+UP*1.35,.12,.12,RUST,1,false))
	if half==Ways.HALF:
		_runs(way,s,span,count,0.,0.,lift,func(from: Vector3,to: Vector3): add.call(from+UP*.42,to+UP*.42,.5,.84,PALE,0,true))
	if n==0 or n==way.points.size()-2:
		for first: bool in [true,false]:
			if (n!=0 if first else n!=way.points.size()-2) or half!=Ways.HALF: continue
			var x := 0. if first else way.length()
			var inner := .4 if first else way.length()-.4
			var row := [-half-EDGE,-Ways.RAMP-EDGE,0.,Ways.RAMP+EDGE,half+EDGE]
			for i in 4:
				if _ways.inside(way.at(inner,(row[i]+row[i+1])*.5),way): continue
				add.call(way.at(x,row[i])+lift+UP*.5,way.at(x,row[i+1])+lift+UP*.5,.4,1.,STONE,0,true)
	if not _detailed: return
	if half==Ways.HALF:
		for side: float in [-1.,1.]:
			_runs(way,s,span,count,side*(half-.7),side*(half-.7),lift+UP*.05,func(from: Vector3,to: Vector3): add.call(from,to,.16,.012,"b9b29c",4,false))
			for k in int(span/8.): add.call(way.at(s+k*8.,side*6.2)+lift+UP*.05,way.at(s+k*8.+3.6,side*6.2)+lift+UP*.05,.16,.012,"c9c3ad",4,false)
	# Expansion joints and drains.
	add.call(way.at(s+.15,-half)+lift+UP*.045,way.at(s+.15,half)+lift+UP*.045,.3,.02,DARK,1,false)
	var middle := (a+b)*.5
	var turn := floori(middle.x/32.)+floori(middle.z/32.)
	if turn&1 or span<10. or a.y-way.level<8.: return
	var roll := _ways.roll(middle)
	var side := (half+EDGE)*(1. if turn&2 else -1.)
	if _ways.inside(way.at(s+4.,signf(side)*(half-.4)),way): return
	var foot := way.at(s+4.,side)+lift
	add.call(foot-UP*1.6,foot-UP*1.6+d*1.2,.5,1.4,RUST,1,false)
	if _after and roll%6==0: # A lamp snapped off at the foot.
		add.call(foot+UP,foot+UP*(1.6+roll%5*.4),.24,.24,STEEL,1,false)
		return
	add.call(foot+UP,foot+UP*10.,.22,.22,STEEL,1,false)
	var tip := way.at(s+4.,side*.72)+lift+UP*10.5
	add.call(foot+UP*10.,tip,.2,.2,STEEL,1,false)
	add.call(tip-d*.7,tip+d*.7,.5,.18,DARK,1,false)


# Stretches of an edge that no other road continues.
func _runs(way: Ways.Way,s: float,span: float,count: int,test: float,side: float,lift: Vector3,draw: Callable) -> void:
	var from := -1
	for k in count+1:
		var free := k<count and not _ways.inside(way.at(s+span*(k+.5)/count,test),way)
		if free and from<0: from = k
		elif not free and from>=0:
			draw.call(way.at(s+span*from/count,side)+lift,way.at(s+span*k/count,side)+lift)
			from = -1


func _pier(way: Ways.Way,s: float) -> void:
	var p := way.at(s)
	var foot := Vector3(p.x,way.level-.5,p.z)
	var wide := 1.7 if way.ramp else 2.4
	var top := p-UP*3.4
	add.call(foot,top,wide,wide*.8,PALE,0,true)
	add.call(foot,foot+UP*1.6,wide+1.2,wide+1.,STONE,0,true)
	var arm := way.half*.72
	add.call(way.at(s,-arm)-UP*3.9,way.at(s,arm)-UP*3.9,2.2,1.4,PALE,0,false)
	if not _ways.masts.has([way,roundi(s)]): return
	# Beside an opening it carries the span with cables from above.
	for side: float in [-1.,1.]:
		var edge := side*(way.half+1.5)
		add.call(way.at(s,edge)-UP*4.,way.at(s,edge)+UP*MAST,1.8,2.4,PALE,0,true)
		for along: float in [-1.,1.]:
			for i in range(1,5):
				var end := s+along*i*Ways.STAY
				if end<0. or end>way.length() or (_after and _ways.lost(way,end)): continue
				add.call(way.at(s,edge)+UP*(MAST-(4-i)*4.-1.),way.at(end,edge)+UP*.3,.4,.4,DARK,1,false)
	add.call(way.at(s,-way.half-1.5)+UP*(MAST-6.),way.at(s,way.half+1.5)+UP*(MAST-6.),1.6,2.,PALE,0,false)
	add.call(way.at(s,-way.half-1.5)-UP*4.4,way.at(s,way.half+1.5)-UP*4.4,2.4,2.4,PALE,0,false)
