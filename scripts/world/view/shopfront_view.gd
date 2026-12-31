extends RefCounted
## What is left of a shop: its front with the pane still in it, somebody's
## wardrobe mirror beside that, and rain water where the pavement sank. She sees
## herself in all three. See mirror_view.gd for what they show. Everything near
## is made of pieces of its own here, because the mirrors cannot see the deck.
##
## Z leads from the street to the shop, as in back_lot_view.gd.
const Lots := preload("res://scripts/world/view/back_lot_view.gd")
const Mirror := preload("res://scripts/world/view/mirror_view.gd")
const Life := preload("res://scripts/world/view/back_way_life.gd")
const Loose := preload("res://scripts/world/view/loose_view.gd")
const UP := Vector3.UP
const FRONT := 1.5 # Of the wall, metres behind the middle of the lot.
const PANE := Rect2(-2.55,.55,2.75,1.95) # From its lower corner, as she sees it.
const GLASS := Rect2(.98,.16,.94,1.98)
const WATER := Vector2(3.5,2.3)
const BLUE := "3f5a68" # Paint of the shop.

# Boxes by layer: with the city and in the water, or only behind her in a mirror.
class Pieces:
	var target
	var t: Transform3D
	var near: bool
	var boxes := [[],[]]


	func put(at: Vector3,size: Vector3,ink: String,finish: int,turn := Basis.IDENTITY) -> void:
		if near: boxes[0].append([at,size,ink,finish,turn])
		else: target._box(t*at,size,ink,false,false,t.basis*turn,finish)


	func behind(at: Vector3,size: Vector3,ink: String) -> void: boxes[1].append([at,size,ink,target.Finish.STONE,Basis.IDENTITY])


	func flush(parent: Node3D) -> void:
		for i in 2:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.use_custom_data = true
			batch.mesh = BoxMesh.new()
			batch.instance_count = boxes[i].size()
			for k in batch.instance_count:
				var one: Array = boxes[i][k]
				batch.set_instance_transform(k,t*Transform3D((one[4] as Basis)*Basis.from_scale(one[1]),one[0]))
				batch.set_instance_color(k,Color(one[2]))
				batch.set_instance_custom_data(k,Color(one[3]+target.CLOSE_DETAIL,target.weather.g,target.weather.b,target.weather.a))
			var node := MultiMeshInstance3D.new()
			node.multimesh = batch
			node.material_override = target.surfaces_material
			node.layers = 1|Mirror.LYING if i==0 else Mirror.UPRIGHT
			if i: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(node)


