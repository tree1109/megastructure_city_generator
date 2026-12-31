extends "res://scripts/world/view/detail_mesh.gd"
const Life := preload("res://scripts/world/ring/street_life.gd")
const RUBBER := "252928"
const GLASS := "24383c"
const PAINT := Life.PAINT
const Detail := preload("res://scripts/world/view/street_detail.gd")
const FAR_EDGE := .035
const Loose := preload("res://scripts/world/view/loose_view.gd")
static var models := {}


static func model(kind: int, variant: int) -> ArrayMesh:
	var key := Vector2i(kind,variant if kind in [Life.CAR,Life.VAN] else 0)
	if not models.has(key):
		models[key] = _model(key.x,key.y)
	return models[key]


# The plain shape stays in the mesh as its own level of detail.
static func _model(kind: int, variant: int) -> ArrayMesh:
	var far := new()
	far._build(kind,variant)
	var near := Detail.new()
	near.make(kind,variant)
	var start := near.vertices.size()
	near.vertices.append_array(far.vertices)
	near.normals.append_array(far.normals)
	near.colors.append_array(far.colors)
	var plain := PackedInt32Array()
	for i in far.indices: plain.append(start+i)
	return near._bake(plain,FAR_EDGE if plain else 0.)


static func draw(target, life: Life) -> void:
	draw_props(target,life.props)


static func draw_props(target, props: Array) -> void:
	var groups := {}
	var loose := Loose.new()
	for prop: Life.Prop in props:
		_strew(loose,prop,props,target.present)
		var mesh := model(prop.kind,prop.variant)
		if not groups.has(mesh): groups[mesh] = []
		groups[mesh].append(prop)
		var size: Vector3 = Life.SIZES[prop.kind]
		var t := prop.pose
		if target.present and prop.kind in [Life.CAR,Life.VAN,Life.BINS,Life.PARCELS]:
			_litter(target,t,prop.variant,prop.kind<=Life.VAN)
		if prop.kind==Life.SHELTER:
			# You can step under the roof. Only the back, seat and cover are solid.
			target._collider(t*Vector3(0,1.32,-.77),Vector3(4.3,2.64,.18),t.basis)
			target._collider(t*Vector3(0,.49,-.36),Vector3(2.35,.98,.84),t.basis)
			target._collider(t*Vector3(0,2.7,0),Vector3(4.6,.24,1.92),t.basis)
		elif prop.kind==Life.BARRIER:
			# The cones give way, see _strew().
			target._collider(t*(Detail.BARRIER_SHIFT+Y*.55),Vector3(1.8,1.1,.5),t.basis)
		elif prop.kind!=Life.PARCELS:
			target._collider(t.origin+Y*size.y*.5,size,t.basis)
	for mesh: ArrayMesh in groups:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = mesh
		batch.instance_count = groups[mesh].size()
		for i in batch.instance_count:
			var prop: Life.Prop = groups[mesh][i]
			batch.set_instance_transform(i,prop.pose)
			batch.set_instance_color(i,Color.WHITE.darkened(prop.variant*.046))
			var wear: Color = target.weather
			wear.r = target.Finish.STEEL+target.CLOSE_DETAIL
			if prop.kind in [Life.CAR,Life.VAN]: wear.b = maxf(wear.b,.62)
			batch.set_instance_custom_data(i,wear)
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = target.surfaces_material
		target.add_child(node)
	if loose.things.is_empty():
		loose.free()
		return
	var rust: Color = target.weather
	rust.r = target.Finish.STEEL+target.CLOSE_DETAIL
	loose.flush(target.surfaces_material,rust)
	target.add_child(loose)


# Light things that belong to a prop and those that ended up beside it.
static func _strew(loose: Loose, prop: Life.Prop, props: Array, after: bool) -> void:
	var t := prop.pose
	var shade := Color.WHITE.darkened(prop.variant*.046)
	if prop.kind==Life.BARRIER:
		var shift := Detail.BARRIER_SHIFT
		loose.add(Loose.CONE,t*Transform3D(Basis.IDENTITY,shift+Vector3(1.12,0,.10)))
		loose.add(Loose.CONE,t*Transform3D(Basis(Y,.35)*Basis(Z,PI*.5+.22),shift+Vector3(.55,.175,.62)),Color.WHITE,false)
	elif prop.kind==Life.PARCELS:
		loose.add(Loose.CARTON,t*Transform3D(Basis(Y,.06),Vector3(-.33,0,-.04)),shade)
		loose.add(Loose.BOX,t*Transform3D(Basis(Y,.42),Vector3(-.28,.455,-.02)),shade,false)
		loose.add(Loose.OPEN,t*Transform3D(Basis(Y,-.22),Vector3(.31,0,.10)),shade)
	if not after or prop.kind not in [Life.BINS,Life.VENDOR]: return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([prop.kind,prop.pose.origin.round(),"strewn"])
	var free := func(at: Vector3, room: float) -> bool:
		var spot := Rect2(at.x-room,at.z-room,room*2.,room*2.)
		return not props.any(func(other: Life.Prop) -> bool: return other!=prop and other.area.intersects(spot))
	var front: float = Life.SIZES[prop.kind].z*.5
	if rng.randf()<.5:
		var pose := t*Transform3D(Basis(Y,rng.randf_range(-.6,.6)),Vector3(rng.randf_range(-.35,.35),0,front+.42))
		if free.call(pose.origin,.36): loose.add([Loose.BOX,Loose.OPEN][rng.randi()%2],pose,shade)
	for i in rng.randi_range(2,4):
		var way := Basis(Y,rng.randf_range(0.,TAU))
		var at := Vector3(rng.randf_range(-1.1,1.1),.0,front+rng.randf_range(.75,1.35))
		var lies := rng.randf()<.7
		if lies: at.y = .038
		var pose := t*Transform3D(way*Basis(Z,PI*.5) if lies else way,at)
		if free.call(pose.origin,.1): loose.add(Loose.CAN,pose,[Color("b9c4c0"),Color("d8b48a"),Color("9fb0bd"),Color("c9968a")][rng.randi()%4],not lies)


