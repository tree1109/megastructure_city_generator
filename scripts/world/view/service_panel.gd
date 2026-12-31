extends RefCounted
## One switchboard for the whole car, plus a takeoff on each supplied deck.
const Grid := preload("res://scripts/world/ring/service_grid.gd")
const E := Grid.E
const W := Grid.W
const BASE := Vector3(-4.98,1.35,-4.57)
const KEY := Vector3(.15,.51,.71)
const GREEN := Color("9bf6ce")
const RED := Color("ff8461")
const GOLD := Color("ffd07a")
const BLUE := Color("8adcff")
enum { BREAKER, BACKUP, WATER }
var network: Grid
var cell: Vector2i
var surfaces: Array[Label3D] = []
var keys: Array[Label3D] = []
var points: Array[Vector3i] = []
var now := 0.


func _init(grid: Grid, c: Vector2i, lift) -> void:
	network = grid
	cell = c
	var body := StaticBody3D.new()
	body.collision_layer = 3
	lift.add_child(body)
	for y: float in lift.plan.levels:
		var p := BASE+Vector3.UP*y
		points.append(network.tap(cell,roundi(y)))
		lift._box(body,p+Vector3(.26,-.95,0),Vector3(.27,.84,1.76),"283032")
		lift._box(body,p+Vector3(.21,.06,0),Vector3(.3,1.56,2.66),"445055")
		lift._box(body,p+Vector3(0,.81,0),Vector3(.24,.075,2.74),"b97b32")
		lift._box(body,p+Vector3(.03,.51,0),Vector3(.08,.38,2.37),"101b20")
		surfaces.append(lift._label(body,p+Vector3(-.03,.51,0),"",.00228))
		for i in 3:
			var at := button(y,i)
			lift._box(body,at+Vector3.RIGHT*.038,Vector3(.08,.61,.764),"101b20")
			lift._box(body,at,KEY,["51392d","4e452e","20485a"][i])
			keys.append(lift._label(body,at+Vector3.LEFT*.09,"",.00265))
			lift._label(body,at+Vector3(.025,-.49,0),["01 配電","02 備援","03 給水"][i],.00215)
	refresh()


static func button(y: float, i: int) -> Vector3:
	return BASE+Vector3(0,y,(i-1)*.815)


func powered() -> bool:
	return network.mains(cell) or network.reserve(cell)>0.


func supply() -> String:
	if network.mains(cell): return "市電"
	if powered(): return "備援 %d s"%ceili(network.reserve(cell))
	return "停電"


func action(n: int, i: int) -> String:
	match i:
		BREAKER:
			if not network.feeds.has(cell): return "未接電"
			if network.broken(E,network.feeds[cell]): return "修復電纜"
			if network.changes.get("isolated",{}).get(cell,false): return "接通市電"
			return "切離市電" if network.mains(cell) else "上游缺電"
		BACKUP:
			if network.mains(cell): return "待命"
			return "運轉中" if powered() else "啟動備援"
		_:
			var p := points[n]
			if p==Grid.NONE: return "無接管"
			if network.broken(W,p): return "修復水管"
			return "查看水壓" if network.flow(p)>0. else "無水壓"


func refresh() -> void:
	var status := supply()
	var p: Vector3i = network.feeds.get(cell,Grid.NONE)
	if network.mains(cell): status += "  餘 %d kW"%network.spare[network.island[p]]
	if network.trunks.has(cell): status += "    超高壓幹線"+("" if network.fed(cell) else "停電")
	for n in points.size():
		var water := "無取水口" if points[n]==Grid.NONE else "給水  %d kPa"%roundi(network.pressure.get(points[n],0.))
		surfaces[n].text = status+"    /    "+water
		surfaces[n].modulate = GREEN if network.mains(cell) else (GOLD if powered() else RED)
		for i in 3:
			var label := keys[n*3+i]
			label.text = action(n,i)
			label.modulate = RED if label.text.begins_with("修復") else (BLUE if i==WATER else GOLD)


func pick(lift, n: int, actor: CharacterBody3D, eye: Vector3, ray: Vector3, limit: float) -> Dictionary:
	for i in 3:
		var pos: Vector3 = lift.to_global(button(lift.plan.levels[n],i))
		var hit = AABB(pos-KEY*.5,KEY).grow(.014).intersects_ray(eye,ray)
		if hit==null or eye.distance_to(hit)>=limit: continue
		var command := {"kind":"lift","lift":lift,"landing":n,"switch":i,"ride":false,
			"button":AABB(pos-KEY*.5,KEY),
			"point":hit,"distance":eye.distance_to(hit),"label":action(n,i)}
		if lift.reachable(command,actor) and lift._clear(eye,hit,actor): return command
	return {}


func operate(n: int, i: int, actor: CharacterBody3D) -> String:
	match i:
		BREAKER:
			if not network.feeds.has(cell): return "未接電網，請啟動備援"
			var repaired := network.broken(E,network.feeds[cell])
			if not repaired and not network.mains(cell) and not network.changes.get("isolated",{}).get(cell,false):
				return "上游無電源或餘量不足，請啟動備援"
			network.switch_feed(cell)
			return ("已修復電纜" if repaired else "已切換電源")+"  ·  "+supply()
		BACKUP:
			if network.activate(cell): return "備援已啟動，可供維修梯行駛 45 秒"
			return "目前使用"+supply()
		_:
			var p := points[n]
			if p==Grid.NONE: return "此層沒有取水口"
			if network.fault(W,p,false):
				return "水管已修復  ·  %d kPa"%roundi(network.pressure.get(p,0.))
			return "有水  ·  %d kPa"%roundi(network.pressure.get(p,0.)) if network.flow(p)>0. else "這條水管沒有水壓"
