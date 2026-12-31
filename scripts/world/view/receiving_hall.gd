extends "res://scripts/world/view/power_desk.gd"
## Lamps, switches and readings of one receiving substation, and the valve
## module that is moved from one hall to the other. The bay in the middle owns
## it. Its switches answer to the same calls as those of a maintenance lift.
const Station := preload("res://scripts/world/ring/receiving_station.gd")
const State := preload("res://scripts/world/ring/receiving_state.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
enum { ENGINE, SPARE, FIT, LINE }
# Foot of each switch, and the way its face looks.
const POSTS := [[Vector3(-83,.8,94.4),Vector3.FORWARD],[Vector3(21,0,34),Vector3.LEFT],[Vector3(-21,0,34),Vector3.RIGHT],[Vector3(0,0,106),Vector3.FORWARD]]
const TITLES := ["備用發電機","B 廳  備用閥組","A 廳  閥塔吊車","主斷路器"]
const LAMPS := [Vector3(-90,34,-10),Vector3(-38,34,-10),Vector3(38,34,-10),Vector3(90,34,-10),Vector3(0,4.4,100),Vector3(0,10.6,184),Vector3(0,30,-203)] # The last two in the yard.
const HUMS := [Vector3(-64,9,6),Vector3(64,9,6),Vector3(0,9,-150)] # Both valve halls and the yard.
const MODULES := [Vector3(34,1.2,-5),Vector3(-22,1.2,14),Vector3(-64,14.4,6)] # On its rack, brought over, in place.
var site: Station.Plan.Site
var state: State
var lamps: Array[OmniLight3D] = []
var tubes: Array[MeshInstance3D] = []
var board: Label3D
var module: Node3D
var _version := -1
var _hums: Array[AudioStreamPlayer3D] = []


func _init(station: Station) -> void:
	site = station.site
	name = "ReceivingHall"
	transform = station.frame()
	for i in POSTS.size(): _post(POSTS[i],TITLES[i])
	for at: Vector3 in LAMPS:
		var small := at.y<10.
		var yard := absf(at.z)>128.
		var lamp := OmniLight3D.new()
		lamp.position = at
		lamp.omni_range = 26. if small else 62.
		lamp.light_energy = 2.4 if small else (4. if yard else 7.)
		lamp.omni_attenuation = .8
		lamp.light_color = Color("ffe9c4") if small else Color("dfeef0")
		add_child(lamp)
		lamps.append(lamp)
		if yard:
			tubes.append(_mesh(self,at+UP*.4,Vector3(5.,.6,1.6),"d9d4c0"))
			continue
		for k: float in ([-9.,9.] if small else [-14.,0.,14.]):
			var size := Vector3(6.,.12,.5) if small else Vector3(3.4,.5,3.4)
			tubes.append(_mesh(self,at+(Vector3(k,.55,0) if small else Vector3(0,8.6,k*2.4)),size,"d9d4c0"))
	board = _label(self,Vector3(0,3.2,Station.ROOM.end.y-1.42),"",.012)
	board.basis = Basis(UP,PI)
	module = Node3D.new()
	add_child(module)
	for k: float in [-2.1,2.1]: _mesh(module,Vector3(k,0,0),Vector3(3.6,1.6,5.4),"c9c4ae")
	_mesh(module,Vector3(0,-1.,0),Vector3(8.4,.35,6.4),"5a686b")
	if site.state==Station.Plan.FAULT:
		# What fell out of the tower stays below it.
		var at: Vector3 = Station.HALLS[0]+Station.VALVES[Station.BROKEN]
		for k in 3:
			var wreck := _mesh(self,at+Vector3(k*2.6-3.,.7+k*.2,(k%2)*2.4-6.),Vector3(3.6,1.4,5.2),["232322","3a3631","2b2a28"][k])
			wreck.rotation = Vector3(.1*k,.9*k,.14)


func connect_state(shared: State) -> void:
	state = shared
	refresh()


# The face of a switch, in the plan of the station.
static func key(i: int) -> AABB: return face(POSTS[i])


func action(i: int) -> String:
	if not state: return ""
	match i:
		ENGINE:
			if state.live(site): return "待命"
			return "停止發電機" if state.get_part(site,"engine") else "啟動發電機"
		SPARE:
			if state.get_part(site,"fitted"): return "備品待命"
			return "已送往 A 廳" if state.get_part(site,"spare") else "送出備用閥組"
		FIT: return "閥塔完好" if state.get_part(site,"fitted") else "吊裝備用閥組"
	if site.state==Station.Plan.DARK: return "幹線無電壓"
	if not state.get_part(site,"fitted"): return "閥塔故障"
	return "切離幹線" if state.get_part(site,"closed") else "合上幹線"


func reading() -> String:
	var lines := ["受電變電站"]
	lines.append("超高壓幹線    "+("無電壓" if site.state==Station.Plan.DARK else "±1,100 kV"))
	if state.live(site):
		lines.append("輸出 345 kV    經核心柱供應整座巨構")
	elif site.state==Station.Plan.DARK:
		lines.append("環壁到這裡之間斷線，巨構使用各層的小型電源")
	elif not state.lit(site):
		lines.append("站內停電    先啟動站房旁的備用發電機")
	elif not state.get_part(site,"spare") and not state.get_part(site,"fitted"):
		lines.append("A 廳閥塔故障    從 B 廳送來備用閥組")
	elif not state.get_part(site,"fitted"):
		lines.append("備用閥組已到 A 廳    用吊車裝上")
	else: lines.append("閥塔完好    可以合上主斷路器")
	return "\n".join(lines)


func refresh() -> void:
	_version = state.version
	var lit := state.lit(site)
	for lamp in lamps: lamp.visible = lit
	for tube in tubes:
		var mat: ShaderMaterial = tube.mesh.material
		mat.set_shader_parameter("glow",Color("e8f0ea"))
		mat.set_shader_parameter("glow_energy",2.2 if lit else 0.)
	_relabel(["幹線無電壓","閥塔故障"])
	board.text = reading()
	board.modulate = GREEN if state.live(site) else (AMBER if lit else Color("7d5a4c"))
	module.position = MODULES[2 if state.get_part(site,"fitted") else (1 if state.get_part(site,"spare") else 0)]
	# A sound station keeps its tower as it was built.
	module.visible = site.state==Station.Plan.FAULT


func tick() -> void:
	if state and _version!=state.version: refresh()
	if state and is_inside_tree(): _hum(state.live(site))


# Live transformers hum. The ear finds the way to them in the dark.
func _hum(live: bool) -> void:
	if live and _hums.is_empty():
		Mix.ensure()
		for at: Vector3 in HUMS:
			var voice := AudioStreamPlayer3D.new()
			voice.stream = Mix.clip("grid_hum",true)
			voice.bus = Mix.AMBIENCE
			voice.volume_db = -9.
			voice.unit_size = 15.
			voice.max_distance = 260.
			voice.position = at
			add_child(voice)
			_hums.append(voice)
	for voice in _hums:
		if voice.stream and voice.playing!=live: voice.playing = live


func powered() -> bool: return state!=null


func operate(i: int) -> String:
	var refused: String = [state.toggle_engine,state.take_spare,state.fit,state.switch_line][i].call(site)
	refresh()
	if refused: return refused
	var off := i==ENGINE and not state.get_part(site,"engine") or i==LINE and not state.live(site)
	Mix.place(self,"switch_off" if off else "switch_on",POSTS[i][0]+UP*1.4,-8.,60.)
	match i:
		ENGINE: return "備用發電機啟動，站內恢復照明" if state.get_part(site,"engine") else "備用發電機停止"
		SPARE: return "吊車把備用閥組送到 A 廳門口"
		FIT: return "備用閥組已裝上，到控制室合上主斷路器"
	return "幹線恢復供電，整座巨構的核心柱都有電了" if state.live(site) else "已切離幹線"
