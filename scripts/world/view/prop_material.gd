extends RefCounted
## Lit props in open yards, camps and vehicles. Leave UI, ghosts, clothing
## and unshaded effects on their own materials.
const PAINT := preload("res://shaders/world/prop.gdshader")
const GLASS := preload("res://shaders/world/prop_glass.gdshader")


static func solid(tint: Color, rough := 1., metal := 0.) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = GLASS if tint.a<1. else PAINT
	paint.set_shader_parameter("tint",tint)
	paint.set_shader_parameter("rough",rough)
	paint.set_shader_parameter("metal",metal)
	return paint


static func vertex(rough := 1., metal := 0., tint := Color.WHITE) -> ShaderMaterial:
	var paint := solid(tint,rough,metal)
	paint.set_shader_parameter("vertex_ink",true)
	return paint


static func imported(source: BaseMaterial3D) -> ShaderMaterial:
	var paint := solid(source.albedo_color,source.roughness,source.metallic)
	if source.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED: paint.shader = GLASS
	paint.set_shader_parameter("shine",source.metallic_specular)
	if source.albedo_texture:
		paint.set_shader_parameter("skin",source.albedo_texture)
		paint.set_shader_parameter("textured",true)
	paint.set_shader_parameter("glow",source.emission)
	if source.emission_enabled:
		paint.set_shader_parameter("glow_energy",source.emission_energy_multiplier)
	return paint
