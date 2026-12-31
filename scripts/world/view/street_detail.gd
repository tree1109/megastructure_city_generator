extends "res://scripts/world/view/detail_mesh.gd"
## What street furniture and wrecks look like next to the walker. The plain
## shapes of street_props.gd take over once a few centimetres are under a pixel.
const Street := preload("res://scripts/assets/street.gd")
const RUBBER := "252928"
const GLASS := "1f3236"
const GRIME := "4b4640"
const OXIDE := "7d5240"
const BARRIER_SHIFT := Vector3(-.22,0,-.28) # Boards and cones share one footprint.
const PALE := "b9b09c"


# A flat quad seen from the side `out` points to.
func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, color: String) -> void:
	var n := (a-c).cross(a-b)
	if n.length_squared()<1e-10: n = (a-d).cross(a-c)
	if n.length_squared()<1e-10: return
	var start := vertices.size()
	var flip := n.dot(out)<0.
	n = n.normalized()*(-1. if flip else 1.)
	var ink := Color(color)
	for p in [a,d,c,b] if flip else [a,b,c,d]:
		vertices.append(p)
		normals.append(n)
		colors.append(ink)
	for i in [0,1,2,0,2,3]: indices.append(start+i)


# Part of the quad a b c d, whose ab is the foot and dc the head, `lift` above it.
func _pane(q: Array, u0: float, u1: float, v0: float, v1: float, lift: float, out: Vector3, color: String) -> void:
	var p: Array[Vector3] = []
	for uv: Vector2 in [Vector2(u0,v0),Vector2(u1,v0),Vector2(u1,v1),Vector2(u0,v1)]:
		p.append((q[0] as Vector3).lerp(q[1],uv.x).lerp((q[3] as Vector3).lerp(q[2],uv.x),uv.y))
	var n := (p[1]-p[0]).cross(p[3]-p[0]).normalized()
	n *= signf(n.dot(out))*lift
	_quad(p[0]+n,p[1]+n,p[2]+n,p[3]+n,out,color)


# Turned round `axis`, from rows of radius and height with hard edges between
# them. `inks` colours single rows.
func _lathe(p: Vector3, profile: Array, sides: int, color: String, axis := Y, inks := {}) -> void:
	var b := Basis(Quaternion(Y,axis))
	for i in profile.size()-1:
		var from: Vector2 = profile[i]
		var to: Vector2 = profile[i+1]
		var slope := Vector2(to.y-from.y,from.x-to.x).normalized()
		var ink := Color(inks.get(i,color))
		var start := vertices.size()
		for j in sides+1:
			var a := TAU*j/sides
			var out := Vector3(cos(a),0,sin(a))
			for row: Vector2 in [from,to]:
				vertices.append(p+b*(out*row.x+Y*row.y))
				normals.append(b*(out*slope.x+Y*slope.y))
				colors.append(ink)
		for j in sides:
			var k := start+j*2
			for n in [k,k+2,k+1,k+2,k+3,k+1]: indices.append(n)


# A box whose top is larger or smaller than its foot.
func _taper(p: Vector3, foot: Vector2, head: Vector2, high: float, color: String, b := Basis.IDENTITY) -> void:
	var low: Array[Vector3] = []
	var top: Array[Vector3] = []
	for s: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		low.append(p+b*Vector3(foot.x*s.x*.5,0,foot.y*s.y*.5))
		top.append(p+b*Vector3(head.x*s.x*.5,high,head.y*s.y*.5))
	for i in 4:
		var j := (i+1)%4
		_quad(low[i],low[j],top[j],top[i],low[i]+low[j]-p*2.,color)
	_quad(top[0],top[1],top[2],top[3],b*Y,color)
	_quad(low[0],low[1],low[2],low[3],-(b*Y),color)


# A thin rod between two points.
func _rod(a: Vector3, b: Vector3, thick: float, color: String) -> void:
	_part("box",(a+b)*.5,Vector3(thick,a.distance_to(b),thick),color,Basis(Quaternion(Y,(b-a).normalized())))


## Fills this kit with one prop.
func make(kind: int, variant: int) -> void:
	match kind:
		Street.CAR: _car(variant)
		Street.VAN: _van(variant)
		Street.BENCH:
			_bench(0.)
			_arms()
		Street.PARCELS: _parcels()
		Street.BARRIER: _barrier()
		Street.SHELTER: _shelter()
		Street.VENDOR: _vendor()
		Street.BINS: _bins()
		Street.HYDRANT: _hydrant()


# --- Car ------------------------------------------------------------------
class Shell:
	var half := 2.16
	var axle := 1.4
	var arch := .41
	var hub := .31 # Height of the middle of an arch.
	var wide := .88
	var mid := .62 # The widest line.
	var crease := .755
	var stops: Array[float] = [] # Stations besides those over the wheels.
	var top: Callable
	var bay := Vector2.ZERO # Without a bonnet from here to there.


func _bonnet_line(x: float) -> float:
	if x>1.02: return lerpf(.905,.80,pow((x-1.02)/1.14,1.6))
	if x< -1.5: return lerpf(.90,.86,(-1.5-x)/.66)
	return .90


# The lower body, drawn over stations that crowd round the wheels.
func _hull(form: Shell, paint: String) -> void:
	var xs := form.stops.duplicate()
	for side: float in [-1.,1.]:
		for j in 9: xs.append(side*form.axle-cos(PI*j/8.)*form.arch)
	xs.sort()
	var rings: Array[Array] = []
	for x: float in xs:
		var end := clampf((absf(x)-form.half+.26)/.26,0.,1.)
		var w := form.wide-.075*end*end-.012*absf(x)
		var top: float = form.top.call(x)-.03*end*end
		var sill := .27+.06*end
		var gap := absf(absf(x)-form.axle)
		if gap<=form.arch+.001: sill = maxf(sill,form.hub+sqrt(maxf(0.,form.arch*form.arch-gap*gap)))
		var lip := maxf(.385,sill+.01)
		var mid := maxf(form.mid,sill+.02)
		rings.append([Vector3(x,sill,w-.035),Vector3(x,lip,w-.016),Vector3(x,mid,w),Vector3(x,maxf(minf(form.crease,top-.08),mid+.012),w-.004),
			Vector3(x,top-.055,w-.045),Vector3(x,top,w-.15),Vector3(x,top+.018,0)])
	for i in rings.size()-1:
		var a := rings[i]
		var b := rings[i+1]
		var bay: bool = a[0].x>=form.bay.x-.03 and b[0].x<=form.bay.y
		for j in 6:
			if bay and j==5: continue
			var ink := GRIME if j==0 and a[0].y<.4 and b[0].y<.4 else paint
			for k: float in [-1.,1.]:
				var m := Vector3(1,1,k)
				_quad(a[j]*m,b[j]*m,b[j+1]*m,a[j+1]*m,Vector3(0,.2+j*.25,k*(1.-j*.17)),ink)
		# Returns of the arches.
		if a[0].y<=.36 and b[0].y<=.36: continue
		for k: float in [-1.,1.]:
			var m := Vector3(1,1,k)
			var deep := Vector3(1,1,k*.62)
			_quad(a[0]*m,b[0]*m,b[0]*deep,a[0]*deep,Vector3(0,-1,0),RUBBER)
	for end: Array in [rings[0],rings[-1]]:
		for j in 6: _quad(end[j],end[j+1],end[j+1]*Vector3(1,1,-1),end[j]*Vector3(1,1,-1),Vector3(end[0].x,0,0),paint)


