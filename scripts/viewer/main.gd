extends Control
## Starts the viewer. Options after `--`:
##     --world-seed=61223     another world
const Overview := preload("res://scripts/viewer/ring_overview.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const MIN_ROOM := Vector2(1200,640) # Logical pixels that the panels need.
var overview := Overview.new()


static func launch_seed(args: PackedStringArray) -> int:
	for arg in args:
		if not arg.begins_with("--world-seed="): continue
		var value := arg.trim_prefix("--world-seed=")
		if value.length()<=10 and value.is_valid_int() and value.to_int()>=0 and value.to_int()<=2147483647:
			return value.to_int()
		push_warning("無效的世界種子，使用預設值 %d"%Ring.DEFAULT_SEED)
	return Ring.DEFAULT_SEED


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().size_changed.connect(_fit)
	_fit()
	overview.quality.apply_surface_style()
	add_child(overview)
	var face := SystemFont.new()
	face.font_names = PackedStringArray(["Microsoft JhengHei","PingFang TC","Noto Sans CJK TC","Noto Sans TC"])
	overview.setup(face,launch_seed(OS.get_cmdline_user_args()))
	overview.closed.connect(get_tree().quit)


# The panels keep their room on a small window.
func _fit() -> void:
	var room := Vector2(get_window().size)/MIN_ROOM
	get_window().content_scale_factor = clampf(minf(room.x,room.y),.4,1.)


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"): return
	get_viewport().set_input_as_handled()
	if overview.atlas: overview.back()
