extends RefCounted
## One merged mesh per kind of tree, a unit high with its foot at the origin.
## A forest bay therefore draws each kind once, whatever its density.
const Flora := preload("res://scripts/world/ring/flora.gd")
const FOOT := .06 # Trunk below ground on slopes, relative to the height.
static var _meshes := {}
static var _materials: Array[ShaderMaterial] = []
var points := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var habit: int


## Used by the distant and shadow meshes.
static func material() -> ShaderMaterial:
	return materials()[0]


## Fades between the fine and the close mesh of every tree.
static func swap_material() -> ShaderMaterial:
	return materials()[1]


## Light and weather have to reach all of these.
static func materials() -> Array[ShaderMaterial]:
	if _materials.is_empty():
		for shader: Shader in [preload("res://shaders/world/tree.gdshader"),preload("res://shaders/world/tree_swap.gdshader")]:
			var made := ShaderMaterial.new()
			made.shader = shader
			_materials.append(made)
	return _materials


## Trees next to the walker, with sprays of leaves on every mass of the crown.
static func close(kind: int) -> ArrayMesh:
	var key := -1-kind
	if not _meshes.has(key): _meshes[key] = load("res://scripts/world/view/flora_mesh.gd").new()._build(kind,true,true)
	return _meshes[key]


static func of(kind: int, fine: bool) -> ArrayMesh:
	var key := kind*2+int(fine)
	if not _meshes.has(key): _meshes[key] = load("res://scripts/world/view/flora_mesh.gd").new()._build(kind,fine)
	return _meshes[key]


# Thickness of the trunk at chest height, relative to the height.
static func girth(kind: int) -> float:
	return [.045,.026,.034,.03,.05,.045,.1][kind]


func _build(kind: int, fine: bool, near := false) -> ArrayMesh:
	habit = Flora.HABIT[kind]
	var leaf: Color = Flora.LEAF[kind]
	var bark := Color(Flora.BARK[kind],0.)
	if near: match kind:
		Flora.CONIFER: _spruce(leaf,bark)
		Flora.EMERGENT: _kapok(leaf,bark)
		Flora.UNDERSTORY: _palm(leaf,bark)
		Flora.UMBRELLA: _acacia(leaf,bark)
		Flora.BROADLEAF: _oak(leaf,bark)
		Flora.DRYLEAF: _teak(leaf,bark)
		Flora.BAMBOO: _culms(leaf,bark)
	else: match kind:
		Flora.CONIFER: _conifer(leaf,bark,fine)
		Flora.EMERGENT: _emergent(leaf,bark,fine)
		Flora.UNDERSTORY: _understory(leaf,bark,fine)
		Flora.UMBRELLA: _umbrella(leaf,bark,fine)
		Flora.BROADLEAF: _broadleaf(leaf,bark,fine,1.)
		Flora.DRYLEAF: _broadleaf(leaf,bark,fine,.82)
		Flora.BAMBOO: _bamboo(leaf,bark,fine)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	# UV carries the seasonal habit and the distant brightness of the leaves.
	# Round crowns show less of their dark rims here, conifers more.
	var gain: float = Flora.GAIN[kind]*(1.2 if kind==Flora.CONIFER else .84)
	var habits := PackedVector2Array()
	for c in colors: habits.append(Vector2(habit,gain) if c.a>.5 else Vector2(0,1))
	arrays[Mesh.ARRAY_TEX_UV] = habits
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


# A short trunk under a round crown of overlapping masses.
func _broadleaf(leaf: Color, bark: Color, fine: bool, wide: float) -> void:
	_limb(Vector3(0,-FOOT,0),Vector3(.01,.55,0),.026,.014,6 if fine else 3,bark)
	if not fine:
		_blob(Vector3.UP*.7,Vector3(.40*wide,.30,.40*wide),6,4,leaf,3)
		return
	_blob(Vector3.UP*.74,Vector3(.27*wide,.25,.27*wide),8,4,leaf.lightened(.05),1)
	for i in 6:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6.+.2)
		var size := .19+.03*sin(i*2.6)
		_limb(Vector3(.008,.38,0),out*.2*wide+Vector3.UP*.58,.010,.005,3,bark)
		_blob(out*.25*wide+Vector3.UP*(.62+.075*sin(i*2.1)),Vector3(size*wide,size*.86,size*wide),7,4,leaf.lightened(.05*sin(i*1.7)),i)