# Rust eats upward from the sill.
func _sills(length: float, z: float, code: int) -> void:
	for k: float in [-1.,1.]:
		for n in 7:
			var x := length*((n-3)/7.+.018*sin(n*7.+code))
			var h := .05+.09*absf(sin(n*13.+code*2.))
			_quad(Vector3(x-.13,.34,k*(z-.008)),Vector3(x+.13,.34,k*(z-.008)),Vector3(x+.05,.36+h,k*(z+.008)),Vector3(x-.07,.35+h*.7,k*(z+.008)),Vector3(0,0,k),OXIDE)


func _car(variant: int) -> void:
	var paint: String = Street.PAINT[variant]
	var open := variant%2==0
	var form := Shell.new()
	form.stops.assign([-2.16,-2.10,-1.905,-.5,.45,2.02,2.10,2.16])
	form.top = _bonnet_line
	if open: form.bay = Vector2(1.02,2.06)
	_hull(form,paint)
	_box(0,.42,0,4.1,.26,1.08,RUBBER)
	_box(0,.40,0,1.9,.2,1.56,RUBBER)
	_cabin(paint,variant)
	for k: float in [-1.,1.]:
		var w := .868
		# Shut lines, handles, mirror and a rubbing strip.
		for x: float in [-.98,-.26,.93]: _box(x,.60,k*(w+.001),.012,.52,.012,RUBBER)
		_box(-.02,.352,k*(w-.018),1.86,.012,.012,RUBBER)
		_box(-.02,.688,k*(w+.006),1.86,.035,.02,GRIME)
		for x: float in [-.80,-.08]:
			_box(x,.79,k*(w+.004),.15,.035,.03,IRON)
			_box(x-.05,.79,k*(w+.018),.03,.02,.02,RUBBER)
		if not (k<0. and variant%2):
			_box(.80,.94,k*.89,.06,.05,.12,GRIME)
			_soft(Vector3(.80,.985,k*.95),Vector3(.10,.13,.13),.03,paint)
			_box(.746,.985,k*.95,.008,.09,.10,GLASS)
		_wheels(k,variant,1.4,.335,.74)
	_sills(1.92,.868,variant)
	_front(paint,open)
	_rear()


func _cabin(paint: String, variant: int) -> void:
	var foot: Array[Vector3] = [Vector3(-1.54,.885,.79),Vector3(1.05,.885,.79)]
	var head: Array[Vector3] = [Vector3(-1.0,1.40,.60),Vector3(.26,1.40,.60)]
	var m := Vector3(1,1,-1)
	for k: float in [-1.,1.]:
		var s := Vector3(1,1,k)
		var q := [foot[0]*s,foot[1]*s,head[1]*s,head[0]*s]
		_quad(q[0],q[1],q[2],q[3],Vector3(0,0,k),paint)
		for w: Vector2 in [Vector2(.09,.475),Vector2(.525,.91)]:
			_pane(q,w.x-.012,w.x+(w.y-w.x)+.012,.07,.93,.004,Vector3(0,0,k),RUBBER)
			_pane(q,w.x,w.y,.11,.89,.009,Vector3(0,0,k),GLASS)
			# Dust has settled along the lower edge.
			_pane(q,w.x,w.y,.11,.20,.012,Vector3(0,0,k),"3b4a49")
		# Rounded shoulder of the roof.
		_quad(head[0]*s,head[1]*s,Vector3(.20,1.452,.50*k),Vector3(-.94,1.452,.50*k),Vector3(0,1,k),paint)
	_quad(Vector3(.20,1.452,.5),Vector3(-.94,1.452,.5),Vector3(-.94,1.452,-.5),Vector3(.20,1.452,-.5),Y,paint)
	var front := [foot[1]*m,foot[1],head[1],head[1]*m]
	var back := [foot[0]*m,foot[0],head[0],head[0]*m]
	for q: Array in [front,back]:
		var out := Vector3(signf(q[0].x),.4,0)
		_quad(q[0],q[1],q[2],q[3],out,paint)
		_pane(q,.045,.955,.05,.95,.004,out,RUBBER)
		_pane(q,.065,.935,.09,.91,.009,out,GLASS)
	_quad(head[1],head[1]*m,Vector3(.20,1.452,-.5),Vector3(.20,1.452,.5),Vector3(1,1,0),paint)
	_quad(head[0],head[0]*m,Vector3(-.94,1.452,-.5),Vector3(-.94,1.452,.5),Vector3(-1,1,0),paint)
	# Gutters, wipers and an aerial.
	for k: float in [-1.,1.]: _rod(Vector3(.22,1.425,k*.575),Vector3(-.96,1.425,k*.575),.016,GRIME)
	for z: float in [-.42,.18]:
		_rod(Vector3(1.055,.915,z),Vector3(.86,1.045,z+.30),.014,RUBBER)
	_rod(Vector3(-1.62,.90,.62),Vector3(-1.78,1.42,.64),.007,IRON)
	if variant%2:
		# A star of cracks on the windscreen.
		for i in 7:
			var a := i*TAU/7.+.3
			var reach := .12+.10*absf(sin(i*3.1))
			var u := .32+cos(a)*reach*.6
			var v := .52+sin(a)*reach
			_crack(front,Vector2(.32,.52),Vector2(u,v))
	# Leaves and dirt that gathered below the screens.
	for i in 9: _box(1.09+.03*sin(i*5.),.915,-.62+i*.155,.07,.012,.09,["6b5c3e","59563c","7a6847"][i%3],Basis(Y,i*1.3))
	_quad(Vector3(-.80,1.456,-.20),Vector3(-.28,1.456,-.33),Vector3(-.18,1.456,.10),Vector3(-.66,1.456,.24),Y,OXIDE)


