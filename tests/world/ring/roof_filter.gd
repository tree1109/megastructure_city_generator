extends SceneTree
## GPU regression. One metre per pixel across an identical ledge inside a
## page and at its boundary, then across a lower ceiling at the same boundary.
const Roof := preload("res://scripts/world/view/roof_shade.gd")
const SIZE := Vector2i(1024,6)
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name()=="headless":
		printerr("Roof filter requires a rendering device")
		quit(1)
		return
	var deck := Image.create_empty(Roof.SIZE,Roof.SIZE,false,Image.FORMAT_RH)
	var sky := Image.create_empty(Roof.SIZE,Roof.SIZE,false,Image.FORMAT_RH)
	sky.fill(Color(Roof.EMPTY,0,0))
	deck.fill(Color(1536,0,0))
	deck.fill_rect(Rect2i(256,0,256,192),Color(Roof.EMPTY,0,0))
	deck.fill_rect(Rect2i(0,320,512,192),Color(256,0,0))
	var atlas := Texture2DArray.new()
	atlas.create_from_images([deck,sky])
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
#include "res://shaders/viewer/roof_shade.gdshaderinc"
void fragment() {
	float row = floor(FRAGCOORD.y);
	float edge = row < 1. ? 2048. : 4096.;
	vec3 p = vec3(edge + FRAGCOORD.x - 512.,128.,1024.*(row+1.));
	// Compare the sunlit deck, its underside and the flared capital below.
	if (row>=3.) {
		p.z = 2048.;
		p.y = row==3. ? 1536. : 1494.;
	}
	vec2 visibility = roof_visibility(p);
	float side = visibility.x;
	float sun = roof_sun(p);
	COLOR = vec4(side,sun,sky_access(side,sun),1.);
	if (row>=3.) {
		float slope = row==5. ? -.5 : 0.;
		COLOR = vec4(structure_access(visibility,sun,1.),
			structure_access(visibility,sun,slope),
			structure_access(visibility,sun,-1.),1.);
	}
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("roof_map",atlas)
	var view := SubViewport.new()
	view.size = SIZE
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	root.add_child(view)
	var strip := ColorRect.new()
	strip.material = material
	strip.size = Vector2(SIZE)
	view.add_child(strip)
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	if not image or image.is_empty():
		printerr("Roof filter requires a rendering device")
		quit(1)
		return
	var largest := 0.
	var mismatch := 0.
	for x in range(1,SIZE.x):
		for y in SIZE.y:
			largest = maxf(largest,absf(image.get_pixel(x,y).r-image.get_pixel(x-1,y).r))
		mismatch = maxf(mismatch,absf(image.get_pixel(x,0).r-image.get_pixel(x,1).r))
	check(largest<.04,"No abrupt step in side light across the 8 m grid")
	check(mismatch<.02,"The 4096 m page seam matches the interior profile")
	var deep := image.get_pixel(0,1)
	var low := image.get_pixel(0,2)
	var outside := image.get_pixel(SIZE.x-1,1)
	check(deep.r<.1 and deep.b<.18,"Deep cover stays dark")
	check(low.r>deep.r+.1 and low.r<outside.r-.1,"Lower ceiling admits more side light")
	check(deep.g<.02 and low.g<.02 and outside.g>.98,"Both ceilings block direct sunlight")
	check(outside.r>.9 and outside.b>.9,"Open sky remains bright")
	var top := image.get_pixel(0,3)
	var back := image.get_pixel(0,4)
	var capital := image.get_pixel(0,5).g
	var rim := image.get_pixel(500,4)
	check(top.r>.98 and top.g>.98,"Sky-facing concrete and exposed walls retain full light")
	check(back.b>.015 and back.b<.08 and back.g<.24,"A 42 m deck retains only weak bounce underneath")
	check(back.b<capital and capital<back.g,"Flared heads ease between ceiling and column")
	check(rim.b>back.b+.02 and rim.b<top.b,"Side openings admit more bounce than solid cover")
	check(top.b<.2,"A downward face never inherits full sky, even without a roof sample")
	print("Sky access  top ",top.r,"  underside ",back.b,"  cap ",capital,"  wall ",back.g,"  rim ",rim.b)
	print("Roof filter failures: ",failures,"  max step: ",largest,"  seam error: ",mismatch)
	quit(failures)
