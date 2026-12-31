extends RefCounted
## Orthographic navigation and detail bands for the world viewer and journal.
## Heights are vertical viewport extents, independent of window resolution.
const STREET := 1280.
const STREET_EXIT := 1536.
const SKYLINE := 2304.
const SKYLINE_EXIT := 2560.
const STOREY := 4096. # The journal shows one storey alone up to here,
const WHOLE := 6144. # and all of them from here.
const CITY := 8192.
const TERRAIN := CITY*2.
const LAST_LEVEL := 8
const SAMPLE_PIXELS := 8.
const OVERLAP := 1.2
const DRAG := 4.


static func turn(yaw: float, tilt: float, motion: Vector2, minimum := .04) -> Vector2:
	return Vector2(yaw-motion.x*.008,clampf(tilt+motion.y*.008,minimum,PI*.5))


static func camera_offset(axes: Basis, pixel: Vector2, viewport: Vector2, extent: float) -> Vector3:
	var shift := (pixel-viewport*.5)*(extent/maxf(1.,viewport.y))
	return axes*Vector3(shift.x,-shift.y,0.)


# Translate the centre along the view ray without moving the pressed pixel.
static func on_plane(point: Vector3, axes: Basis, y: float) -> Vector3:
	return point-axes.z*((point.y-y)/axes.z.y)


static func zoom_step(extent: float) -> float:
	return .85 if extent>=CITY*.5 else .83


static func advance(previous: float, goal: float, delta: float) -> float:
	var gap := log(goal/previous)
	var step := minf(delta,.05)
	var travel := clampf(gap*(1.-exp(-26.*step)),-5.*step,5.*step)
	return goal if absf(gap-travel)<.0003 else previous*exp(travel)


static func city_weight(metres: float) -> float:
	return 1.-smoothstep(CITY,TERRAIN,metres)


## How far the storeys above the one that is shown are back in the picture.
static func rise(metres: float) -> float:
	return smoothstep(STOREY,WHOLE,metres)


static func detail_in(pixels: float, units: float, samples: int) -> float:
	return clampf(pixels*units/(samples*SAMPLE_PIXELS),7.1,10.)


static func detail_out(threshold: float) -> float:
	return 2.*OVERLAP*threshold


static func terrain_level(level: int, units: float, threshold: float) -> int:
	while units<=threshold and level<LAST_LEVEL:
		level += 1
		units *= 2.
	while units>=detail_out(threshold) and level>0:
		level -= 1
		units *= .5
	return level
