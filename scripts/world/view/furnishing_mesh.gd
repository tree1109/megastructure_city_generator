extends "res://scripts/world/view/detail_mesh.gd"
## Bake a small kit once. Instances share the mesh across rooms, levels and bays.
const F := preload("res://scripts/world/ring/furnishing_plan.gd")
# Beyond roughly twelve metres a pixel covers this much at 1080p.
const FAR_EDGE := .015
const DETAILED := [F.BED,F.SOFA,F.TABLE,F.LOCKER,F.SHELF,F.CARTONS]
static var _models := {}
var stripped := false


static func model(kind: int, missing_part := false) -> ArrayMesh:
	var key := -1-kind if missing_part else kind
	if not _models.has(key):
		var kit := new()
		kit.stripped = missing_part
		_models[key] = kit._build(kind)
	return _models[key]


func _build(kind: int) -> ArrayMesh:
	match kind:
		F.BED,F.SOFA,F.TABLE,F.LOCKER,F.SHELF: _living(kind)
		F.PRESS,F.BENCH,F.RACK,F.PALLET: _works(kind)
		F.SEATS,F.TICKETS,F.KIOSK: _station(kind)
		F.PUMP,F.TANK,F.PIPE_BANK: _water(kind)
		F.TRANSFORMER,F.BOARD,F.SPOOL: _electric(kind)
		_: _waste(kind)
	if stripped or kind not in DETAILED: return _bake()
	var near := indices
	indices = PackedInt32Array()
	_plain(kind)
	var far := indices
	indices = near
	return _bake(far,FAR_EDGE)


func _legs(w: float, h: float, d: float, shift := 0.) -> void:
	for k: float in [-1.,1.]:
		for j: float in [-1.,1.]:
			_box(shift+k*w,h*.5,j*d,.075,h,.075,STEEL)


func _living(kind: int) -> void:
	match kind:
		F.BED: _bed()
		F.SOFA: _sofa()
		F.TABLE: _table()
		F.LOCKER: _locker()
		F.SHELF: _shelf()


func _bed() -> void:
	# Slatted headboard on two posts, low rail at the foot.
	for k: float in [-1.,1.]:
		_box(k*.55,.50,1.06,.075,1.,.075,"6b4c3c")
		_box(k*.55,.24,-1.06,.075,.48,.075,"6b4c3c")
		_box(k*.565,.31,0,.045,.16,2.06,WOOD)
	_box(0,.94,1.06,1.12,.10,.05,"7c5a47")
	for j in 5: _box(-.4+j*.2,.65,1.06,.13,.50,.028,"8a6752")
	_box(0,.36,-1.06,1.06,.15,.04,"7c5a47")
	for j in 9: _box(0,.36,-.92+j*.23,1.09,.025,.10,"a98a6c")
	_soft(Vector3(0,.475,0),Vector3(1.05,.205,2.02),.06,BONE)
	for k: float in [-1.,1.]: _soft(Vector3(k*.527,.475,0),Vector3(.012,.03,1.8),.005,"a99f88")
	_soft(Vector3(.05,.63,.77),Vector3(.72,.15,.40),.07,"e8dfc9",Basis(Y,.09)*Basis(X,-.10))
	if not stripped: _blanket()


# One cloth over the mattress. It hangs down both sides, wrinkles near the
# folds and slides a little to one side as if left in a hurry.
func _blanket() -> void:
	const ACROSS := 18
	const ALONG := 15
	var place := func(u: float, w: float) -> Vector3:
		var s := (u-.5)*1.62+.05*sin(w*4.)+.04
		var half := .535
		var z := lerpf(-1.015,.43,w)+.035*sin(u*6.+.8)*w
		var over := absf(s)-half
		var crease := .011*sin(s*17.+z*6.)*sin(z*9.+1.)+.007*sin(z*23.+s*5.)
		if over<=0.: return Vector3(s,.612+crease-.02*pow(absf(s)/half,8.),z)
		var ripple := .013*sin(z*21.+signf(s))*minf(over*6.,1.)
		return Vector3(signf(s)*(half+.018+ripple),.592-over+crease,z)
	_cloth(place,ACROSS,ALONG,"688b8b","547c7d")
	# The folded-back top edge shows the paler lining.
	var fold := func(u: float, w: float) -> Vector3:
		var c: Vector3 = place.call(u,lerpf(.86,1.,w))
		return c+Vector3(signf(c.x)*.007 if absf(c.x)>.53 else 0.,.012+.026*sin(w*PI),.0)
	_cloth(fold,ACROSS,3,"a3b6ae","8fa69e")


