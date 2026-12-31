extends RefCounted
## What the collapses around one post left of its shaft. Derived from the
## decks it carried, so a broken shaft never stands below a sound floor.
const V := preload("res://scripts/world/ring/structure_volume.gd")
enum { SOUND, SPALLED, BROKEN }
const TITLES := ["完整","半破損","全破損"]
const GROUND := 26. # Depth of the buried foot.
var grade := SOUND
var cut := INF # Elevation of the break.
# Quadrants of each level whose deck fell, with the bits of Member.loads.
var lost: Dictionary[int,int] = {}
var salt := 0


static func deck_of(corner: Vector2i,y: int,bit: int) -> Vector3i:
	return Vector3i(corner.x-(bit&1),y,corner.y-(bit>>1))


func _init(v: V = null,corner := Vector2i.ZERO,fallen: Dictionary = {},blast := 0.) -> void:
	if not v: return
	var post := v.posts[corner]
	var i := (v.x>>8)+corner.x-(V.SIDE>>1)
	var k := (v.z>>8)+corner.y-(V.SIDE>>1)
	salt = roundi(v.sampler._corner(i,0,k,V.PERIOD,4409)*65535.)
	var ground := post.box.position.y+GROUND
	var sound := ground
	var bare := 0
	for y in post.stops:
		var mask := int(post.loads.get(y,0))
		var gone := 0
		for bit in 4:
			if mask&(1<<bit) and fallen.has(deck_of(corner,y,bit)): gone |= 1<<bit
		if gone: lost[y] = gone
		if mask&~gone:
			sound = y
			bare = 0
		else: bare += 1
	if lost.is_empty(): return
	grade = SPALLED
	# Nothing rests on the shaft above its last sound floor. The more storeys
	# came down past it, the less likely it still stands.
	# The shock of the largest bomb broke those beside it.
	if bare==0 or v.sampler._corner(i,1,k,V.PERIOD,4409)>.4+.15*bare+blast: return
	snap(post,sound,v.sampler._corner(i,2,k,V.PERIOD,4409))


# Break between two elevations, just above any remains of a lost floor.
func snap(post: V.Member,sound: float,share: float) -> void:
	var low := sound+34.
	var high := float(post.stops[-1])-V.UNDERSIDE-34.
	if high<low: return
	cut = lerpf(low,high,share*share)
	for y in post.stops:
		if cut>y-V.UNDERSIDE-26. and cut<y+9.: cut = y+9.
	if cut>high+.5:
		cut = low
		for y in post.stops:
			if cut>y-V.UNDERSIDE-26. and cut<y+9.:
				cut = INF
				return
	grade = BROKEN


func lost_at(y: int) -> int:
	return 0 if y>cut else int(lost.get(y,0))
