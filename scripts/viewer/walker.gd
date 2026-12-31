extends CharacterBody3D
## An unseen pair of eyes on foot, 1.7 m tall, to walk the city at street level.
## Lifts and trains take it along through carried().
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Weather := preload("res://scripts/world/climate/world_weather.gd")
const HEIGHT := 1.7
const EYES := 1.58
const RADIUS := .24
const WALK := 1.8 # m/s. Streets are long, so this is a brisk walk,
const RUN := 6. # and this a good run.
const STEP := .32 # The highest kerb it walks up without a jump.
const JUMP := 3.6
var lens := Camera3D.new()
var shape := CapsuleShape3D.new()
var collider := CollisionShape3D.new()
var clock := preload("res://scripts/world/climate/world_clock.gd").new()
var storms: Storms
var yaw := 0.
var pitch := 0.
var _weather := Weather.new()
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func setup(seed_value: int) -> void:
	storms = Storms.new(seed_value)
	collision_layer = 4
	floor_snap_length = .28
	floor_max_angle = deg_to_rad(50.)
	shape.radius = RADIUS
	shape.height = HEIGHT
	collider.shape = shape
	collider.position.y = HEIGHT*.5
	add_child(collider)
	lens.position.y = EYES
	lens.near = .05
	add_child(lens)


func look(turn: Vector2) -> void:
	yaw = wrapf(yaw-turn.x,-PI,PI)
	pitch = clampf(pitch-turn.y,-1.42,1.42)
	lens.rotation = Vector3(pitch,yaw,0.)


func land(at: Vector3, view: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	yaw = view.y
	pitch = clampf(view.x,-.42,.2)
	look(Vector2.ZERO)
	reset_physics_interpolation()


func weather() -> Dictionary:
	return storms.apply(_weather.sample(clock),clock,clock.x,clock.z,global_position.y,null)


## Whatever it stands in has moved. See ride_along.gd.
func carried(moved: Transform3D, _pace := NAN) -> void:
	global_position = moved*global_position
	yaw = wrapf(yaw+moved.basis.get_euler().y,-PI,PI)
	look(Vector2.ZERO)


## The origin of the scene has moved.
func translate_frame(delta: Vector3) -> void:
	global_position += delta
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var axis := Input.get_vector("move_left","move_right","move_forward","move_back")
	var way := Basis(Vector3.UP,yaw)*Vector3(axis.x,0.,axis.y)*(RUN if Input.is_action_pressed("sprint") else WALK)
	var level := Vector3(velocity.x,0.,velocity.z).move_toward(way,delta*(24. if is_on_floor() else 6.))
	velocity.x = level.x
	velocity.z = level.z
	if not is_on_floor(): velocity.y -= _gravity*delta
	elif Input.is_action_just_pressed("jump"): velocity.y = JUMP
	if is_on_floor() and velocity.y<=0.: _climb(level*delta)
	move_and_slide()


# Kerbs, sills and the odd stair stop a capsule. Goes up where the way is
# clear a little higher and there is something to stand on.
func _climb(ahead: Vector3) -> void:
	if ahead.length_squared()<1e-8 or not test_move(global_transform,ahead): return
	var up := global_transform.translated(Vector3.UP*STEP)
	if test_move(global_transform,Vector3.UP*STEP) or test_move(up,ahead): return
	var reach := ahead.normalized()*maxf(ahead.length(),.06)
	var hit := KinematicCollision3D.new()
	if not test_move(up.translated(reach),Vector3.DOWN*STEP,hit) or hit.get_normal().y<.64: return
	global_position.y += STEP+hit.get_travel().y