func _cloth(place: Callable, nu: int, nw: int, light: String, dark: String) -> void:
	var start := vertices.size()
	for i in nu+1:
		for j in nw+1:
			var u := i/float(nu)
			var w := j/float(nw)
			var p: Vector3 = place.call(u,w)
			var du: Vector3 = place.call(u+.004,w)-place.call(u-.004,w)
			var dw: Vector3 = place.call(u,w+.004)-place.call(u,w-.004)
			var n := dw.cross(du).normalized()
			vertices.append(p)
			normals.append(n)
			colors.append(Color(dark).lerp(Color(light),smoothstep(.55,1.,n.y)))
	for i in nu:
		for j in nw:
			var a := start+i*(nw+1)+j
			for k in [a,a+nw+1,a+1,a+1,a+nw+1,a+nw+2]: indices.append(k)


func _sofa() -> void:
	_legs(.40,.17,1.02)
	_box(0,.24,0,.92,.17,2.2,"6a5044")
	_soft(Vector3(-.39,.60,0),Vector3(.17,.76,2.26),.06,"8a5545",Basis(Z,.09))
	for k: float in [-1.,1.]:
		_soft(Vector3(.0,.44,k*1.05),Vector3(.94,.50,.19),.06,"8a5545")
		_tube(.01,.68,k*1.05,.21,.92,"935c49",X)
	# The middle seat has given way and its back cushion leans out.
	if stripped: return
	for j in [-1,0,1]:
		var worn := 1. if j==0 else 0.
		_soft(Vector3(.08,.43-worn*.03,j*.625),Vector3(.74,.19,.60),.06,"b57b5a" if j else "a97153",Basis(Z,-.03-worn*.05))
		_soft(Vector3(-.20+worn*.04,.73-worn*.02,j*.625),Vector3(.20,.48,.58),.075,"a56b52" if j else "9b634b",Basis(Z,.18+worn*.07)*Basis(X,worn*.05))
	_soft(Vector3(.05,.66,-.72),Vector3(.13,.38,.38),.06,"7c9791",Basis(Z,.42)*Basis(X,.3))
	_box(.462,.24,.4,.012,.1,.14,"8c6a55")


func _table() -> void:
	for k in 5: _box(-.70+k*.18,.765,0,.174,.045,1.72,["a38265","9a795d","aa8a6c"][k%3])
	for k: float in [-1.,1.]:
		_box(-.34,.695,k*.74,.70,.09,.035,"80624c")
		_box(-.34+k*.34,.695,0,.035,.09,1.46,"80624c")
		for j: float in [-1.,1.]: _box(-.34+k*.34,.37,j*.75,.065,.74,.065,"73563f")
	# A meal that was never cleared away.
	_can(-.42,.796,.36,.25,.014,"d5cdb9")
	_can(-.42,.806,.36,.17,.008,"b9ae97")
	_box(-.24,.795,.37,.012,.008,.19,IRON,Basis(Y,.2))
	_can(-.24,.842,-.18,.085,.105,"5f8784")
	_box(-.24,.842,-.115,.016,.06,.045,"5f8784")
	for k: float in [-1.,1.]:
		_box(-.52,.802,-.48+k*.082,.23,.016,.16,BONE,Basis(Y,.12)*Basis(X,k*.10))
	_box(-.52,.791,-.48,.25,.008,.34,"7a5648",Basis(Y,.12))
	# Two chairs, one pushed back at an angle.
	if stripped: return
	for k: float in [-1.,1.]:
		var turn := Basis(Y,.13 if k>0. else -.04)
		var c := Vector3(.43 if k>0. else .39,0,k*.47)
		_soft(c+Vector3.UP*.455,Vector3(.44,.05,.44),.02,"a07b5e",turn)
		for i: float in [-1.,1.]:
			for j: float in [-1.,1.]:
				var tall := .93 if i>0. else .44
				var foot := c+turn*Vector3(i*.185,tall*.5,j*.185)
				_box(foot.x,foot.y,foot.z,.038,tall,.038,"80624c",turn)
			var rail := c+turn*Vector3(0,.20,i*.185)
			_box(rail.x,rail.y,rail.z,.36,.025,.022,"73563f",turn)
		for i in 3:
			var slat := c+turn*Vector3(.188,.60+i*.125,0)
			_box(slat.x,slat.y,slat.z,.018,.075,.36,"987458",turn)