func _crack(q: Array, from: Vector2, to: Vector2) -> void:
	var ends: Array[Vector3] = []
	for uv: Vector2 in [from,to]:
		ends.append((q[0] as Vector3).lerp(q[1],uv.x).lerp((q[3] as Vector3).lerp(q[2],uv.x),uv.y)+Vector3(.010,.014,0))
	_rod(ends[0],ends[1],.005,PALE)


func _wheels(k: float, variant: int, axle: float, r: float, z: float) -> void:
	for j: float in [-1.,1.]:
		var flat := j>0. and k>0. and variant%2==1
		var at := Vector3(j*axle,r-(.02 if not flat else .04),k*z)
		var rim_r := r-.12
		_lathe(at,[Vector2(rim_r-.015,-.10),Vector2(r-.03,-.105),Vector2(r,-.075),Vector2(r,.075),Vector2(r-.03,.105),Vector2(rim_r,.112)],20,RUBBER,Z*k,{2:"1d2120"})
		var rim := IRON if (j>0.)==(variant%2==0) else OXIDE
		_lathe(at,[Vector2(rim_r,.112),Vector2(rim_r-.01,.085),Vector2(rim_r-.025,.06),Vector2(.10,.085),Vector2(.075,.115),Vector2(.0,.12)],20,rim,Z*k,{1:GRIME})
		for i in 5:
			var a := i*TAU/5.+j
			_part("can",at+Vector3(cos(a),sin(a),0)*rim_r*.63+Z*k*.078,Vector3(.05,.012,.05),RUBBER,Basis(Quaternion(Y,Z)))
		if flat: _box(at.x,.025,at.z,.30,.05,.24,RUBBER)


func _front(paint: String, open: bool) -> void:
	_box(2.155,.665,0,.03,.15,.86,RUBBER)
	for i in 5: _box(2.175,.61+i*.028,0,.012,.010,.84,IRON)
	_box(2.182,.665,0,.012,.07,.09,PALE)
	for k: float in [-1.,1.]:
		_part("pipe",Vector3(2.150,.67,k*.575),Vector3(.185,.05,.185),IRON,Basis(Quaternion(Y,X)))
		_part("pipe",Vector3(2.165,.67,k*.575),Vector3(.155,.05,.155),"c9c4b2" if k>0. or open else RUBBER,Basis(Quaternion(Y,X)))
		_box(2.10,.66,k*.80,.06,.10,.03,"8f6238")
	_soft(Vector3(2.19,.46,0),Vector3(.15,.17,1.78),.045,GRIME)
	_box(2.262,.47,0,.012,.04,1.6,RUBBER)
	_box(2.268,.45,0,.012,.11,.42,PALE,Basis(X,.05))
	for i in 5: _box(2.276,.45,-.13+i*.065,.006,.055,.03,DARK,Basis(X,.05))
	if not open:
		for z: float in [-.70,.70]: _rod(Vector3(1.10,.915,z),Vector3(2.03,.832,z*.96),.010,RUBBER)
		_quad(Vector3(1.50,.898,.05),Vector3(1.92,.868,-.06),Vector3(1.88,.871,.45),Vector3(1.44,.903,.38),Y,OXIDE)
		return
	# Engine bay with what is left of the engine.
	_box(1.54,.60,0,1.04,.06,1.42,RUBBER)
	for k: float in [-1.,1.]: _box(1.54,.74,k*.725,1.04,.28,.02,GRIME)
	_box(1.03,.74,0,.03,.29,1.42,GRIME)
	_box(2.05,.72,0,.03,.22,1.42,GRIME)
	_box(1.46,.72,-.03,.50,.20,.30,STEEL)
	_box(1.46,.845,-.03,.46,.06,.17,OXIDE)
	for i in 4: _tube(1.28+i*.12,.885,-.03,.035,.05,RUBBER)
	_lathe(Vector3(1.44,.80,.25),[Vector2(.12,0),Vector2(.13,.02),Vector2(.13,.07),Vector2(.05,.09),Vector2(0,.09)],12,GRIME)
	_box(1.30,.74,-.50,.26,.19,.17,"33373a")
	for z: float in [-.54,-.46]: _tube(1.22,.85,z,.025,.03,IRON)
	_box(1.93,.75,-.05,.06,.25,.80,RUBBER)
	for i in 9: _box(1.90,.75,-.41+i*.09,.012,.22,.02,IRON)
	_box(1.72,.78,.50,.20,.17,.16,PALE)
	_rod(Vector3(1.64,.80,-.10),Vector3(1.90,.86,-.25),.035,RUBBER)
	_rod(Vector3(1.30,.86,-.46),Vector3(1.46,.87,-.20),.016,"7a3b34")
	# The bonnet stands on its stay, ribbed below.
	var hinge := Basis(Z,.86)
	var mid := Vector3(1.04,.915,0)+hinge*Vector3(.47,0,0)
	_part("box",mid,Vector3(.94,.022,1.42),paint,hinge)
	for z: float in [-.45,0.,.45]: _part("box",mid+hinge*Vector3(0,-.022,z),Vector3(.86,.024,.05),GRIME,hinge)
	_part("box",mid+hinge*Vector3(.44,-.016,0),Vector3(.05,.04,1.40),GRIME,hinge)
	_part("box",mid+hinge*Vector3(.02,.013,.18),Vector3(.36,.006,.45),OXIDE,hinge*Basis(Y,.2))
	_rod(Vector3(1.72,.84,.68),mid+hinge*Vector3(.12,-.02,.62),.014,IRON)


