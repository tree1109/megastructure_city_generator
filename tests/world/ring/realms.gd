extends SceneTree
## Realms and names are the same in whatever order they are asked for, names do
## not come twice in a neighbourhood, and the charter is kept to the letter.
const Realms := preload("res://scripts/world/ring/realms.gd")
const Pools := preload("res://scripts/world/ring/name_pools.gd")
const Charter := preload("res://scripts/world/ring/realm_charter.gd")
const Net := Realms.Net
const Ring := Realms.Ring
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func fresh(value: int) -> Realms:
	Realms._kept.clear()
	return Realms.new(Net.new(Net.Urban.new(Ring.new(value))))


func digest(realms: Realms,s: int) -> int:
	return hash(realms.towns(s).map(func(town): return [town.x,town.z,town.name,town.major]+([town.district.name,realms.code(Vector2i(town.x,town.z)),town.district.realm.name if town.district.realm else "",town.district.realm.color if town.district.realm else Color.BLACK] if town.district else [])))


func _init() -> void:
	for value: int in [114514,61223]:
		var start := Time.get_ticks_msec()
		var realms := fresh(value)
		var before := {}
		for s in range(0,12): before[s] = digest(realms,s)
		print("Twelve sections ",Time.get_ticks_msec()-start," ms")
		# One name each within four sections, whatever it belongs to.
		var states := {}
		for s in range(0,12):
			var near := {}
			for d in range(maxi(0,s-3),s+1):
				for town: Realms.Town in realms.towns(d):
					check(not near.has(town.name),"One town of a name: "+town.name)
					near[town.name] = true
			for at: Vector2i in realms.districts(s):
				var district: Realms.District = realms.districts(s)[at]
				check(district.capital!="" and district.name!="","Every district has a name")
				var state := district.realm
				if not state: continue
				if not states.has(state.key): states[state.key] = {"name":state.name}
				check(not states[state.key].has(district.name),"One district of a name in "+state.name)
				states[state.key][district.name] = true
		var names := {}
		for key in states:
			check(not names.has(states[key].name),"One realm of a name: "+states[key].name)
			names[states[key].name] = true
		var numbers := {}
		for s in range(0,12):
			for at: Vector2i in realms.districts(s):
				if absi(at.y)>Realms.RIM: continue
				check(not numbers.has(realms.code(at)),"One district of a number")
				numbers[realms.code(at)] = true
		# Land meets across blocks.
		for s: int in [4,8]:
			var west := realms.land(s-1)
			var east := realms.land(s)
			var wide := Realms.BLOCK*Realms.COLUMNS+1
			for j in Realms.ROWS:
				var a := west.holder[j*wide+wide-1]
				var b := east.holder[j*wide]
				check((west.capitals[a] if a>=0 else null)==(east.capitals[b] if b>=0 else null),"Borders meet")
		realms = fresh(value)
		for s: int in [9,2,5]: check(digest(realms,s)==before[s],"Order does not matter")
		# Both sides of the wall where the ends of the ring meet.
		@warning_ignore("integer_division")
		var end := Net.PERIOD/2
		check(digest(realms,end)==digest(realms,-end) and not realms.towns(end-1).is_empty(),"The ends have names")
	var realms := fresh(Charter.SEED)
	for row in Charter.REALMS:
		for line in row[3]:
			var at := Vector2i(line[3],line[4])
			var district: Realms.District = realms.districts(Realms.section_of(at.x)).get(at)
			check(district and district.name==line[0] and district.capital==line[1] and district.realm.name==row[0] and realms.code(at)==line[2],"Charter kept: "+line[1])
			check(realms.holder(at.x,at.y)==at,"A capital holds its own ground")
	# The flavour turns along the ring, and every pool has its place.
	var world := Ring.new(Charter.SEED)
	var tally := {}
	for n in 400:
		var pool := Pools.choose(Pools.flavour(world,n*Net.SECTION*2,0),float(hash(n)%1000)*.001)
		tally[pool.name] = tally.get(pool.name,0)+1
	print(tally)
	check(tally.size()==Pools.all.size() and tally.values().min()>12,"Every pool in use")
	print("Realm failures: ",failures)
	quit(failures)
