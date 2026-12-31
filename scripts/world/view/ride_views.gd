extends Camera3D
## Ways to look at a train for whoever rides on it: ahead from its front, back
## from its rear, from the track before it, from above, and a free one that
## keeps up with it. Every place is reckoned along the track from the middle of
## the train, so a view takes each bend with it. A train that has these fills
## in a Subject. Call step() once the train is in its new place.
const Mix := preload("res://scripts/audio/sound_mix.gd")
const UP := Vector3.UP
enum { OWN, FRONT, REAR, AHEAD, ABOVE, FREE }
const NAMES := ["旅人","車頭","車尾","正前方","上方","自由"]
const LENS := 60.
const DOWN := -.56 # The slant from above.
const ROAM := Vector2(350.,300.) # How far aside and how high the free view gets.
const LOW := .6 # Above the ground, at least.
const MOVING := .4 # From this speed on the way a train goes is settled.
const FAST := 83. # For the sound of the wind.


## What the views have to know of a train.
class Subject:
	var rail: Callable # The track so many metres down the line from the middle of the train, looking down the line.
	var way: Callable # 1 when it goes down the line, or will do so next, else -1.
	var speed: Callable
	var half := 100. # From its middle to the tip of a nose,
	var high := 4. # up to the roof,
	var cab := 2.5 # and to the eyes of a driver.
	var ground := 0. # Height of the ground in the scene.
	var of # The train itself, for the one who made this.


var subject: Subject
var kind := OWN
var pace := 20. # Of the free view, on top of that of the train.
var _way := 1
var _aside := Vector2.ZERO # Looked away from where a view points.
var _zoom := 1.
var _at := Vector3.ZERO # The free view beside the rail: right, up and back,
var _aim := Vector2.ZERO # and where it looks from there.
var _roamed := false
var _wind := AudioStreamPlayer.new()


func _ready() -> void:
	fov = LENS
	Mix.ensure()
	_wind.stream = Mix.clip("wind_gap",true)
	_wind.bus = Mix.EFFECTS
	add_child(_wind)


func active() -> bool: return kind!=OWN


## Takes up a view of a train, or puts the present one back to where it began.
func pick(which: int,train: Subject = null) -> void:
	if train:
		subject = train
		_roamed = false
	var again := which==kind
	kind = which
	# At a last stop all views keep to the ends as they were.
	if train or subject.speed.call()>MOVING: _way = subject.way.call()
	_aside = Vector2.ZERO
	_zoom = 1.
	if kind==FREE and (again or not _roamed): _begin()
	step(0.)
	make_current()


func leave() -> void:
	kind = OWN
	subject = null
	_wind.stop()


# Beside the front, where most of the train is in sight.
func _begin() -> void:
	_roamed = true
	var high := subject.high
	_at = Vector3(_way*high*5.,high*2.9,-_way*(subject.half+high*4.))
	var look := Vector3(0.,high*.5,-_way*(subject.half-high*8.))-_at
	_aim = Vector2(atan2(look.y,Vector2(look.x,look.z).length()),atan2(-look.x,-look.z))


func turn(by: Vector2) -> void:
	if kind==FREE: _aim = Vector2(clampf(_aim.x-by.y,-1.54,1.54),wrapf(_aim.y-by.x,-PI,PI))
	else: _aside = Vector2(_aside.x-by.y,wrapf(_aside.y-by.x,-PI,PI))
	step(0.)


## One notch of the wheel: closer, or faster in the free view.
func wheel(closer: bool) -> void:
	if kind==FREE: pace = clampf(pace*(1.4 if closer else 1./1.4),2.,200.)
	else: _zoom = clampf(_zoom*(.85 if closer else 1./.85),.4,3.5 if kind in [AHEAD,ABOVE] else 1.3)
	step(0.)


## `push` moves the free view: to its right, up, and back, each at most 1. With
## more than that it goes faster.
func step(delta: float,push := Vector3.ZERO) -> void:
	if kind==OWN: return
	var speed: float = subject.speed.call()
	# At its last stop a train turns back. The view stays until it leaves.
	if speed>MOVING: _way = subject.way.call()
	if kind==FREE: _roam(delta,push)
	else: _stand()
	if not _wind.stream: return
	_wind.volume_linear = .3*pow(clampf(speed/FAST,0.,1.2),1.4)
	_wind.pitch_scale = lerpf(.7,1.25,clampf(speed/FAST,0.,1.))
	if not _wind.playing: _wind.play()


static func _level(rail: Transform3D) -> Basis: return Basis(UP,atan2(rail.basis.z.x,rail.basis.z.z))


func _stand() -> void:
	var high := subject.high
	var far := subject.half+.5
	var up := subject.cab
	var look := Vector2.ZERO
	match kind:
		REAR:
			far = -far
			look.y = PI
		AHEAD:
			far += high*3.6*_zoom
			up = high*(.62+.3*minf(_zoom,1.5))
			look = Vector2(atan2(high*.5-up,high*3.6*_zoom),PI)
		ABOVE:
			up = high+high*7.*_zoom
			far += up/tan(DOWN)-high*2.
			look.x = DOWN
	var rail: Transform3D = subject.rail.call(far*_way)
	# Whoever looks out of the train leans into the bends with it.
	var mounted := kind in [FRONT,REAR]
	var stand := rail.basis if mounted else _level(rail)
	fov = clampf(LENS*_zoom,20.,85.) if mounted else LENS
	_aside.x = clampf(_aside.x,-1.54-look.x,1.54-look.x)
	global_transform = Transform3D(stand*Basis(UP,look.y+_aside.y+(0. if _way>0 else PI))*Basis(Vector3.RIGHT,look.x+_aside.x),rail.origin+stand.y*up)


func _roam(delta: float,push: Vector3) -> void:
	var rail: Transform3D = subject.rail.call(-_at.z)
	var level := _level(rail)
	var look := Basis.from_euler(Vector3(_aim.x,_aim.y,0.))
	if push!=Vector3.ZERO and delta>0.:
		_at += (look*Vector3(push.x,0.,push.z)+UP*push.y)*pace*delta
		var end := subject.half+ROAM.x
		_at = _at.clamp(Vector3(-ROAM.x,subject.ground+LOW-rail.origin.y,-end),Vector3(ROAM.x,ROAM.y,end))
		rail = subject.rail.call(-_at.z)
		level = _level(rail)
	fov = LENS
	var place := rail.origin+level*Vector3(_at.x,_at.y,0.)
	# The rail itself goes up and down, not least where the track leans.
	place.y = maxf(place.y,subject.ground+LOW)
	global_transform = Transform3D(level*look,place)
