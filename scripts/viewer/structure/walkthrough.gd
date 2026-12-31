extends Control
## One independent SubViewport. Fly or walk through the generated city without
## touching the source deck camera.
signal closed
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Deck := Stage.Deck
const Hud := Deck.Hud
const Walker := preload("res://scripts/viewer/walker.gd")
const UP := Vector3.UP
var canvas := SubViewportContainer.new()
var world := SubViewport.new()
var stage := Stage.new()
var atmosphere := preload("res://scripts/viewer/structure/deck_atmosphere.gd").new()
var daylight := preload("res://scripts/viewer/structure/daylight_panel.gd").new()
const Voyage := preload("res://scripts/viewer/structure/voyage.gd")
const SpaceView := preload("res://scripts/viewer/structure/space_view.gd")
const FILL_STOPS := 2.5 # How much brighter the fill light makes the picture.
var voyage := Voyage.new()
var space_view: SpaceView
var pace := 0. # Speed of the last flight step, m/s.
var roof := 0.
var flight_basis: Basis
var flight_fov: float
var fly := Camera3D.new()
var walker := Walker.new()
var walking := false
var speed := 24.
var home: Transform3D
var lower: float
var upper: float
var volume: Deck.Volume
var switching := false
var lod_map := preload("res://scripts/viewer/structure/stream_map.gd").new()
var lod_toggle := Button.new()
var mode_button := Button.new()
var fill_button := Button.new()
var mode := Label.new()
var coords := Label.new()
var angles := Label.new()
var seed_label := Label.new()
var hints := Label.new()
var message := Label.new()
var timeout := 0.
var rotating := false
var saved_mouse: Input.MouseMode
var captured_at := Vector2.ZERO
var _look := preload("res://scripts/viewer/mouse_look.gd").new()

# The bays that are built at once around the one to start on.
static func window(key: Vector3i) -> Array[Vector2i]:
	var corner := (Vector2i(key.x,key.z)-Vector2i.ONE*(Deck.SIDE>>1)).clampi(0,Deck.Volume.SIDE-Deck.SIDE)
	var bays: Array[Vector2i] = []
	for z in Deck.SIDE: for x in Deck.SIDE: bays.append(corner+Vector2i(x,z))
	return bays


func setup_nearby(cell: Deck.MeshView, terrain: Deck.Ground.Terrain, cells: Dictionary, yaw: float, plot: int, timeline,
		bridge: Deck.Routes.Bridge = null, tower: Deck.Routes.Tower = null) -> void:
	var net := cell.active
	var key := net.deck.key
	var corner: Vector2i = window(key)[0]
	var cached := {}
	for p in cells: cached[p] = cells[p].active
	var patch := Deck.Ground.new()
	patch.update_patch(terrain,Rect2(Vector2(corner)*Deck.Volume.BAY,Vector2.ONE*Deck.SPAN))
	_setup(net.deck,patch,Deck.routes_for(net,corner,cached),cell.after,yaw,plot,timeline,bridge,tower)
	patch.free()


func _setup(data: Deck.Space, ground: Deck.Ground, window: Dictionary, after: bool, yaw: float,
		selected: int, timeline, bridge: Deck.Routes.Bridge, tower: Deck.Routes.Tower) -> void:
	saved_mouse = Input.mouse_mode
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	canvas.stretch = true
	# Input is routed once here, including keys while the pointer is over HUD.
	canvas.mouse_filter = MOUSE_FILTER_IGNORE
	world.own_world_3d = true
	world.msaa_3d = Viewport.MSAA_4X
	canvas.add_child(world)
	world.add_child(stage)
	world.add_child(fly)
	volume = data.history.city.plan.volume
	lower = ground.low-5.
	upper = volume.top+120.
	stage.build_patch(data.history,ground,window,data.key,after)
	stage.shifted.connect(_shift_frame)
	_start(data,after,yaw,selected,bridge,tower)
	world.add_child(atmosphere)
	atmosphere.setup(data.history,after,fly,stage)
	space_view = SpaceView.new(atmosphere,volume.data.world_seed)
	if timeline:
		timeline.quality.apply(atmosphere,world)
		walker.clock = timeline.clock
		daylight.timeline = timeline
	else: walker.clock.seconds = walker.clock.DAY*.5
	world.audio_listener_enable_3d = true
	walker.setup(volume.data.world_seed)
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	walker.position = home.origin
	walker.hide()
	world.add_child(walker)
	walker.lens.environment = fly.environment
	walker.lens.compositor = fly.compositor
	walker.lens.far = fly.far
	fly.make_current()
	_locate(fly.position)
	atmosphere.sync(walker.clock)
	_hud(data.key,after)
	_refresh()
	_pointer()


