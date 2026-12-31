extends RefCounted
## One instance batch per model per building. All small details share the
## template mesh. Tables and workbenches have a usable horizontal surface.
const F := preload("res://scripts/world/ring/furnishing_plan.gd")
const Kit := preload("res://scripts/world/view/furnishing_mesh.gd")
const TINT := F.TINT
# Detailed pieces batch by storey and bay, so only the rooms around the camera
# use the full mesh. Everything else stays one batch per building.
const BAY := 16.
# Occupied parts of the dining surface, relative to the tabletop centre.
# The plate, spoon, mug and book in Kit._table don't need physics bodies.
const MEAL := [Rect2(-.22,.22,.36,.29),Rect2(.045,-.235,.11,.15),Rect2(-.33,-.67,.30,.38)]
var groups := {}
var wear := 0.


func add(target, contents: F, frame: Transform3D) -> void:
	wear = contents.wear
	for item in contents.items:
		var yaw := 0. if item.facing>0 else PI
		var transform := frame*Transform3D(Basis(Vector3.UP,yaw),Vector3(item.center.x,0,item.center.y))
		var key: Variant = item.kind
		if item.kind in Kit.DETAILED:
			key = Vector4i(item.kind,floori(item.center.x/BAY),roundi(frame.origin.y*10.),floori(item.center.y/BAY))
		add_piece(key,transform,item.variant,item.spot)
		if item.kind>=F.RUBBLE: continue
		var shapes := _colliders(target,item.kind,transform)
		if not item.spot.is_empty():
			item.spot.shapes = shapes
			item.spot.variant = item.variant
			item.spot.wear = wear
			for shape in shapes: shape.set_meta(&"fixture",true)


func add_piece(key: Variant, pose: Transform3D, variant: int, spot := {}) -> void:
	if not groups.has(key): groups[key] = []
	groups[key].append([pose,variant,spot])


static func _colliders(target, kind: int, pose: Transform3D) -> Array:
	# Clearance envelopes include the chairs and the tool board. Using the
	# envelope top as a shelf would leave placed items hanging in the air.
	match kind:
		F.PUMP:
			var base: CollisionShape3D = target._collider(pose*Vector3(0.,.26,0.),Vector3(2.12,.52,3.48),pose.basis)
			var body: CollisionShape3D = target._collider(pose*Vector3(0.,1.44,.82),Vector3(2.12,1.88,1.84),pose.basis)
			var motor: CollisionShape3D = target._collider(pose*Vector3(-.19,1.,-.81),Vector3(1.,1.,1.42),pose.basis)
			for part in [base,body,motor]: part.set_meta(&"no_item_drop",true)
			return [base,body,motor]
		F.TABLE:
			var top: CollisionShape3D = target._collider(pose*Vector3(-.34,.7875/2.,0.),Vector3(.894,.7875,1.72),pose.basis)
			top.set_meta(&"reserved_top",MEAL)
			var chairs: CollisionShape3D = target._collider(pose*Vector3(.41,.465,0.),Vector3(.55,.93,1.48),pose.basis)
			chairs.set_meta(&"no_item_drop",true)
			return [top,chairs]
		F.BENCH:
			var top: CollisionShape3D = target._collider(pose*Vector3(0.,.955/2.,0.),Vector3(.96,.955,2.44),pose.basis)
			var board: CollisionShape3D = target._collider(pose*Vector3(-.415,1.24,0.),Vector3(.13,.70,2.40),pose.basis)
			var tools: CollisionShape3D = target._collider(pose*Vector3(.1,1.11,.62),Vector3(.66,.30,.61),pose.basis)
			board.set_meta(&"no_item_drop",true)
			tools.set_meta(&"no_item_drop",true)
			return [top,board,tools]
		_:
			var size: Vector3 = F.SIZES[kind]
			var body: CollisionShape3D = target._collider(pose.origin+Vector3.UP*size.y*.5,size,pose.basis)
			body.set_meta(&"no_item_drop",true)
			return [body]


# Nobody looks for them from further away than `reach`, if it is not 0.
func flush(target,reach := 0.) -> void:
	for key: Variant in groups:
		var kind: int = key.x if key is Vector4i else key
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = Kit.model(kind)
		var metal := kind in [F.LOCKER,F.PRESS,F.RACK,F.PUMP,F.TANK,F.PIPE_BANK,F.TRANSFORMER,F.BOARD,F.SCRAP]
		var finish: int = target.Finish.STEEL if metal else target.Finish.ROAD
		var data := Color(finish,0.,wear,0.)
		var parts: Array = groups[key]
		var node := MultiMeshInstance3D.new()
		var slots := []
		batch.instance_count = parts.size()
		for i in parts.size():
			var spot: Dictionary = parts[i][2]
			if not spot.is_empty():
				spot.batch = node
				spot.slot = i
			slots.append(spot)
			batch.set_instance_transform(i,parts[i][0])
			batch.set_instance_color(i,Color(TINT[parts[i][1]]).darkened(wear*.12))
			batch.set_instance_custom_data(i,data)
		if kind<F.RUBBLE: node.set_meta(&"slots",slots)
		node.multimesh = batch
		node.material_override = target.surfaces_material
		node.visibility_range_end = reach
		if kind>=F.RUBBLE:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = minf(preload("res://scripts/world/view/lod.gd").LITTER,reach if reach>0. else INF)
		target.add_child(node)
	groups.clear()


# Only changed pieces leave the shared batch. Swap the last visible slot
# into the gap, keeping every other room's render index valid.
static func apply_damage(spot: Dictionary, removed: bool) -> void:
	if not spot.has("batch") or spot.get("removed",false): return
	if spot.slot>=0:
		var node: MultiMeshInstance3D = spot.batch
		var batch := node.multimesh
		var slots: Array = node.get_meta(&"slots")
		var i: int = spot.slot
		if not removed:
			var remnant := MultiMeshInstance3D.new()
			var single := MultiMesh.new()
			single.transform_format = MultiMesh.TRANSFORM_3D
			single.use_colors = true
			single.use_custom_data = true
			single.mesh = Kit.model(spot.furniture,true)
			single.instance_count = 1
			_copy_slot(batch,i,single,0)
			remnant.multimesh = single
			remnant.material_override = node.material_override
			node.add_child(remnant)
			spot.remnant = remnant
			if spot.furniture==F.TABLE: spot.shapes[1].disabled = true
			if spot.furniture in [F.BENCH,F.PUMP]: spot.shapes[2].disabled = true
		var last := slots.size()-1
		if i!=last:
			_copy_slot(batch,last,batch,i)
			slots[i] = slots[last]
			if not slots[i].is_empty(): slots[i].slot = i
		slots.pop_back()
		batch.visible_instance_count = last
		spot.slot = -1
	if removed:
		spot.removed = true
		if spot.has("remnant"): spot.remnant.queue_free()
		for shape: CollisionShape3D in spot.shapes: shape.disabled = true


static func _copy_slot(source: MultiMesh, i: int, dest: MultiMesh, j: int) -> void:
	dest.set_instance_transform(j,source.get_instance_transform(i))
	dest.set_instance_color(j,source.get_instance_color(i))
	dest.set_instance_custom_data(j,source.get_instance_custom_data(i))