# A spreading clump of culms with drooping plumes.
func _bamboo(leaf: Color, bark: Color, fine: bool) -> void:
	for i in (11 if fine else 4):
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
		var lean := .06+.017*i
		var h := .96-.028*i
		var foot := out*(.012+.006*i)
		var knee := out*lean+Vector3.UP*h*.68
		var tip := out*(lean*2.5)+Vector3.UP*h
		_limb(foot-Vector3.UP*FOOT,knee,.006,.005,4 if fine else 3,bark)
		_limb(knee,tip,.005,.002,3,bark)
		for j in (5 if fine else 2):
			var t := j/(4. if fine else 1.)
			var at := knee.lerp(tip,t)
			var way := out.rotated(Vector3.UP,j*2.1)
			var span := .15 if fine else .24
			var across := way.cross(Vector3.UP)*span*.38
			_leaf([at,at+way*span*.55-across+Vector3.UP*.03,at+way*span*.55+across+Vector3.UP*.03,at+way*span-Vector3.UP*.06],leaf.lightened(.03*j))


# Drooping tiers with a notched hem, narrow enough for a dense stand.
func _conifer(leaf: Color, bark: Color, fine: bool) -> void:
	_limb(Vector3(0,-FOOT,0),Vector3(0,.5 if fine else .3,0),.017,.009,6 if fine else 3,bark)
	var tiers := 7 if fine else 3
	for i in tiers:
		var t := float(i)/tiers
		var low := lerpf(.13,.84,t)
		var high := minf(1.,low+(.27 if fine else .46)*(1.-t*.4))
		if i==tiers-1: high = 1.
		_tier(low,high,.155*pow(1.-t,.8)+.022,9 if fine else 5,i*1.3,leaf.darkened(.22*(1.-t)))


func _tier(low: float, high: float, radius: float, sides: int, turn: float, ink: Color) -> void:
	var top := points.size()
	points.append(Vector3(0,high,0))
	normals.append(Vector3.UP)
	colors.append(ink.lightened(.05))
	for i in sides*2:
		var a := turn+PI*i/sides
		var notch := 1. if i%2==0 else .72
		var out := Vector3(cos(a),0,sin(a))
		points.append(out*radius*notch+Vector3.UP*(low+(.0 if i%2==0 else .02)))
		normals.append((out+Vector3.UP*.75).normalized())
		colors.append(ink if i%2==0 else ink.darkened(.3))
		indices.append_array(PackedInt32Array([top,top+1+i,top+1+(i+1)%(sides*2)]))


# A bare column on buttress roots carries a broad, broken crown.
func _emergent(leaf: Color, bark: Color, fine: bool) -> void:
	_limb(Vector3(0,-FOOT,0),Vector3(.012,.74,0),.02,.012,7 if fine else 4,bark)
	if fine:
		for i in 5:
			var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/5.+.3)
			_fin(out*.085-Vector3.UP*FOOT,out*.012+Vector3.UP*.13,bark)
			var tip := out*.17+Vector3.UP*(.80+.03*sin(i*2.4))
			_limb(Vector3(.01,.62,0),tip,.009,.004,4,bark)
	for i in (7 if fine else 3):
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*(TAU/6. if fine else TAU/3.))
		var top := i==6 or (not fine and i==0)
		var at := Vector3.UP*.9 if top else out*.19+Vector3.UP*(.80+.045*sin(i*2.7))
		var size := Vector3(.17,.095,.17)*(1.+.16*sin(i*4.1)) if fine else Vector3(.25,.12,.25)
		_blob(at,size,8 if fine else 5,4 if fine else 3,leaf.lightened(.09*maxf(0.,sin(i*2.7))),i)


func _understory(leaf: Color, bark: Color, fine: bool) -> void:
	_limb(Vector3(0,-FOOT*2.,0),Vector3(0,.7,0),.018,.01,5 if fine else 3,bark)
	if not fine:
		_blob(Vector3.UP*.72,Vector3(.27,.27,.27),5,3,leaf,2)
		return
	# Large leaves radiate from a short trunk.
	for i in 14:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
		var h := .48+.036*i
		var span := .34-.012*i
		var root := Vector3.UP*h
		var knee := out*span*.55+Vector3.UP*(h+.11)
		var tip := out*span+Vector3.UP*(h-.02)
		var across := out.cross(Vector3.UP)*.07
		_leaf([root,knee-across,knee+across,tip],leaf.lightened(.012*i))


