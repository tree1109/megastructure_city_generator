extends RefCounted
## Audio buses, and short ways to play a sound. Outside feeds Ambience, Space
## feeds Effects. Missing files stay silent.
const FOLDER := "res://assets/audio/"
const AMBIENCE := &"Ambience"
const OUTSIDE := &"Outside"
const EFFECTS := &"Effects"
const SPACE := &"Space"


static func ensure() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree and not tree.process_frame.is_connected(_let_it_finish): tree.process_frame.connect(_let_it_finish)
	for entry in [[AMBIENCE,&"Master"],[OUTSIDE,AMBIENCE],[EFFECTS,&"Master"],[SPACE,EFFECTS]]:
		if AudioServer.get_bus_index(entry[0])>=0: continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count-1
		AudioServer.set_bus_name(index,entry[0])
		AudioServer.set_bus_send(index,entry[1])


# Godot 4.8 drops the old loudness of a voice two frames after a new one is set,
# also while its sound thread still reads it, and then crashes. Nobody holds this
# lock for longer than one step of the mix. Godot issue 124217, remove when solved.
static func _let_it_finish() -> void:
	AudioServer.lock()
	AudioServer.unlock()


static func clip(title: String, loop := false) -> AudioStream:
	var path := FOLDER+title+".ogg"
	if not ResourceLoader.exists(path): return null
	var stream := load(path) as AudioStreamOggVorbis
	if stream: stream.loop = loop
	return stream


## A sound at a point of any scene, in the metres of that node.
static func place(parent: Node3D, title: String, at: Vector3, decibels := -8., reach := 28.) -> AudioStreamPlayer3D:
	var stream := clip(title)
	if not stream or not parent.is_inside_tree(): return null
	ensure()
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = SPACE
	player.volume_db = decibels
	player.unit_size = 2.5
	player.max_distance = reach
	player.position = at
	player.finished.connect(player.queue_free)
	parent.add_child(player)
	player.play()
	return player


# One of several takes, never the same twice in a row.
static func takes(title: String, count: int, pitch: float, decibels: float) -> AudioStreamRandomizer:
	var result := AudioStreamRandomizer.new()
	result.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	result.random_pitch = pitch
	result.random_volume_offset_db = decibels
	for i in count:
		var take := clip("%s_%d"%[title,i+1])
		if take: result.add_stream(-1,take)
	return result