func _rear() -> void:
	for k: float in [-1.,1.]:
		_box(-2.150,.70,k*.60,.04,.13,.25,"6b3830")
		_box(-2.158,.70,k*.50,.04,.10,.05,"b08a55")
		_box(-2.150,.70,k*.735,.05,.13,.03,"6b3830")
	_soft(Vector3(-2.18,.46,0),Vector3(.15,.17,1.76),.045,GRIME)
	_box(-2.156,.665,0,.02,.12,.42,PALE)
	for i in 5: _box(-2.168,.665,-.13+i*.065,.006,.055,.03,DARK)
	_box(-2.155,.775,0,.02,.02,.20,IRON)
	for z: float in [-.70,.70]: _rod(Vector3(-1.60,.905,z),Vector3(-2.10,.872,z*.95),.010,RUBBER)
	_part("can",Vector3(-2.16,.30,-.45),Vector3(.055,.20,.055),OXIDE,Basis(Quaternion(Y,X)))
	_part("can",Vector3(-1.62,.79,.868),Vector3(.13,.012,.13),GRIME,Basis(Quaternion(Y,Z)))


# --- Van --------------------------------------------------------------------
func _van_line(x: float) -> float:
	return lerpf(1.10,.98,clampf((x-2.12)/.37,0.,1.))


func _van(variant: int) -> void:
	var paint: String = Street.PAINT[variant]
	var form := Shell.new()
	form.half = 2.49
	form.axle = 1.62
	form.arch = .49
	form.hub = .37
	form.wide = .975
	form.mid = .84
	form.crease = .93
	form.stops.assign([-2.49,-2.43,-2.23,-.6,.5,2.25,2.42,2.49])
	form.top = _van_line
	_hull(form,paint)
	_box(0,.46,0,4.7,.30,1.16,RUBBER)
	_box(0,.42,0,2.1,.24,1.74,RUBBER)
	# Upper body: one long side with the slope of the windscreen in front.
	var foot: Array[Vector3] = [Vector3(-2.46,1.075,.925),Vector3(2.15,1.075,.925)]
	var head: Array[Vector3] = [Vector3(-2.43,2.20,.865),Vector3(1.60,2.20,.865)]
	var ridge: Array[Vector3] = [Vector3(-2.38,2.275,.76),Vector3(1.50,2.275,.76)]
	var m := Vector3(1,1,-1)
	for k: float in [-1.,1.]:
		var s := Vector3(1,1,k)
		var out := Vector3(0,0,k)
		var q := [foot[0]*s,foot[1]*s,head[1]*s,head[0]*s]
		_quad(q[0],q[1],q[2],q[3],out,paint)
		_pane(q,.745,.935,.10,.86,.004,out,RUBBER)
		for w: Vector2 in [Vector2(.752,.80),Vector2(.812,.928)]:
			_pane(q,w.x,w.y,.13,.83,.009,out,GLASS)
			_pane(q,w.x,w.y,.13,.21,.012,out,"3b4a49")
		# Livery, pressed ribs and what is left of a sign.
		_pane(q,.015,.72,.42,.60,.004,out,PALE)
		_pane(q,.05,.20,.36,.66,.008,out,BLUE)
		_pane(q,.075,.175,.47,.55,.011,out,PALE)
		for i in 5: _pane(q,.24+i*.045,.262+i*.045+.012*(i%2),.47,.55,.008,out,GRIME)
		for u: float in [.33,.70]: _pane(q,u,u+.004,.0,.98,.008,out,RUBBER)
		_pane(q,.33,.70,.90,.93,.012,out,GRIME)
		_quad(head[0]*s,head[1]*s,ridge[1]*s,ridge[0]*s,Vector3(0,1,k),paint)
		for x: float in [-.94,.77]: _box(x,.70,k*.957,.014,.70,.014,RUBBER)
		_box(-.10,.815,k*.968,2.0,.05,.022,GRIME)
		for x: float in [.62,.93]: _box(x,1.0,k*.955,.17,.04,.035,IRON)
		if not (k<0. and variant%2):
			_box(1.90,1.24,k*.96,.05,.04,.12,GRIME)
			_soft(Vector3(1.91,1.34,k*1.02),Vector3(.09,.28,.15),.03,RUBBER)
			_box(1.862,1.34,k*1.02,.006,.22,.11,GLASS)
		_wheels(k,variant,1.62,.40,.825)
		_rod(Vector3(-2.36,2.255,k*.80),Vector3(1.46,2.255,k*.80),.02,GRIME)
	_sills(2.1,.955,variant)
	_quad(ridge[0],ridge[1],ridge[1]*m,ridge[0]*m,Y,paint)
	for i in 7: _box(-2.1+i*.52,2.28,0,.05,.018,1.42,paint)
	var front := [foot[1]*m,foot[1],head[1],head[1]*m]
	_quad(front[0],front[1],front[2],front[3],Vector3(1,.4,0),paint)
	_pane(front,.045,.955,.06,.94,.004,X,RUBBER)
	_pane(front,.065,.935,.09,.91,.009,X,GLASS)
	_quad(head[1],head[1]*m,ridge[1]*m,ridge[1],Vector3(1,1,0),paint)
	_quad(head[0],head[0]*m,ridge[0]*m,ridge[0],Vector3(-1,1,0),paint)
	for z: float in [-.55,.12]: _rod(Vector3(2.165,1.12,z),Vector3(1.99,1.50,z+.36),.016,RUBBER)
	if variant%2:
		for i in 7:
			var a := i*TAU/7.+.3
			var reach := .10+.09*absf(sin(i*3.1))
			_crack(front,Vector2(.68,.45),Vector2(.68+cos(a)*reach*.7,.45+sin(a)*reach))
	_van_ends(paint,[foot[0]*m,foot[0],head[0],head[0]*m])
	if variant%2: return
	# A rack with a ladder still lashed on.
	for x: float in [-1.9,-.7,.5]:
		_box(x,2.345,0,.035,.03,1.5,IRON)
		for k: float in [-1.,1.]: _box(x,2.31,k*.72,.035,.07,.03,IRON)
	for z: float in [.22,.52]: _box(-.7,2.375,z,2.9,.05,.028,"8a7a60")
	for i in 9: _box(-2.0+i*.32,2.375,.37,.028,.028,.30,"8a7a60")
	_soft(Vector3(-1.2,2.40,-.32),Vector3(1.1,.13,.42),.06,"56605a",Basis(Y,.05))


