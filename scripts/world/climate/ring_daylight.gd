extends RefCounted
## Shared simulation and preview model. SI units throughout, except explicit hours.
## An aperture centre crosses X=0 at noon. +X advances local phase.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Calendar := preload("res://scripts/world/climate/world_calendar.gd")
const R := Ring.LENGTH/TAU
const STAR := 695700000.0
const MU := 1.32712440041279419e20
const GROUND_G := 9.80665
const C := 299792458.0
const DAY := Calendar.DAY
const YEAR_DAYS := Calendar.DAYS_PER_YEAR
const SECTOR_DAY := DAY/3600.
const WINTER_MID := Calendar.DAYS_PER_SEASON*.5 # zero-based index of the local day
var sectors: int
var winter: float
var summer: float
var spin: float
var omega: float
var radius: float
var pitch: float
var transit: float
var width: float
var error := ""


func _init(count := 10, shortest := 8., longest := 16., radius_ratio := 0.) -> void:
	if count<1 or count>Ring.LENGTH or not is_finite(shortest) or not is_finite(longest) or shortest<0. or shortest>longest or longest>SECTOR_DAY:
		error = "遮光區數或日長範圍無效"
		return
	sectors = count
	winter = shortest
	summer = longest
	spin = sqrt((GROUND_G+MU/(R*R))/R)
	var relative := TAU/(count*DAY)
	omega = spin-relative
	if radius_ratio==0. and is_zero_approx(omega*DAY):
		error = "相對週期要求靜止遮光區，無自由圓軌道"
		return
	radius = pow(MU/(omega*omega),1./3.) if radius_ratio==0. else radius_ratio*R
	if not is_finite(radius) or radius<=STAR or radius>=R:
		error = "遮光半徑須在恆星表面和居住環之間"
		return
	pitch = TAU*radius/count
	# Offset of a tangential ray where it first reaches the shade cylinder.
	transit = 2.*(asin(STAR/radius)-asin(STAR/R))/relative
	# Conservative axial envelope. A ray may hit the cylinder off the meridian.
	var reach := (R-sqrt(radius*radius-STAR*STAR))/(R-STAR)
	width = Ring.WIDTH+(2.*STAR-Ring.WIDTH)*reach
	if transit>3600.*minf(winter,SECTOR_DAY-summer):
		error = "半影重疊，無法同時保有全亮與全暗時段"


func control_acceleration() -> float:
	# Positive is extra inward acceleration for a forced circular orbit.
	return omega*omega*radius-MU/(radius*radius)


func hours_at(elapsed_days: float) -> float:
	var angle := TAU*fposmod(elapsed_days-WINTER_MID,YEAR_DAYS)/YEAR_DAYS
	return lerpf(winter,summer,.5-.5*cos(angle))


func dimensions(hours: float) -> Dictionary:
	if not error.is_empty() or not is_finite(hours) or hours*3600.<transit or hours*3600.>DAY-transit: return {}
	var gap := pitch*hours/SECTOR_DAY
	return {"gap_m":gap,"shade_m":pitch-gap,"width_m":width,
		"full_light_s":hours*3600.-transit,"full_dark_s":DAY-hours*3600.-transit,
		"transition_s":transit,"dawn_h":(SECTOR_DAY-hours)*.5,"dusk_h":(SECTOR_DAY+hours)*.5}


# Fraction of a uniformly bright stellar disk past a locally straight edge.
static func visible_disk(u: float) -> float:
	if u>=1.: return 1.
	if u<=-1.: return 0.
	return (acos(-u)+u*sqrt(1.-u*u))/PI


# End of the shade in radii of the star from its centre. It keeps counting
# once the disk is clear, so whatever stands out from the end moves off too.
func edge_travel(local_s: float, hours: float) -> float:
	var distance_to_noon := absf(fposmod(local_s,DAY)-DAY*.5)
	return (hours*1800.-distance_to_noon)*2./transit


func edge_position(local_s: float, hours: float) -> float:
	return clampf(edge_travel(local_s,hours),-1.,1.)


func transmission(local_s: float, hours: float) -> float:
	return visible_disk(edge_position(local_s,hours))


func phase_seconds(along_m: int) -> float:
	# Reduce whole sectors as integers. Adjacent metres near the seam must
	# still be distinct, while equivalent X positions must agree at 00:00.
	if Ring.LENGTH%sectors==0:
		@warning_ignore("integer_division")
		var span := Ring.LENGTH/sectors
		return DAY*posmod(along_m,span)/span
	return DAY*fposmod(float(Ring.along(along_m))*sectors/Ring.LENGTH,1.)


# Solve for the two half-light edges at one instant. At different longitudes
# the same opening has slightly different seasonal schedules.
func aperture(seconds: float) -> Vector2:
	var edges := Vector2(0.25,0.75)
	for i in 2:
		var phase := float(edges[i])
		for step in 5:
			var hours := hours_at(seconds/DAY-phase)
			phase = .5+(i*2.-1.)*hours/48.
		edges[i] = phase
	return edges


func sample(seconds: float, along_m: int, across_m := 0) -> Dictionary:
	if not error.is_empty() or not is_finite(seconds): return {}
	var local := fposmod(fposmod(seconds,DAY)+phase_seconds(along_m),DAY)
	# Hold a single schedule for one local pass. Both sides of midnight are dark.
	var noon_day := (seconds-local)/DAY
	var hours := hours_at(noon_day)
	var edge := edge_position(local,hours)
	var light := visible_disk(edge)
	var tilt := atan2(float(Ring.across(across_m)),R)
	return {"local_s":local,"local_h":local/3600.,"day_h":hours,"visible":light,
		"edge":edge,"travel":edge_travel(local,hours),"opening":local<DAY*.5,
		"solar":Vector3(0.,cos(tilt),-sin(tilt)),"direct":light*cos(tilt)}
