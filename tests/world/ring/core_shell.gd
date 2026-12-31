extends SceneTree
## A ray through the solid shell parts catches both misplaced portals and
## the former gap across nearly half the footing. Test both render distances.
const Frame := preload("res://scripts/world/ring/support_frame.gd")
const Shell := preload("res://scripts/world/ring/core_shell.gd")
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok: return
	if failures<10: printerr(label)
	failures += 1


func _blocked(parts: Array[Transform3D], a: Vector3, b: Vector3) -> bool:
	for inverse in parts:
		if UNIT.intersects_segment(inverse*a,inverse*b)!=null: return true
	return false


func _opening(parts: Array[Transform3D], foot: Vector3, n: Vector3, vehicle: bool) -> void:
	var half := 9. if vehicle else 4.
	for offset: float in [-half,0.,half]:
		for height: float in [.3,10. if vehicle else 5.]:
			var p := foot+Vector3.UP*height+Vector3.UP.cross(n)*offset
			_check(not _blocked(parts,p+n*45.,p+n*95.),"Blocked entrance %s %s"%[p,n])


func _exercise(axes: Vector2i, detailed: bool, ramp: bool) -> void:
	var post := Frame.V.Core.new(Vector2i.ZERO,0.)
	post.service_axes = axes
	post.access = axes!=Vector2i.ZERO
	post.stops = PackedInt32Array([144,336,528])
	post.finish()
	var entry := Vector3i(-1,144,-1)
	var gate := post.direction(entry)
	var foot := post.direction(Vector3i(0,336,-1))
	var frame := Frame.new()
	Shell.build(frame,post,[entry] if ramp else [],{144:gate,336:foot},detailed)
	var parts: Array[Transform3D] = []
	for part in frame.parts:
		if part.solid: parts.append(part.t.affine_inverse())
	_opening(parts,Vector3.ZERO,Shell.GATE,ramp)
	var cap := Vector3.UP*(14. if ramp else 9.)
	_check(_blocked(parts,cap+Shell.GATE*60.,cap+Shell.GATE*84.),"Disconnected ground lintel")
	_opening(parts,Vector3.UP*144.,gate,ramp)
	_opening(parts,Vector3.UP*336.,foot,false)
	for axis: Vector3 in [Vector3.RIGHT,Vector3.BACK]:
		var has_road := (axes.x if axis.x else axes.y)!=0
		for offset: float in [-7.,0.,7.]:
			var p := axis*(64.+offset)+Vector3.UP*2.
			var d := axis.cross(Vector3.UP)*96.
			_check(_blocked(parts,p-d,p+d)!=has_road,"Service street clearance "+str([axes,axis,offset]))
	# Grounded piers extend from below grade, also in the two service facades.
	var backed := 0
	for i in Frame.SIDES:
		var n := Vector3.BACK.rotated(Vector3.UP,TAU*(i+.5)/Frame.SIDES)
		var p := Vector3.DOWN*2.
		if _blocked(parts,p+n*61.,p+n*86.): backed += 1
		var top := Vector3.UP*530.
		_check(_blocked(parts,top+n*62.,top+n*75.),"Closed stop has hole "+str(n))
	_check(backed>=28,"Insufficient bearing sectors "+str([axes,backed]))


func _initialize() -> void:
	for axes: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		for detailed: bool in [false,true]:
			_exercise(axes,detailed,false)
			if axes!=Vector2i.ZERO: _exercise(axes,detailed,true)
	print("Core shell failures: ",failures)
	quit(int(failures>0))