# Forked stem below a thin, wide, layered canopy.
func _umbrella(leaf: Color, bark: Color, fine: bool) -> void:
	var fork := Vector3(.02,.34,0)
	_limb(Vector3(0,-FOOT,0),fork,.03,.022,6 if fine else 4,bark)
	for i in (5 if fine else 3):
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/(5. if fine else 3.)+.4)
		var tip := out*(.34+.07*sin(i*2.1))+Vector3.UP*(.83+.05*sin(i*3.7))
		_limb(fork,tip,.016,.006,4 if fine else 3,bark)
		_blob(tip+Vector3.UP*.035,Vector3(.31,.062,.29) if fine else Vector3(.37,.075,.37),9 if fine else 6,3,leaf.lightened(.05*sin(i*2.)),i)
	_blob(Vector3.UP*.94,Vector3(.34,.06,.33),9 if fine else 6,3,leaf.lightened(.06),7)


static func _dice(i: int, salt: int) -> float:
	return fposmod(sin(i*12.9898+salt*78.233)*43758.5453,1.)


# A limb in bends, thinner towards its end.
func _bough(path: Array, r0: float, r1: float, sides: int, ink: Color) -> void:
	for i in path.size()-1:
		var n := path.size()-1.
		_limb(path[i],path[i+1],lerpf(r0,r1,i/n),lerpf(r0,r1,(i+1)/n),sides,ink)


# Roots that swell out of the ground round a trunk.
func _roots(count: int, reach: float, high: float, ink: Color) -> void:
	for i in count:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/count+.5*_dice(i,3))
		_limb(out*reach*(.8+.4*_dice(i,4))-Vector3.UP*FOOT*.5,out*.006+Vector3.UP*high,.004,.013,4,ink)


# Leaves over a dark core. Every spray is a folded kite whose shading follows
# the mass it grows from, so the crown stays round while its rim breaks up.
func _foliage(at: Vector3, size: Vector3, count: int, span: float, ink: Color, salt: int) -> void:
	# Shelves show their underside, so leaves have to hang clear of the core.
	var shelf := size.y<size.x*.6
	_blob(at,size*(Vector3(.76,.5,.76) if shelf else Vector3.ONE*.84),7,4,ink.darkened(.24),salt)
	for i in count:
		var y := 1.-2.*(i+.5)/count
		if y<(-.97 if shelf else -.8): continue
		var a := i*2.39996+salt
		var flat := sqrt(1.-y*y)
		var unit := Vector3(cos(a)*flat,y,sin(a)*flat)
		var swell := .86+.24*_dice(i,salt)
		var root := at+unit*size*swell*.80
		var turn := Vector3.UP.cross(unit)
		turn = (turn if turn.length()>.05 else Vector3.RIGHT).normalized().rotated(unit,TAU*_dice(i,salt+9))
		var way := (turn+unit*(.55+.5*_dice(i,salt+5))+Vector3.DOWN*.35).normalized()
		var long := span*(.75+.6*_dice(i,salt+2))
		var across := way.cross(unit).normalized()*long*.29
		var shine := (unit+Vector3.UP*.4).normalized()
		var tint := ink.darkened(.22*clampf(.2-y,0.,1.)).lightened(.16*_dice(i,salt+7)*clampf(.4+y,0.,1.))
		_kite(root,way,across,unit,long,shine,tint)


func _kite(root: Vector3, way: Vector3, across: Vector3, lift: Vector3, long: float, shine: Vector3, ink: Color) -> void:
	var start := points.size()
	var belly := root+way*long*.45+lift*long*.12
	points.append_array(PackedVector3Array([root,belly-across,belly+across,root+way*long]))
	for j in 4:
		normals.append(shine)
		colors.append(ink.darkened(.12) if j==0 else ink)
	indices.append_array(PackedInt32Array([start,start+1,start+3,start,start+3,start+2]))