func _locker() -> void:
	_box(0,.05,0,.60,.10,1.22,DARK)
	_box(-.02,1.08,0,.60,1.96,1.27,STEEL)
	_box(0,2.075,0,.67,.03,1.30,"56666a")
	if stripped:
		_box(.28,1.08,0,.06,1.89,1.19,DARK)
		_box(.30,1.08,0,.07,.07,1.23,STEEL)
		return
	for k: float in [-1.,1.]:
		_box(.295,1.08,k*.313,.035,1.91,.60,"6f7f7a")
		_box(.316,1.40,k*.313,.016,1.18,.52,"80918a")
		_box(.316,.46,k*.313,.016,.60,.52,"80918a")
		for j in 5: _box(.327,1.70+j*.045,k*.313,.010,.017,.34,DARK)
		for j in 3: _box(.327,.26+j*.045,k*.313,.010,.017,.34,DARK)
		for y in [.35,1.08,1.80]: _can(.318,y,k*.612,.026,.10,"4c5a5d")
		_box(.330,1.03,k*.075,.012,.19,.055,"3d494d")
		_box(.345,1.03,k*.075,.018,.13,.022,"b0b9b2")
	_box(.328,1.52,.30,.006,.11,.16,BONE,Basis(X,.05))
	_box(.328,.70,-.38,.006,.09,.12,"b5834f",Basis(X,-.12))


# Silhouette and colour blocks for rooms seen through a doorway or a window.
func _plain(kind: int) -> void:
	match kind:
		F.BED:
			for k: float in [-1.,1.]:
				_box(0,.25,k*1.06,1.17,.42,.07,"6b4c3c")
			_box(0,.72,1.06,1.17,.54,.05,"7c5a47")
			_box(0,.46,0,1.10,.24,2.04,BONE)
			_box(0,.64,.77,.72,.13,.38,"e8dfc9")
			_box(0,.50,-.36,1.13,.23,1.34,"5f8384")
			_box(0,.51,.33,1.14,.24,.17,"9cb0a7")
		F.SOFA:
			_legs(.4,.22,1.)
			_box(0,.29,0,.96,.25,2.28,"725849")
			_box(-.36,.67,0,.22,.67,2.28,"935c49",Basis(Z,.09))
			for j in [-1,0,1]:
				_box(.08,.49,j*.66,.72,.19,.64,"bb805d")
				_box(-.19,.77,j*.66,.21,.49,.64,"a96e54",Basis(Z,.18))
			for k: float in [-1.,1.]: _box(0,.57,k*1.07,.96,.36,.16,"935c49")
		F.TABLE:
			_legs(.31,.71,.72,-.34)
			_box(-.34,.75,0,.88,.09,1.72,WOOD)
			_box(-.35,.83,.35,.4,.065,.29,BONE,Basis(Y,.18))
			_tube(-.24,.875,-.28,.14,.16,"b4c5c3")
			for k: float in [-1.,1.]:
				_box(.46,.46,k*.49,.58,.09,.54,WOOD)
				_box(.71,.73,k*.49,.08,.47,.54,"88664e")
				for j: float in [-1.,1.]: _box(.46,.21,k*.49+j*.21,.49,.42,.055,STEEL)
		F.LOCKER:
			_box(0,1.04,0,.63,2.08,1.27,STEEL)
			for k: float in [-1.,1.]: _box(.318,1.08,k*.313,.02,1.86,.55,"7c8d86")
		F.SHELF:
			_box(-.235,.93,0,.03,1.84,1.5,"6a4e3d")
			for k: float in [-1.,1.]: _box(0,.93,k*.745,.50,1.86,.05,WOOD)
			for j in 5: _box(0,.05+j*.45,0,.50,.045,1.45,WOOD)
			_box(.06,1.55,-.47,.20,.25,.44,"76684f")
			_box(.06,1.49,.42,.21,.13,.28,"75735f")
			_box(.07,1.06,-.35,.11,.19,.62,"b0a68a")
			_box(.07,1.04,.36,.12,.12,.32,"9a8a62")
			_box(.02,.65,-.42,.36,.24,.45,"9a805a")
			_box(.02,.64,.32,.36,.21,.45,"8d8f7c")
			_box(.02,.22,-.38,.42,.29,.54,"98795a")
			_box(.03,.22,.24,.20,.29,.30,"5d7a6d")
		F.CARTONS:
			_box(-.15,.21,.11,.53,.42,.58,"a8885e")
			_box(.25,.13,-.18,.35,.26,.43,"8b6a50",Basis(Y,-.21))


