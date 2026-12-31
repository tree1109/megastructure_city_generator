extends CompositorEffect
## Runs the cloud volumes at half resolution before transparent objects.
## CloudView prepares the values, the composite material shows the result.
const FOLDER := "res://shaders/world/clouds/"
const NOISE := 128
const COLUMN := 1024
const COLUMN_TEXEL := 80.
const BLOCK_BYTES := 1296 # Match cloud_block.glslinc.
const HISTORY := .88
const BAKE := 4

var values := PackedFloat32Array() # Written by CloudView, everything but the camera.
var origin := Vector2.ZERO # Stage origin in metres since the map anchor.
# Textures of the rendering device, looked up in set_values.
var map_a := RID()
var map_b := RID()
var map_c := RID()
var roofs := RID() # Highest surfaces, from RoofShade.
var planes := Vector2(.09,30000.) # Overridden by the camera each frame.
var light := Texture2DRD.new()
var range_map := Texture2DRD.new()
var ready := false
var restart := true

var _rd: RenderingDevice
var _pipes := {}
var _shaders := {}
var _made: Array[RID] = []
var _targets := {}
var _old: Array[RID] = []
var _size := Vector2i.ZERO
var _noise: RID
var _column: RID
var _smooth: RID
var _tiled: RID
var _point: RID
var _block: RID
var _bare: RID # Stands in for the roof map in scenes without a city.
var _empty: RID # Shown until the first frame has been marched.
var _frame := 0
var _corner := Vector2.ZERO # First column texel of the last bake.
var _last_view := Transform3D()
var _last_origin := Vector2.ZERO
var _lock := Mutex.new()
var _seconds := 0.
var _mapped := 0.
var _last_seconds := 0.
var _last_map := 0.


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_SKY
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_start)


func _notification(what: int) -> void:
	if what!=NOTIFICATION_PREDELETE or not _rd: return
	var list: Array[RID] = _made.duplicate()
	for key in _targets: list.append(_targets[key])
	list.append_array(_old)
	# The last reference can go away on the main or weather worker thread.
	# Keep the output wrappers alive until the rendering device can detach them.
	RenderingServer.call_on_render_thread(_dispose_handles.bind(list,light,range_map))


static func _dispose_handles(list: Array[RID], picture: Texture2DRD, distances: Texture2DRD) -> void:
	var rd := RenderingServer.get_rendering_device()
	if not rd: return
	# Materials may outlive the camera that owns the effect.
	picture.texture_rd_rid = RID()
	distances.texture_rd_rid = RID()
	for id in list:
		if id.is_valid(): rd.free_rid(id)


func set_values(next: PackedFloat32Array, at: Vector2, a: Texture2D, b: Texture2D, c: Texture2D, seconds: float, mapped: float, clip: Vector2, roof: Texture2DArray = null) -> void:
	var ta := RenderingServer.texture_get_rd_texture(a.get_rid())
	var tb := RenderingServer.texture_get_rd_texture(b.get_rid())
	var tc := RenderingServer.texture_get_rd_texture(c.get_rid())
	var tops := RenderingServer.texture_get_rd_texture(roof.get_rid()) if roof else RID()
	_lock.lock()
	_seconds = seconds
	_mapped = mapped
	planes = clip
	values = next
	origin = at
	map_a = ta
	map_b = tb
	map_c = tc
	roofs = tops
	_lock.unlock()