static func _litter(target,t: Transform3D,variant: int,car: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([variant,t.basis.x])
	for i in range(5+variant):
		var side := -1. if car else 1.
		var at := t*Vector3(rng.randf_range(-1.75,1.75),.013+.002*i,side*(rng.randf_range(1.1,1.84) if car else rng.randf_range(.32,1.12)))
		var w := rng.randf_range(.055,.19)
		var ink: String = ["b3a992","696452","a1aca6","836857"][i%4]
		target._box(at,Vector3(w,.012,1.45*w),ink,false,false,Basis(Y,rng.randf_range(0.,PI)),target.Finish.ROAD)


func _build(kind: int, variant: int) -> void:
	match kind:
		Life.CAR,Life.VAN: _vehicle(kind==Life.VAN,variant)
		Life.BENCH: _seat(0.)
		Life.SHELTER:
			_seat(-.36)
			for k: float in [-1.,1.]:
				_box(k*2.04,1.31,-.77,.12,2.62,.16,STEEL)
				_box(k*2.04,2.34,-.42,.095,.91,.085,IRON,Basis(X,.89))
			_box(0,2.69,0,4.59,.2,1.9,STEEL)
			_box(0,2.73,.93,4.58,.21,.04,OCHRE)
			_box(0,1.34,-.77,4.08,1.84,.06,"3f5253")
			_box(0,1.86,-.7,3.99,.12,.04,RUST)
			_box(1.48,1.54,-.66,.68,1.22,.06,BONE)
			for j in 6: _box(1.45,1.94-j*.15,-.62,.47 if j%3 else .31,.06,.03,STEEL)
			_box(-1.3,2.13,-.58,1.3,.3,.12,"29373b")
			for j in 4: _box(-1.7+j*.23,2.13,-.51,.13,.16,.04,BONE)
		Life.VENDOR:
			_box(0,1.04,-.03,1.19,2.08,.83,RUST)
			_box(0,1.44,.4,1.04,.96,.05,GLASS)
			for j in 3:
				_box(0,1.04+j*.29,.43,.99,.04,.055,IRON)
				for i in 6:
					if (i+3*j)%4: _tube(-.4+i*.16,1.16+j*.29,.43,.09,.17,[BONE,BLUE,OCHRE][i%3])
			_box(0,.44,.39,.74,.24,.07,DARK)
			_box(.35,.8,.4,.25,.16,.065,"1d282b")
			_box(-.26,.77,.4,.39,.13,.04,BONE,Basis(Z,-.12))
		Life.BINS:
			for k: float in [-1.,1.]:
				_box(k*.41,.66,0,.74,1.07,.87,STEEL if k>0. else GREEN)
				_box(k*.41,1.23,0,.79,.13,.95,DARK,Basis(X,k*.14))
				_box(k*.41,.86,.45,.46,.24,.035,BONE)
				for j: float in [-1.,1.]: _tube(k*.41+j*.3,.12,-.28,.24,.12,RUBBER,X)
		Life.PARCELS: _box(.26,.006,.37,.57,.004,.30,BONE)
		Life.BARRIER:
			var p := Detail.BARRIER_SHIFT
			for k: float in [-1.,1.]: _box(p.x+k*.72,.53,p.z,.05,1.06,.06,IRON)
			for k: float in [-1.,1.]: _box(p.x+k*.72,.035,p.z,.09,.07,.56,DARK)
			for j in 2:
				_box(p.x,.48+j*.4,p.z+.045,1.74,.2,.03,BONE)
				for i in 3: _box(p.x-.55+i*.55,.48+j*.4,p.z+.05,.16,.19,.03,"8c5a4b")
			_box(p.x-.72,1.18,p.z,.12,.16,.12,"b0793c")
		Life.HYDRANT:
			_tube(0,.43,0,.31,.86,RUST)
			_tube(0,.91,0,.4,.14,IRON)
			_tube(0,.62,0,.25,.67,RUST,X)
			_tube(0,.12,0,.43,.15,DARK)


func _seat(z: float) -> void:
	for k: float in [-1.,1.]:
		_box(k*.89,.24,z,.1,.48,.54,STEEL)
		_box(k*.89,.72,z-.26,.09,.69,.1,STEEL,Basis(X,-.13))
	for i in 4: _box(0,.48,z-.19+i*.15,2.32,.09,.13,WOOD)
	for i in 2: _box(0,.76+i*.18,z-.25,2.32,.15,.085,WOOD,Basis(X,-.13))


func _vehicle(van: bool, variant: int) -> void:
	# Long axis +X. Sunken tyres, unlit lamps, oxidation along the sills.
	var body: String = PAINT[variant]
	var half := 2.49 if van else 2.16
	var w := .975 if van else .88
	var top := 2.29 if van else 1.46
	var belt := 1.09 if van else .87
	_box(0,.45,0,half*1.94,.31,w*1.82,DARK)
	_box(0,(belt+.38)*.5,0,half*2.,belt-.38,w*2.,body)
	_box(-.2,top,0,3.96 if van else 2.06,.12,1.91 if van else 1.55,body)
	if van:
		_box(-.88,1.69,0,3.11,1.22,1.94,body)
		_box(1.29,1.66,0,1.24,1.16,1.85,GLASS)
		_box(2.025,1.665,0,.13,1.19,1.88,GLASS,Basis(Z,.36))
		_box(-2.45,1.54,0,.05,1.41,.045,DARK)
	else:
		_box(-.2,1.14,0,2.13,.55,1.55,GLASS)
		_box(1.12,1.15,0,.12,.83,1.56,GLASS,Basis(Z,.76))
		_box(-1.46,1.14,0,.13,.72,1.54,GLASS,Basis(Z,-.64))
	for k: float in [-1.,1.]:
		var side := k*(w+.01)
		_box(half*k,.4,0,.21,.19,w*2.04,DARK)
		_box(0,.44,side,half*1.89,.13,.04,RUST)
		_box(1.34 if van else -.18,(belt+top)*.5,k*(.94 if van else .79),.09,top-belt,.04,body)
		if van:
			_box(-.87,1.52,side,3.05,.22,.05,"c5b795")
			_box(-1.9,1.52,k*(w+.04),.57,.34,.025,BLUE)
			_box(.62,1.39,side,.07,1.58,.05,STEEL)
			_box(2.03,1.66,k*.91,.14,1.21,.09,body,Basis(Z,.36))
		else:
			for j in [-1.,1.]:
				_box(1.12 if j>0 else -1.46,1.14,k*.79,.13,.78,.06,body,Basis(Z,.76 if j>0 else -.64))
		for j: float in [-1.,1.]:
			var axle := j*half*.65
			var r := .42 if van else .345
			_tube(axle,r-.035,k*(w-.03),r*2.,.25,RUBBER,Z)
			_tube(axle,r-.035,k*(w+.095),r*1.18,.045,IRON if j>0. else RUST,Z)
			_tube(axle,r-.035,k*(w+.12),r*.51,.025,DARK,Z)
			_box((half+.02)*j,belt-.16,k*w*.71,.08,.17,.36,BONE if j>0 else "703e32")
			_box(j*.52,belt-.105,side,.21,.058,.04,IRON)
		for n in 5:
			_box(-.72+n*.31,.51+.035*sin(n*13.+variant),k*(w+.018),.23,.07+n*.022,.02,"80503b",Basis(Z,.13*n))
	_box(half+.025,.68,0,.08,.2,.78,RUBBER)
	_box(-half-.03,.63,0,.07,.16,.49,BONE)
	if not van and variant%2==0:
		# Missing engine cover, exposed radiator and a bent sheet of metal.
		_box(1.79,.89,0,.68,.05,1.51,RUBBER)
		for j in 5: _box(1.74,.97,-.42+j*.21,.36,.12,.11,STEEL)
		_box(1.63,1.22,0,.87,.07,1.56,body,Basis(Z,.93))
		_box(1.59,1.235,.2,.38,.074,.47,RUST,Basis(Z,.93))
	else:
		_box(half-.4,belt+.007,.15,.48,.028,.61,"80573e",Basis(Y,.12))
	for k: float in [-1.,1.]:
		_box(-.26,top+.065,k*.57,1.13,.028,.13,RUST,Basis(Y,.06*k))
		_box(-.87,top+.068,k*.63,.34,.026,.17,"79513c",Basis(Y,.31*k))
		if van:
			_box(-2.47,1.41,k*.45,.06,1.58,.84,"8c8678" if k>0 else body)
			_box(-2.51,1.76,k*.45,.05,.61,.72,GLASS)
			_box(-2.55,1.74,k*.45,.045,.12,.82,WOOD,Basis(X,.41*k))