# Broadleaf: a bent trunk on roots that divides into boughs, each with its mass.
func _oak(leaf: Color, bark: Color) -> void:
	_roots(6,.052,.055,bark)
	var fork := Vector3(.018,.36,.008)
	_bough([Vector3(0,-FOOT,0),Vector3(-.006,.12,.004),Vector3(.008,.25,-.004),fork],.027,.019,8,bark)
	_bough([fork,Vector3(.004,.52,.012),Vector3(-.01,.72,0)],.016,.006,6,bark)
	_foliage(Vector3(-.005,.83,0),Vector3(.21,.16,.21),120,.066,leaf.lightened(.07),1)
	_foliage(Vector3(.0,.66,0),Vector3(.20,.17,.20),64,.064,leaf.darkened(.10),2)
	for i in 7:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/7.+.35*_dice(i,1))
		var reach := .235+.05*_dice(i,2)
		var high := .54+.16*_dice(i,5)
		var tip := out*reach+Vector3.UP*high
		_bough([fork-Vector3.UP*.05*_dice(i,6),fork.lerp(tip,.5)+Vector3.UP*.02,tip],.0105,.004,5,bark)
		var wide := .135+.035*_dice(i,3)
		_foliage(tip+Vector3.UP*.02,Vector3(wide,wide*.78,wide),84,.060,leaf.lightened(.08*(_dice(i,8)-.3)),i+3)
	# Bare twigs that lost their leaves below the crown.
	for i in 3:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.2+1.)
		var knee := out*.05+Vector3.UP*(.30+.03*i)
		_bough([Vector3.UP*(.24+.03*i),knee,knee+out*.05+Vector3.UP*.012],.005,.0015,3,bark)


# Spruce: whorls of hanging boughs round a trunk that shows between them.
func _spruce(leaf: Color, bark: Color) -> void:
	_roots(5,.036,.035,bark)
	_bough([Vector3(0,-FOOT,0),Vector3(.002,.3,0),Vector3(-.002,.65,0),Vector3(0,.985,0)],.017,.002,7,bark)
	# Keeps the sky from showing through the middle.
	for i in 5:
		var low := .20+.155*i
		_tier(low,minf(low+.27,.99),.108*(1.-i/5.3),7,i*1.1,leaf.darkened(.16))
	var whorls := 23
	for i in whorls:
		var t := float(i)/(whorls-1)
		var y := lerpf(.20,.95,pow(t,.92))
		var reach := .172*pow(1.-t,.82)+.014
		var boughs := 9 if t<.6 else 7 if t<.85 else 5
		for j in boughs:
			var id := i*11+j
			if t<.12 and _dice(id,4)<.35:
				# Dead wood near the ground.
				var bare := Vector3.RIGHT.rotated(Vector3.UP,j*TAU/boughs+i)
				_limb(Vector3.UP*y,bare*reach*.7+Vector3.UP*(y-.01),.0028,.0008,3,bark)
				continue
			var out := Vector3.RIGHT.rotated(Vector3.UP,(j+.5*(i%2))*TAU/boughs+.4*_dice(id,1))
			var far := reach*(.82+.32*_dice(id,2))
			var root := Vector3.UP*(y+.012)
			var mid := out*far*.55+Vector3.UP*(y-far*.20)
			var tip := out*far+Vector3.UP*(y-far*(.50+.22*_dice(id,3)))
			var across := out.cross(Vector3.UP)*far*(.21+.05*_dice(id,5))
			var ink := leaf.darkened(.20*(1.-t)).lightened(.10*_dice(id,6))
			_branch(root,mid,tip,across,out,ink)


# One bough: a ridge with needles hanging to both sides and a forked end.
func _branch(root: Vector3, mid: Vector3, tip: Vector3, across: Vector3, out: Vector3, ink: Color) -> void:
	var start := points.size()
	var sag := Vector3.UP*across.length()*.62
	points.append_array(PackedVector3Array([root,mid,tip,
		mid-across-sag+out*across.length()*.4,mid+across-sag+out*across.length()*.4,
		root.lerp(mid,.35)-across*.55-sag*.8,root.lerp(mid,.35)+across*.55-sag*.8]))
	for j in 7:
		normals.append((out*.8+Vector3.UP).normalized())
		colors.append(ink.lightened(.05) if j<3 else ink.darkened(.15))
	for k: int in [0,1,5,1,3,5,1,2,3,0,6,1,1,6,4,1,4,2]: indices.append(start+k)


