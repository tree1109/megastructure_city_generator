extends Node3D
## The bay owns the cab, landings and controls. World shifts move the whole
## assembly together. Only the active passenger and the vehicles standing in
## the car follow the vertical motion.
const Access := preload("res://scripts/world/ring/core_access.gd")
const Drive := preload("res://scripts/world/ring/lift_drive.gd")
const Board := preload("res://scripts/world/view/service_panel.gd")
const Voice := preload("res://scripts/audio/lift_voice.gd")
var station: Board
var feedback := ""
var notices: Array[Label3D] = []
var _version := -1
const AMBER := "d49234"
const EDGE := "343c40"
const PANEL := "162b33"
const UP := Vector3.UP
const CALL := Vector3(-4.14,1.35,2.17)
const SWITCH := Vector3(2.83,1.42,0.)
const BUTTON := Vector3(.23,.82,.96)
var plan: Access
var _paint: ShaderMaterial
var drive: Drive
var car := StaticBody3D.new()
var _voice: Voice
var barriers: Array[StaticBody3D] = []
var cabin_gate: StaticBody3D
var indicators: Array[Label3D] = []
var passenger := false
var vehicles := [] # All those of the world, set with every step.
var freight := [] # Those travelling with the car.
const ROOM := Vector4(-3.03,2.7,-2.6,2.6) # Free floor of the car, X then Z.
const DOORWAY := -3.86 # A vehicle this far out is clear of the landing gate.
const SEATED := 4.6 # Reach of a driver who cannot step up to the button.


func setup(access: Access, bay) -> void:
	plan = access
	_paint = bay.coat(preload("res://shaders/world/core_paint.gdshader"))
	drive = Drive.new(plan.levels)
	position = Vector3(plan.center.x+Access.LIFT_X,0.,plan.center.z)
	name = "MaintenanceLift"
	for n in plan.levels.size():
		var base := UP*plan.levels[n]
		_entrance(bay,n)
		for side: float in [-1.,1.]:
			bay._box(position+base+Vector3(-3.83,1.95,side*2.65),Vector3(.35,4.,.45),AMBER,true,false,Basis.IDENTITY,bay.Finish.STEEL)
			# Fence the two shoulders of the boarding area.
			bay._box(position+base+Vector3(-4.6,.65,side*4.55),Vector3(.13,1.3,3.6),EDGE,true)
		bay._box(position+base+Vector3(-3.87,3.8,0.),Vector3(.44,.92,5.8),PANEL,true)
		notices.append(_label(self,base+Vector3(-4.11,3.8,0.),"維修梯   /   "+plan.title(n),.0068))
		bay._box(position+base+CALL,BUTTON,PANEL,true)
		_label(self,base+CALL+Vector3.LEFT*.13,"呼叫",.006)
		var gate := _gate(self,base+Vector3.LEFT*3.74)
		barriers.append(gate)
	add_child(car)
	car.set_meta(&"no_item_drop",true)
	car.collision_layer = 3
	car.position.y = drive.height
	_box(car,Vector3.DOWN*.17,Vector3(6.62,.34,5.64),EDGE)
	_box(car,UP*4.25,Vector3(6.62,.26,5.64),AMBER)
	for side: float in [-1.,1.]:
		_box(car,Vector3(0,.55,side*2.72),Vector3(6.58,1.1,.19),AMBER)
		for x: float in [-3.13,0.,3.13]:
			_box(car,Vector3(x,2.58,side*2.72),Vector3(.17,3.2,.19),EDGE)
	_box(car,Vector3(3.18,2.,0.),Vector3(.24,4.2,5.6),EDGE)
	_box(car,Vector3(2.99,1.77,0.),Vector3(.16,1.98,3.48),PANEL)
	_box(car,Vector3(2.89,2.71,0.),Vector3(.08,.1,3.48),AMBER)
	_label(car,Vector3(2.89,2.28,0.),"維修升降梯",.007)
	for side: float in [-1.,1.]:
		var at := SWITCH+Vector3.BACK*side*.82
		_box(car,at,BUTTON,EDGE)
		_box(car,at+UP*.36,Vector3(.25,.08,.96),AMBER)
		indicators.append(_label(car,at+Vector3.LEFT*.14,"",.004))
	cabin_gate = _gate(car,Vector3.LEFT*3.14)
	_sync_gates()