func _van_ends(paint: String, back: Array) -> void:
	# Front: grille, lamps and bumper.
	_box(2.482,.80,0,.03,.19,.92,RUBBER)
	for i in 5: _box(2.500,.735+i*.034,0,.012,.012,.90,IRON)
	_box(2.508,.80,0,.012,.10,.10,PALE)
	for k: float in [-1.,1.]:
		_box(2.480,.80,k*.635,.05,.20,.25,IRON)
		_box(2.500,.80,k*.635,.03,.16,.21,"c9c4b2" if k>0. else RUBBER)
		_box(2.44,.80,k*.835,.06,.14,.05,"8f6238")
	_soft(Vector3(2.51,.50,0),Vector3(.15,.20,1.94),.05,GRIME)
	_box(2.588,.49,0,.012,.11,.42,PALE,Basis(X,-.04))
	for i in 5: _box(2.596,.49,-.13+i*.065,.006,.055,.03,DARK,Basis(X,-.04))
	# Rear: two doors with windows, hinges and a bar across them.
	_quad(back[0],back[1],back[2],back[3],-X,paint)
	for w: Vector2 in [Vector2(.07,.46),Vector2(.54,.93)]:
		_pane(back,w.x-.015,w.x+(w.y-w.x)+.015,.42,.90,.004,-X,RUBBER)
		_pane(back,w.x,w.y,.45,.87,.009,-X,GLASS)
		_pane(back,w.x,w.y,.45,.52,.012,-X,"3b4a49")
	_pane(back,.496,.504,.0,1.,.010,-X,RUBBER)
	_box(-2.497,.80,0,.012,.52,.014,RUBBER)
	for k: float in [-1.,1.]:
		for y: float in [.72,1.22,2.05]: _box(-2.475,y,k*.88,.035,.09,.05,GRIME)
		_box(-2.485,.72,k*.80,.05,.28,.11,"6b3830")
		_box(-2.500,.68,k*.80,.04,.07,.08,"b08a55")
		_rod(Vector3(-2.505,.62,k*.07),Vector3(-2.475,2.12,k*.07),.022,IRON)
	_part("box",Vector3(-2.482,1.36,-.25),Vector3(.03,.035,1.0),WOOD,Basis(X,.18))
	_box(-2.52,.55,0,.12,.14,1.80,GRIME)
	_box(-2.505,.80,-.36,.012,.12,.42,PALE)
	for i in 5: _box(-2.514,.80,-.49+i*.065,.006,.055,.03,DARK)
	_quad(Vector3(-.9,2.279,-.28),Vector3(.2,2.279,-.42),Vector3(.35,2.279,.02),Vector3(-.7,2.279,.12),Y,OXIDE)


# --- Bus shelter ------------------------------------------------------------
func _shelter() -> void:
	for x: float in [-2.04,-.68,.68,2.04]:
		_box(x,1.32,-.77,.08,2.64,.10,STEEL)
		_box(x,.012,-.77,.20,.024,.24,GRIME)
		for k: float in [-1.,1.]: _part("can",Vector3(x+.07*k,.032,-.68),Vector3(.028,.02,.028),IRON)
	for y: float in [.34,2.32]: _box(0,y,-.77,4.16,.06,.07,STEEL)
	# Three glazed bays. The last one has gone, but for shards in its frame.
	for i in 2:
		var x := -1.36+i*1.36
		_box(x,1.33,-.77,1.27,1.92,.014,"50645f")
		_box(x,.44,-.758,1.27,.14,.012,"6a6a5a")
		for j in 3: _box(x-.35+j*.35,1.62,-.758,.05,.28,.006,"71837b",Basis(Z,.5))
		_box(x,1.93,-.758,1.27,.07,.008,PALE)
	for t: Array in [[.74,.38,.95,.38,.78,.86],[1.02,.38,1.36,.38,1.12,.56],[1.98,.38,1.70,.38,1.96,1.12],[1.98,2.28,1.52,2.28,1.94,1.78],[.74,2.28,.98,2.28,.76,1.98]]:
		for k: float in [-1.,1.]: _quad(Vector3(t[0],t[1],-.77+.004*k),Vector3(t[2],t[3],-.77+.004*k),Vector3(t[4],t[5],-.77+.004*k),Vector3(t[4],t[5],-.77+.004*k),Z*k,"5b706a")
	for i in 7: _box(1.0+.13*i,.012,-.62+.16*sin(i*4.),.09,.010,.05,"6f837c",Basis(Y,i*1.1))
	# A folded roof on brackets with a gutter along the kerb.
	var tilt := Basis(X,-.045)
	_part("box",Vector3(0,2.74,.0),Vector3(4.56,.05,1.84),STEEL,tilt)
	for i in 12: _part("box",Vector3(-2.2+i*.4,2.775,0),Vector3(.045,.035,1.84),GRIME,tilt)
	_box(0,2.72,.925,4.59,.17,.03,"94804f")
	_box(0,2.72,.943,4.45,.025,.01,GRIME)
	_box(0,2.655,-.90,4.56,.09,.08,GRIME)
	for x: float in [-2.04,-.68,.68,2.04]:
		_rod(Vector3(x,2.30,-.72),Vector3(x,2.70,.55),.05,IRON)
		_box(x,2.70,0,.06,.05,1.7,IRON)
	_tube(2.17,1.36,-.87,.07,2.62,GRIME)
	# Lamp below the roof, hanging from one side.
	_box(-.1,2.62,.12,1.5,.05,.14,IRON,Basis(Z,-.03))
	_box(-.1,2.59,.12,1.4,.02,.08,PALE,Basis(Z,-.03))
	# Route board and timetable case.
	_box(-1.34,2.47,-.68,1.30,.24,.05,DARK)
	_box(-1.84,2.47,-.65,.17,.17,.012,"94804f")
	for j in 4: _box(-1.60+j*.21,2.47,-.65,.15 if j%2 else .10,.05,.012,BONE)
	_box(1.36,1.50,-.70,.72,1.06,.06,GRIME)
	_box(1.36,1.50,-.666,.64,.98,.012,PALE)
	_box(1.36,1.92,-.658,.64,.10,.008,BLUE)
	for j in 9: _box(1.27 if j%4 else 1.33,1.79-j*.075,-.658,.38 if j%4 else .50,.022,.006,DARK)
	for j in 9: _box(1.60,1.79-j*.075,-.658,.07,.022,.006,OXIDE)
	_part("box",Vector3(1.24,1.22,-.652),Vector3(.28,.20,.006),"c7bfa9",Basis(Z,.09))
	_bench(-.36)