# Rainforest middle storey: long, arching, torn leaves all along the upper stem.
func _palm(leaf: Color, bark: Color) -> void:
	_roots(7,.045,.05,bark)
	var path: Array[Vector3] = [Vector3(0,-FOOT*2.,0),Vector3(.012,.15,0),Vector3(.004,.32,.006),Vector3(-.006,.5,.002),Vector3(.004,.70,0),Vector3(0,.88,0)]
	_bough(path,.0165,.005,7,bark)
	for i in 6:
		# Scars of fallen leaves.
		var y := .08+.063*i
		var j := 0
		while path[j+1].y<y: j += 1
		var part := (y-path[j].y)/(path[j+1].y-path[j].y)
		var r := lerpf(.0165,.005,(j+part)/(path.size()-1))*1.07
		var at := path[j].lerp(path[j+1],part)
		_limb(at,at+Vector3.UP*.004,r,r*.97,7,bark.darkened(.12))
	for i in 20:
		var t := i/19.
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)
		var span := lerpf(.35,.17,t)*(.9+.2*_dice(i,1))
		var rise := lerpf(.10,.24,t)
		var base := Vector3(0,.47+.40*t,0)
		var dry := i in [1,3]
		var ink := Color("#574c36") if dry else leaf.darkened(.12*(1.-t)).lightened(.12*_dice(i,2))
		_frond(base,out,span,rise,ink,bark if dry else leaf.darkened(.2),i)


func _frond(base: Vector3, out: Vector3, span: float, rise: float, ink: Color, stalk: Color, salt: int) -> void:
	var rib: Array[Vector3] = []
	for j in 6:
		var t := j/5.
		rib.append(base+out*span*t*(1.-.10*t*t)+Vector3.UP*(rise*t*1.15-(rise+.12)*t*t*.95))
	_bough([rib[0],rib[1],rib[2]],.0045,.0025,3,Color(stalk,0.))
	var across := out.cross(Vector3.UP)
	for j in range(1,5):
		# Leaflets in pairs, broad enough to read as one torn blade.
		var wide: float = span*[0.,.17,.24,.22,.14][j]
		var way := (rib[j+1]-rib[j]).normalized()
		for k: float in [-1.,1.]:
			var droop := .30+.25*_dice(salt*7+j,int(k)+3)
			var tip := rib[j]+across*k*wide+way*wide*.75-Vector3.UP*wide*droop
			var start := points.size()
			points.append_array(PackedVector3Array([rib[j],rib[j+1],tip,rib[j].lerp(rib[j+1],.8)+across*k*wide*.75+way*wide*.55-Vector3.UP*wide*droop*.5]))
			for n in 4:
				normals.append((Vector3.UP+across*k*.45+out*.2).normalized())
				colors.append(ink.darkened(.10) if n<2 else ink.lightened(.05 if k>0. else 0.))
			indices.append_array(PackedInt32Array([start,start+1,start+3,start,start+3,start+2]))
	_leaf([rib[4],rib[5]-across*span*.03,rib[5]+across*span*.03,rib[5]+out*span*.10-Vector3.UP*span*.10],ink)


# Rainforest giant: a pale column on plank buttresses under a broken crown.
func _kapok(leaf: Color, bark: Color) -> void:
	_bough([Vector3(0,-FOOT,0),Vector3(.002,.22,.002),Vector3(.008,.48,-.002),Vector3(.012,.74,0),Vector3(.004,.88,.004)],.019,.007,9,bark)
	for i in 7:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/7.+.4*_dice(i,1))
		var reach := .062+.034*_dice(i,2)
		var high := .10+.05*_dice(i,3)
		_fin(out*reach-Vector3.UP*FOOT,out*.012+Vector3.UP*high,bark.darkened(.08*_dice(i,4)))
		_limb(out*reach-Vector3.UP*FOOT*.5,out*reach*1.5-Vector3.UP*FOOT*.6,.005,.002,4,bark)
	# Lianas run from the boughs down to the ground.
	for i in 5:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996+.7)
		var top := out*(.05+.05*_dice(i,5))+Vector3.UP*(.69+.02*_dice(i,6))
		var low := out*(.045+.05*_dice(i,7))+-Vector3.UP*FOOT*.5
		_bough([top,top.lerp(low,.5)-out*.012,low],.0011,.0013,3,bark.darkened(.2))
	for i in 7:
		var last := i==6
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6.)
		var at := Vector3.UP*.905 if last else out*.19+Vector3.UP*(.80+.045*sin(i*2.7))
		var size := Vector3(.165,.085,.165)*(1.+.16*sin(i*4.1))
		if not last:
			var foot := Vector3(.01,.60+.05*_dice(i,9),0)
			_bough([foot,foot.lerp(at,.5)-Vector3.UP*.012,at-Vector3.UP*.02],.0095,.004,6,bark)
			for j in 2:
				var side := out.rotated(Vector3.UP,.55*(j*2-1))
				_limb(foot.lerp(at,.6)-Vector3.UP*.012,at+side*.09-Vector3.UP*.01,.004,.0015,3,bark)
		_foliage(at,size,104,.042,leaf.lightened(.09*maxf(0.,sin(i*2.7))),i+20)


