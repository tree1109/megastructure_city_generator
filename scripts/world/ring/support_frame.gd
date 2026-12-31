extends RefCounted
## Structural geometry in plan metres. Shared by streaming, skyline and
## collision. Radial order: utility well, internal bearings, road, shell.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const CoreAccess := preload("res://scripts/world/ring/core_access.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const RADIUS := V.Core.RADIUS
const THICKNESS := V.Core.THICKNESS
const SIDES := 32
const CONCRETE := "999992"
const DARK := "696d6b"
const STEEL := "424849"
const CAR := "b78a49"
const RUST := "885438"
const RUST_DARK := "593f33"
const UP := Vector3.UP
class Part:
	var t: Transform3D
	var ink: String
	var solid: bool
	var tube: bool

var parts: Array[Part] = []
var services := {}
var bearing_levels := PackedInt32Array()
var access: CoreAccess


func _part(p: Vector3, s: Vector3, ink: String, b := Basis.IDENTITY, solid := true, tube := false) -> void:
	var part := Part.new()
	part.t = Transform3D(b*Basis.from_scale(s),p)
	part.ink = ink
	part.solid = solid
	part.tube = tube
	parts.append(part)


func _beam(a: Vector3,b: Vector3,width: float,depth: float,ink: String) -> void:
	_part((a+b)*.5,Vector3(width,depth,a.distance_to(b)),ink,Basis.looking_at(b-a,UP))


func lift(post: V.Member, detailed: bool, fallen := {}, cut := INF) -> void:
	if post.lift_face==Vector3.ZERO: return
	var d := post.lift_face
	var b := Basis.looking_at(-d,UP)
	var foot := post.box.get_center()
	foot.y = post.box.position.y+26.
	# A broken shaft takes the rails above the break with it.
	var height := minf(post.stops[-1],cut-16.)-foot.y
	var width := 10.
	var rail := foot+d*post.lift_reach
	var mid := rail+UP*(height*.5)
	var cab := rail+UP*minf(height*.43,52.)+d*3.2
	if post.stops.size()>1: cab.y = post.stops[0]+4.5
	if not detailed:
		_part(mid,Vector3(width+1.,height,1.7),STEEL,b,false)
		_part(cab,Vector3(width,8.,6.),CAR,b,false)
		return
	_part(mid,Vector3(width,height,1.),DARK,b)
	for sign_x in [-1.,1.]:
		_part(mid+b.x*sign_x*width*.46+d*.6,Vector3(.65,height,1.3),STEEL,b)
	# Ties back to the shaft between landings.
	for y in range(18,int(height)-24,24):
		var root := rail-d*(post.lift_reach-post.box.size.x*.455)+UP*y
		for sign_x: float in [-1.,1.]: _beam(root+b.x*sign_x*3.,rail+UP*y+b.x*sign_x*4.,.9,1.1,STEEL)
	# Where its own corner is open, a landing crosses to the decks beside it.
	var bay := Vector2i((Vector2(foot.x,foot.z)/V.BAY).round())
	for y in post.stops:
		if y>cut-16.: break
		var platform := rail+d*5.6
		platform.y = y-.61
		var half := post.lift_reach+14.
		var floor := int(d.x<0.)+2*int(d.z<0.)
		if int(post.loads.get(y,0)) & (1<<floor) and not fallen.has(Vector3i(bay.x-(floor&1),y,bay.y-(floor>>1))):
			_part(platform,Vector3(width+4.,1.3,9.),DARK,b)
			continue
		for sign_x: float in [-1.,1.]:
			var way := b.x*sign_x
			var west := int(way.x<0.)
			var north := int(way.z<0.)
			var held := bool(int(post.loads.get(y,0)) & (1<<(west+2*north)))
			var present := held and not fallen.has(Vector3i(bay.x-west,y,bay.y-north))
			var run := half if present else width*.5+2.
			_part(platform+way*run*.5,Vector3(run,1.3,9.),DARK,b)
			for side: float in [-1.,1.]:
				if side<0. and not present: continue
				var from := platform+way*(8. if side<0. else 0.)+d*side*4.3+UP*1.7
				_beam(from,platform+way*(run-9. if present else run)+d*side*4.3+UP*1.7,.14,.14,CAR)
	_part(cab,Vector3(width,8.,6.),CAR,b)
	_part(cab+d*3.05+UP*1.5,Vector3(width*.84,2.1,.14),"262e32",b,false)
	_part(cab+UP*4.,Vector3(width+.65,.5,6.6),STEEL,b,false)