func _start(data: Deck.Space, after: bool, yaw: float, selected: int,
		bridge: Deck.Routes.Bridge, tower: Deck.Routes.Tower) -> void:
	var center := data.history.built_roads.position(data.key)
	var lost := not data.record or (after and data.record.broken!=0)
	var start := center+UP*10.
	var aim := -Basis(UP,yaw).z
	if bridge:
		var a := bridge.a.door
		var b := bridge.b.door
		start = a.lerp(b,.28)+UP*3.
		aim = (b-a).normalized()
	elif tower:
		aim = (tower.center-center)*Vector3(1,0,1)
	elif selected>=0 and not lost:
		var site := data.plots[selected].site
		start = site.tap+UP*5.
		aim = site.entry-site.tap
	elif not lost and not data.roads.is_empty():
		# Look down the street most closely aligned to the deck camera.
		var best := -INF
		for road in data.roads:
			if after and road.broken: continue
			var score := aim.dot(Vector3(road.direction))
			if score>best:
				best = score
				start = center-Vector3(road.direction)*10.+UP*8.
		if best>-INF: aim = center-start+UP*8.
	fly.position = start
	fly.rotation = Vector3(-.12,atan2(-aim.x,-aim.z),0)
	home = fly.transform


# Another place to begin than the picked deck, also for the way back.
func look_from(at: Vector3, view: Vector3) -> void:
	fly.position = at
	fly.rotation = view
	home = fly.transform
	_locate(at)


