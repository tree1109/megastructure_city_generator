extends RefCounted
## A silhouette at the scale of a few tens of metres per pixel. Read the
## surveyed plates directly, without streets, interiors, physics or a roof map.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Ring := Volume.Ring
const Strikes := preload("res://scripts/world/ring/war_strikes.gd")
const Shore := preload("res://scripts/world/ring/shore_relief.gd")
const SIDE := Volume.SIDE
const BAY := Volume.BAY
const ROW := SIDE+1
const BOX := [0,1,2,0,2,3, 4,6,5,4,7,6, 0,4,5,0,5,1, 1,5,6,1,6,2, 2,6,7,2,7,3, 3,7,4,3,4,0]
const SLAB := Color("#627076")
const TOWER := Color("#798085")
const HULK := Color("#8d8b84") # Of a tower that burnt out.
const SUPPORT := Color("#72797a")
const CORE := Color("#795248")
var vertices := PackedVector3Array()
var indices := PackedInt32Array()
var colors := PackedColorArray()
var decks := 0
var crowns := 0
var cores := 0
var water := false


func build(chunk: Ring.Chunk, survey: Volume.Sampler, evolved: bool) -> void:
	var ox := chunk.start_x>>8
	var oz := chunk.start_z>>8
	var loads := PackedFloat32Array()
	loads.resize(ROW*ROW)
	var coverage := PackedByteArray()
	coverage.resize(ROW*ROW)
	# Share every terrain corner, including the last row with the next page.
	var front := Shore.Terrain.Field.reaching(survey.data,ox*BAY,oz*BAY,SIDE*BAY) as Shore.Terrain.Field
	var shift := front.shift(ox*BAY,oz*BAY) if front else Vector2i.ZERO
	for z in ROW:
		for x in ROW:
			var m := survey.data.sample_at((ox+x)*BAY,(oz+z)*BAY)
			var pit := Shore.Terrain.Field.sunken(survey.data,(ox+x)*BAY,(oz+z)*BAY)
			var lake := not is_nan(pit.y)
			m[0] = pit.y if lake else m[0]+pit.x
			vertices.append(Vector3(x*BAY,m[0],z*BAY))
			var soil := Color("#b19675").lerp(Color("#536d43"),smoothstep(14.,77.,m[2]))
			soil = soil.lerp(Color("#becacd"),1.-smoothstep(-10.,1.,m[1]))
			if front: soil = soil.lerp(Color("#76834e"),.72*smoothstep(0.,.45,front.heat(shift.x+x*BAY,shift.y+z*BAY)))
			if lake: soil = Color("#3f5f68")
			var land := survey.data.land
			colors.append(land.tint(soil.srgb_to_linear(),(ox+x)*BAY,(oz+z)*BAY,m[0]).linear_to_srgb() if land else soil)
			if m[0]<0.: water = true
	var shore := Shore.new(survey.data,ox*BAY,oz*BAY,func(x: int, z: int) -> float: return vertices[z*ROW+x].y,4)
	var strikes := Strikes.over(survey.data,Vector2i(ox,oz),SIDE) as Strikes if evolved else null
	for z in SIDE:
		for x in SIDE:
			var i := ox+x
			var k := oz+z
			var cell := survey.cell_at(i,k,true)
			var floors := cell.floors
			if strikes: # What the largest bombs brought down.
				floors = PackedInt32Array()
				for n in cell.floors.size(): if not strikes.brings_down(x,cell.floors[n],z,cell.floors.size()-1-n): floors.append(cell.floors[n])
			if floors.is_empty(): continue
			# Only district-scale breaches are legible this far away. Individual
			# failed bays and the surviving machinery come with the detailed page.
			if evolved and survey.region.sample(i*BAY+128,k*BAY+128,cell.environment).z>0.: continue
			var peak := floors[-1]
			var origin := Vector3(x*BAY,0,z*BAY)
			colors[z*ROW+x].a = .12
			for y in floors:
				var shade := 1. if y==peak else .08
				var at := origin+Vector3.UP*y
				if cell.shapes.has(y):
					_cut(at,cell.shapes[y],Color(SLAB,shade))
				else:
					_box(at-Vector3.UP*Volume.UNDERSIDE,Vector3(BAY,Volume.UNDERSIDE,BAY),Color(SLAB,shade))
				decks += 1
			for d: Vector2i in Volume.CORNERS:
				var key := (z+d.y)*ROW+x+d.x
				if cell.shapes.has(peak) and not cell.shapes[peak].has(Vector2(d)*BAY): continue
				loads[key] = maxf(loads[key],peak)
				if cell.shapes.is_empty(): coverage[key] += 1
			if cell.shapes.has(peak): continue
			# Group the roofline with the same height field as CityBlocks.
			var density := survey._field(i,peak,k,2,640,923)
			var mark := hash(Vector3i(i,peak,k))^survey.data.world_seed
			var count := (mark&3) if density>.22 else (mark&1)
			var burnt := strikes!=null and strikes.zero.is_finite() and strikes.blown(Vector2(x+.5,z+.5))<Shore.Terrain.Field.FAR
			for n in count:
				var lot := (n+(mark>>3))&3
				var h := lerpf(52.,190.,float((mark>>(6*n+6))&63)/63.)*lerpf(.65,1.32,density)
				var pos := origin+Vector3(40+112*(lot&1),peak,44+112*(lot>>1))
				_box(pos,Vector3(64,h*(.8 if burnt else 1.),56),HULK if burnt else TOWER)
				crowns += 1
	# The corners know by now which bays lie in the shade of a deck.
	for z in SIDE:
		for x in SIDE:
			var a := z*ROW+x
			if shore.bays.has(Vector2i(x,z)): _coast(shore,Vector2i(x,z),a)
			else: indices.append_array(PackedInt32Array([a,a+1,a+ROW,a+1,a+ROW+1,a+ROW]))
	for z in ROW:
		for x in ROW:
			var index := z*ROW+x
			var high := loads[index]
			var foot := vertices[index]-Vector3.UP*20.
			if high<=0. or high<=foot.y: continue
			var i := ox+x
			var k := oz+z
			# The ring's four boundary faces meet a wall. Do not project
			# the half-width of a surrogate post through it.
			if absi(k)>=Volume.EDGE or absi(i)>=(Volume.PERIOD>>1): continue
			# A core can only grow at a survey station shared by whole plates.
			var riser := survey._corner(i,0,k,Volume.PERIOD,225)>.87
			var core := coverage[index]>=2 and posmod(k,4)==2 and posmod(i,4)==2+((k>>2)&1)
			if not core and not riser and ((i+k)&1)!=0 and coverage[index]==4: continue
			if core:
				var post := Volume.Core.new(Vector2i(x,z),foot.y)
				post.plan_crown(chunk.seed_value,i*BAY,k*BAY)
				high += post.projection
				cores += 1
			var width := 2.*Volume.Core.OUTER if core else (56. if riser else 26.)
			_box(foot-Vector3(.5,0,.5)*width,Vector3(width,high-foot.y,width),Color(CORE if core else SUPPORT,.48))


