extends RefCounted
## What the traveller changed in the receiving substations. One expedition owns
## it, independently of loaded plans, as a station feeds far more than one.
const Plan := preload("res://scripts/world/ring/receiving_plan.gd")
var changes: Dictionary[int,Dictionary] = {}
var version := 0
var restored := 0 # Lines switched on by hand since the start, for whoever listens.


# As found, before anybody touched it. A dark station was never broken itself.
static func found(site: Plan.Site) -> Dictionary:
	var sound := site.state!=Plan.FAULT
	return {"engine":false,"spare":false,"fitted":sound,"closed":sound}


func get_part(site: Plan.Site,part: String) -> bool:
	return changes.get(site.id,found(site))[part]


# Does the trunk line feed the structure right now?
func live(site: Plan.Site) -> bool:
	return site.state!=Plan.DARK and get_part(site,"fitted") and get_part(site,"closed")


# Current for the lamps and the hoist of the station itself.
func lit(site: Plan.Site) -> bool:
	return live(site) or get_part(site,"engine")


func put(site: Plan.Site,part: String,value: bool) -> void:
	changes.get_or_add(site.id,found(site))[part] = value
	version += 1


# Continue a saved journey. The number of a station is the same in every run.
func restore(saved: Dictionary) -> void:
	changes.assign(saved)
	version += 1


# Each step returns why it cannot be taken yet, or nothing once it is done.
func toggle_engine(site: Plan.Site) -> String:
	if live(site): return "幹線供電中，備用發電機待命"
	put(site,"engine",not get_part(site,"engine"))
	return ""


func take_spare(site: Plan.Site) -> String:
	if get_part(site,"fitted"): return "A 廳的閥塔完好，不需要備品"
	if get_part(site,"spare"): return "備用閥組已在 A 廳門口"
	if not lit(site): return "吊車沒有電，先啟動備用發電機"
	put(site,"spare",true)
	return ""


func fit(site: Plan.Site) -> String:
	if get_part(site,"fitted"): return "閥塔完好"
	if not get_part(site,"spare"): return "先到 B 廳送來備用閥組"
	if not lit(site): return "吊車沒有電，先啟動備用發電機"
	put(site,"fitted",true)
	return ""


func switch_line(site: Plan.Site) -> String:
	if site.state==Plan.DARK: return "環壁到這裡的幹線沒有電壓，在這裡修不好"
	if not get_part(site,"fitted"): return "A 廳閥塔故障，斷路器鎖住"
	var closed := get_part(site,"closed")
	if not closed and not lit(site): return "控制室沒有電，先啟動備用發電機"
	# The engine stops by itself once the line carries the station.
	if not closed: put(site,"engine",false)
	put(site,"closed",not closed)
	if not closed: restored += 1
	return ""