func _shelf() -> void:
	_box(-.235,.93,0,.03,1.84,1.5,"6a4e3d")
	for k: float in [-1.,1.]: _box(0,.93,k*.745,.50,1.86,.05,WOOD)
	for j in 5:
		if stripped and j==3: continue
		_box(0,.05+j*.45,0,.50,.04,1.45,WOOD)
		_box(.245,.05+j*.45,0,.018,.055,1.45,"8a6b52")
	if stripped: return
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# Books, some fallen over.
	var z := -.68
	for i in 9:
		var thick := rng.randf_range(.03,.058)
		var tall := rng.randf_range(.22,.31)
		var deep := rng.randf_range(.17,.22)
		var ink: String = ["7a5648","56706f","a08a5c","4d5b66","8d6a58"][i%5]
		_box(.06,1.42+tall*.5,z+thick*.5,deep,tall,thick,ink)
		_box(.06+deep*.5+.001,1.42+tall*.72,z+thick*.5,.003,.02,thick*.8,BONE)
		z += thick+.003
	_box(.05,1.42+.115,z+.095,.2,.25,.04,"8f4f3d",Basis(X,.62))
	for i in 3: _box(.06,1.44+i*.043,.42,.21,.04,.30-.03*i,["50666a","a99467","75503f"][i],Basis(Y,.12*i-.1))
	# Jars and tins.
	for i in 5:
		var at := -.62+i*.135
		var high := .16+.03*(i%3)
		_can(.07,.97+high*.5,at,.105,high,["8aa39a","b9a67d","8f6a4b"][i%3])
		_can(.07,.97+high+.012,at,.092,.028,IRON if i%2 else "a9553c")
		_can(.07,.97+high*.45,at,.108,high*.4,"ddd0ae")
	for i in 3: _can(.05+.05*(i%2),.97+.05,.24+i*.125,.10,.10,[RUST,"8e9a97","b38a48"][i])
	_can(.06,.97+.155,.30,.10,.10,"8e9a97")
	# A basket with rolled cloth, then folded blankets.
	for i in 5: _soft(Vector3(.02,.545+i*.034,-.42),Vector3(.36,.036,.44+.012*(i%2)),.012,"a58458" if i%2 else "8f7049")
	for i in 3: _can(.02,.74,-.55+i*.13,.12,.28,["8b9f97","c6b796","7f5c4b"][i],X)
	for i in 4: _soft(Vector3(.02,.55+i*.055,.32),Vector3(.36,.056,.46-.02*(i%2)),.025,["62807f","cbbd9f","7f6456","8b9f97"][i])
	# Heavy goods on the bottom: a crate and a canister.
	for i in 3: _box(.23,.125+i*.095,-.38,.02,.08,.52,"a5865f")
	for k: float in [-1.,1.]:
		_box(.03,.22,-.38+k*.25,.40,.28,.02,"8f724f")
		_box(.243,.22,-.38+k*.22,.012,.29,.04,"725a40")
	_box(.02,.10,-.38,.38,.03,.5,"8f724f")
	_box(.02,.23,-.38,.36,.24,.47,"6d5f50")
	_soft(Vector3(.03,.215,.24),Vector3(.20,.29,.30),.03,"5d7a6d")
	_can(.03,.375,.16,.05,.04,DARK)
	_box(.03,.385,.29,.03,.02,.14,"4b6459")
	_soft(Vector3(.02,.15,.57),Vector3(.30,.17,.24),.06,"b7a27a")


