extends SceneTree
## Whatever lies in a car stays at its place in that car, also in the cars where
## the traveller is not, through every bend and up and down the ramps.
const Train := preload("res://scripts/world/view/metro_train.gd")
const Service := Train.Service
const View := Service.Metro.V
const PLACE := [114514,2004992,-489472]
const STEP := 1./60.
const NEAR := .5 # The origin stays behind here, so single precision drifts by some 0.3 m in 2 km.
var failures := 0


# Without the city around it.
class Line extends "res://scripts/world/view/metro_train.gd":
	func _offset(_hop: Service.Hop) -> Vector3: return Vector3.ZERO


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var view := View.new(View.Ring.new(PLACE[0]),PLACE[1],PLACE[2])
	var service := Service.new(Service.Plan.shared(view.data))
	var hops := service.survey(Rect2i(Vector2i((view.x>>8)-(View.SIDE>>1),(view.z>>8)-(View.SIDE>>1)),Vector2i.ONE*View.SIDE))
	service.adopt(hops)
	for hop: Service.Hop in hops: hop.state = Service.OPEN
	var train := Line.new()
	root.add_child(train)
	train.setup(null)
	train.service = service
	var actor := CharacterBody3D.new()
	root.add_child(actor)
	var items := []
	train.carried.connect(func(moved: Transform3D,holds: Callable) -> void:
		for item in items: if holds.call(item.pos)>=0: item.pos = moved*item.pos)
	var unit: Train.Unit = train._unit()
	train.units.append(unit)
	var rides := 0
	for hop: Service.Hop in hops:
		if hop.slot<0: continue
		for flipped in [false,true]:
			rides += 1
			service.now = 1000.*Service.EVERY+hop.slot*Service.EVERY/Service.SLOTS
			unit.train = service._train(hop,1,1000)
			unit.flipped = flipped
			train._set_down(unit,Vector3.ZERO)
			train._mine = unit
			# The traveller stands in one of the cars, something lies at both ends of each.
			var mine := rides%Service.CARS
			var stand := Vector3(0,1.12,0)
			actor.global_position = unit.cars[mine].transform*stand
			items.clear()
			for n in Service.CARS: for z: float in [-5.,2.,5.]: items.append({"car":n,"at":Vector3(.3,1.12,z),"pos":unit.cars[n].transform*Vector3(.3,1.12,z)})
			var worst := 0.
			var t := 0.
			while t<hop.run()-1.:
				t += STEP
				service.now += STEP
				train._advance(actor)
				for item in items: worst = maxf(worst,item.pos.distance_to(unit.cars[item.car].transform*item.at))
			check(worst<NEAR,"Things stay in their car over %d m%s: %.2f m off"%[hop.length," backwards" if flipped else "",worst])
			check(actor.global_position.distance_to(unit.cars[mine].transform*stand)<NEAR,"The traveller stays in car %d"%mine)
	check(rides>=6,"Enough rides: %d"%rides)
	print("Metro items: %d rides, %d failures"%[rides,failures])
	quit(int(failures>0))
