extends RefCounted
## Names of the stations on railways, for the main thread. The first one of a
## section of the network takes seconds, so one thread works out the sections
## that somebody asks about, and ends when there are no more. All views share
## one of these, see ring_stream.gd.
const Names := preload("res://scripts/world/ring/express_names.gd")
const Realms := Names.Realms
const Net := Names.Net
const Ring := Names.Ring
## Goes up with every section that is ready, for whoever shows names.
var version: int: get = _version
var _desk := Desk.new()
var _worker := Thread.new()


# Shared with the thread, which must not keep the names themselves.
class Desk:
	var gate := Mutex.new()
	var wishes := [] # World and section, the first one is under way.
	var known := {} # The same, to names by line.
	var stop := false
	var version := 0
	var realms: Realms # Of the thread alone.


func _version() -> int: return _desk.version


## Bare name of the station on the line with that key, or "" as long as nobody
## knows it. Ask again later.
func name_of(world_seed: int,key: Vector4i) -> String:
	var wish := [world_seed,Realms.canonical(floori(float(key.x)/Net.COLUMNS))]
	_desk.gate.lock()
	var names = _desk.known.get(wish)
	if names==null and not wish in _desk.wishes: _desk.wishes.append(wish)
	var idle := _desk.wishes.is_empty()
	_desk.gate.unlock()
	if not idle and not _worker.is_alive():
		if _worker.is_started(): _worker.wait_to_finish()
		if _worker.start(_work.bind(_desk),Thread.PRIORITY_LOW)!=OK: push_warning("無法查車站的名字")
	return names.get(key,"") if names!=null else ""


## Is a section still being worked out?
func busy() -> bool: return _worker.is_alive()


## Waits for the thread, a few seconds at most. Another name_of() starts it anew.
func close() -> void: _finish(_desk,_worker)


# Whoever is being deleted can no longer call its own functions.
func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE: _finish(_desk,_worker)


static func _finish(desk: Desk,worker: Thread) -> void:
	desk.gate.lock()
	desk.stop = true
	desk.wishes.clear()
	desk.gate.unlock()
	if worker.is_started(): worker.wait_to_finish()
	desk.stop = false


static func _work(desk: Desk) -> void:
	while true:
		desk.gate.lock()
		var wish = desk.wishes[0] if not desk.wishes.is_empty() else null
		desk.gate.unlock()
		if wish==null: return
		var names := _section(desk,wish[0],wish[1])
		desk.gate.lock()
		if not desk.stop:
			desk.known[wish] = names
			desk.wishes.erase(wish)
			desk.version += 1
		desk.gate.unlock()


# What takes long is asked for piece by piece, so as to give up in between.
static func _section(desk: Desk,world_seed: int,index: int) -> Dictionary:
	if not desk.realms or desk.realms.world.world_seed!=world_seed: desk.realms = Realms.new(Net.new(Net.Urban.new(Ring.new(world_seed))))
	var realms := desk.realms
	var steps: Array[Callable] = []
	for s in range(index-1,index+2): steps.append(realms.net.section.bind(s))
	steps.append(realms.net.lines.bind(index))
	var block := floori(float(index)/Realms.BLOCK)*Realms.BLOCK
	for s in range(block-Realms.MARGIN,block+Realms.BLOCK+Realms.MARGIN): if Realms.canonical(s)==s: steps.append(realms.capitals.bind(s))
	steps.append_array([realms.land.bind(index),realms.towns.bind(index)])
	for step in steps:
		if desk.stop: return {}
		step.call()
	var names := {}
	for line: Net.Line in realms.net.lines(index): if line.kind&Net.RAIL: names[line.key] = Names.of(realms,line.key)
	return names