func connect_grid(grid: Board.Grid, c: Vector2i, now: float) -> void:
	station = Board.new(grid,c,self)
	station.now = now
	_dock(grid.changes.get("landing",{}).get(c,0))
	_refresh_power()


func disconnect_grid() -> void:
	if not station: return
	station.network.motor(station.cell,false)
	# Leaving the world on the way still arrives, with all that stands inside.
	if drive.moving(): _dock(drive.destination)


# The car stays at the landing where it was left, also for bays loaded anew.
func _dock(n: int) -> void:
	if n<0 or n>=plan.levels.size() or (n==drive.floor_index and not drive.moving()): return
	var rise := plan.levels[n]-drive.height
	drive = Drive.new(plan.levels)
	drive.floor_index = n
	drive.destination = n
	drive.height = plan.levels[n]
	car.position.y = drive.height
	for vehicle in freight: vehicle.lifted(rise)
	_arrive()


func _arrive() -> void:
	passenger = false
	for vehicle in freight: vehicle.release()
	freight.clear()
	if station: station.network.changes.get_or_add("landing",{})[station.cell] = drive.floor_index
	_sync_gates()


# 1 with the whole hull on the floor of the car, 0 clear of it, -1 between.
func stands(vehicle) -> int:
	var pose: Transform3D = car.global_transform.affine_inverse()*vehicle.global_transform
	if absf(pose.origin.y)>.5: return 0
	var half: Vector3 = vehicle.row.hull*.5
	var low := Vector2.INF
	var high := -Vector2.INF
	for x: float in [-half.x,half.x]:
		for z: float in [-half.z,half.z]:
			var p := pose*Vector3(x,0.,z)
			low = low.min(Vector2(p.x,p.z))
			high = high.max(Vector2(p.x,p.z))
	if high.x<DOORWAY or low.x>3.4 or high.y<-2.9 or low.y>2.9: return 0
	return 1 if low.x>=ROOM.x and high.x<=ROOM.y and low.y>=ROOM.z and high.y<=ROOM.w else -1


# The traveller on foot, or the vehicle under the driver.
static func _base(actor: CharacterBody3D) -> Node3D:
	var mount = actor.get("mount")
	return mount if mount else actor


static func _chest(actor: CharacterBody3D) -> Vector3:
	return actor.global_position+UP*(.6 if actor.get("mount") else 1.28)


func _refresh_power() -> void:
	_version = station.network.version
	station.refresh()
	for n in notices.size():
		notices[n].text = "維修梯  /  "+plan.title(n)+"  ·  "+station.supply()
		notices[n].modulate = Color("fff2ca") if station.powered() else Board.RED
	_sync_gates()


func _entrance(bay, n: int) -> void:
	var d := plan.directions[n]
	var b := Basis.looking_at(-d,UP)
	var at := plan.bridge(n)[0]+d*12.
	for side: float in [-1.,1.]:
		bay._box(at+b.x*side*1.55+UP*1.96,Vector3(.14,3.94,.14),AMBER,true,false,b,bay.Finish.STEEL)
	bay._box(at+UP*3.6,Vector3(3.32,.86,.19),PANEL,false,false,b,bay.Finish.PAINT)
	var guide := _label(self,at-position+UP*3.6+d*.11,"維修梯",.0088)
	guide.basis = b
	guide.double_sided = false


