extends RefCounted
## Ground colours by climate, one lookup for near ground and distant pages.
const Flora := preload("res://scripts/world/ring/flora.gd")
const SIZE := Vector2i(96,64)
static var _tones: Texture2DArray


static func tones() -> Texture2DArray:
	if _tones: return _tones
	var layers: Array[Image] = []
	for i in 3: layers.append(Image.create_empty(SIZE.x,SIZE.y,false,Image.FORMAT_RGBAH))
	for y in SIZE.y:
		for x in SIZE.x:
			var set := Flora.ground(lerpf(-40.,40.,x/(SIZE.x-1.)),100.*y/(SIZE.y-1.))
			for i in 3: layers[i].set_pixel(x,y,set[i])
	_tones = Texture2DArray.new()
	_tones.create_from_images(layers)
	return _tones


static func bind(material: ShaderMaterial) -> void:
	material.set_shader_parameter("flora_tones",tones())