func _works(kind: int) -> void:
	match kind:
		F.PRESS:
			_box(0,.15,0,2.28,.3,3.1,STEEL)
			_box(-.27,.64,0,1.53,.71,2.86,"527273")
			for k: float in [-1.,1.]:
				_box(-.62,1.83,k*1.18,.73,2.94,.55,GREEN)
				_tube(.38,1.94,k*1.13,.21,1.87,IRON)
				_box(.84,1.23,k*1.26,.4,.83,.42,OCHRE)
			_box(-.07,2.97,0,1.81,.75,2.97,"4c7979")
			if stripped: return
			_tube(.04,2.4,0,.79,.51,STEEL)
			_box(.07,2.1,0,1.41,.3,1.95,OCHRE)
			_box(.07,1.,0,1.89,.16,2.56,IRON)
			_box(.11,1.18,0,1.12,.21,1.42,DARK)
			for i in 9: _box(.78,2.1,-.85+i*.21,.018,.29,.085,DARK,Basis(X,-.43))
			_box(.5,1.66,-1.29,.43,.59,.47,STEEL)
			_box(.725,1.76,-1.29,.03,.21,.33,"92b6ac")
			_tube(.74,1.52,-1.29,.13,.045,"d55335",X)
		F.BENCH:
			_legs(.39,.89,1.12)
			_box(0,.9,0,.96,.11,2.44,WOOD)
			_box(-.44,1.24,0,.07,.7,2.4,STEEL)
			for j in 7: _box(-.39,1.32,j*.22-.96,.07,.28+.053*(j%3),.072,IRON)
			_box(0,.59,.68,.8,.51,.96,RUST)
			for j in 3: _box(.42,.43+.16*j,.68,.04,.04,.58,DARK)
			if stripped: return
			_box(.1,1.1,.62,.64,.28,.58,"ab603d")
			_box(.1,1.24,.62,.66,.04,.61,OCHRE)
		F.RACK:
			_legs(.6,3.12,1.58)
			for j in 4:
				_box(0,.09+j*.99,0,1.33,.15,3.32,"b46a40")
				if stripped: continue
				if j==3: break
				for i in 3:
					if i==1 and j==2: continue
					var z := i-1.
					_box(0,.52+j*.99,z,1.07,.69,.88,[WOOD,IRON,"bda578"][(j+i)%3])
					_box(0,.52+j*.99,z,1.09,.71,.066,STEEL)
		F.PALLET:
			for i in [-1,0,1]: _box(.58*i,.08,0,.18,.16,1.62,WOOD)
			for i in 7: _box(0,.19,i*.245-.735,1.38,.07,.2,"c8a877")
			_box(0,.67,0,1.25,.89,1.43,"997753")
			if stripped: return
			for k: float in [-1.,1.]:
				_box(0,.67,k*.51,1.27,.92,.066,DARK)
				_box(.636,.69,k*.36,.02,.2,.24,BONE)


