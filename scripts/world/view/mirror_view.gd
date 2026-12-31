extends MeshInstance3D
## A flat mirror. Close to it a second camera draws what it shows, but only the
## travellers, the lamps and the few pieces of the place that are on LAYER, not
## the city. So it costs little more than her figure. Nothing is drawn while
## nobody can see the mirror, or when the player turned reflections off.
const Quality := preload("res://scripts/world/view/scene_quality.gd")
const SHADER := preload("res://shaders/world/looking_glass.gdshader")
const LAYER := 1 << 16 # What mirrors show besides the figures. Lamps need it too.
const UPRIGHT := 1 << 17 # Only for those that stand: the ground, and what is behind her.
const LYING := 1 << 18 # And only for water: a front would hide everything from the mirror in it.
const FIGURES := 1 << 14 | 1 << 19 # Layers kept free for figures, which only a mirror shows whole.
enum Kind { MIRROR, PANE, PUDDLE }
const NEAR := 15. # Metres to the eye from which it is drawn,
const FAR := 19. # and from which it is dropped again.
const RINGS := 6

var kind := Kind.MIRROR
var size := Vector2.ONE
var coat := ShaderMaterial.new()
var view: SubViewport
var lens: Camera3D
var _air: Environment
var _rings: Array[Vector4] = []
var waded := 0. # Metres since the last ring, see back_way_life.gd.
var _last := 0


## The quad faces +Z of `t`, for a puddle that is up.
func setup(what: Kind,t: Transform3D,wide: Vector2,seed_id: int) -> void:
	kind = what
	size = wide
	transform = t
	var quad := QuadMesh.new()
	quad.size = wide
	mesh = quad
	coat.shader = SHADER
	coat.set_shader_parameter("kind",kind)
	coat.set_shader_parameter("size",size)
	coat.set_shader_parameter("seed",float(posmod(seed_id,997))*.37)
	material_override = coat
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 90.
	_rings.resize(RINGS)
	_rings.fill(Vector4.ZERO)
	# The view and the figure are where they will be drawn.
	process_priority = 200


static func works() -> bool: return Quality.mirrors>0 and DisplayServer.get_name()!="headless"


func _process(delta: float) -> void:
	if kind==Kind.PUDDLE: _age(delta)
	var eye := get_viewport().get_camera_3d()
	if not eye: return
	if _wanted(eye): _follow(eye)
	elif view and view.render_target_update_mode!=SubViewport.UPDATE_DISABLED:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		coat.set_shader_parameter("live",false)
	if view and eye.global_position.distance_to(global_position)>FAR*2.: _drop()


func _exit_tree() -> void: _drop()


func _drop() -> void:
	if not view: return
	view.queue_free()
	view = null
	coat.set_shader_parameter("live",false)
	coat.set_shader_parameter("image",null)


func _wanted(eye: Camera3D) -> bool:
	if not works() or not is_visible_in_tree(): return false
	# A puddle takes its own share only when there is enough.
	if kind==Kind.PUDDLE and Quality.mirrors<2: return false
	var p := global_transform.affine_inverse()*eye.global_position
	var far := Vector3(maxf(absf(p.x)-size.x*.5,0.),maxf(absf(p.y)-size.y*.5,0.),p.z).length()
	if p.z<.02 or far>(FAR if view else NEAR): return false
	for plane in eye.get_frustum():
		if [Vector3(-1,-1,0),Vector3(1,-1,0),Vector3(1,1,0),Vector3(-1,1,0)].all(func(c: Vector3) -> bool: return plane.is_point_over(global_transform*(c*Vector3(size.x,size.y,0.)*.5))): return false
	return true


func _build() -> void:
	view = SubViewport.new()
	view.transparent_bg = true
	view.use_hdr_2d = true
	view.positional_shadow_atlas_size = 0
	view.msaa_3d = Viewport.MSAA_2X
	view.mesh_lod_threshold = 3.
	view.gui_disable_input = true
	view.world_3d = get_viewport().find_world_3d()
	lens = Camera3D.new()
	lens.cull_mask = FIGURES|LAYER|(LYING if kind==Kind.PUDDLE else UPRIGHT)
	_air = Environment.new()
	_air.background_mode = Environment.BG_CLEAR_COLOR
	_air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	lens.environment = _air
	view.add_child(lens)
	add_child(view)
	lens.make_current()
	coat.set_shader_parameter("image",view.get_texture())


func _follow(eye: Camera3D) -> void:
	if not view: _build()
	var shown := get_viewport().get_visible_rect().size
	if get_viewport() is SubViewport: shown = Vector2((get_viewport() as SubViewport).size)
	var high := 640. if Quality.mirrors>1 else 360.
	var want := Vector2i((shown*minf(1.,high/shown.y)).ceil())
	if view.size!=want: view.size = want
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	coat.set_shader_parameter("live",true)
	lens.fov = eye.fov
	lens.keep_aspect = eye.keep_aspect
	lens.near = eye.near
	lens.far = 60.
	lens.global_transform = turned(global_transform,eye.global_transform)
	var air := eye.environment if eye.environment else get_world_3d().environment
	if air:
		_air.ambient_light_color = air.ambient_light_color
		_air.ambient_light_energy = air.ambient_light_energy


## Where a camera stands behind the mirror. The picture comes out the wrong way
## round, for no camera can be a mirror image of itself. The shader turns it.
static func turned(plane: Transform3D,eye: Transform3D) -> Transform3D:
	var n := plane.basis.z.normalized()
	var flip := func(v: Vector3) -> Vector3: return v-2.*v.dot(n)*n
	return Transform3D(Basis(-(flip.call(eye.basis.x) as Vector3),flip.call(eye.basis.y),flip.call(eye.basis.z)),plane.origin+(flip.call(eye.origin-plane.origin) as Vector3))


# --- Water ----------------------------------------------------------------

func _age(delta: float) -> void:
	var any := false
	for i in RINGS:
		if _rings[i].w<=0.: continue
		any = true
		_rings[i].z += delta
		if _rings[i].z>2.2: _rings[i] = Vector4.ZERO
	if any: coat.set_shader_parameter("rings",_rings)


## Is a point of the world above the water?
func wet(p: Vector3) -> bool:
	var q := to_local(p)
	return q.z<.35 and q.z> -.2 and Vector2(q.x/size.x,q.y/size.y).length()<.36


func ring(p: Vector3,strong: float) -> void:
	var q := to_local(p)
	# UV runs down where Y runs up.
	_rings[_last] = Vector4(q.x,-q.y,0.,strong)
	_last = (_last+1)%RINGS
