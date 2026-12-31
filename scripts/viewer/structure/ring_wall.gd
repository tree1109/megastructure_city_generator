extends MeshInstance3D
## One local rendering of the antipodal boundary. Both neighbours sample
## the same global heights along the seam. Translucent for debug inspection.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const HEIGHT := 2304.


func update_wall(volume: Volume, terrain: Terrain, region: Rect2) -> void:
	var x := volume.wall_x
	visible = x>=region.position.x and x<=region.end.x
	if not visible:
		mesh = null
		return
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var offset := 0
	for z in range(int(region.position.y),int(region.end.y)+1,Terrain.STEP):
		var low := terrain.height(x,z)-32.
		for h in [0.,HEIGHT-12.,HEIGHT]:
			vertices.append(Vector3(x,low+h,z))
			colors.append(Color("#efb26f") if h==HEIGHT else Color("#ae7954"))
		if z<region.end.y:
			for j in 2:
				var i := offset+j
				indices.append_array(PackedInt32Array([i,i+1,i+3,i+1,i+4,i+3]))
		offset += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_COLOR] = colors
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh = surface
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_color.a = .47
	material_override = mat
