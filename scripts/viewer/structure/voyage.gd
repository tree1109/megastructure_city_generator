extends RefCounted
## Flight from the streets to the shades. Lengths are 64-bit metres, because a
## 32-bit height is only good to 16 km out there.
const Daylight := preload("res://scripts/world/climate/ring_daylight.gd")
const Wall := preload("res://scripts/world/view/rim_wall.gd")
const Ring := Daylight.Ring
const R := Daylight.R
const STAR := Daylight.STAR
const LIGHT := Daylight.C
## Share of the clear distance covered each second, at the default speed.
const PACE := .5
const BASE := 24.
const FASTEST := 2.
## The camera node stops rising here. Everything beyond is drawn by the sky.
const PARK := 4.e6
const SHADE_GAP := 2.e7 # Flight ends this far in front of the shades.
const OUTER := 2.e11
## Height above the roofs where streaming of bays gives way to pages alone.
const CRUISE := 3200.
const LANDFALL := 2600.
var height := 0. # Above the datum, metres.
var cruising := false
var ceiling := R-Daylight.new().radius-SHADE_GAP


# Metres from the axis of the ring to the observer.
func reach() -> float:
	return R-height


# Clear distance to the surface of the star.
func star_clear(z: float) -> float:
	return sqrt(reach()*reach()+z*z)-STAR


# Clear distance to the end of the flight in front of the shades.
func shade_clear() -> float:
	return maxf(0.,ceiling-height)


# Both ends of the nearest shade along its orbit, in metres from the observer.
# Morning and evening take their hours from the day they belong to.
static func shade_ends(model: Daylight, seconds: float, local: float) -> PackedFloat64Array:
	var phase := local/Daylight.DAY
	var noon := (seconds-local)/Daylight.DAY+roundf(phase)
	var low := roundf(phase)-.5+model.hours_at(noon-1.)/48.
	var high := roundf(phase)+.5-model.hours_at(noon)/48.
	return [(low-phase)*model.pitch,(high-phase)*model.pitch]


# Clear distance to roofs or, outside the walls, to the rim.
func ring_clear(z: float, roof: float) -> float:
	var beside := maxf(0.,absf(z)-Ring.HALF)
	return maxf(0.,height-roof) if beside==0. else sqrt(pow(maxf(0.,height-Wall.HEIGHT),2.)+beside*beside)


# Close to anything the chosen speed applies. Elsewhere speed grows with the
# distance, so every doubling of the height takes the same time.
func rate(speed: float, sprint: bool, z: float, roof: float) -> float:
	var push := speed*(4. if sprint else 1.)
	var pace := minf(push/BASE*PACE,FASTEST)
	return maxf(push,pace*minf(ring_clear(z,roof),shade_clear()+SHADE_GAP*.02))


# Move `step` metres. Returns the change of X on the ground and of Z.
func advance(step: Vector3, z: float) -> Vector2:
	height += step.y
	var x := float(step.x)
	# Close to the axis a short path passes over a long stretch of ring.
	return Vector2(x*R/maxf(reach(),STAR*.5),step.z)


# End before the shades. Outside the ring stay above the walls.
func confine(z: float, floor_y: float) -> void:
	if absf(z)>Ring.HALF-1.: floor_y = maxf(floor_y,Wall.HEIGHT+2000.)
	height = clampf(height,floor_y,ceiling)


func cruise(roof: float) -> bool:
	cruising = height-roof>(LANDFALL if cruising else CRUISE)
	return cruising


static func distance(metres: float) -> String:
	if metres<10000.: return "%.1f m"%metres
	if metres<1.e7: return "%.1f km"%(metres*.001)
	if metres<1.e11: return "%.1f 萬 km"%(metres*1.e-7)
	return "%.3f 億 km"%(metres*1.e-11)


static func pace_label(rate_ms: float) -> String:
	if rate_ms<1000.: return "%.1f m/s"%rate_ms
	if rate_ms<LIGHT*.1: return "%.1f km/s"%(rate_ms*.001)
	return "%.2f 倍光速"%(rate_ms/LIGHT)