func core(post: V.Core, fallen: Dictionary, ramp: V.Ramp = null, stops: Array[Vector3i] = [], graphs: Dictionary = {}, detailed := false, cut := INF) -> void:
	var base := post.center
	access = CoreAccess.new(post,fallen,ramp,stops)
	preload("res://scripts/world/ring/core_shell.gd").build(self,post,stops,access.portals,detailed)
	# Seats meet the bay boundary. Twin girders extend under the neighbouring
	# edge beam. Collapse removes only that face's slab, leaving a short stub.
	for key in post.seats:
		var d := post.direction(key)
		var lateral := UP.cross(d)
		var seat := post.seats[key]
		var exists := not fallen.has(key)
		if exists:
			if not bearing_levels.has(key.y): bearing_levels.append(key.y)
			_part(seat.get_center(),seat.size-UP*.16,CONCRETE)
		var p := base+d*66.
		p.y = key.y-V.DECK_DEPTH-10.
		var span := 50.
		for side: float in [-1.,1.]:
			var q := p+lateral*side*21.
			var toe := p+d*(span if exists else 10.)+lateral*side*21.
			_beam(q,toe,12.,22.,CONCRETE)
	access.fit_out(self,detailed)
	if detailed:
		preload("res://scripts/world/ring/core_utilities.gd").build(self,post,fallen,graphs,ramp,stops)
	if cut<INF: _behead(post,cut,detailed)


# Everything above a ragged line round the shell is gone.
func _behead(post: V.Core, cut: float, detailed: bool) -> void:
	var line := func(p: Vector3) -> float: return ragged(cut,atan2(p.x-post.center.x,p.z-post.center.z),post.cell.x*7+post.cell.y)
	var whole := parts
	parts = []
	for part in whole:
		var limit: float = line.call(part.t.origin)
		var skin := part.t.basis.z.length()==THICKNESS and part.t.basis.x.length()>13.
		var high := part.t.origin.y+part.t.basis.y.length()*.5
		if skin and high>limit-12. and part.t.origin.y*2.-high<limit-14.:
			# The wall tore in strips.
			var t := part.t
			part.t = shorten(t,limit-12.)
			parts.append(part)
			for i in 3:
				var tall := 3.+fposmod(sin(t.origin.x*3.1+t.origin.z*1.7+i*2.3)*917.,1.)*19.
				var at := t.origin+t.basis.x.normalized()*(i-1)*4.62
				at.y = limit-12.+tall*.5
				_part(at,Vector3(4.62,tall,THICKNESS),RUST if i!=1 else RUST_DARK,t.basis.orthonormalized())
				if not detailed: continue
				for m in 3:
					var root := at+t.basis.x.normalized()*(m-1)*1.4+UP*tall*.5
					_beam(root-UP,root+UP*(1.5+fposmod(root.x*7.3+root.z*3.1,4.))+t.basis.z.normalized()*(fposmod(root.z*5.7,3.)-1.5),.35,.35,RUST_DARK)
			continue
		part.t = shorten(part.t,limit-4.)
		if part.t!=Transform3D(): parts.append(part)


static func ragged(cut: float, angle: float, salt: int) -> float:
	return cut+15.*sin(angle*2.+salt)+9.*sin(angle*5.+salt*2.3)+5.*sin(angle*11.+salt*.7)


## The part of an upright or inclined box below a height, or an empty transform.
static func shorten(t: Transform3D, limit: float) -> Transform3D:
	var half := (absf(t.basis.x.y)+absf(t.basis.y.y)+absf(t.basis.z.y))*.5
	if t.origin.y+half<=limit: return t
	var low := t.origin.y-half
	if low>=limit-.2: return Transform3D()
	var tall := 0
	for i in 3: if absf(t.basis[i].y)>absf(t.basis[tall].y): tall = i
	if absf(t.basis[tall].y)<4.: return Transform3D()
	var share := (limit-low)/(half*2.)
	t.origin -= t.basis[tall]*signf(t.basis[tall].y)*(1.-share)*.5
	t.basis[tall] *= share
	return t