func _gate(parent: Node3D, at: Vector3) -> StaticBody3D:
	var door := StaticBody3D.new()
	door.set_meta(&"no_item_drop",true)
	parent.add_child(door)
	door.position = at
	_box(door,UP*.59,Vector3(.14,1.18,5.3),EDGE)
	_box(door,UP*1.21,Vector3(.18,.15,5.3),AMBER)
	return door


func _sync_gates() -> void:
	for n in barriers.size():
		var closed := drive.moving() or n!=drive.floor_index
		barriers[n].visible = closed
		barriers[n].collision_layer = 3 if closed else 0
	cabin_gate.visible = drive.moving()
	cabin_gate.collision_layer = 3 if drive.moving() else 0
	for i in 2:
		var target := drive.floor_index+(2*i-1)
		var available := target>=0 and target<plan.levels.size()
		indicators[i].text = (("↑\n" if i else "↓\n")+plan.title(target)) if available else "—"
		if drive.moving():
			var going_up := drive.destination>drive.floor_index
			indicators[i].text = plan.title(drive.destination) if going_up==bool(i) else "—"
		if drive.emergency: indicators[i].text = "緊急\n停靠"
		elif station and not station.powered(): indicators[i].text = "停電"


func _label(parent: Node3D, at: Vector3, words: String, scale_m: float) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.font_size = 56
	label.pixel_size = scale_m
	label.modulate = Color("fff2ca")
	label.outline_size = 9
	label.position = at
	label.rotation.y = -PI*.5
	label.visibility_range_end = 110.
	parent.add_child(label)
	return label