func _station(kind: int) -> void:
	match kind:
		F.SEATS:
			_box(0,.36,0,.15,.12,2.5,STEEL)
			for k: float in [-1.,1.]:
				_box(0,.18,k*.88,.12,.36,.15,IRON)
				_box(0,.05,k*.88,.74,.1,.15,STEEL)
			for j in [-1,0,1]:
				if stripped and j==0: continue
				var c := BLUE if j else "b38b58"
				_box(.05,.48,j*.82,.68,.13,.75,c)
				_box(-.31,.79,j*.82,.12,.62,.75,c,Basis(Z,.19))
				_box(0,.65,j*.82+.38,.52,.07,.055,IRON)
		F.TICKETS:
			_box(-.06,1.08,0,.85,2.16,1.58,"374e61")
			_box(-.02,2.18,0,.91,.22,1.61,OCHRE)
			if stripped: return
			for k: float in [-1.,1.]:
				_box(.37,1.47,k*.387,.07,.65,.67,IRON)
				_box(.418,1.49,k*.387,.042,.48,.56,DARK)
				_box(.41,1.,k*.387,.15,.16,.67,"b2bbae")
				_box(.37,.71,k*.387,.042,.1,.39,DARK)
		F.KIOSK:
			_box(0,.51,0,1.47,1.02,3.07,BLUE)
			_box(0,1.04,0,1.65,.1,3.19,BONE)
			for k: float in [-1.,1.]: _box(.5,1.78,k*1.48,.095,1.48,.09,STEEL)
			_box(0,2.47,0,1.63,.4,3.15,STEEL)
			_box(.82,2.33,0,.016,.07,3.15,OCHRE)
			for j in 7: _box(.82,2.51,.27*j-.84,.019,.13,.19,BONE)
			if not stripped: _box(.14,1.28,.47,.31,.37,.58,DARK,Basis(Z,.15))


func _valve(x: float,y: float,z: float) -> void:
	_tube(x-.1,y,z,.086,.24,IRON,X)
	_part("ring",Vector3(x,y,z),Vector3.ONE*.46,"c65135",Basis(Z,PI*.5))
	for i in 3: _box(x,y,z,.045,.046,.42,"be4d2d",Basis(X,PI*i/3.))


func _water(kind: int) -> void:
	match kind:
		F.PUMP:
			_box(0,.18,0,2.06,.36,3.41,IRON)
			_box(-.18,.43,0,1.22,.19,3.22,STEEL)
			if not stripped:
				_tube(-.19,1.,-.72,.89,1.54,GREEN,Z)
				for i in 6: _tube(-.19,1.,-1.21+i*.19,.99,.07,"417272",Z)
			_tube(-.19,1.,.26,.37,.49,IRON,Z)
			_tube(-.19,1.,.91,1.38,.91,BLUE,Z)
			_tube(-.19,1.,1.47,.64,.44,STEEL,Z)
			_tube(-.19,1.89,.95,.46,.9,GREEN)
			_tube(-.19,2.28,.95,.72,.12,IRON)
			_tube(.57,1.,.91,.36,.49,IRON,X)
			_valve(.88,1.,.91)
		F.TANK:
			_tube(0,.17,0,1.9,.34,STEEL)
			_tube(0,1.46,0,1.71,2.62,"719c9e")
			for h in [.43,1.92,2.64]: _tube(0,h,0,1.8,.12,STEEL)
			if stripped: return
			_tube(0,2.98,0,.74,.38,IRON)
			_tube(.9,1.41,0,.085,1.69,"e3d9bd")
			for j in 9: _box(.92,.67+j*.186,.14,.047,.024,.12,DARK)
		F.PIPE_BANK:
			for j in [-1,0,1]:
				_tube(-.12,1.46,j*1.12,.46,2.92,BLUE if j else RUST)
				for h in [.28,1.01,1.59,2.63]:
					_tube(-.12,h,j*1.12,.64,.085,IRON)
				_tube(.13,1.3,j*1.12,.32,.38,STEEL,X)
				if not stripped or j!=0: _valve(.43,1.3,j*1.12)
			_tube(-.12,2.34,0,.42,3.44,STEEL,Z)


