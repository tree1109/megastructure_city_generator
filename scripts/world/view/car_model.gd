extends RefCounted
## Cars of the passenger trains, made in Blender. Whatever is close comes as two
## meshes, X with everything and X_MID without bevels and small parts. FAR_X
## is one closed shell for trains in a row of instances, SKY_X almost a box.
const COAT := preload("res://shaders/world/metro_car.gdshader")
const PANE := preload("res://shaders/world/metro_glass.gdshader")
const NEAR := 45. # Metres within which a part shows all its detail.
enum { MATT, METAL, GLOW, GLASS, WINDOW } # WINDOW is what a distant car has instead of glass.
const NAMES := ["MATT","METAL","GLOW","GLASS","PANE"] # In the files.
const LIT := Color("352d22") # Of distant windows, too faint to show by day,
const LAMPS := Color("746a58") # and of the plain insides once the lamps are too far to be real.
static var _plain: Dictionary[Mesh,Mesh] = {}


## All meshes of a file by name, painted. `rough` is that of the first
## finishes, `fading` how far the lamps inside carry on being real ones.
static func meshes(file: PackedScene,rough: Dictionary,fading: Vector2) -> Dictionary[StringName,Mesh]:
	var paints := {}
	var found: Dictionary[StringName,Mesh] = {}
	var made := file.instantiate()
	for node: MeshInstance3D in made.get_children():
		var inside := node.name.begins_with("IN_") and node.name.ends_with("_MID")
		for i in node.mesh.get_surface_count():
			var finish := NAMES.find(node.mesh.surface_get_material(i).resource_name)
			var key := [finish,inside]
			if not paints.has(key):
				paints[key] = paint(finish,rough)
				if inside and finish<GLOW:
					paints[key].set_shader_parameter("lamps",LAMPS)
					paints[key].set_shader_parameter("fading",fading)
			node.mesh.surface_set_material(i,paints[key])
		found[node.name] = node.mesh
	made.free()
	for name_ in found:
		var twin := StringName(name_+"_MID")
		if found.has(twin): _plain[found[name_]] = found[twin]
	return found


static func paint(finish: int,rough: Dictionary) -> Material:
	if finish==GLOW:
		var lamp := StandardMaterial3D.new()
		lamp.vertex_color_use_as_albedo = true
		lamp.vertex_color_is_srgb = true
		lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return lamp
	var coat := ShaderMaterial.new()
	coat.shader = PANE if finish==GLASS else COAT
	coat.set_shader_parameter("roughness",rough[GLASS if finish==WINDOW else finish])
	coat.set_shader_parameter("metallic",.45 if finish==METAL else 0.)
	if finish==WINDOW: coat.set_shader_parameter("lit",LIT)
	return coat


## Puts a part on a car, and its plain twin on that part. Returns both.
static func put(on: Node3D,mesh: Mesh,at := Transform3D.IDENTITY) -> Array[MeshInstance3D]:
	var look := MeshInstance3D.new()
	look.mesh = mesh
	look.transform = at
	on.add_child(look)
	if not _plain.has(mesh): return [look]
	look.visibility_range_end = NEAR
	var twin := MeshInstance3D.new()
	twin.mesh = _plain[mesh]
	twin.visibility_range_begin = NEAR
	# Distances are measured to the middle of the box, so both have the same.
	look.custom_aabb = mesh.get_aabb().merge(twin.mesh.get_aabb())
	twin.custom_aabb = look.custom_aabb
	look.add_child(twin)
	return [look,twin]