func _start() -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd: return
	for step in ["noise","column","march","blend"]:
		var file: RDShaderFile = load(FOLDER+"cloud_%s.glsl"%step)
		var spirv := file.get_spirv()
		if not spirv.compile_error_compute.is_empty():
			push_error("Cloud %s: %s"%[step,spirv.compile_error_compute])
			return
		_shaders[step] = _rd.shader_create_from_spirv(spirv)
		_pipes[step] = _rd.compute_pipeline_create(_shaders[step])
		_made.append(_shaders[step])
	_point = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST,RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_smooth = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR,RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	_tiled = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR,RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)
	_block = _rd.uniform_buffer_create(BLOCK_BYTES)
	_noise = _texture(Vector3i(NOISE,NOISE,NOISE),RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
	_column = _texture(Vector3i(COLUMN,COLUMN,1),RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	_made.append_array([_block,_noise,_column])
	var group := Vector3i.ONE*ceili(NOISE/4.)
	_run("noise",[_image(0,_noise)],group)
	_empty = _texture(Vector3i(4,4,1),RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	_rd.texture_clear(_empty,Color(0.,0.,0.,0.),0,1,0,1)
	_made.append(_empty)
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R16_SFLOAT
	f.width = 4
	f.height = 4
	f.array_layers = 2
	f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_bare = _rd.texture_create(f,RDTextureView.new())
	_made.append(_bare)
	_publish.call_deferred(_empty,_empty)
	ready = true


func _sampler(filter: RenderingDevice.SamplerFilter, repeat: RenderingDevice.SamplerRepeatMode) -> RID:
	var s := RDSamplerState.new()
	s.min_filter = filter
	s.mag_filter = filter
	s.repeat_u = repeat
	s.repeat_v = repeat
	s.repeat_w = repeat
	var id := _rd.sampler_create(s)
	_made.append(id)
	return id


func _texture(size: Vector3i, format: RenderingDevice.DataFormat) -> RID:
	var f := RDTextureFormat.new()
	f.format = format
	f.width = size.x
	f.height = size.y
	f.depth = size.z
	f.texture_type = RenderingDevice.TEXTURE_TYPE_3D if size.z>1 else RenderingDevice.TEXTURE_TYPE_2D
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT|RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT|RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	return _rd.texture_create(f,RDTextureView.new())


func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids: u.add_id(id)
	return u


func _image(binding: int, id: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_IMAGE,binding,[id])


func _read(binding: int, id: RID, sampler: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,binding,[sampler,id])


func _run(step: String, uniforms: Array[RDUniform], groups: Vector3i) -> void:
	var uniform_set := UniformSetCacheRD.get_cache(_shaders[step],0,uniforms)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list,_pipes[step])
	_rd.compute_list_bind_uniform_set(list,uniform_set,0)
	_rd.compute_list_dispatch(list,groups.x,groups.y,groups.z)
	_rd.compute_list_end()


# Materials keep their textures bound, so these change only on the main thread
# and the old ones stay alive until the new ones are in use.
func _publish(picture: RID, distances: RID, retired: Array[RID] = []) -> void:
	light.texture_rd_rid = picture
	range_map.texture_rd_rid = distances
	if retired.is_empty(): return
	# Wait for materials to rebind. A later resize can already be queued.
	await RenderingServer.frame_post_draw
	RenderingServer.call_on_render_thread(_release.bind(retired))


func _release(retired: Array[RID]) -> void:
	for id in retired:
		_old.erase(id)
		_rd.free_rid(id)


func _resize(size: Vector2i) -> Array[RID]:
	_size = size
	var retired: Array[RID] = []
	for key in _targets: retired.append(_targets[key])
	_old.append_array(retired)
	var half := Vector3i(ceili(size.x*.5),ceili(size.y*.5),1)
	var few := Vector3i(ceili(half.x*.5),ceili(half.y*.5),1)
	for key in ["even","odd","shown"]: _targets[key] = _texture(half,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	_targets.fresh = _texture(few,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	_targets.fresh_range = _texture(few,RenderingDevice.DATA_FORMAT_R32G32_SFLOAT)
	_targets.range = _texture(half,RenderingDevice.DATA_FORMAT_R32G32_SFLOAT)
	restart = true
	return retired


# Never call RenderingServer in here. Any call first runs what other threads
# have queued. When a worker reads a mesh back for its collision shape, that
# ends the frame halfway, the multisampled picture is dropped and the whole
# view shows noise for one frame.
func _render_callback(_type: int, data: RenderData) -> void:
	if not ready: return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := data.get_render_scene_data()
	if not buffers or not scene: return
	_lock.lock()
	var list := values.duplicate()
	var at := origin
	var ta := map_a
	var tb := map_b
	var tc := map_c
	var tops := roofs
	var clip := planes
	var seconds := _seconds
	var mapped := _mapped
	_lock.unlock()
	if list.is_empty(): return
	var size := buffers.get_internal_size()
	if size.x<8 or size.y<8: return
	# A map upload can lag behind a window resize. Keep the last complete
	# pair bound until all inputs are ready and both outputs have been written.
	var depth := buffers.get_depth_texture()
	for id in [ta,tb,tc]:
		if not id.is_valid() or not _rd.texture_is_valid(id): return
	if not depth.is_valid(): return
	var resized := size!=_size
	var retired: Array[RID]
	if resized: retired = _resize(size)
	var half := Vector2i(ceili(size.x*.5),ceili(size.y*.5))
	var view := scene.get_cam_transform()
	var lens := scene.get_cam_projection()
	# A floating origin moves the stage below a still camera.
	var shift := at-_last_origin
	var jump := (view.origin+Vector3(shift.x,0.,shift.y)).distance_to(_last_view.origin)
	var elapsed := absf(seconds-_last_seconds)
	var new_map := mapped!=_last_map
	if jump>400. or elapsed>2400. or absf(mapped-_last_map)>2400.: restart = true
	var before := _last_view.affine_inverse()*Transform3D(Basis.IDENTITY,Vector3(shift.x,0.,shift.y))
	var head := PackedFloat32Array()
	for m: Transform3D in [view,before]:
		for v in [m.basis.x,m.basis.y,m.basis.z]: head.append_array([v.x,v.y,v.z,0.])
		head.append_array([m.origin.x,m.origin.y,m.origin.z,1.])
	head.append_array([1./absf(lens.x.x),1./absf(lens.y.y),clip.x,clip.y])
	head.append_array([view.origin.x,view.origin.y,view.origin.z,float(_frame%4096)])
	head.append_array([half.x,half.y,size.x,size.y])
	list = head+list
	# Column texels stay on one grid while the camera moves. Clouds drift about
	# a metre in four frames, far less than a texel, so not every frame bakes.
	# At accelerated time the field changes enough to need a fresh column
	# every frame. Avoid retaining a long trail behind moving towers.
	var fast := smoothstep(5.,60.,elapsed)
	var bake := restart or new_map or fast>0. or shift!=Vector2.ZERO or _frame%BAKE==0
	if bake: _corner = (Vector2(view.origin.x,view.origin.z)/COLUMN_TEXEL-Vector2.ONE*COLUMN*.5).floor()*COLUMN_TEXEL
	list[COLUMN_AT] = _corner.x
	list[COLUMN_AT+1] = _corner.y
	list[HISTORY_AT] = 0. if restart else lerpf(HISTORY,.56,fast)
	if not tops.is_valid() or not _rd.texture_is_valid(tops):
		tops = _bare
		list[ROOF_ENABLED_AT] = 0. # Never index the small fallback as a full roof atlas.
	var bytes := list.to_byte_array()
	bytes.resize(BLOCK_BYTES)
	_rd.buffer_update(_block,0,BLOCK_BYTES,bytes)
	var block := _uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER,0,[_block])
	var now: RID = _targets.even if _frame%2==0 else _targets.odd
	var past: RID = _targets.odd if _frame%2==0 else _targets.even
	var groups := Vector3i(ceili(half.x/8.),ceili(half.y/8.),1)
	if bake: _run("column",[block,_read(1,ta,_smooth),_read(2,tb,_smooth),_image(3,_column)],Vector3i(COLUMN/8,COLUMN/8,1))
	_run("march",[block,_read(1,depth,_point),_read(2,_column,_smooth),_read(3,_noise,_tiled),_read(4,tb,_smooth),
		_image(5,_targets.fresh),_image(6,_targets.fresh_range),_read(7,tc,_smooth),_read(8,tops,_point)],Vector3i(ceili(half.x/16.),ceili(half.y/16.),1))
	_run("blend",[block,_read(1,_targets.fresh,_point),_read(2,_targets.fresh_range,_point),_read(3,past,_smooth),_image(4,now),_image(5,_targets.shown),
		_read(6,depth,_point),_image(7,_targets.range)],groups)
	if resized: _publish.call_deferred(_targets.shown,_targets.range,retired)
	_last_view = view
	_last_seconds = seconds
	_last_map = mapped
	_last_origin = at
	_frame += 1
	restart = false


# Offsets in floats: two matrices, lens, eye, size, light, edge, map, column.
const HISTORY_AT := 32+12+3
const COLUMN_AT := 32+12+4+4+4
const ROOF_ENABLED_AT := BLOCK_BYTES/4-9 # roof.w, followed by room and walls.