# Savanna: a forked stem carries thin, wide shelves of small leaves.
func _acacia(leaf: Color, bark: Color) -> void:
	_roots(5,.055,.05,bark)
	var fork := Vector3(.02,.34,0)
	_bough([Vector3(0,-FOOT,0),Vector3(-.008,.12,.004),Vector3(.012,.24,-.004),fork],.029,.021,8,bark)
	for i in 5:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/5.+.4)
		var tip := out*(.34+.07*sin(i*2.1))+Vector3.UP*(.83+.05*sin(i*3.7))
		var knee := fork.lerp(tip,.45)+out*.03-Vector3.UP*.03
		_bough([fork,knee,tip],.0145,.005,6,bark)
		for j in 4:
			var side := out.rotated(Vector3.UP,(j-1.5)*.75)
			_limb(knee.lerp(tip,.45+.12*j),tip+side*.17+Vector3.UP*.02,.0045,.0012,3,bark)
		_foliage(tip+Vector3.UP*.035,Vector3(.29,.05,.27),118,.050,leaf.lightened(.05*sin(i*2.)),i+40)
	_bough([fork,Vector3(.01,.62,.02),Vector3(0,.92,0)],.011,.004,5,bark)
	_foliage(Vector3.UP*.94,Vector3(.32,.05,.31),130,.050,leaf.lightened(.06),47)
	# Dead spurs on the stem.
	for i in 4:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*1.9+.3)
		var root := Vector3(.004,.17+.05*i,0)
		_bough([root,root+out*.05+Vector3.UP*.012,root+out*.085+Vector3.UP*.045],.004,.001,3,bark.darkened(.15))


# Monsoon forest: a straight, narrower crown of large, hanging leaves.
func _teak(leaf: Color, bark: Color) -> void:
	_roots(6,.05,.07,bark)
	_bough([Vector3(0,-FOOT,0),Vector3(.004,.2,0),Vector3(-.004,.42,.004),Vector3(.004,.64,0),Vector3(0,.86,0)],.024,.005,8,bark)
	_foliage(Vector3.UP*.85,Vector3(.17,.13,.17),72,.085,leaf.lightened(.06),61)
	_foliage(Vector3.UP*.68,Vector3(.17,.15,.17),44,.085,leaf.darkened(.10),62)
	for i in 8:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996+.3*_dice(i,1))
		var high := .47+.037*i
		var tip := out*(.235-.012*i+.03*_dice(i,2))+Vector3.UP*(high+.09)
		_bough([Vector3.UP*(high-.07),out*.10+Vector3.UP*(high+.02),tip],.0085,.003,5,bark)
		var wide := .122+.025*_dice(i,3)
		_foliage(tip,Vector3(wide,wide*.82,wide),54,.085,leaf.lightened(.10*(_dice(i,4)-.3)),i+63)


