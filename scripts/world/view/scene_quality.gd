extends RefCounted
## Player preferences for the playable city and the viewer's live walkthrough.
## Keep the menu backdrop and the survey maps on their cheaper lighting paths.
## The first picture of the game waits for this script: preload nothing here.
const MIN_METRES := 204.8
const MAX_METRES := 1024.
const STEP_METRES := 51.2
enum Edges { ROUGH, FXAA, TWO, FOUR }
# Lowest and highest value of every preference that a preset covers.
const LIMITS := {"resolution":[50,100],"edges":[0,3],"shadows":[0,2],"contact":[0,2],"grass":[0,2],"air":[0,1]}
# Low, middle and high. The last one is how the city was made to look.
const PRESETS := [
	{"resolution":70,"edges":Edges.FXAA,"shadows":0,"contact":0,"grass":0,"air":0},
	{"resolution":85,"edges":Edges.TWO,"shadows":1,"contact":1,"grass":1,"air":1},
	{"resolution":100,"edges":Edges.FOUR,"shadows":2,"contact":2,"grass":2,"air":1},
]
# Atlas of the star in pixels, its filter, and how many lamps throw shadows.
const SHADOWS := [
	[2048,RenderingServer.SHADOW_QUALITY_HARD,0],
	[2048,RenderingServer.SHADOW_QUALITY_SOFT_LOW,1], # A cheaper filter shows its grain.
	[4096,RenderingServer.SHADOW_QUALITY_SOFT_LOW,3],
]
# Share of the tufts, and of the distance at which they end.
const GRASS := [Vector2(.35,.6),Vector2(.65,.8),Vector2.ONE]
const TUFTS := &"tufts" # Group of all grass. Its nodes know how to trim().
const DIM := 60
const BRIGHT := 180
# Shared by gameplay, the walkthrough and every yard, including newly loaded meshes.
static var _default_style: Vector2 = ProjectSettings.get_setting("shader_globals/world_surface_style").value
static var surface_style := _default_style
static var grass := Vector2.ONE # Read by grass that is still to grow.
static var mirrors := 2 # Read by mirror_view.gd: none, small, or sharp and in puddles too.
var detail: Dictionary = PRESETS[-1].duplicate()
var enabled := false
var distance_m := MIN_METRES
var brightness := 100 # Percent of the exposure.
var pixelated := true # Independent of the performance presets.
var dithered := true


static func supported() -> bool:
	return RenderingServer.get_current_rendering_method()=="forward_plus"


## Which preset all of the details match, or -1.
func preset() -> int:
	return PRESETS.find(detail)


func read(config: ConfigFile) -> void:
	var pixels = config.get_value("quality","pixelated",true)
	pixelated = pixels if pixels is bool else true
	var dither = config.get_value("quality","dithered",true)
	dithered = dither if dither is bool else true
	var active = config.get_value("quality","sdfgi",false)
	enabled = active is bool and active
	var metres = config.get_value("quality","sdfgi_range_m",MIN_METRES)
	distance_m = MIN_METRES
	if (metres is float or metres is int) and is_finite(metres) and metres>=MIN_METRES and metres<=MAX_METRES:
		distance_m = snappedf(snappedf(metres,STEP_METRES),.1)
	for key: String in LIMITS:
		var value = config.get_value("quality",key,PRESETS[-1][key])
		detail[key] = value if value is int and value>=LIMITS[key][0] and value<=LIMITS[key][1] else PRESETS[-1][key]
	var glow = config.get_value("quality","brightness",100)
	brightness = glow if glow is int and glow>=DIM and glow<=BRIGHT else 100


func write(config: ConfigFile) -> void:
	config.set_value("quality","pixelated",pixelated)
	config.set_value("quality","dithered",dithered)
	config.set_value("quality","sdfgi",enabled)
	config.set_value("quality","sdfgi_range_m",distance_m)
	config.set_value("quality","brightness",brightness)
	for key: String in LIMITS: config.set_value("quality",key,detail[key])


func apply_surface_style() -> void:
	surface_style = Vector2(_default_style.x if pixelated else 0.,_default_style.y if dithered else 0.)
	RenderingServer.global_shader_parameter_set(&"world_surface_style",surface_style)


## `air` is a deck_atmosphere.gd inside the tree, `view` the viewport that shows
## it. Can be repeated at any time, also while the world stands still.
func apply(air: Node3D, view: Viewport) -> void:
	var smooth: int = detail.edges
	view.msaa_3d = {Edges.TWO:Viewport.MSAA_2X,Edges.FOUR:Viewport.MSAA_4X}.get(smooth,Viewport.MSAA_DISABLED)
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if smooth==Edges.FXAA else Viewport.SCREEN_SPACE_AA_DISABLED
	view.scaling_3d_scale = detail.resolution*.01
	view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if supported() and detail.resolution<100 else Viewport.SCALING_3D_MODE_BILINEAR
	var shadows: Array = SHADOWS[detail.shadows]
	RenderingServer.directional_shadow_atlas_set_size(shadows[0],true)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadows[1])
	# As wide on the ground as ever. A wider edge falls apart into grain.
	air.sun.shadow_blur = air.SHADOW_EDGE*shadows[0]/SHADOWS[-1][0]
	air.sun.directional_shadow_blend_splits = detail.shadows>0
	air.lamp_shadows = shadows[2]
	air.shafts.wanted = detail.air>0
	air.brightness = brightness*.01
	apply_surface_style()
	if supported(): _light(air.env)
	grass = GRASS[detail.grass]
	mirrors = detail.contact
	air.get_tree().call_group(TUFTS,"trim")
	air.refresh()


func _light(env: Environment) -> void:
	# Set the cell size via the range before allocating the first GI volume.
	env.sdfgi_max_distance = distance_m
	env.sdfgi_enabled = enabled
	env.ssao_enabled = detail.contact>0
	env.ssil_enabled = detail.contact>1
	env.ssr_enabled = detail.contact>1
	env.volumetric_fog_enabled = detail.air>0
