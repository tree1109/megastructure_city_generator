extends SceneTree
## Columns of the cities make room for the great freight line: along the line by
## the quick start, nothing they are made of reaches into the way of a train.
const Gate := preload("res://scripts/world/ring/freight_gate.gd")
const Plan := preload("res://scripts/world/ring/freight_plan.gd")
const Volume := Gate.V
const Lane := Gate.Lane
const Column := preload("res://scripts/world/ring/column_form.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const SEED := 114514
const WIDE := 18. # Half of what two trains take,
const HIGH := 15.5 # and up from a little above the rail.
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func _initialize() -> void:
	var world := Plan.Ring.new(SEED)
	var plan := Plan.new(Plan.Urban.shared(world))
	var most := 40
	for word in OS.get_cmdline_user_args(): if word=="all": most = 1000
	var seen := 0
	var gates := 0
	var legs := [0,0,0]
	var tall := INF
	var piers := 0
	# With "wide" also the lines around.
	for plain in plan.net.near(2704000,-67200,Vector2.ONE,60000. if "wide" in OS.get_cmdline_user_args() else 2000.):
		var line := plan.trunk(plain)
		Lane.tell(SEED,line)
		var cells := {}
		for p in line.points: cells[Vector2i(floori((line.x+p.x)/4096.),floori((line.z+p.z)/4096.))] = true
		for cell: Vector2i in cells:
			if seen>=most: break
			seen += 1
			var v := Volume.new(world,Plan.Ring.along(cell.x*4096+2048),cell.y*4096+2048)
			for pier in v.trunks.posts():
				var kept = Gate.pier(v,pier)
				if kept!=pier: print("Pier at X %d, Z %d: legs %s, road %.0f above the ground"%[v.x-Volume.HALF+roundi(pier.p.x),v.z-Volume.HALF+roundi(pier.p.y),kept.wide if kept else -1.,pier.road-pier.foot])
				if not kept:
					piers += 1
					print("No pier at X %d, Z %d"%[v.x-Volume.HALF+roundi(pier.p.x),v.z-Volume.HALF+roundi(pier.p.y)])
			for corner: Vector2i in v.posts:
				var post = v.posts[corner]
				var gate = Gate.over(v,corner,post)
				if not gate:
					check(not _hit(line,v,_shape(post,post)),"Column at %s of %s stands in the way"%[corner,cell])
					continue
				gates += 1
				if gate.post==post:
					check(not _hit(line,v,_shape(post,gate.hoist)),"Hoist at %s of %s"%[corner,cell])
					continue
				legs[gate.boxes.size()-1] += 1
				print("Portal at X %d, Z %d"%[v.x-Volume.HALF+corner.x*Volume.BAY,v.z-Volume.HALF+corner.y*Volume.BAY])
				tall = minf(tall,post.box.end.y-gate.post.box.position.y)
				check(gate.post.stops==post.stops and is_equal_approx(gate.post.box.end.y,post.box.end.y),"The column carries the same floors")
				var shape := _shape(gate.post,gate.hoist)
				for box: Transform3D in gate.boxes: shape.append_array(_points(box))
				check(not _hit(line,v,shape),"Portal at %s of %s stands in the way"%[corner,cell])
	print("%d plans, %d gates, by legs %s, shortest column %.0f m, %d piers of trunk roads left out"%[seen,gates,legs,tall,piers])
	check(gates>0,"Some columns stand on the line")
	check(legs[0]==0,"Every portal has a leg")
	print("Freight gate failures: ",failures)
	quit(failures)


func _shape(post: Volume.Member,hoist: Volume.Member) -> PackedVector3Array:
	var found := PackedVector3Array()
	var form := Column.new(post,false)
	# Long faces have no points in between.
	for n in range(0,form.indices.size(),3):
		var a := form.vertices[form.indices[n]]
		var b := form.vertices[form.indices[n+1]]
		var c := form.vertices[form.indices[n+2]]
		for pair: Array in [[a,b],[b,c],[c,a]]:
			var many := maxi(1,ceili(pair[0].distance_to(pair[1])/4.))
			for i in many: found.append(pair[0].lerp(pair[1],float(i)/many))
	var lift := Supports.new()
	lift.lift(hoist,false)
	for part in lift.parts: found.append_array(_points(part.t))
	return found


func _points(box: Transform3D) -> PackedVector3Array:
	var found := PackedVector3Array()
	var size := box.basis.get_scale().abs()
	var n := Vector3i((size/3.).ceil()).clampi(1,400)
	for i in n.x+1: for j in n.y+1: for k in n.z+1:
		if i in [0,n.x] or j in [0,n.y] or k in [0,n.z]: found.append(box*Vector3(float(i)/n.x-.5,float(j)/n.y-.5,float(k)/n.z-.5))
	return found


# Any point of it in the way of a train?
func _hit(line,v: Volume,points: PackedVector3Array) -> bool:
	var shift := Vector3(Plan.Ring.along(v.x-Volume.HALF-line.x),0.,v.z-Volume.HALF-line.z)
	var close := -1
	var least := 160.
	var middle := points[0]+shift
	for n in line.points.size():
		var away := Vector2(line.points[n].x-middle.x,line.points[n].z-middle.z).length()
		if away<least:
			least = away
			close = n
	if close<0: return false
	for p in points:
		for n in range(maxi(0,close-6),mini(line.points.size()-1,close+7)):
			var a: Vector3 = line.points[n]
			var b: Vector3 = line.points[n+1]
			var way := Vector2(b.x-a.x,b.z-a.z)
			var q := Vector2(p.x+shift.x-a.x,p.z+shift.z-a.z)
			var t := q.dot(way)/way.length_squared()
			if t<0. or t>1.: continue
			var high: float = p.y-lerpf(a.y,b.y,t)
			if absf(q.cross(way.normalized()))<WIDE and high>1. and high<1.+HIGH: return true
	return false
