extends RefCounted
## Data behind one level of the distant map: gradient lattices of the climate
## fields, outlines of the structures and road lines. Built on a worker.
## The bake shader evaluates the same noise as RingWorld from these lattices.
const Flora := preload("res://scripts/world/ring/flora.gd")
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Ring := Flora.Ring
const Urban := Routes.Urban
const Plate := Urban.Plate
const TILE := Urban.TILE
const WIDE := Ring.WIDTH
const TEXELS := 1024 # Width of the lattice table.
const TIERS := 8
# Metres and texels along and across. From the fourth level on the map covers
# the whole width of the ring.
const SPAN: Array[Vector2i] = [Vector2i(1<<15,1<<15),Vector2i(1<<17,1<<17),Vector2i(1<<19,1<<19),
	Vector2i(1<<21,1<<21),Vector2i(1<<23,WIDE),Vector2i(1<<25,WIDE),Vector2i(1<<27,WIDE),Vector2i(1<<29,WIDE)]
const SIZE: Array[Vector2i] = [Vector2i(512,512),Vector2i(512,512),Vector2i(512,512),
	Vector2i(512,512),Vector2i(1024,512),Vector2i(1024,128),Vector2i(1024,64),Vector2i(2048,32)]
const DRAWN := 4 # Levels fine enough to show single structures.
const ENGINEERED := 3
const PAVED := 2 # Levels fine enough to show roads.
# Channel and largest cell of each field, in the order of the bake shader.
const FIELDS := [Vector2i(1,1024000),Vector2i(2,256000),Vector2i(3,128000),Vector2i(4,512000),
	Vector2i(5,512000),Vector2i(6,512000),Vector2i(7,256000)]
const OCTAVES := 7*3+2 # Three of every field, two for the woods.
var level: int
var x: int # World metres of the low corner.
var z: int
var detailed := false
var phase := PackedVector4Array() # Offset in cells, cells across the window.
var place := PackedVector4Array() # First entry, row length, weight.
var table: Image
var season := Vector2.ZERO
var woods: Image # Colour of closed forest by climate in that season.
var shapes: Array[PackedVector2Array] = [] # Metres from the low corner.
var tones := PackedFloat32Array() # Storey height from 0 to 1, below 0 for holes.
var roads := PackedVector4Array()


func _init(tier: int, near_x: int, near_z: int) -> void:
	level = tier
	var span := SPAN[level]
	# Windows start on plan corners, so roads and outlines never depend on them.
	var grid := Routes.STEP if level==0 else TILE
	x = snappedi(near_x-(span.x>>1),grid)
	z = -Ring.HALF if span.y==WIDE else snappedi(near_z-(span.y>>1),grid)


# Offset of the middle from an observer, in metres.
func offset(from_x: int, from_z: int) -> Vector2:
	return Vector2(Ring.along(x+(SPAN[level].x>>1)-from_x),z+(SPAN[level].y>>1)-from_z)


func build(world: Ring, region: Urban, with_details: bool) -> void:
	_fields(world)
	detailed = with_details and level<DRAWN
	if not detailed: return
	_structures(world,region)
	if level<PAVED:
		var span := SPAN[level].x
		roads = Routes.new(world,x,z,false,false,region,span).highways


func _fields(world: Ring) -> void:
	var data := PackedByteArray()
	phase.resize(OCTAVES)
	place.resize(OCTAVES)
	for i in FIELDS.size():
		var channel: int = FIELDS[i].x
		var key := world.sub_seed(channel,0)
		for n in 3:
			var cell: int = FIELDS[i].y>>n
			var from_x := x+key%int(FIELDS[i].y)
			var from_z := z+2048000+((key>>8)%int(FIELDS[i].y))
			_lattice(world,data,i*3+n,from_x,from_z,cell,channel,[1.,.48,.22][n])
	# Stands of trees only show on the finest level. Same noise as Flora.thicket.
	var wood := world.sub_seed(905,512)
	for n in 2:
		if level==0: _lattice(world,data,OCTAVES-2+n,x,z,[512,128][n],wood+n,[1.,.45][n])
		else:
			phase[OCTAVES-2+n] = Vector4.ZERO
			place[OCTAVES-2+n] = Vector4.ZERO
	var rows := ceili(float(maxi(1,data.size()))/TEXELS)
	data.resize(rows*TEXELS)
	table = Image.create_from_data(TEXELS,rows,false,Image.FORMAT_R8,data)


@warning_ignore("integer_division")
func _lattice(world: Ring, data: PackedByteArray, slot: int, from_x: int, from_z: int, cell: int, channel: int, weight: float) -> void:
	var span := SPAN[level]
	# Octaves finer than the texels would only alias.
	weight *= smoothstep(1.,2.5,cell*float(SIZE[level].x)/span.x)
	var u := posmod(from_x,Ring.LENGTH)
	var ix := u/cell
	var iz := (from_z-posmod(from_z,cell))/cell
	var cells := Vector2(span)/cell
	phase[slot] = Vector4(float(u%cell)/cell,float(posmod(from_z,cell))/cell,cells.x,cells.y)
	if weight<=0.:
		place[slot] = Vector4.ZERO
		return
	var row := ceili(cells.x)+2
	var count := ceili(cells.y)+2
	place[slot] = Vector4(data.size(),row,weight,0.)
	var key := world.sub_seed(channel,cell)
	var around := Ring.LENGTH/cell
	for j in count:
		for i in row:
			data.append(hash(Vector3i((ix+i)%around,iz+j,key))&7)


func _structures(world: Ring, region: Urban) -> void:
	var span := SPAN[level]
	for j in range((z>>14)-2,((z+span.y)>>14)+3):
		for i in range((x>>14)-2,((x+span.x)>>14)+3):
			var site := region.site(i,j)
			if site.tier==Urban.WILD or absi(site.x)>Ring.X_LIMIT: continue
			if level>=ENGINEERED and site.tier<Urban.CITY: continue
			for plan: Plate.Structure in region.structures(i,j):
				var origin := Vector2(plan.anchor.x*Plate.BAY-x,plan.anchor.y*Plate.BAY-z)
				if level<ENGINEERED:
					plan.engineer(world)
					for n in plan.storeys.size():
						for k in plan.storeys[n].loops.size():
							# Wells of a few bays vanish into the mean further out.
							if k>0 and level>1: break
							_add(origin,plan.storeys[n].loops[k],-1. if k>0 else (n+1.)/plan.storeys.size())
				else:
					var body := PackedVector2Array()
					for p: Vector2i in [Vector2i.ZERO,Vector2i(plan.size.x,0),plan.size,Vector2i(0,plan.size.y)]: body.append(Vector2(plan.bay(p)))
					_add(origin,body,.7)


func _add(origin: Vector2, loop: PackedVector2Array, tone: float) -> void:
	var shape := PackedVector2Array()
	for p in loop: shape.append(origin+p*Plate.BAY)
	# An outline that touches itself can't be filled.
	if Geometry2D.triangulate_polygon(shape).is_empty(): return
	shapes.append(shape)
	tones.append(tone)
