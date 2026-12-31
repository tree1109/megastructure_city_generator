extends RefCounted
## Old quarters as they look from half a kilometre away: the paving of their
## streets and the body of every house, for four by four bays of one storey.
## Vertices have the format of skyline_page.gd. The page that owns the bays also
## hides here what is drawn nearer.
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Ruins := preload("res://scripts/world/ring/war_ruins.gd")
const Houses := preload("res://scripts/world/view/street_infill_view.gd")
const Weave := Page.City.Grown.Weave
const Volume := Page.Volume
const SIDE := 4 # Bays.
const BAY := float(Volume.BAY)
const LIFT := [0.,.5,.5,.46,.42,.38] # Of the paving by class, above the deck.
const INK := ["414a51","414a51","454d50","514f49","5a564c","524f48"]
const BASE := "6d6a60"
const COARSE := 1.6 # Metres in a pixel from which on the small things go.
static var _roofs := {} # Ink of the largest part on top, by style and variant.
static var _gate := Mutex.new()
var vertices := PackedVector3Array()
var owners := PackedVector2Array()
var surfaces := PackedVector2Array()
var colors := PackedColorArray()
var fine := PackedInt32Array()
var coarse := PackedInt32Array()
var houses := 0
var cancelled := false # By the main thread, when nobody wants it any more.


func build(history: Page.History,low: Vector3i,evolved: bool) -> void:
	var city := history.city
	var v := city.plan.volume
	for z in SIDE:
		for x in SIDE:
			var key := low+Vector3i(x,0,z)
			if not history.decks.has(key) or city.grown.around(key).is_empty(): continue
			if evolved and history.fallen.has(key): continue
			for field in city.grown.around(key):
				if cancelled: return
				city.grown.weave(city,field)
			var roof := float(v.cell_at(key.x,key.z).terrain)
			for y in v.cell_at(key.x,key.z).floors: if not (evolved and history.fallen.has(Vector3i(key.x,y,key.z))): roof = y
			var plan := Plan.new(Plan.Routes.new(Plan.Space.new(history,key)),evolved)
			if not plan.grown: continue
			var owner := Vector2(key.x,key.z)
			for road in plan.grown.roads:
				if road.given: continue
				for piece in Geometry2D.intersect_polyline_with_polygon(road.risen(),plan.ground): _strip(piece,road.half,road.rank,float(key.y),owner,roof,road)
			for yard in plan.grown.yards:
				var side := yard.front*(yard.half.y+.6)
				for piece in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([yard.center-side,yard.center+side]),plan.ground): _strip(piece,yard.half.x,Weave.Class.PASSAGE,float(key.y),owner,roof)
			for home in plan.homes: _house(home,owner,roof)
			for r in plan.wrecks: _wreck(r,float(key.y),owner,roof)


func _strip(line: PackedVector2Array,half: float,rank: int,y: float,owner: Vector2,roof: float,road: Weave.Road = null) -> void:
	if line.size()<2: return
	var across := Plan.Ways.sides(line)
	var start := vertices.size()
	var ink := Color(Color(INK[rank]),clampf((roof-y)/760.,0.,1.))
	for i in line.size():
		var high: float = y+LIFT[rank]
		if road and not road.climb.is_empty(): high += road.height(Weave.beside(road.line,line[i]).x)
		for side: float in [-1.,1.]:
			var p := line[i]+across[i]*side*half
			vertices.append(Vector3(p.x,high,p.y))
			owners.append(owner)
			surfaces.append(Vector2.ZERO)
			colors.append(ink)
	for i in line.size()-1:
		var a := start+i*2
		var quad := PackedInt32Array([a,a+1,a+2,a+1,a+3,a+2])
		fine.append_array(quad)
		if rank<=Weave.Class.LANE or half>4.: coarse.append_array(quad)


# Walls and a flat top. Nobody sees the floor from there, nor what is on the roof.
func _house(home: Plan.Home,owner: Vector2,roof: float) -> void:
	houses += 1
	var industrial: bool = home.style in [Plan.SHED,Plan.GARAGE,Plan.DEPOT]
	var ink := Color(Houses._shed_color(home.style) if industrial else Houses.CONCRETE[home.variant])
	var wall := Houses.facade(home.size,home.style)
	var place := owner+wall.owner_share() if wall else owner
	var start := vertices.size()
	var half := home.size*.5
	var shade := clampf((roof-home.frame.origin.y)/760.,0.,1.)
	for y: int in 2:
		for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
			vertices.append(home.frame*Vector3(corner.x*half.x,y*home.size.y,corner.y*half.z))
			owners.append(place)
			surfaces.append(wall.corner_uv(Vector3(corner.x,y,corner.y)) if wall else Vector2(0.,y*home.size.y))
			colors.append(Color(ink,shade))
	var top := Color(_roof(home,ink),shade)
	for i in 4:
		vertices.append(vertices[start+4+i])
		owners.append(owner)
		surfaces.append(Vector2.ZERO)
		colors.append(top)
	var faces := PackedInt32Array()
	for i in 4:
		var a := start+i
		var b := start+(i+1)%4
		faces.append_array(PackedInt32Array([a,a+4,b,b,a+4,b+4]))
	faces.append_array(PackedInt32Array([start+8,start+9,start+10,start+8,start+10,start+11]))
	if home.base>0.: # What it stands on.
		var foot := vertices.size()
		for y: float in [-home.base,0.]:
			for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				vertices.append(home.frame*Vector3(corner.x*half.x,y,corner.y*half.z))
				owners.append(owner)
				surfaces.append(Vector2.ZERO)
				colors.append(Color(Color(BASE),shade))
		for i in 4:
			var a := foot+i
			var b := foot+(i+1)%4
			faces.append_array(PackedInt32Array([a,a+4,b,b,a+4,b+4]))
	fine.append_array(faces)
	if home.floors>1 or half.x*half.z>16.: coarse.append_array(faces)


# Every large piece of a ruin is a box.
func _wreck(r,y: float,owner: Vector2,roof: float) -> void:
	for part in Ruins.new(r,func(_p: Vector2) -> float: return y,false).parts:
		if not part.coarse: continue
		var start := vertices.size()
		var ink := Color(Color(part.ink).darkened(.14),clampf((roof-y)/760.,0.,1.))
		for i in 8:
			vertices.append(part.t*Vector3((i&1)-.5,(i>>1&1)-.5,(i>>2)-.5))
			owners.append(owner)
			surfaces.append(Vector2.ZERO)
			colors.append(ink)
		for q: Array in [[0,2,3,1],[4,5,7,6],[0,4,6,2],[1,3,7,5],[2,6,7,3]]:
			for n: int in [0,1,2,0,2,3]:
				fine.append(start+q[n])
				if r.left==Ruins.SHELL: coarse.append(start+q[n])


static func _roof(home: Plan.Home,ink: Color) -> Color:
	var id := Vector2i(home.style,home.variant)
	_gate.lock()
	if not _roofs.has(id):
		var best := 0.
		_roofs[id] = ink
		for part in Houses.roof_bodies(home.size,home.style,home.variant):
			if part.size.x*part.size.z<=best: continue
			best = part.size.x*part.size.z
			_roofs[id] = Color(part.ink)
	var found: Color = _roofs[id]
	_gate.unlock()
	return found