func _box(parent: StaticBody3D, at: Vector3, size: Vector3, ink: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _paint
	part.set_instance_shader_parameter("ink",Color(ink))
	part.position = at
	parent.add_child(part)
	var obstacle := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	obstacle.shape = shape
	obstacle.position = at
	parent.add_child(obstacle)


func inside(actor: CharacterBody3D) -> bool:
	if actor.get("mount"): return stands(actor.mount)==1
	var p := car.to_local(actor.global_position)
	return absf(p.y)<.35 and absf(p.x)<2.55 and absf(p.z)<2.15


func pick(actor: CharacterBody3D, eye: Vector3, ray: Vector3, limit: float) -> Dictionary:
	var aboard := inside(actor)
	var at := to_local(_base(actor).global_position)
	if absf(at.x)>8. or absf(at.z)>7.5: return {}
	for n in plan.levels.size():
		if absf(at.y-plan.levels[n])>.42: continue
		if station and not aboard and at.z< -1.:
			var hit_panel := station.pick(self,n,actor,eye,ray,limit)
			if not hit_panel.is_empty(): return hit_panel
		if drive.moving(): return {}
		for step in ([-1,1] if aboard else [0]):
			var target: int = n+step
			if target<0 or target>=plan.levels.size() or target==drive.floor_index: continue
			var panel := SWITCH+Vector3.BACK*float(step)*.82 if aboard else CALL
			var pos := to_global(panel+UP*plan.levels[n])
			var hit = AABB(pos-BUTTON*.5,BUTTON).grow(.024).intersects_ray(eye,ray)
			if hit==null or eye.distance_to(hit)>=limit: continue
			var command := {"kind":"lift","lift":self,"destination":target,"ride":aboard,
				"button":AABB(pos-BUTTON*.5,BUTTON),
				"point":hit,"distance":eye.distance_to(hit),"label":("搭乘至 "+plan.title(target)) if aboard else "呼叫維修梯"}
			if station and not station.powered(): command.label = "停電，請用門外左側維修盤"
			if reachable(command,actor) and _clear(eye,hit,actor): return command
	return {}


func _clear(from: Vector3, to: Vector3, actor: CharacterBody3D) -> bool:
	var ignored: Array[RID] = [actor.get_rid()]
	if actor.get("mount"): ignored.append(actor.mount.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(from,to-from.direction_to(to)*.045,1|8,ignored)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func reachable(command: Dictionary, actor: CharacterBody3D) -> bool:
	if not is_inside_tree() or inside(actor)!=command.ride: return false
	if command.has("switch"):
		if not station or command.label!=station.action(command.landing,command.switch): return false
	elif drive.moving(): return false
	var chest := _chest(actor)
	return chest.distance_to(command.point)<(SEATED if actor.get("mount") else 2.6) and _clear(chest,command.point,actor)


func use(command: Dictionary, actor: CharacterBody3D) -> bool:
	if not reachable(command,actor): return false
	feedback = command.label
	if command.has("switch"):
		var before: int = station.network.version
		feedback = station.operate(command.landing,command.switch,actor)
		if command.switch!=Board.WATER and station.network.version!=before:
			Voice.Mix.place(self,"switch_on" if station.powered() else "switch_off",to_local(command.point),-10.)
		_refresh_power()
		return true
	return send(command.destination,command.ride)


# Landings a driver can choose from the seat, by what the choice is called.
func offers(actor: CharacterBody3D) -> Dictionary:
	var rides := {}
	if drive.moving(): return rides
	if inside(actor):
		for n in range(plan.levels.size()-1,-1,-1):
			if n!=drive.floor_index: rides["搭乘至 "+plan.title(n)] = send.bind(n,true)
		return rides
	var at := to_local(_base(actor).global_position)
	if at.x< -9. or at.x>DOORWAY or absf(at.z)>6.: return rides
	for n in plan.levels.size():
		if n!=drive.floor_index and absf(at.y-plan.levels[n])<.42: rides["呼叫維修梯"] = send.bind(n,false)
	return rides


func send(destination: int, ride: bool) -> bool:
	feedback = ("前往 " if ride else "維修梯前往 ")+plan.title(destination)
	if station and not station.powered():
		feedback = "停電，請用門外左側維修盤"
		return true
	for vehicle in vehicles:
		if stands(vehicle)<0:
			feedback = vehicle.row.title+"擋住閘門，請整台開進去或開出來"
			return true
	if not drive.request(destination): return false
	if station: station.network.motor(station.cell,true)
	if not _voice: _voice = Voice.hang(car,Drive.MAX_SPEED,140.)
	passenger = ride
	for vehicle in vehicles:
		if stands(vehicle)==0: continue
		vehicle.board_lift(self)
		freight.append(vehicle)
	_sync_gates()
	return true


func step(delta: float, actor: CharacterBody3D) -> void:
	if station and _version!=station.network.version: _refresh_power()
	if not drive.moving(): return
	if passenger:
		# A sprint into the side rail must not release a passenger. A debug
		# teleport or leaving walking mode, on the other hand, ends the ride.
		var rel := car.to_local(_base(actor).global_position) if actor else Vector3.INF
		passenger = absf(rel.x)<3.4 and absf(rel.z)<2.9 and absf(rel.y)<.75
	if station and not drive.emergency:
		station.network.consume(station.cell,delta)
	var braking := drive.emergency
	drive.advance(delta,not station or station.powered())
	if station and (not drive.moving() or drive.emergency):
		station.network.motor(station.cell,false)
	if braking!=drive.emergency: _sync_gates()
	if _voice: _voice.follow(drive.speed,drive.moving())
	var rise := drive.height-car.position.y
	car.position.y = drive.height
	for vehicle in freight: vehicle.lifted(rise)
	# Commit the moving floor before the traveller's floor snap runs this tick.
	car.force_update_transform()
	if passenger and actor.get("mount"):
		actor.global_position.y += rise
	elif passenger:
		# Keep the body inside the cage even when sprinting into a moving
		# wall. The player's normal physics still runs for needs and clothing.
		var local := car.to_local(actor.global_position)
		local.y = .003
		local.x = clampf(local.x,-2.32,2.32)
		local.z = clampf(local.z,-1.96,1.96)
		actor.global_position = car.to_global(local)
		actor.velocity = Vector3.ZERO
	if not drive.moving():
		_arrive()
		if station: _refresh_power()