func _bench(z: float) -> void:
	for k: float in [-1.,1.]:
		for f: float in [-.21,.21]:
			_box(k*.92,.23,z+f,.055,.46,.055,STEEL)
			_box(k*.92,.01,z+f,.11,.02,.11,GRIME)
		_box(k*.92,.445,z,.055,.05,.50,STEEL)
		_part("box",Vector3(k*.92,.73,z-.27),Vector3(.055,.62,.045),STEEL,Basis(X,-.13))
	_box(0,.40,z,1.84,.035,.05,STEEL)
	for i in 4:
		# The front slat has snapped off at one end.
		if i==3: _box(-.32,.487,z-.19+i*.15,1.66,.035,.115,"8d7259")
		else: _box(0,.487,z-.19+i*.15,2.30,.035,.115,["937a60","a08569","8a7058"][i])
	for i in 2: _part("box",Vector3(0,.76+i*.17,z-.245-i*.02),Vector3(2.30,.115,.03),["97805f","86704f"][i],Basis(X,-.13))
	for k: float in [-1.,1.]:
		for i in 3: _part("can",Vector3(k*.92,.507,z-.19+i*.15),Vector3(.022,.008,.022),IRON)


func _arms() -> void:
	for k: float in [-1.,1.]:
		_box(k*.975,.70,.02,.05,.035,.46,GRIME)
		_box(k*.975,.59,.21,.035,.22,.035,STEEL)
	_part("box",Vector3(0,.925,-.258),Vector3(.20,.055,.008),"94804f",Basis(X,-.13))


# --- Parcels ------------------------------------------------------------------
func _parcels() -> void:
	# The cartons themselves give way, see loose_view.gd. Papers and tape stay.
	for i in 4: _box(.05+.14*i,.006+.002*i,.42-.10*(i%2),.15,.003,.20,[PALE,BONE][i%2],Basis(Y,i*.9))


# Opened and gone through.
func _opened() -> void:
	var b := Basis.IDENTITY
	var p := Vector3.ZERO
	var s := Vector3(.50,.36,.50)
	const SIDE := "927c63"
	for k: float in [-1.,1.]:
		_part("box",p+b*Vector3(k*s.x*.5,s.y*.5,0),Vector3(.014,s.y,s.z),SIDE,b)
		_part("box",p+b*Vector3(0,s.y*.5,k*s.z*.5),Vector3(s.x,s.y,.014),SIDE,b)
		_part("box",p+b*Vector3(k*(s.x*.5+.045),s.y-.055,0),Vector3(.012,.16,s.z*.96),"a28d73",b*Basis(Z,k*.75))
		_part("box",p+b*Vector3(0,s.y-.05,k*(s.z*.5+.05)),Vector3(s.x*.94,.16,.012),"a28d73",b*Basis(X,-k*.85))
	_part("box",p+Y*.10,Vector3(s.x*.96,.02,s.z*.96),"5c5040",b)
	_soft(p+b*Vector3(-.10,.20,.04),Vector3(.25,.17,.36),.05,"6d7772",b*Basis(Z,.12))
	_soft(p+b*Vector3(.12,.17,-.08),Vector3(.20,.12,.26),.04,"8b7f6c",b)
	_lathe(p+b*Vector3(.15,.13,.13),[Vector2(.036,0),Vector2(.036,.12),Vector2(.028,.135),Vector2(0,.135)],10,"7a5a4c",Y,{2:IRON})
	_part("box",p+b*Vector3(.0,.18,s.z*.5+.009),Vector3(.17,.11,.004),PALE,b)


## A light thing that gives way, on its foot. Kinds as in loose_view.gd.
func loose(kind: int) -> void:
	match kind:
		0: _cone(Vector3.ZERO,Basis.IDENTITY)
		1: _carton(Y*.225,Vector3(.62,.45,.55),"8e7862",Basis.IDENTITY)
		2: _carton(Y*.20,Vector3(.52,.40,.46),"9c856b",Basis.IDENTITY)
		3: _opened()
		4:
			_lathe(Vector3.ZERO,[Vector2(0,.003),Vector2(.031,.0),Vector2(.0375,.008),Vector2(.0375,.102),Vector2(.031,.11),Vector2(.029,.106),Vector2(0,.105)],12,BONE,Y,{0:STEEL,1:STEEL,3:STEEL,4:STEEL,5:IRON})
			_lathe(Y*.040,[Vector2(.0379,0),Vector2(.0379,.032)],12,OXIDE)


func _carton(p: Vector3, s: Vector3, ink: String, b: Basis) -> void:
	_part("box",p,s,ink,b)
	_part("box",p+b*Vector3(0,s.y*.5+.001,0),Vector3(s.x*1.004,.005,.07),"b3a283",b)
	for k: float in [-1.,1.]:
		_part("box",p+b*Vector3(k*(s.x*.5+.001),s.y*.5-.05,0),Vector3(.005,.10,.07),"b3a283",b)
		# Crushed corners and a damp foot.
		_part("box",p+b*Vector3(0,-s.y*.5+.035,k*(s.z*.5+.001)),Vector3(s.x,.07,.004),"6d5c4b",b)
	_part("box",p+b*Vector3(s.x*.16,.02,s.z*.5+.002),Vector3(.20,.14,.004),PALE,b)
	for j in 3: _part("box",p+b*Vector3(s.x*.16-.01*j,.055-.03*j,s.z*.5+.005),Vector3(.14-.02*j,.010,.003),DARK,b)
	_part("box",p+b*Vector3(-s.x*.26,-.02,s.z*.5+.002),Vector3(.07,.09,.004),OXIDE,b)


