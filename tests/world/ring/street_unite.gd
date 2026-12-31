extends SceneTree
## Pieces of an old quarter that grew apart are joined one after another. In
## this superblock the third piece meets the way that the second one was given,
## between its ends. That way has to count as a street by then.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Grown := Arrival.Space.City.Grown
const KEY := Vector3i(2,592,-4)
var failures := 0


# Hears what a script reports from any thread.
class Ear extends Logger:
	var heard := PackedStringArray()
	var gate := Mutex.new()

	func _log_error(_function: String,file: String,line: int,code: String,rationale: String,_notify: bool,_type: int,_traces: Array[ScriptBacktrace]) -> void:
		gate.lock()
		heard.append("%s:%d %s %s"%[file,line,code,rationale])
		gate.unlock()


func check(ok: bool,what: String) -> void:
	if ok: return
	failures += 1
	push_error(what)


func _initialize() -> void:
	var usual := Grown.enabled()
	Grown.enable(true)
	var city = Arrival.generate(114514,2004992,-497664).history.city
	Grown.enable(usual)
	var field = city.grown.fields.get(KEY)
	check(field!=null,"The superblock is an old quarter")
	if field:
		var ear := Ear.new()
		OS.add_logger(ear)
		var weave = city.grown.weave(city,field)
		OS.remove_logger(ear)
		check(ear.heard.is_empty(),"Errors while the streets grew: %s"%ear.heard)
		check(pieces(weave)==1,"One network of streets, not %d"%pieces(weave))
	print("Street unite failures: ",failures)
	quit(int(failures>0))


# Networks that no road leads between.
func pieces(weave) -> int:
	var links := {}
	for road in weave.roads:
		for pair: Vector2i in [road.ends,Vector2i(road.ends.y,road.ends.x)]:
			if not links.has(pair.x): links[pair.x] = []
			links[pair.x].append(pair.y)
	var seen := {}
	var found := 0
	for start: int in links:
		if seen.has(start): continue
		found += 1
		seen[start] = true
		var queue := [start]
		while queue:
			for n: int in links[queue.pop_back()]:
				if seen.has(n): continue
				seen[n] = true
				queue.append(n)
	return found