# A bay that the waterline can cross, between the corners from vertex `a` on.
func _coast(shore: Shore, bay: Vector2i, a: int) -> void:
	var start := vertices.size()
	var fine: PackedFloat32Array = shore.bays[bay]
	var row := shore.steps+1
	for j in row:
		var v := float(j)/shore.steps
		for i in row:
			var u := float(i)/shore.steps
			var h := fine[j*row+i]
			if h<0.: water = true
			vertices.append(Vector3(bay.x*BAY+i*shore.step,h,bay.y*BAY+j*shore.step))
			colors.append(colors[a].lerp(colors[a+1],u).lerp(colors[a+ROW].lerp(colors[a+ROW+1],u),v))
			if i==shore.steps or j==shore.steps: continue
			var n := start+j*row+i
			indices.append_array(PackedInt32Array([n,n+1,n+row,n+1,n+row+1,n+row]))


func _box(p: Vector3, size: Vector3, ink: Color) -> void:
	var start := vertices.size()
	var u := Vector3.RIGHT*size.x
	var v := Vector3.BACK*size.z
	for i in 2:
		vertices.append(p)
		vertices.append(p+u)
		vertices.append(p+u+v)
		vertices.append(p+v)
		p.y += size.y
	for i in 8: colors.append(ink)
	for n: int in BOX: indices.append(start+n)


func _cut(at: Vector3, shape: PackedVector2Array, ink: Color) -> void:
	var start := vertices.size()
	var cap := Geometry2D.triangulate_polygon(shape)
	var n := shape.size()
	for i in 2:
		for q in shape:
			vertices.append(at+Vector3(q.x,-i*Volume.UNDERSIDE,q.y))
			colors.append(ink)
		for j in cap: indices.append(start+i*n+j)
	for i in n:
		var a := start+i
		var b := start+(i+1)%n
		indices.append_array(PackedInt32Array([a,b,a+n,a+n,b,b+n]))