# --- Vending machine --------------------------------------------------------
func _vendor() -> void:
	const SKIN := "7c6058"
	for k: float in [-1.,1.]:
		for f: float in [-.32,.26]: _box(k*.50,.04,f,.09,.08,.09,RUBBER)
	# The shell leaves a hollow for the shelves behind the missing pane.
	_box(0,1.07,-.27,1.18,1.98,.36,SKIN)
	for k: float in [-1.,1.]: _box(k*.555,1.07,.12,.07,1.98,.46,SKIN)
	_box(0,.49,.12,1.05,.82,.46,SKIN)
	_box(0,1.965,.12,1.05,.19,.46,SKIN)
	_box(0,1.385,-.085,1.04,.97,.02,"1a2426")
	_box(.375,1.385,.12,.29,.97,.44,"6a524b")
	_box(-.145,.905,.12,.75,.02,.42,GRIME)
	# Header, trims and rounded corners.
	_box(0,1.965,.358,1.03,.15,.02,PALE)
	_box(-.16,1.965,.371,.52,.055,.008,BLUE)
	_box(.30,1.965,.371,.22,.055,.008,OXIDE)
	for k: float in [-1.,1.]: _tube(k*.575,1.07,.335,.045,1.98,IRON)
	_box(0,2.068,-.05,1.19,.022,.82,GRIME)
	for y: float in [.905,1.86]: _box(-.145,y,.352,.75,.025,.02,IRON)
	for x: float in [-.515,.225]: _box(x,1.385,.352,.025,.96,.02,IRON)
	# Three shelves, half sold out.
	for j in 3:
		var y := 1.0+j*.30
		_box(-.145,y-.012,.09,.72,.018,.34,IRON)
		_box(-.145,y-.005,.265,.72,.045,.012,PALE)
		for i in 6:
			var x := -.445+i*.12
			_box(x,y-.005,.273,.05,.022,.004,[OXIDE,DARK][(i+j)%2])
			if (i*5+j*3)%7<3: continue
			var ink: String = ["9a4a3c","5b7f8b","b58a45","7f8f6a","b9b09c"][(i+j*2)%5]
			for d in 2:
				if d and (i+j)%3==0: continue
				_lathe(Vector3(x,y,.19-d*.13),[Vector2(.030,0),Vector2(.034,.012),Vector2(.034,.105),Vector2(.026,.122),Vector2(0,.122)],8,ink,Y,{2:IRON,3:IRON})
				_box(x,y+.06,.225-d*.13,.03,.04,.004,PALE)
	# Fallen cans and glass left in the frame.
	_lathe(Vector3(-.30,.95,.20),[Vector2(0,0),Vector2(.032,0),Vector2(.034,.11),Vector2(0,.12)],8,"5b7f8b",Vector3(.9,0,.43).normalized())
	for t: Array in [[-.50,.92,-.32,.92,-.49,1.12],[-.28,.92,-.12,.92,-.20,.99],[.21,.92,.08,.92,.205,1.06],[-.50,1.845,-.50,1.62,-.38,1.845],[.21,1.845,.21,1.70,.02,1.845]]:
		for k: float in [-1.,1.]: _quad(Vector3(t[0],t[1],.345+.003*k),Vector3(t[2],t[3],.345+.003*k),Vector3(t[4],t[5],.345+.003*k),Vector3(t[4],t[5],.345+.003*k),Z*k,"6d827e")
	# Money panel: display, keys, slots and coin return.
	_box(.375,1.68,.346,.21,.09,.02,"16201f")
	_box(.345,1.68,.358,.10,.035,.004,"6f7d5c")
	for i in 12: _box(.315+(i%3)*.06,1.555-(i/3)*.05,.347,.042,.034,.018,PALE if i!=7 else GRIME)
	_box(.375,1.30,.347,.17,.10,.02,GRIME)
	_box(.375,1.30,.359,.12,.014,.006,RUBBER)
	_box(.44,1.19,.347,.02,.06,.02,RUBBER)
	_box(.33,1.19,.345,.05,.05,.015,IRON)
	_box(.375,1.04,.346,.13,.10,.016,GRIME)
	_box(.375,1.035,.356,.10,.06,.004,RUBBER)
	# Collection flap in its recess, notices, vents and a dented corner.
	_box(-.12,.52,.352,.72,.26,.012,GRIME)
	_box(-.12,.50,.360,.66,.19,.010,RUBBER)
	_part("box",Vector3(-.12,.555,.372),Vector3(.64,.13,.010),STEEL,Basis(X,-.22))
	_part("box",Vector3(-.30,.77,.354),Vector3(.24,.13,.004),PALE,Basis(Z,-.07))
	for j in 3: _part("box",Vector3(-.31,.80-j*.03,.358),Vector3(.17,.010,.003),DARK,Basis(Z,-.07))
	_part("box",Vector3(.36,.72,.354),Vector3(.13,.17,.004),"b58a45",Basis(Z,.05))
	for i in 7: _box(-.02,.17+i*.028,.354,.80,.010,.006,RUBBER)
	for k: float in [-1.,1.]:
		for i in 8: _box(k*.592,.32+i*.045,-.18,.006,.018,.36,RUBBER)
	for i in 6:
		var x := -.50+i*.2
		var h := .05+.09*absf(sin(i*4.3))
		_quad(Vector3(x-.10,.082,.357),Vector3(x+.10,.082,.357),Vector3(x+.05,.09+h,.357),Vector3(x-.06,.085+h*.6,.357),Z,OXIDE)
	_tube(.47,.60,-.455,.02,1.0,RUBBER)


# --- Waste bins --------------------------------------------------------------
func _bins() -> void:
	for k: float in [-1.,1.]:
		var ink := "4d5a5c" if k>0. else "55766d"
		var x := k*.41
		_taper(Vector3(x,.13,.0),Vector2(.60,.68),Vector2(.73,.84),.98,ink)
		# Ribs, rolled rim and the grip between the wheels.
		for j: float in [-.17,.17]: _part("box",Vector3(x+j,.62,.388),Vector3(.035,.90,.03),ink,Basis(X,.082))
		for s: float in [-1.,1.]:
			for j: float in [-.2,.2]: _part("box",Vector3(x+s*.338,.60,j),Vector3(.022,.86,.05),ink,Basis(Z,-.066*s))
		for s: float in [-1.,1.]:
			_box(x,1.105,s*.425,.79,.05,.035,ink)
			_box(x+s*.378,1.105,0,.035,.05,.85,ink)
		_rod(Vector3(x-.30,1.07,-.475),Vector3(x+.30,1.07,-.475),.032,RUBBER)
		for s: float in [-1.,1.]:
			_box(x+s*.28,1.075,-.45,.03,.05,.06,ink)
			_lathe(Vector3(x+s*.285,.13,-.31),[Vector2(0,-.035),Vector2(.11,-.035),Vector2(.125,-.02),Vector2(.125,.02),Vector2(.11,.035),Vector2(.06,.035),Vector2(.05,.02),Vector2(0,.02)],14,RUBBER,X*s,{5:GRIME,6:IRON})
		_rod(Vector3(x-.27,.13,-.31),Vector3(x+.27,.13,-.31),.025,IRON)
		_box(x,.10,.27,.40,.06,.06,ink)
		_part("box",Vector3(x,.80,.418),Vector3(.30,.20,.006),PALE,Basis(X,.082))
		_part("box",Vector3(x,.84,.425),Vector3(.24,.035,.006),BLUE if k<0. else OXIDE,Basis(X,.082))
		for j in 2: _part("box",Vector3(x-.03,.785-j*.035,.419),Vector3(.17,.012,.006),DARK,Basis(X,.082))
	# One lid is shut, the other rests on what no longer fits.
	_lid(-.41,Basis.IDENTITY,"3d5650")
	_lid(.41,Basis(X,-.27),"394446")
	_soft(Vector3(.33,1.16,.14),Vector3(.40,.22,.42),.10,"2b2f31",Basis(Y,.3))
	_soft(Vector3(.58,1.14,.22),Vector3(.26,.16,.30),.07,"57534a",Basis(Y,-.4))
	_soft(Vector3(.38,1.13,.36),Vector3(.20,.12,.14),.05,"66594a",Basis(Z,.3))