static func draw(target,t: Transform3D,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var p := Pieces.new()
	p.target = target
	p.t = t
	p.near = life!=null
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	var paint: String = [BLUE,"6a4a3c","4d6152"][rng.randi()%3]
	target.hold(&"concrete",Lots.block(Vector3(6.,3.,1.15)),t*Transform3D(Basis.IDENTITY,Vector3(0.,1.5,FRONT+.575)))
	var back := PANE.end.x
	# Below, beside and above the pane.
	p.put(Vector3(PANE.get_center().x,PANE.position.y*.5,FRONT+.5),Vector3(PANE.size.x,PANE.position.y,1.),paint,stone)
	p.put(Vector3((-3.+PANE.position.x)*.5,1.5,FRONT+.55),Vector3(PANE.position.x+3.,3.,1.15),paint,stone)
	p.put(Vector3((back+3.)*.5,1.4,FRONT+.57),Vector3(3.-back,2.8,1.1),"8d8b80",stone)
	p.put(Vector3(PANE.get_center().x,(PANE.end.y+3.)*.5,FRONT+.5),Vector3(PANE.size.x,3.-PANE.end.y,1.),paint,stone)
	p.put(Vector3(PANE.get_center().x,1.5,FRONT+1.06),Vector3(PANE.size.x,2.,.1),"33302b",stone)
	# The sign, and what is left of the awning.
	p.put(Vector3(-1.2,2.76,FRONT-.05),Vector3(3.2,.36,.09),"b79a5e",steel)
	if not p.near:
		p.put(Vector3(PANE.get_center().x,PANE.get_center().y,FRONT-.01),Vector3(PANE.size.x,PANE.size.y,.03),"1b2326",steel)
		p.put(Vector3(GLASS.get_center().x,GLASS.get_center().y,FRONT-.03),Vector3(GLASS.size.x,GLASS.size.y,.03),"39454a",steel)
		return
	for i in 7: p.put(Vector3(-2.35+i*.38,2.76,FRONT-.105),Vector3([.2,.26,.14,.24,.2,.1,.24][i],[.2,.05,.22,.18,.05,.2,.16][i],.02),"3a3228",steel)
	for x: float in [PANE.position.x,PANE.get_center().x+.35,PANE.end.x]: p.put(Vector3(x,PANE.get_center().y,FRONT-.03),Vector3(.06,PANE.size.y+.06,.09),"3c4345",steel)
	for y: float in [PANE.position.y,PANE.end.y]: p.put(Vector3(PANE.get_center().x,y,FRONT-.03),Vector3(PANE.size.x+.06,.06,.09),"3c4345",steel)
	p.put(Vector3(PANE.get_center().x,PANE.position.y-.05,FRONT-.12),Vector3(PANE.size.x+.2,.05,.24),"8a8d86",stone)
	# Frame of the mirror, which leans against the wall by its thickness.
	for x: float in [GLASS.position.x,GLASS.end.x]: p.put(Vector3(x,GLASS.get_center().y,FRONT-.035),Vector3(.09,GLASS.size.y+.09,.07),"6b4a30",stone)
	for y: float in [GLASS.position.y,GLASS.end.y]: p.put(Vector3(GLASS.get_center().x,y,FRONT-.035),Vector3(GLASS.size.x+.09,.09,.07),"6b4a30",stone)
	p.put(Vector3(GLASS.get_center().x,GLASS.end.y+.1,FRONT-.035),Vector3(.5,.12,.06),"6b4a30",stone)
	# Behind the pane: a stand with a dress nobody bought, tins, a doll's chair.
	p.put(Vector3(-1.75,.8,FRONT+.62),Vector3(.04,.5,.04),"7c6549",stone)
	p.put(Vector3(-1.75,2.0,FRONT+.62),Vector3(.06,.12,.06),"94805f",stone)
	var dress := MeshInstance3D.new()
	dress.mesh = _dress()
	dress.transform = t*Transform3D(Basis(UP,.35),Vector3(-1.75,0.,FRONT+.62))
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(["7a4b45","54666c","8a7650"][rng.randi()%3])
	cloth.roughness = 1.
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	dress.material_override = cloth
	dress.layers = 1|Mirror.LYING
	life.add_child(dress)
	p.put(Vector3(-.55,1.1,FRONT+.7),Vector3(1.1,.04,.4),"7c6549",stone)
	for i in 5: p.put(Vector3(-.95+i*.2,1.19,FRONT+.66+.06*(i%2)),Vector3(.09,.14,.09),Lots.TINS[i%3],steel)
	p.put(Vector3(-.5,.72,FRONT+.55),Vector3(.4,.32,.36),"94805f",stone)
	# What stands behind her in a mirror, without its details.
	p.behind(Vector3(0.,-.03,-3.7),Vector3(13.,.05,10.5),"6f736e")
	p.behind(Vector3(-3.6,2.9,-8.9),Vector3(5.6,5.8,.4),"6d7170")
	p.behind(Vector3(3.1,2.1,-8.9),Vector3(5.8,4.2,.4),"827c70")
	for i in 4: p.behind(Vector3([-5.1,-2.9,2.0,4.6][i],[3.9,1.6,1.7,1.4][i],-8.68),Vector3([1.,1.3,1.4,1.][i],[1.2,1.5,1.5,2.2][i],.06),"22292c")
	p.flush(life)
	# She stands in the light, and the shop behind the pane does not.
	var lamp := Vector3(-2.75,2.35,-2.3)
	var first: int = target.surfaces.size()
	Lots.flood(target,t,lamp,Vector3(.15,.95,.35)-lamp,46.,1.25,life)
	target.close_from(first)
	life.glow(t*(lamp+Vector3(0.,0.,.06)),Vector3(.26,.2,.1))
	target.lamps.append(t*Vector3(2.5,2.3,FRONT-.7))
	life.glow(t*Vector3(2.62,2.35,FRONT-.12),Vector3(.13,.2,.13))
	# Panes look back at the street.
	var out := Basis(Vector3.LEFT,UP,Vector3.FORWARD)
	life.mirror(Mirror.Kind.PANE,t*Transform3D(out,Vector3(PANE.get_center().x,PANE.get_center().y,FRONT-.012)),PANE.size,rng.randi())
	life.mirror(Mirror.Kind.MIRROR,t*Transform3D(out,Vector3(GLASS.get_center().x,GLASS.get_center().y,FRONT-.05)),GLASS.size,rng.randi())
	life.mirror(Mirror.Kind.PUDDLE,t*Transform3D(Basis(Vector3.RIGHT,UP,Vector3.BACK)*Basis(Vector3.RIGHT,-PI*.5),Vector3(-.5,.022,-.75)),WATER,rng.randi())
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,.35),Vector3(2.5,0.,FRONT-.5)))
	loose.add(Loose.OPEN,t*Transform3D(Basis(UP,-.5),Vector3(-2.7,0.,FRONT-.45)))
	for i in 3: Lots._tin(loose,t,Vector3(2.1+i*.17,0.,FRONT-1.0-.1*(i%2)),rng.randf()*TAU,i)


# A sleeveless dress on a stand: rings of [height, half width, half depth, folds].
static func _dress() -> ArrayMesh:
	var rings := [[1.96,.045,.045,0.],[1.93,.075,.06,0.],[1.90,.165,.075,0.],[1.80,.170,.105,0.],[1.70,.150,.115,0.],[1.58,.115,.085,0.],[1.50,.130,.100,.01],[1.36,.185,.150,.03],[1.12,.240,.200,.07],[.90,.285,.235,.10]]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 44
	for row: Array in rings: for i in N+1:
		var turn := i*TAU/N
		var out: float = 1.+row[3]*sin(turn*11.)
		surface.add_vertex(Vector3(cos(turn)*row[1]*out,row[0],sin(turn)*row[2]*out))
	for r in rings.size()-1: for i in N:
		var k: int = r*(N+1)+i
		for one: int in [k,k+N+1,k+1,k+1,k+N+1,k+N+2]: surface.add_index(one)
	surface.generate_normals()
	return surface.commit()