# A clump of jointed culms that arch outward under their plumes.
func _culms(leaf: Color, bark: Color) -> void:
	for i in 15:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)
		var lean := .05+.0125*i
		var h := .97-.022*i-.05*_dice(i,1)
		var foot := out*(.010+.0052*i)
		var path: Array[Vector3] = [foot-Vector3.UP*FOOT]
		for j in 6:
			var t := (j+1)/6.
			path.append(foot+out*(lean*2.5-.02)*t*t*t+Vector3.UP*h*(t-.05*t*t*t))
		var ink := bark.lightened(.10*_dice(i,2)) if i%5 else Color(Color("#8c7a4c"),0.)
		_bough(path,.0062,.0016,4,ink)
		# Rings at the joints of the lower stem.
		for j in 4:
			var t := .09+.11*j+.02*_dice(i,3)
			var at: Vector3 = path[0].lerp(path[1],clampf(t*6.,0.,1.)) if t<1./6. else path[int(t*6.)].lerp(path[int(t*6.)+1],fposmod(t*6.,1.))
			_limb(at,at+Vector3.UP*.004,.0074-.0006*j,.0070-.0006*j,4,ink.darkened(.28))
		for j in 7:
			var t := .42+.58*j/6.
			var k := mini(5,int(t*6.))
			var at := path[k].lerp(path[k+1],t*6.-k)
			var way := (out.rotated(Vector3.UP,j*2.4+i)+out*.35).normalized()
			_plume(at,way,.115+.05*_dice(i*7+j,4),leaf.darkened(.18*(1.-t)).lightened(.10*_dice(i*7+j,5)),bark,i*7+j)


# A twig with narrow leaves that hang to both sides.
func _plume(root: Vector3, way: Vector3, span: float, ink: Color, bark: Color, salt: int) -> void:
	var tip := root+way*span*.8+Vector3.UP*span*.12
	_limb(root,tip,.0016,.0008,3,bark)
	var across := way.cross(Vector3.UP).normalized()
	for j in 7:
		var side := 0. if j==6 else 1. if j%2 else -1.
		var at := root.lerp(tip,.22+.13*j)
		var out := (way*(.75+.3*_dice(salt,j))+across*side*.8-Vector3.UP*(.35+.4*_dice(salt,j+9))).normalized()
		var long := span*(.50+.20*_dice(salt,j+20))
		var shine := (Vector3.UP+way*.4+across*side*.3).normalized()
		_kite(at,out,out.cross(Vector3.UP).normalized()*long*.15,Vector3.UP,long,shine,ink)


func _limb(a: Vector3, b: Vector3, r0: float, r1: float, sides: int, ink: Color) -> void:
	var axis := (b-a).normalized()
	var side := axis.cross(Vector3.RIGHT if absf(axis.x)<.8 else Vector3.BACK).normalized()
	var start := points.size()
	for i in sides:
		var out := side.rotated(axis,TAU*i/sides)
		for end in 2:
			points.append((b if end else a)+out*(r1 if end else r0))
			normals.append(out)
			colors.append(ink)
		var j := (i+1)%sides
		indices.append_array(PackedInt32Array([start+i*2,start+i*2+1,start+j*2,start+j*2,start+i*2+1,start+j*2+1]))


func _fin(foot: Vector3, top: Vector3, ink: Color) -> void:
	var across := Vector3(foot.x,0,foot.z).cross(Vector3.UP).normalized()*.006
	var base := Vector3(0,foot.y,0)
	for k: float in [-1.,1.]:
		var start := points.size()
		points.append_array(PackedVector3Array([base+across*k,foot,top]))
		for j in 3:
			normals.append(across.normalized()*k)
			colors.append(ink)
		indices.append_array(PackedInt32Array([start,start+1,start+2]))


func _leaf(p: Array, ink: Color) -> void:
	var start := points.size()
	for q: Vector3 in p:
		points.append(q)
		normals.append((Vector3.UP+Vector3(q.x,0,q.z)).normalized())
		colors.append(ink)
	indices.append_array(PackedInt32Array([start,start+1,start+2,start+1,start+3,start+2]))


# A lumpy ellipsoid, darker below so layers of a crown stay readable.
func _blob(at: Vector3, size: Vector3, sides: int, rings: int, ink: Color, salt: int) -> void:
	var start := points.size()
	for j in rings+1:
		var v := PI*j/rings
		for i in sides:
			var a := TAU*i/sides+salt
			var unit := Vector3(cos(a)*sin(v),cos(v),sin(a)*sin(v))
			var swell := 1.+.17*sin(i*2.3+j*1.9+salt*3.)*sin(v)
			points.append(at+unit*size*swell)
			normals.append((unit/size).normalized())
			colors.append(ink.darkened(.34*clampf(.35-unit.y,0.,1.)))
			if j==rings: continue
			var n := (i+1)%sides
			var p := start+j*sides
			if j>0: indices.append_array(PackedInt32Array([p+i,p+n,p+sides+i]))
			if j<rings-1: indices.append_array(PackedInt32Array([p+n,p+sides+n,p+sides+i]))