func _hud(key: Vector3i, after: bool) -> void:
	var header := PanelContainer.new()
	add_child(header)
	header.add_theme_stylebox_override("panel",Hud.style(Color("#0b202fe6"),9,8))
	header.set_anchors_preset(PRESET_TOP_WIDE)
	header.offset_left = 14
	header.offset_top = 14
	header.offset_right = -14
	var row := HBoxContainer.new()
	header.add_child(row)
	row.add_theme_constant_override("separation",10)
	lod_toggle.text = "區塊 LOD   L"
	lod_toggle.focus_mode = FOCUS_NONE
	lod_toggle.toggle_mode = true
	lod_toggle.position = Vector2(14,76)
	lod_toggle.tooltip_text = "檢視實際載入的近、中、遠景。金線為巨構分區邊界"
	add_child(lod_toggle)
	lod_map.stream = stage
	add_child(lod_map)
	lod_toggle.toggled.connect(lod_map.set_visible)
	lod_toggle.button_pressed = true
	var title := Label.new()
	title.text = "  起點   /   %s%02d    ·    %d m    ·    %s   "%[String.chr(65+key.x),key.z+1,key.y,"演化後" if after else "演化前"]
	title.modulate = Deck.GOLD
	row.add_child(title)
	row.add_child(mode)
	mode.modulate = Deck.MINT
	row.add_child(coords)
	coords.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coords.size_flags_horizontal = SIZE_EXPAND_FILL
	coords.clip_text = true
	coords.modulate = Deck.DIM
	add_child(daylight)
	daylight.setup(row,walker.clock)
	daylight.inspect_star.connect(_inspect_star)
	fill_button.text = "補光   F"
	fill_button.toggle_mode = true
	fill_button.tooltip_text = "把整個畫面調亮，方便看清楚樓層內部"
	fill_button.toggled.connect(func(on: bool): atmosphere.extra_stops = FILL_STOPS if on else 0.)
	row.add_child(fill_button)
	row.add_child(mode_button)
	mode_button.pressed.connect(_toggle)
	var reset := Button.new()
	reset.text = "回選點   R"
	reset.pressed.connect(_reset)
	row.add_child(reset)
	var back := Button.new()
	back.text = "返回巨構   Esc"
	back.pressed.connect(closed.emit)
	row.add_child(back)
	for button in [fill_button,mode_button,reset,back]: button.focus_mode = FOCUS_NONE
	var footer := VBoxContainer.new()
	add_child(footer)
	footer.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	footer.grow_horizontal = GROW_DIRECTION_BOTH
	footer.minimum_size_changed.connect(footer.reset_size)
	footer.grow_vertical = GROW_DIRECTION_BEGIN
	footer.offset_top = -18
	footer.offset_bottom = -18
	footer.mouse_filter = MOUSE_FILTER_IGNORE
	for label in [message,hints]:
		footer.add_child(label)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_stylebox_override("normal",Hud.style(Color("#0b202fde"),10,7))
		label.mouse_filter = MOUSE_FILTER_IGNORE
	message.modulate = Deck.GOLD
	message.hide()
	seed_label.text = "種子  "+volume.data.caption(volume.data.world_seed)
	seed_label.mouse_filter = MOUSE_FILTER_IGNORE
	seed_label.add_theme_font_size_override("font_size",15)
	seed_label.add_theme_color_override("font_color",Deck.DIM)
	seed_label.add_theme_stylebox_override("normal",Hud.style(Color("#0b202fc4"),9,7))
	add_child(seed_label)
	seed_label.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT,PRESET_MODE_MINSIZE,14)
	angles.mouse_filter = MOUSE_FILTER_IGNORE
	angles.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	angles.add_theme_font_size_override("font_size",14)
	angles.add_theme_color_override("font_color",Deck.DIM)
	angles.add_theme_stylebox_override("normal",Hud.style(Color("#0b202fc4"),9,7))
	angles.custom_minimum_size.x = maxf(seed_label.size.x,124.)
	add_child(angles)
	angles.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT,PRESET_MODE_MINSIZE,14)
	angles.position.y -= seed_label.size.y+4.
	angles.grow_horizontal = GROW_DIRECTION_BEGIN
	angles.grow_vertical = GROW_DIRECTION_BEGIN


func _refresh() -> void:
	daylight.zenith.disabled = walking
	mode.text = "步行" if walking else "自由飛行   "+Voyage.pace_label(maxf(speed,pace))
	mode_button.text = "自由飛行   Tab" if walking else "步行   Tab"
	hints.text = "WASD 移動    ·    Shift 加速    ·    "
	if walking:
		hints.text += "空白鍵跳躍    ·    E 使用升降梯和開關    ·    移動滑鼠環視"
	else:
		hints.text += "Q 下降 / E 上升    ·    右鍵環視    ·    滾輪調速，越高越快    ·    "+("R 回選點" if voyage.cruising else "Tab 在下方落地")
		if daylight.zenith.button_pressed:
			hints.text = "天頂觀測   ·   雲與樓板會遮蔽恆星   ·   右鍵回到飛行"


func _inspect_star(on: bool) -> void:
	if on:
		flight_basis = fly.basis
		flight_fov = fly.fov
		fly.basis = Basis.looking_at(walker.clock.sun_direction,Vector3.BACK)
		fly.fov = 1.2
		# A dark filter, or the glare hides the outline of the shade.
		atmosphere.inspect_star(true)
	else:
		fly.basis = flight_basis
		fly.fov = flight_fov
		atmosphere.inspect_star(false)
	_refresh()


func _notice(text: String) -> void:
	message.text = text
	message.show()
	timeout = 3.


func _pointer() -> void:
	if walking:
		rotating = false
		if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED: _look.begin(get_viewport().get_mouse_position())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if walking or rotating else Input.MOUSE_MODE_VISIBLE


func _toggle() -> void:
	daylight.reset_lens()
	if walking:
		fly.position = walker.position+UP*Walker.EYES
		fly.rotation = Vector3(walker.pitch,walker.yaw,0)
		_fly_mode()
	elif voyage.cruising: _notice("高度太高，請先降到樓頂附近，或按 R 回選點")
	else:
		switching = true # Physics queries run on the next fixed tick.


