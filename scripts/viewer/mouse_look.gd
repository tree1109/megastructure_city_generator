extends RefCounted
## Mouse look for a captured pointer. Only the press location is in UI units.
const RADIANS_PER_PIXEL := .003
var _grab := Vector2.ZERO
var _warp_until_frame := -1


func begin(at: Vector2) -> void:
	_grab = at
	# A real move can arrive before the OS recentres the cursor.
	_warp_until_frame = Engine.get_process_frames()+1


func turn(event: InputEventMouseMotion, viewport: Viewport) -> Vector2:
	var bounds := viewport.get_visible_rect()
	var screen := Vector2(viewport.get_window().size)
	if not bounds.has_area() or screen.x<=0. or screen.y<=0.: return Vector2.ZERO
	var pixels := event.screen_relative
	if pixels==Vector2.ZERO: pixels = event.relative*screen/bounds.size
	if not pixels.is_finite() or pixels==Vector2.ZERO: return Vector2.ZERO
	# Only match the press-to-centre trip during the capture or next frame.
	if Engine.get_process_frames()<=_warp_until_frame:
		var warp := (bounds.get_center()-_grab)*screen/bounds.size
		if warp.length_squared()>64. and pixels.distance_squared_to(warp)<=4.:
			_warp_until_frame = -1
			return Vector2.ZERO
	# Centre coordinates can also arrive as a delta during a continuous drag.
	# Allow a few pixels for motion accumulated in the same input packet.
	var middle := screen*.5
	if pixels.distance_squared_to(middle)<=64. or pixels.distance_squared_to(-middle)<=64.:
		return Vector2.ZERO
	var angle := pixels*RADIANS_PER_PIXEL
	return Vector2.ZERO if angle.length_squared()>PI*PI else angle