func _electric(kind: int) -> void:
	match kind:
		F.TRANSFORMER:
			_box(0,.17,0,2.29,.34,3.39,STEEL)
			_box(0,1.24,0,1.51,1.84,3.05,"697975")
			_box(0,2.19,0,1.72,.17,3.2,IRON)
			for i in 15: _box(0,1.28,i*.185-1.295,2.08,1.42,.077,"475958")
			if stripped: return
			for j in [-1,0,1]:
				_tube(.12,2.72,j*.96,.18,.91,RUST)
				for i in 5: _tube(.12,2.43+i*.142,j*.96,.38,.065,"bb855b")
				_tube(.12,3.15,j*.96,.16,.16,BONE)
		F.BOARD:
			_box(-.07,1.21,0,.96,2.42,2.26,STEEL)
			for j in [-1,0,1]:
				var z: float = j*.74
				if stripped and j==0:
					_box(.42,1.22,z,.08,2.2,.7,DARK)
					continue
				_box(.42,1.22,z,.11,2.2,.7,IRON)
				_box(.48,1.69,z,.04,.54,.57,DARK)
				_box(.51,1.76,z,.04,.25,.37,BONE)
				_box(.54,1.76,z,.03,.19,.025,DARK,Basis(X,.61))
				_box(.495,1.19,z,.05,.12,.5,OCHRE)
				for i in 4: _box(.48,.35+i*.09,z,.04,.035,.52,STEEL)
		F.SPOOL:
			_tube(0,.59,0,.32 if stripped else .87,.92,"864f36",Z)
			for k: float in [-1.,1.]:
				_tube(0,.59,k*.51,1.18,.11,WOOD,Z)
				_tube(0,.59,k*.58,.29,.07,DARK,Z)
			if stripped: return
			for i in 8: _tube(0,.59,-.39+i*.11,.92,.047,"4b3a33",Z)


func _waste(kind: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = kind+841
	match kind:
		F.RUBBLE:
			for i in 11:
				var h := rng.randf_range(.05,.22)
				_box(rng.randf_range(-.33,.33),h*.491+.0302,rng.randf_range(-.34,.34),
					.32,h,.21,[IRON,"8b8173","635e55"][i%3],Basis(Y,rng.randf()*PI)*Basis(Z,.19))
		F.PAPER:
			for i in 6:
				_box(rng.randf_range(-.21,.21),.008+i*.005,rng.randf_range(-.29,.29),
					.21,.009,.29,BONE if i%2 else "a49171",Basis(Y,rng.randf()*PI))
		F.SCRAP:
			for j in [-1,0,1]:
				_box(.21*j,.074,.05*j,.13,.14,.99,RUST if j else IRON,Basis(Y,.18*j))
			_box(0,.18,0,.91,.083,.29,STEEL,Basis(Y,-.23)*Basis(Z,.16))
		F.CARTONS:
			# One still taped shut, one opened and emptied in a hurry.
			_box(-.15,.205,.11,.52,.41,.57,"a8885e")
			_box(-.15,.411,.11,.525,.006,.085,"cdb283")
			for k: float in [-1.,1.]: _box(-.15+k*.261,.35,.11,.005,.12,.085,"cdb283")
			_box(.112,.22,.20,.005,.12,.17,BONE)
			var b := Basis(Y,-.21)
			var c := Vector3(.25,0,-.18)
			for part in [[Vector3(0,.012,0),Vector3(.33,.02,.41)],[Vector3(.16,.13,0),Vector3(.014,.25,.42)],
				[Vector3(-.16,.13,0),Vector3(.014,.25,.42)],[Vector3(0,.13,.203),Vector3(.33,.25,.014)],[Vector3(0,.13,-.203),Vector3(.33,.25,.014)]]:
				_part("box",c+b*part[0],part[1],"8b6a50",b)
			_part("box",c+b*Vector3(0,.215,-.222),Vector3(.31,.080,.008),"9c7a5d",b*Basis(X,-.35))
			_part("box",c+b*Vector3(-.145,.30,0),Vector3(.008,.10,.40),"9c7a5d",b*Basis(Z,-.30))
			_soft(c+Vector3(.02,.07,.03),Vector3(.24,.10,.28),.04,"b9b09a",b)
