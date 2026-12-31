extends RefCounted
## What runs in one ancient substation in the ring wall. The bus inside the wall
## never lost its voltage, so nothing has to be brought here. The traveller wakes
## the station, cools and starts its two converters, one for each pole of the
## line, and shares what they give between the cities and the railway.
signal changed
signal rail_supply_changed(on: bool,megawatts: float)
const POLE_MW := 450. # One converter fills half of either feeder.
const WARM := 12. # Seconds until the coolant runs cold.
enum { CITY, RAIL }
var fault := true # The second pole of the line to the cities lies on the ground
var spare := false # until its current takes the spare wire instead.
var awake := false
var cooled: Array[float] = [-1.,-1.] # When the pumps were started, or -1.
var running: Array[bool] = [false,false]
var closed: Array[bool] = [false,false]
var trips := 0
var now := 0.
var version := 0
var _rail := 0.
const SAVED := ["fault","spare","awake","cooled","running","closed","trips"]


func save() -> Dictionary:
	var row := {"now":now}
	for field: String in SAVED: row[field] = get(field).duplicate() if get(field) is Array else get(field)
	return row


# `from` is the time of the world in the run that goes on.
func restore(row: Dictionary,from := 0.) -> void:
	for field: String in SAVED:
		if get(field) is Array: get(field).assign(row[field])
		else: set(field,row[field])
	for i in 2: if cooled[i]>=0.: cooled[i] += from-float(row.now)
	now = from
	_report()


func cold(pole: int) -> bool: return cooled[pole]>=0. and now-cooled[pole]>=WARM


func pressure(pole: int) -> float: return clampf((now-cooled[pole])/WARM,0.,1.) if cooled[pole]>=0. else 0.


func grounded() -> bool: return fault and not spare


func power(feeder: int) -> float:
	return POLE_MW*(int(running[0])+int(running[1])) if closed[feeder] else 0.


# What a converter gives now, over all the feeders it is connected to.
func output(pole: int) -> float:
	return POLE_MW*(int(closed[CITY])+int(closed[RAIL])) if running[pole] else 0.


# Does this pole of the line to the cities carry current?
func carries(pole: int) -> bool: return closed[CITY] and running[pole]


func rail_supply() -> Array: return [power(RAIL)>0.,power(RAIL)]


## One whose first converter never stopped feeding the railways.
static func working():
	var made = new()
	made.awake = true
	made.cooled[0] = 0.
	made.running[0] = true
	made.closed[RAIL] = true
	made._report()
	return made


# Each step returns why it cannot be taken yet, or nothing once it is done.
func wake() -> String:
	if awake: return "電站已經醒了"
	awake = true
	_report()
	return ""


func cool(pole: int) -> String:
	if not awake: return "冷卻泵沒有電，先回大門啟動電站"
	if running[pole]: return "換流器運轉中，冷卻不能停"
	cooled[pole] = now if cooled[pole]<0. else -1.
	_report()
	return ""


func start(pole: int) -> String:
	if not awake: return "電站還沒有啟動"
	if running[pole]:
		running[pole] = false
		_report()
		return ""
	if cooled[pole]<0.: return "閥塔沒有冷卻，先開冷卻泵"
	if not cold(pole): return "冷卻水還不夠冷，再等 %d 秒"%ceili(WARM-now+cooled[pole])
	running[pole] = true
	return _guard()


func switch(feeder: int) -> String:
	if not awake: return "電站還沒有啟動"
	closed[feeder] = not closed[feeder]
	return _guard()


# At the tower where the line bends, the spare wire takes over from the pole.
func tie() -> String:
	if running[1] and closed[CITY]: return "這條線正在送電，先切斷城市幹線"
	spare = not spare
	_report()
	return ""


# A pole that lies on the ground trips its converter within a moment.
func _guard() -> String:
	var tripped := grounded() and carries(1)
	if tripped:
		running[1] = false
		trips += 1
	_report()
	return "二號極跳脫。故障測距顯示導線在幹線上接地" if tripped else ""


func _report() -> void:
	version += 1
	changed.emit()
	var megawatts := power(RAIL)
	if megawatts==_rail: return
	_rail = megawatts
	rail_supply_changed.emit(megawatts>0.,megawatts)
