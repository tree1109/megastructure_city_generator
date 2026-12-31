extends RefCounted
## Travel between surviving datums in metres, independent of scene objects.
const MAX_SPEED := 22.
const ACCELERATION := 11.
var levels: PackedFloat32Array
var floor_index := 0
var destination := 0
var height: float
var speed := 0.
var emergency := false


func _init(stops: PackedFloat32Array) -> void:
	levels = stops
	height = levels[0]


func moving() -> bool:
	return emergency or destination!=floor_index


func request(index: int) -> bool:
	if moving() or index<0 or index>=levels.size() or index==floor_index: return false
	destination = index
	return true


func advance(delta: float, powered := true) -> void:
	if not moving(): return
	# Once the brake trips, finish the gravity-assisted descent even if
	# power returns. The last departed stop may also be the safe stop.
	if not powered and not emergency:
		emergency = true
		speed = 0.
		destination = 0
		for n in levels.size():
			if levels[n]>height: break
			destination = n
	var goal := levels[destination]
	var slow := sqrt(2.*ACCELERATION*absf(goal-height))
	speed = move_toward(speed,minf(7. if emergency else MAX_SPEED,slow),ACCELERATION*delta)
	height = move_toward(height,goal,speed*delta)
	if height==goal:
		floor_index = destination
		speed = 0.
		emergency = false