func _lid(x: float, tilt: Basis, ink: String) -> void:
	var hinge := Vector3(x,1.145,-.44)
	_part("box",hinge+tilt*Vector3(0,.022,.445),Vector3(.80,.035,.91),ink,tilt)
	_part("box",hinge+tilt*Vector3(0,.052,.43),Vector3(.62,.03,.66),ink,tilt)
	_part("box",hinge+tilt*Vector3(0,.005,.895),Vector3(.80,.06,.025),ink,tilt)
	for s: float in [-1.,1.]:
		_part("box",hinge+tilt*Vector3(s*.392,.002,.445),Vector3(.02,.06,.90),ink,tilt)
		_part("can",hinge+Vector3(s*.27,.0,-.01),Vector3(.05,.10,.05),RUBBER,Basis(Quaternion(Y,X)))


# --- Hydrant ------------------------------------------------------------------
func _hydrant() -> void:
	const RED := "7c4b41"
	_lathe(Vector3.ZERO,[Vector2(.215,0),Vector2(.215,.045),Vector2(.15,.05),Vector2(.135,.10),Vector2(.125,.14),Vector2(.125,.62),
		Vector2(.17,.63),Vector2(.17,.665),Vector2(.185,.67),Vector2(.185,.70),Vector2(.155,.71),Vector2(.145,.77),Vector2(.105,.84),Vector2(.05,.875),Vector2(0,.88)],18,RED,Y,{0:GRIME,1:GRIME,2:OXIDE,3:OXIDE,8:PALE,9:PALE})
	_part("can",Vector3(0,.90,0),Vector3(.075,.06,.075),GRIME)
	_box(0,.945,0,.045,.05,.045,GRIME)
	for i in 8:
		var a := i*TAU/8.
		_part("can",Vector3(cos(a)*.185,.058,sin(a)*.185),Vector3(.034,.03,.034),IRON)
		if i%2==0: _box(cos(a+.4)*.155,.648,sin(a+.4)*.155,.03,.055,.03,GRIME)
	# Two hose outlets and the larger one to the street, all with caps.
	for out: Array in [[X,.30,.075,.48],[-X,.30,.075,.48],[Z,.235,.095,.42]]:
		var axis: Vector3 = out[0]
		var r: float = out[2]
		var long: float = out[1]
		_lathe(Vector3(0,out[3],0),[Vector2(r*.8,.09),Vector2(r*.8,long-.09),Vector2(r*1.12,long-.085),Vector2(r*1.12,long-.03),Vector2(r*.9,long-.012),Vector2(0,long-.01)],12,RED,axis,{2:GRIME,3:GRIME,4:GRIME})
		_part("box",Vector3(0,out[3],0)+axis*(long+.004),Vector3(.036,.036,.036),IRON)
	# Chain of the front cap.
	var last := Vector3(.055,.33,.15)
	for i in range(1,8):
		var t := i/7.
		var next := Vector3(.055+.13*t,.33-.10*sin(PI*t)+.09*t,.15-.06*t)
		_rod(last,next,.013,IRON)
		last = next
	# Paint has flaked off low down.
	for i in 5:
		var a := i*1.3+.5
		var h := .09+.05*sin(i*3.)
		_box(cos(a)*.121,.20+h*.4,sin(a)*.121,.075,h,.014,OXIDE,Basis(Y,PI*.5-a))
	for i in 6: _box(.2*cos(i*2.4),.006,.22*sin(i*2.4),.05,.012,.03,OXIDE,Basis(Y,i*1.7))


# --- Barrier ------------------------------------------------------------------
# A closed kerb: striped boards on feet and a lamp. Its cones give way, see
# loose_view.gd.
func _barrier() -> void:
	for k: float in [-1.,1.]:
		_box(k*.72,.035,0,.09,.07,.56,GRIME)
		_soft(Vector3(k*.72,.10,.17),Vector3(.30,.10,.20),.04,"5d574a",Basis(Y,.15*k))
		for z: float in [-.022,.022]: _box(k*.72,.55,z,.045,1.0,.012,IRON)
		_box(k*.72,.55,0,.045,1.0,.03,IRON)
	for j in 2:
		var y := .48+j*.40
		var b := Basis(Z,-.05 if j==0 else .012)
		_part("box",Vector3(0,y,.045),Vector3(1.74,.20,.03),PALE,b)
		for i in 6:
			var x := -.72+i*.29
			var c := Vector3(0,y,.062)
			_quad(c+b*Vector3(x-.10,-.098,0),c+b*Vector3(x+.03,-.098,0),c+b*Vector3(x+.13,.098,0),c+b*Vector3(x,.098,0),Z,"8c5a4b")
		for k: float in [-1.,1.]: _part("can",Vector3(k*.72,y,.066),Vector3(.03,.012,.03),GRIME,Basis(Quaternion(Y,Z)))
	_box(-.72,1.09,0,.11,.09,.09,DARK)
	_lathe(Vector3(-.72,1.135,0),[Vector2(.055,0),Vector2(.06,.02),Vector2(.06,.09),Vector2(.035,.125),Vector2(0,.13)],12,"b0793c")
	for i in vertices.size(): vertices[i] += BARRIER_SHIFT


func _cone(p: Vector3, b: Basis) -> void:
	_part("box",p+b*Vector3(0,.018,0),Vector3(.36,.036,.36),RUBBER,b)
	_lathe(p,[Vector2(.135,.036),Vector2(.128,.07),Vector2(.095,.25),Vector2(.073,.37),Vector2(.050,.49),Vector2(.028,.62),Vector2(.018,.625)],14,"8f5a45",b*Y,{2:PALE,4:PALE,5:RUBBER})
