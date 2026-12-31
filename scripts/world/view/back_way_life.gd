extends Node3D
## What answers to the traveller in a place of back_ways.gd: strips of cloth
## that hang across the way and swing aside, a girder that creaks and sheds dust
## under the feet, a steep panel from which grit runs down, a shaft that blows
## at whoever comes near. Also holds the few
## lamps that stand on the ground and throw her shadow on the walls.
const GROUP := &"back_way"
const UP := Vector3.UP
const PARTS := 5 # Pieces of one strip.
const REACH := 26. # Nothing stirs beyond, metres.
const BODY := .26
const Mirror := preload("res://scripts/world/view/mirror_view.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
# Of the air from a shaft: how far it reaches, half its width there, and m/s.
const LONG := 11.
const WIDE := 1.35
const FAST := 16.
const BLADES := 5
const PAST := .62 # This far behind the cloth it slips off her.


class Cloth:
	var at: Vector3 # Middle of its upper edge.
	var side: Vector3 # Along that edge.
	var wide: float
	var long: float
	var room: Vector2 # From there to what stands at either end of its line.
	var ink: Color
	var first := 0
	var bent := Vector2.ZERO # Of the lower edge: through the way, and aside.
	var pace := Vector2.ZERO
	var held := 0. # From which side she pushes.
	var aside := 0. # Where it went to let the view through.
	var phase := 0.


# A rag on a pole. It streams with the wind that she feels, and hangs without.
class Flag:
	var at: Vector3
	var way: Vector3 # Where it streams while nobody has felt the wind yet.
	var long: float
	var wide: float
	var ink: Color
	var first := 0
	var phase := 0.
	var tied := false # To a stream, whatever the weather.


# Air that comes out of a shaft through a fan.
class Stream:
	var at: Vector3 # Middle of the opening.
	var way: Vector3
	var phase: float
	var fan: MultiMeshInstance3D
	var damp: CPUParticles3D
	var bits: CPUParticles3D
	var voice: AudioStreamPlayer3D
	var turned := 0.


var streams: Array[Stream] = []
var mirrors: Array[Mirror] = []
var cloths: Array[Cloth] = []
var flags: Array[Flag] = []
var _wind := Vector3.ZERO
static var _soft: StandardMaterial3D
static var _paper: StandardMaterial3D
static var _grows: Curve
static var _fades: Gradient
var _girders: Array[Array] = [] # Middle of the top, the way along it and half its length.
var _screes: Array[Array] = [] # Foot, head, half the width and colour of a slope.
var _batch: MultiMesh
var _walked := 0.
var _seen := Vector3.INF
var _time := 0.
var _rustled := 0.


func lamp(at: Vector3,way: Vector3,reach: float,angle: float,energy: float) -> void:
	var light := SpotLight3D.new()
	light.light_color = Color("ffd097")
	light.spot_range = reach
	light.spot_angle = angle
	light.spot_attenuation = .7
	light.spot_angle_attenuation = .8
	light.light_energy = energy
	light.light_volumetric_fog_energy = .8
	light.light_specular = .3
	light.layers |= Mirror.LAYER
	light.shadow_enabled = true
	light.shadow_blur = .8
	light.distance_fade_enabled = true
	light.distance_fade_begin = 55.
	light.distance_fade_shadow = 45.
	light.distance_fade_length = 14.
	light.transform = Transform3D(Basis.looking_at(way,UP),at)
	add_child(light)


func cloth(at: Vector3,side: Vector3,wide: float,long: float,room: Vector2,ink: Color) -> void:
	var one := Cloth.new()
	one.at = at
	one.side = side
	one.wide = wide
	one.long = long
	one.room = room.max(Vector2.ONE*wide*.5)
	one.ink = ink
	one.phase = fposmod(at.x*.37+at.z*1.31,TAU)
	cloths.append(one)


func flag(at: Vector3,way: Vector3,long: float,wide: float,ink: Color,tied := false) -> void:
	var one := Flag.new()
	one.at = at
	one.way = way
	one.long = long
	one.wide = wide
	one.ink = ink
	one.phase = fposmod(at.y*7.3+at.x,TAU)
	one.tied = tied
	flags.append(one)


func stream(at: Vector3,way: Vector3,phase: float) -> void:
	var one := Stream.new()
	one.at = at
	one.way = way
	one.phase = phase
	streams.append(one)


func mirror(kind: Mirror.Kind,t: Transform3D,size: Vector2,seed_id: int) -> void:
	var one := Mirror.new()
	one.setup(kind,t,size,seed_id)
	add_child(one)
	mirrors.append(one)


## A lit pane of a lamp that mirrors show as well.
func glow(at: Vector3,size: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.mesh.size = size
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.albedo_color = Color("ffe2b0")
	node.material_override = skin
	node.layers = 1|Mirror.LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	add_child(node)


func girder(at: Vector3,way: Vector3,half: float) -> void: _girders.append([at,way,half])
func scree(foot: Vector3,head: Vector3,half: float,ink := Color("8f8a7e")) -> void: _screes.append([foot,head,half,ink])


func flush(material: Material,wear: Color) -> void:
	add_to_group(GROUP)
	for one in streams: _open(one,material,wear)
	if cloths.is_empty() and flags.is_empty(): return
	_batch = MultiMesh.new()
	_batch.transform_format = MultiMesh.TRANSFORM_3D
	_batch.use_colors = true
	_batch.use_custom_data = true
	_batch.mesh = BoxMesh.new()
	_batch.instance_count = (cloths.size()+flags.size())*PARTS
	for i in cloths.size():
		var one := cloths[i]
		one.first = i*PARTS
		for k in PARTS:
			_batch.set_instance_color(one.first+k,one.ink.darkened(.05*(k%2)))
			_batch.set_instance_custom_data(one.first+k,wear)
		_hang(one)
	for i in flags.size():
		var one := flags[i]
		one.first = (cloths.size()+i)*PARTS
		for k in PARTS:
			_batch.set_instance_color(one.first+k,one.ink.darkened(.06*(k%2)))
			_batch.set_instance_custom_data(one.first+k,wear)
		_stream(one,one.way*7.)
	var node := MultiMeshInstance3D.new()
	node.multimesh = _batch
	node.material_override = material
	node.visibility_range_end = 120.
	add_child(node)


# Through the way it bends, and hardly at the top. Aside it gathers on its line,
# leans over, and stops at the wall.
func lie(one: Cloth) -> Array[Transform3D]:
	var parts: Array[Transform3D] = []
	var through := UP.cross(one.side)
	var last := one.at
	var step := one.long/PARTS
	var off := absf(one.bent.y)
	var wide := clampf(one.wide-off*.6,minf(one.wide*.4,.28),one.wide)
	var top := (one.wide-wide)*.5
	var low := clampf(off-(one.wide-wide)*.5,top,maxf(top,(one.room.y if one.bent.y>0. else one.room.x)-wide*.5))
	var lean := one.side*signf(one.bent.y)
	last += lean*top
	lean *= (low-top)/PARTS
	for k in PARTS:
		var t := float(k+1)/PARTS
		var slant := clampf(one.bent.x*(pow(t,1.5)-pow(t-1./PARTS,1.5))/step,-.95,.95)
		var way := through*slant-UP*sqrt(1.-slant*slant)
		parts.append(Transform3D(Basis(one.side*wide,-way*(step+.015)-lean,one.side.cross(-way)*.014*one.wide/wide),last+(way*step+lean)*.5))
		last += way*step+lean
	return parts


func _hang(one: Cloth) -> void:
	var parts := lie(one)
	for k in PARTS: _batch.set_instance_transform(one.first+k,parts[k])


# Every part trails the one before it, and the wave runs out along them.
func _stream(one: Flag,wind: Vector3) -> void:
	var force := wind.length()
	var level := Vector3(wind.x,0.,wind.z)
	var way := level.normalized() if level.length()>.05 else one.way
	var lift := clampf(force/9.,0.,1.)
	var last := one.at
	var step := one.long/PARTS
	for k in PARTS:
		var beat := sin(_time*(3.+force*.75)-k*1.15+one.phase)
		var part := (way*lift-UP*(1.05-lift)+UP.cross(way)*beat*(.12+.38*lift)*(.35+k*.18)+UP*beat*.1*lift).normalized()
		var up := UP.slide(part)
		up = up.normalized() if up.length()>.12 else way.slide(part).normalized()
		_batch.set_instance_transform(one.first+k,Transform3D(Basis(up.cross(part)*.012,up*one.wide*(1.-.1*k),part*(step+.012)),last+part*step*.5))
		last += part*step


## `sounds` has once(title, place, decibels, reach). It may be null.
func step(delta: float,player,sounds) -> void:
	_time += delta
	_rustled -= delta
	var p: Vector3 = to_local(player.global_position) if player else Vector3.INF
	if not p.is_finite(): return
	var pace: Vector3 = player.mount.travel() if player.mount and player.mount.has_method("travel") else player.velocity
	var lens := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := to_local(lens.global_position) if lens else p
	if eye.distance_squared_to(p)>144.: eye = p # Not hers, for that is 9 at most.
	# One that still swings comes to rest, however far she went meanwhile.
	for one in cloths: if one.at.distance_squared_to(p)<REACH*REACH or one.bent.length_squared()>.01: _swing(one,p,eye,pace,delta,sounds)
	if not flags.is_empty():
		var felt: Vector3 = player.character.breeze if player.get("character") else Vector3.ZERO
		_wind = _wind.lerp(felt,1.-exp(-delta*1.5))
		for one in flags:
			if one.at.distance_squared_to(p)>2500.: continue
			if one.tied: _stream(one,one.way*(12.+2.*sin(_time*1.7+one.phase*.2)))
			else: _stream(one,_wind if _wind.length()>.6 else one.way*7.)
	for one in streams: _blow(one,p,player,delta,sounds!=null)
	for one in mirrors:
		if one.kind==Mirror.Kind.PUDDLE: _wade(one,player,pace,delta,sounds)
		else: _admire(one,player,pace)
	_tread(p,pace,player.is_on_floor(),sounds)


# She only looks at herself when she stops in front of it, or walks by slowly.
func _admire(one: Mirror,player,pace: Vector3) -> void:
	var figure = player.get("avatar")
	if not figure or player.mount or pace.length()>2.2: return
	var p: Vector3 = one.to_local(player.global_position+UP*1.2)
	if p.z<.2 or p.z>2.6 or absf(p.x)>one.size.x*.5+.25: return
	var facing: Vector3 = -figure.global_basis.z.normalized()
	if facing.dot(-one.global_basis.z.normalized())>.45: figure.flesh.glass.see(one.global_transform)


# Rings run out from every step, and a few drops fly.
func _wade(one: Mirror,player,pace: Vector3,delta: float,sounds) -> void:
	if player.mount or not player.is_on_floor() or not one.wet(player.global_position):
		one.waded = .5
		return
	one.waded += pace.length()*delta
	if one.waded<.62: return
	one.waded = 0.
	var at: Vector3 = player.global_position
	one.ring(at,clampf(pace.length()*.45,.3,1.4))
	if sounds: sounds.once("drip_%d"%randi_range(1,5),at,-9.,18.)
	_dust(to_local(at)+UP*.05,Color("9fb2ba"),10,.9,Vector3(.10,.01,.10),Basis(Vector3.RIGHT,PI),Vector3.DOWN*7.)


# Opening of a vent, as wide as the fan in it.
func _open(one: Stream,material: Material,wear: Color) -> void:
	var blades := MultiMesh.new()
	blades.transform_format = MultiMesh.TRANSFORM_3D
	blades.use_colors = true
	blades.use_custom_data = true
	blades.mesh = BoxMesh.new()
	blades.instance_count = BLADES+1
	for i in BLADES+1:
		var turn := Basis(Vector3.BACK,i*TAU/BLADES)
		blades.set_instance_transform(i,Transform3D(turn*Basis(UP,.5)*Basis.from_scale(Vector3(.36,.80,.025)),turn*Vector3(0.,.56,0.)) if i<BLADES else Transform3D(Basis.from_scale(Vector3(.3,.3,.3)),Vector3.ZERO))
		blades.set_instance_color(i,Color("59625f") if i<BLADES else Color("7a4a31"))
		blades.set_instance_custom_data(i,wear)
	one.fan = MultiMeshInstance3D.new()
	one.fan.multimesh = blades
	one.fan.material_override = material
	one.fan.visibility_range_end = 120.
	one.fan.transform = Transform3D(Basis.looking_at(one.way,UP),one.at-one.way*.45)
	add_child(one.fan)
	if not _soft: _soften()
	one.damp = _cloud(one,54,1.25,Vector2(1.1,1.1),_soft,Vector2(6.5,9.5),7.)
	one.damp.scale_amount_curve = _grows
	one.damp.color_ramp = _fades
	one.bits = _cloud(one,16,1.3,Vector2(.035,.022),_paper,Vector2(6.,11.),11.)
	one.bits.gravity = Vector3.DOWN*1.6
	one.bits.particle_flag_rotate_y = true


func _cloud(one: Stream,count: int,lasts: float,size: Vector2,skin: Material,speed: Vector2,spread: float) -> CPUParticles3D:
	var cloud := CPUParticles3D.new()
	cloud.emitting = false
	cloud.amount = count
	cloud.lifetime = lasts
	cloud.randomness = .5
	cloud.mesh = QuadMesh.new()
	cloud.mesh.size = size
	cloud.mesh.material = skin
	cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	cloud.emission_box_extents = Vector3(.8,.8,.05)
	cloud.direction = Vector3.FORWARD
	cloud.spread = spread
	cloud.gravity = UP*.5
	cloud.initial_velocity_min = speed.x
	cloud.initial_velocity_max = speed.y
	cloud.damping_min = 2.
	cloud.damping_max = 3.
	cloud.angle_max = 360.
	cloud.scale_amount_min = .7
	cloud.scale_amount_max = 1.3
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cloud.visibility_range_end = 60.
	cloud.transform = Transform3D(Basis.looking_at(one.way,UP),one.at-one.way*.1)
	add_child(cloud)
	return cloud


static func _soften() -> void:
	var fade := Gradient.new()
	fade.set_color(0,Color.WHITE)
	fade.set_color(1,Color(1.,1.,1.,0.))
	fade.add_point(.3,Color(1.,1.,1.,.66))
	fade.add_point(.65,Color(1.,1.,1.,.16))
	var disc := GradientTexture2D.new()
	disc.gradient = fade
	disc.fill = GradientTexture2D.FILL_RADIAL
	disc.fill_from = Vector2(.5,.5)
	disc.fill_to = Vector2(.98,.5)
	disc.width = 64
	disc.height = 64
	_soft = StandardMaterial3D.new()
	_soft.albedo_texture = disc
	_soft.albedo_color = Color(.86,.9,.92,.075)
	_soft.vertex_color_use_as_albedo = true
	_soft.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_soft.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_soft.billboard_keep_scale = true
	_soft.proximity_fade_enabled = true # Or the ground cuts it off in a line.
	_soft.proximity_fade_distance = .5
	_soft.backlight_enabled = true
	_soft.backlight = Color(.8,.8,.8)
	_soft.roughness = 1.
	_soft.metallic_specular = 0.
	_paper = StandardMaterial3D.new()
	_paper.albedo_color = Color("b9b4a4")
	_paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paper.roughness = 1.
	_grows = Curve.new()
	_grows.max_value = 3.
	_grows.add_point(Vector2(0.,.6))
	_grows.add_point(Vector2(1.,2.6))
	_fades = Gradient.new()
	_fades.set_color(0,Color(1.,1.,1.,0.))
	_fades.set_color(1,Color(1.,1.,1.,0.))
	_fades.add_point(.12,Color.WHITE)
	_fades.add_point(.5,Color(1.,1.,1.,.55))


## How fast the air is at a point, seen from the opening it comes from.
static func force(ahead: float,aside: float) -> float:
	if ahead<0. or ahead>LONG: return 0.
	var half := WIDE+ahead*.09
	return FAST*(1.-smoothstep(half*.65,half,absf(aside)))*(1.-.35*ahead/LONG)*smoothstep(LONG,LONG-3.,ahead)


func _blow(one: Stream,p: Vector3,player,delta: float,heard: bool) -> void:
	var off := p+UP-one.at
	var near := off.length()<45.
	if one.damp.emitting!=near:
		one.damp.emitting = near
		one.bits.emitting = near
		if near and heard and not one.voice:
			Mix.ensure()
			one.voice = AudioStreamPlayer3D.new()
			one.voice.stream = Mix.clip("wind_gap",true)
			one.voice.bus = Mix.AMBIENCE
			one.voice.unit_size = 3.
			one.voice.max_distance = 34.
			one.voice.volume_db = -5.
			one.voice.position = one.at
			add_child(one.voice)
		if one.voice: one.voice.playing = near
	if not near: return
	# It breathes, and the fan follows late.
	var beat := .88+.12*sin(_time*1.9+one.phase)*sin(_time*.73)
	one.turned = fposmod(one.turned+delta*(3.4+1.2*sin(_time*.6+one.phase)),TAU)
	one.fan.transform = Transform3D(Basis.looking_at(one.way,UP)*Basis(Vector3.BACK,one.turned),one.fan.position)
	if player.mount or not player.get("character") or absf(off.y)>1.6: return
	var strong := force(off.dot(one.way),off.dot(UP.cross(one.way)))
	if strong>0.: player.character.touch.gust.blow(global_basis*one.way*strong*beat)


func _swing(one: Cloth,p: Vector3,eye: Vector3,pace: Vector3,delta: float,sounds) -> void:
	var through := UP.cross(one.side)
	var off := p-one.at
	var ahead := off.dot(through)
	var along := off.dot(one.side)
	var goal := Vector2(sin(_time*1.1+one.phase)*.035,0.)
	var hard := 26.
	if absf(along)<one.wide*.5+BODY and off.y> -3.6 and off.y<0.:
		if one.held==0. and absf(ahead)<BODY+.12 and pace.length()>.2:
			one.held = signf(pace.dot(through)) if absf(pace.dot(through))>.15 else -signf(ahead)
			if _rustled<=0. and sounds:
				_rustled = .35
				sounds.once("cloth_%d"%randi_range(1,3),to_global(one.at-UP*1.2),-15.,14.)
		if one.held!=0. and ahead*one.held<PAST and ahead*one.held> -BODY-.2:
			# It lies on her chest, and slides off to the nearer side.
			goal = Vector2(one.held*(ahead*one.held+BODY+.1)*1.25,-signf(along if along!=0. else 1.)*(one.wide*.5+BODY-absf(along))*.55)
			hard = 190.
		else: one.held = 0.
	else: one.held = 0.
	# It never hangs between her and the view: it stays parted until that has
	# followed her through, and parts early for one that went ahead.
	var back := (eye-one.at).dot(through)
	if absf(back-ahead)>.1 and back*ahead<0. and (one.held==0. or back*one.held>0.):
		var cross := lerpf(along,(eye-one.at).dot(one.side),ahead/(ahead-back))
		# Once it went to one side it does not flutter to the other.
		if one.aside==0. or cross*one.aside>.15: one.aside = -1. if cross>0. else 1.
		var gone := one.wide*.5+.6+cross*one.aside
		if gone>.1:
			goal = Vector2(goal.x+signf(ahead)*.12,one.aside*gone*2.1)
			hard = 60.
	else: one.aside = 0.
	one.pace += (goal-one.bent)*hard*delta
	one.pace *= exp(-delta*(14. if hard>40. else 2.2))
	one.bent += one.pace*delta
	_hang(one)


# Once per step or so.
func _tread(p: Vector3,pace: Vector3,down: bool,sounds) -> void:
	if not _seen.is_finite() or _seen.distance_to(p)>2.: _seen = p
	var level := Vector2(p.x-_seen.x,p.z-_seen.z).length()
	_seen = p
	if not down: return
	var girder := _girders.find_custom(_on_girder.bind(p))
	var steel := girder>=0
	var scree := -1 if steel else _screes.find_custom(_on_scree.bind(p))
	if not steel and scree<0:
		_walked = .5
		return
	_walked += level
	if _walked<(.75 if steel else .9): return
	_walked = 0.
	if steel:
		if sounds: sounds.once("tick_%d"%randi_range(1,6) if randf()<.7 else "salvage_%d"%randi_range(1,2),to_global(p),-13.,24.)
		_dust(p-UP*.28,Color("a89a86"),16,.10,Vector3(.14,.02,.3),Basis.looking_at(_girders[girder][1],UP),Vector3.DOWN*5.5)
	else:
		if sounds: sounds.once("grit_%d"%randi_range(1,3),to_global(p),-15.,18.)
		# It runs down along the face.
		var down_it: Vector3 = (_screes[scree][0]-_screes[scree][1]).normalized()
		var turn := Basis.looking_at(down_it,UP)
		_dust(p+turn.y*.06,_screes[scree][3],16,.5,Vector3(.3,.01,.2),turn*Basis(Vector3.RIGHT,PI*.5),down_it*3.)


func _on_girder(one: Array,p: Vector3) -> bool:
	var q: Vector3 = p-one[0]
	return q.y> -.1 and q.y<.4 and absf(q.dot(one[1]))<one[2] and absf(q.dot(UP.cross(one[1])))<.27


# On its face, not below it.
func _on_scree(one: Array,p: Vector3) -> bool:
	var way: Vector3 = one[1]-one[0]
	var turn := Basis.looking_at(way,UP)
	var q: Vector3 = (p-one[0])*turn
	return absf(q.x)<one[2] and absf(q.y)<.45 and -q.z>0. and -q.z<way.length()


# It leaves along the lower end of `turn` and is drawn on by `pull`.
func _dust(at: Vector3,ink: Color,count: int,speed: float,spread: Vector3,turn: Basis,pull: Vector3) -> void:
	var fall := CPUParticles3D.new()
	fall.one_shot = true
	fall.amount = count
	fall.lifetime = 1.1
	fall.explosiveness = .75
	fall.randomness = .4
	fall.mesh = BoxMesh.new()
	fall.mesh.size = Vector3.ONE*.02
	var skin := StandardMaterial3D.new()
	skin.albedo_color = ink
	skin.roughness = 1.
	fall.mesh.material = skin
	fall.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fall.emission_box_extents = spread
	fall.direction = Vector3.DOWN
	fall.spread = 24.
	fall.gravity = pull
	fall.initial_velocity_min = speed*.4
	fall.initial_velocity_max = speed*1.4
	fall.scale_amount_min = .35
	fall.scale_amount_max = 1.2
	fall.transform = Transform3D(turn,at)
	add_child(fall)
	fall.emitting = true
	fall.finished.connect(fall.queue_free)
