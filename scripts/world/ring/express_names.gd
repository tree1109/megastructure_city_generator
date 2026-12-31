extends RefCounted
## Names of the stations on railways, one for every line of the network, as no
## line has two. The one closest to a town has its name, and the rest are named
## as towns there would be. The first call for a section takes seconds. On a
## thread only, with a Realms of its own.
const Realms := preload("res://scripts/world/ring/realms.gd")
const Net := Realms.Net
const Ring := Realms.Ring
const NEAR := 20000. # Metres from a town to a line that serves it.


static func of(realms: Realms,key: Vector4i) -> String:
	var index := floori(float(key.x)/Net.COLUMNS)
	var names: Dictionary = realms._once(["stations",Realms.canonical(index)],_section.bind(realms,Realms.canonical(index)))
	return names.get(key,"")


static func _section(realms: Realms,index: int) -> Dictionary:
	var rails := []
	for line in realms.net.lines(index): if line.kind&Net.RAIL: rails.append(line)
	rails.sort_custom(func(a: Net.Line,b: Net.Line) -> bool: return a.key<b.key)
	var used := {}
	var close := []
	for town: Realms.Town in realms.towns(index):
		used[town.name] = true
		for pool in Realms.Pools.all: for stem in pool.stems: if town.name.begins_with(stem): used[stem] = true
		for line: Net.Line in rails:
			var p := Vector2(Ring.along(town.x-line.x),town.z-line.z)
			var away := INF
			for n in range(1,line.points.size()): away = minf(away,Geometry2D.get_closest_point_to_segment(p,line.points[n-1],line.points[n]).distance_to(p))
			if away<NEAR: close.append([away,line.key,town.name])
	close.sort()
	var names := {}
	var served := {}
	for one: Array in close:
		if names.has(one[1]) or served.has(one[2]): continue
		names[one[1]] = one[2]
		served[one[2]] = true
	for line: Net.Line in rails:
		if names.has(line.key): continue
		var middle := line.points[line.points.size()>>1]
		var at := Vector2i(Ring.along(line.x+roundi(middle.x)),line.z+roundi(middle.y))
		var pool := realms._speech(at)
		var name := realms._name_town(at,pool,index,used)
		if names.values().has(name) or not Realms._turn(name,index): name = _another(name,realms._roll(at,8),pool,index,names,used)
		names[line.key] = name
	return names


# Some tongues run out of names in a long section, and what they give then may
# be taken here or next door.
static func _another(name: String,roll: float,pool: Realms.Pools.Pool,index: int,names: Dictionary,used: Dictionary) -> String:
	for head: String in ["新","東","西","南","北","上","下"]:
		for n in pool.stems.size():
			var other := head+pool.stems[(floori(roll*pool.stems.size())+n)%pool.stems.size()]
			if used.has(other) or names.values().has(other) or not Realms._turn(other,index) or not Realms.Pools.sound(other): continue
			return other
	return name
