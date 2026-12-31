extends SceneTree
## Names of railway stations: none comes twice among neighbours, and the thread
## that works them out ends whenever nobody needs it any more.
const Stations := preload("res://scripts/world/ring/station_names.gd")
const Names := Stations.Names
const Net := Stations.Net
const Ring := Stations.Ring
const Realms := Stations.Realms
const SEED := 114514
const LONGEST := 9 # Letters that signs and the map have room for.
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL: ",label)


func _initialize() -> void:
	await _thread()
	for value: int in [SEED,61223]: _unique(value)
	print("Station name failures: ",failures)
	quit(int(failures>0))


func _unique(value: int) -> void:
	var realms := Realms.new(Net.new(Net.Urban.new(Ring.new(value))))
	var seen := {}
	var count := 0
	for s in range(1,8):
		var here := {}
		for line: Net.Line in realms.net.lines(s):
			if not line.kind&Net.RAIL: continue
			var name := Names.of(realms,line.key)
			count += 1
			check(name!="" and name.length()<=LONGEST,"A name for %s: '%s'"%[line.key,name])
			check(not here.has(name),"One %s in section %d"%[name,s])
			check(not seen.has(name) or s-seen[name]>=2,"No %s in the sections %d and %d"%[name,seen.get(name,0),s])
			here[name] = true
		for name: String in here: seen[name] = s
	print("Seed ",value,": ",count," names in 7 sections, ",seen.size()," different ones")
	check(count>100 and seen.size()>count*.9,"Hardly any comes twice at all")


func _thread() -> void:
	var names := Stations.new()
	var realms := Realms.new(Net.new(Net.Urban.new(Ring.new(SEED))))
	var key := Vector4i(329,-8,2,-1)
	var worst := 0
	var since := Time.get_ticks_msec()
	check(names.name_of(SEED,key)=="" and names.busy() and names.version==0,"Not known at once")
	var name := ""
	while name=="" and Time.get_ticks_msec()-since<90000:
		var before := Time.get_ticks_usec()
		name = names.name_of(SEED,key)
		worst = maxi(worst,Time.get_ticks_usec()-before)
		await process_frame
	print("'",name,"' after ",Time.get_ticks_msec()-since," ms, the longest question took ",worst," us")
	check(name!="" and name==Names.of(realms,key),"The same name as asked for directly")
	check(worst<50000,"Nobody waits for the thread")
	check(names.version==1,"Views can tell that there are news")
	for line: Net.Line in realms.net.lines(4): if line.kind&Net.RAIL: check(names.name_of(SEED,line.key)==Names.of(realms,line.key),"The whole section is there")
	check(names.name_of(SEED,Vector4i(329,99999,0,0))=="" and names.version==1,"No line, no name")
	for i in 20: await process_frame
	check(not names.busy(),"The thread has ended")
	# Another section and another world. Give up in the middle of it.
	names.name_of(SEED,Vector4i(-900,0,0,0))
	names.name_of(61223,key)
	OS.delay_msec(300)
	since = Time.get_ticks_msec()
	names.close()
	print("Gives up after ",Time.get_ticks_msec()-since," ms")
	check(not names.busy() and names.version==1,"Closed without the names")
	check(Time.get_ticks_msec()-since<6000,"Before long")
	check(names.name_of(SEED,key)==name,"What was known stays")
	check(names.name_of(61223,key)=="" and names.busy(),"And starts again when asked")
	since = Time.get_ticks_msec()
	names = null # Deleted while the thread runs.
	print("Deleted after ",Time.get_ticks_msec()-since," ms")
	# As when the game quits: the thread is still running at the end of this test.
	var last := Stations.new()
	last.name_of(61223,Vector4i(-300,0,0,0))
	set_meta("last",last)