func _fly_mode() -> void:
	walking = false
	switching = false
	rotating = false
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	walker.hide()
	fly.make_current()
	_pointer()
	_refresh()


func _shift_frame(delta: Vector3) -> void:
	fly.position += delta
	fly.reset_physics_interpolation()
	if walking: walker.translate_frame(delta)


func _reset() -> void:
	daylight.reset_lens()
	var was_walking := walking
	_fly_mode()
	stage.descend()
	stage.reset_origin()
	fly.transform = home
	voyage.height = home.origin.y
	voyage.cruising = false
	pace = 0.
	stage.last_safe = home.origin
	switching = was_walking
	message.hide()


# What a hand would reach for: a button in view, or what a train or a station
# offers here.
func _offer() -> Dictionary:
	var at := world.get_visible_rect().get_center()
	var command := stage.lift_target(walker,walker.lens.project_ray_origin(at),walker.lens.project_ray_normal(at))
	if not command.is_empty(): return {"verb":command.label,"use":func() -> String: return command.lift.feedback if command.lift.use(command,walker) else ""}
	for ride in stage.rides:
		var thing: Dictionary = ride.near(walker)
		if not thing.is_empty(): return thing
	return {}


func _use() -> void:
	var thing := _offer()
	if thing.is_empty(): return
	var said: String = thing.use.call()
	if said!="": _notice(said)


func _landing(at: Vector3) -> Vector3:
	return preload("res://scripts/world/ring/arrival.gd").landing(stage.get_world_3d().direct_space_state,at,lower-4.,walker.shape,walker.collider.position)


func _land() -> void:
	switching = false
	var foot := _landing(fly.position)
	if not foot.is_finite():
		_notice("下方沒有安全落腳點，請飛到開闊處，或按 R 回選點")
		return
	if not stage.prepare_landing(foot):
		switching = true
		return
	walking = true
	rotating = false
	walker.land(foot,fly.rotation)
	walker.lens.make_current()
	walker.process_mode = Node.PROCESS_MODE_INHERIT
	walker.show()
	message.hide()
	_pointer()
	_refresh()


func _physics_process(delta: float) -> void:
	if daylight.zenith.button_pressed: return
	stage.rebase(walker.position if walking else fly.position)
	stage.step_lifts(delta,walker if walking else null)
	if switching and stage.supported(fly.position):
		_land()
		if switching: return
	if walking:
		var p := walker.position
		walker.position = stage.follow(p)
		if walker.position.y<stage.ground_at(walker.position)-5.:
			_reset()
			_notice("已離開預覽範圍，返回選點")
		return
	var axis := Input.get_vector("move_left","move_right","move_forward","move_back")
	var rise := float(Input.is_physical_key_pressed(KEY_E))-float(Input.is_physical_key_pressed(KEY_Q))
	var direction := fly.basis*Vector3(axis.x,0,axis.y)+UP*rise
	_travel(direction.limit_length(),delta)


func _ground(p: Vector3) -> float:
	var ground := stage.ground_at(p)
	if is_finite(ground): return ground
	var x := stage.grid.world_x(p)
	var z := stage.grid.world_z(p)
	return volume.data.height_at(volume.data.along(x),volume.data.across(z))


# Highest roof of the plan below. Beyond loaded plans keep the last one.
func _roof(p: Vector3, ground: float) -> float:
	var plan: Dictionary = stage.grid.plans.get(Stage.Grid.parent(stage.grid.key_at(p)),{})
	if not plan.is_empty(): roof = plan.history.city.plan.volume.top
	return maxf(roof,ground)


