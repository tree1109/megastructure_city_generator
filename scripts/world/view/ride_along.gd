extends RefCounted
## Takes along whoever and whatever stands in something that has moved. Call it
## for a car before the car itself is set down at its new place.


## `holds` tells whether a point is inside. The one who sits in a vehicle comes
## with the vehicle. A train adds its speed in m/s.
static func carry(moved: Transform3D,holds: Callable,actor: CharacterBody3D,vehicles: Array,pace := NAN) -> bool:
	if moved.is_equal_approx(Transform3D.IDENTITY) and moved.origin==Vector3.ZERO: return aboard(holds,actor)
	var turn := moved.basis.get_euler().y
	var riding := aboard(holds,actor)
	for vehicle in vehicles:
		if not holds.call(vehicle.global_position+Vector3.UP*.3): continue
		vehicle.global_transform = moved*vehicle.global_transform
		vehicle.yaw = wrapf(vehicle.yaw+turn,-PI,PI)
		vehicle._facing = vehicle.yaw
		if not vehicle.stream: vehicle.spot = vehicle.global_position
	if riding: actor.carried(moved,pace)
	return riding


static func aboard(holds: Callable,actor: CharacterBody3D) -> bool:
	return actor!=null and actor.is_visible_in_tree() and holds.call(actor.global_position+Vector3.UP*.3)
