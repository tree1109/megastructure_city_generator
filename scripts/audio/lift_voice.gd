extends AudioStreamPlayer3D
## Motor, start and stop of a lift. It hangs in the car and follows its speed,
## so every lift sounds, wherever it stands.
const Mix := preload("res://scripts/audio/sound_mix.gd")
var _top := 1.
var _on := false
var _idle := 0 # Ticks since the lift was last moved on.


## `top` is the full speed in m/s, `reach` the metres at which it fades out.
static func hang(car: Node3D, top: float, reach := 90.) -> AudioStreamPlayer3D:
	Mix.ensure()
	var voice := new()
	voice._top = top
	voice.stream = Mix.clip("lift_run",true)
	voice.bus = Mix.EFFECTS
	voice.unit_size = 6.
	voice.max_distance = reach
	voice.position = Vector3.UP*3.
	car.add_child(voice)
	return voice


# With time stopped nobody steps the lift, and its motor holds its breath.
func _physics_process(_delta: float) -> void:
	_idle += 1
	stream_paused = _idle>2


func follow(speed: float, moving: bool) -> void:
	_idle = 0
	if moving!=_on:
		_on = moving
		Mix.place(get_parent(),"lift_start" if moving else "lift_stop",Vector3.UP*.5,-7.,max_distance*.6)
		if not moving: stop()
	if not moving or not stream: return
	var share := clampf(absf(speed)/_top,0.,1.)
	volume_db = lerpf(-22.,-9.,sqrt(share))
	pitch_scale = lerpf(.7,1.2,share)
	if not playing: play(randf()*stream.get_length())