func _travel(direction: Vector3, delta: float) -> void:
	# The node is exact up to the parking height. Views may also place it.
	if fly.position.y<Voyage.PARK: voyage.height = fly.position.y
	var z := float(stage.grid.world_z(fly.position))
	var ground := _ground(fly.position)
	var rate := voyage.rate(speed,Input.is_action_pressed("sprint"),z,_roof(fly.position,ground))
	var shift := voyage.advance(direction*rate*delta,z)
	var next := Vector3(fly.position.x+shift.x,0.,fly.position.z+shift.y)
	if voyage.cruise(_roof(next,ground)):
		var wide := Voyage.OUTER if voyage.height>Voyage.Wall.HEIGHT else Stage.Grid.Ring.HALF-1.
		next.z = clampf(next.z,-wide-stage.grid.world_z(Vector3.ZERO),wide-stage.grid.world_z(Vector3.ZERO))
		stage.cruise(Vector3(next.x,voyage.height,next.z))
	else:
		stage.descend()
		next.y = voyage.height
		next = stage.follow(next,false)
	voyage.confine(float(stage.grid.world_z(next)),_ground(next)-5.)
	next.y = minf(voyage.height,Voyage.PARK)
	fly.position = next
	if voyage.cruising: stage.rebase(next)
	var shown := rate if direction!=Vector3.ZERO else voyage.rate(speed,false,z,roof)
	if not is_equal_approx(shown,pace):
		pace = shown
		_refresh()


func _process(delta: float) -> void:
	timeout -= delta
	if timeout<=0.: message.hide()
	_locate(walker.position if walking else fly.position)
	daylight.tick(delta)
	if daylight.local_weather.button_pressed:
		if not walking: walker.position = fly.position
		atmosphere.sync(walker.clock,walker.weather(),walker.storms)
	else: atmosphere.sync(walker.clock)
	var at := walker.position if walking else fly.position
	if walking or at.y<Voyage.PARK: voyage.height = at.y
	space_view.sync(voyage,at,_ground(at),walker.clock,stage,delta)


func _locate(p: Vector3) -> void:
	var x := stage.grid.world_x(p)
	var z := stage.grid.world_z(p)
	walker.clock.set_ring_position(x,z)
	coords.text = "X %d   ·   Y %.1f   ·   Z %d m"%[x,p.y,z]
	if voyage.cruising: coords.text = "高 %s   ·   距遮光板 %s"%[Voyage.distance(voyage.height),Voyage.distance(voyage.shade_clear()+Voyage.SHADE_GAP)]
	if stage.at_wall: coords.text += "    ·    環帶邊界"
	elif stage.waiting: coords.text += "    ·    載入中…"
	var lens: Camera3D = walker.lens if walking else fly
	lod_map.update_view(p,lens)
	var r := lens.global_rotation_degrees
	angles.text = "水平  %+.1f°\n俯仰  %+.1f°\n視野  %.1f°"%[r.y,r.x,lens.fov]


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB: _toggle()
			KEY_L: lod_toggle.button_pressed = not lod_toggle.button_pressed
			KEY_F: fill_button.button_pressed = not fill_button.button_pressed
			KEY_R: _reset()
			KEY_E:
				if not walking: return
				_use()
			_: return
	elif event is InputEventMouseButton:
		if not rotating and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE and get_viewport().gui_get_hovered_control() is BaseButton: return
		if not rotating and lod_toggle.get_global_rect().has_point(event.position): return
		if not rotating and daylight.visible and daylight.get_global_rect().has_point(event.position): return
		if walking and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
			_use()
		elif event.button_index==MOUSE_BUTTON_RIGHT:
			if event.pressed==rotating: return
			if daylight.zenith.button_pressed:
				daylight.reset_lens()
				get_viewport().set_input_as_handled()
				return
			if walking: return
			rotating = event.pressed
			if rotating:
				captured_at = event.position
				_look.begin(captured_at)
			_pointer()
			if not rotating: get_viewport().warp_mouse(captured_at)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			if not walking:
				speed = clampf(speed*(1.5 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./1.5),2.,160.)
				_refresh()
		else: return
	elif event is InputEventMouseMotion and (rotating or walking):
		var turn := _look.turn(event,get_viewport())
		if walking: walker.look(turn)
		else:
			fly.rotation.y -= turn.x
			fly.rotation.x = clampf(fly.rotation.x-turn.y,-1.54,1.54)
	else: return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree():
		rotating = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif what==NOTIFICATION_APPLICATION_FOCUS_IN and is_inside_tree():
		_pointer()


func _exit_tree() -> void:
	if space_view: space_view.close()
	Input.mouse_mode = saved_mouse
