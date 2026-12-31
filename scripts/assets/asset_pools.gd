extends RefCounted
## Ordered candidate lists, separate from the placement rules. Retain the
## original random draw for each pool so default seeds keep their layouts.
const Registry := preload("res://scripts/assets/asset_registry.gd")
const F := Registry.Furniture
const S := Registry.Street
const Trees := Registry.Env.Trees
const Infill := Registry.Env.Infill
const Factory := Registry.Env.Factory
enum { UNIFORM, FRACTION, MODULO }
const Stock := Registry.Supplies
const House := Registry.Env.House
const Building := Registry.Env.Building
const NONE := -1
# Indexed by the actual site use, independent of the five architectural
# profiles. "place" selects an existing garment distribution only.
const SUPPLY := {
	Building.HOUSING:{"loose":"loose_daily","slots":["home_food","home_drink","home_extra"],
		"place":"housing","chance":.14,"rucksack":2},
	Building.WORKS:{"loose":"loose_works","slots":["works_stock","works_extra","works_ration"],
		"place":"works","chance":.10,"rucksack":2},
	Building.STATION:{"loose":"loose_station","slots":["station_drink","station_extra"],
		"place":"station","chance":.10,"rucksack":3},
	Building.PUMP:{"loose":"loose_pump","slots":["pump_drink","works_extra"],
		"place":"pump","chance":.07},
	Building.SUBSTATION:{"loose":"loose_power","slots":["power_fuel","works_extra","works_ration"],
		"place":"substation","chance":.07},
	Building.MARKET:{"loose":"loose_market","slots":["market_food","market_goods","home_drink"],
		"place":"housing","chance":.12,"rucksack":2},
	Building.CIVIC:{"loose":"loose_civic","slots":["civic_aid","civic_rest"],
		"place":"station","chance":.09,"rucksack":1},
	Building.WORKSHOP:{"loose":"loose_workshop","slots":["workshop_parts","workshop_tools","works_ration"],
		"place":"works","chance":.13,"rucksack":1},
	Building.WAREHOUSE:{"loose":"loose_warehouse","slots":["warehouse_goods","warehouse_stock","works_ration"],
		"place":"works","chance":.06,"rucksack":3},
	Building.PLANT:{"loose":"loose_plant","slots":["plant_parts","plant_stock","works_ration"],
		"place":"substation","chance":.09},
	Building.GREENHOUSE:{"loose":"loose_greenhouse","slots":["greenhouse_food","greenhouse_stock","pump_drink"],
		"place":"pump","chance":.08},
}

const LIGHT_POOLS := {
	Building.HOUSING:"daily_lights", Building.STATION:"daily_lights", Building.MARKET:"daily_lights",
	Building.CIVIC:"daily_lights", Building.GREENHOUSE:"daily_lights",
	Building.WORKS:"site_lights", Building.WORKSHOP:"site_lights", Building.WAREHOUSE:"site_lights",
	Building.PUMP:"site_lights", Building.SUBSTATION:"site_lights", Building.PLANT:"site_lights",
}

const CAMP_POOLS := {
	Building.HOUSING:"kitchen_gear", Building.STATION:"kitchen_gear", Building.MARKET:"kitchen_gear",
	Building.CIVIC:"kitchen_gear", Building.GREENHOUSE:"kitchen_gear",
	Building.WORKS:"crew_gear", Building.WORKSHOP:"crew_gear", Building.WAREHOUSE:"crew_gear",
	Building.PUMP:"crew_gear", Building.SUBSTATION:"crew_gear", Building.PLANT:"crew_gear",
}

const BASE := {
	"kitchen_gear":{"title":"民用櫃・炊具與熱飲","family":Stock,"kinds":[Stock.KETTLE,Stock.PAN,Stock.CUP,Stock.JUG,Stock.COFFEE,Stock.TEA,Stock.CAMP_TABLE,NONE],"weights":[4,3,5,2,3,4,2,77],"draw":FRACTION},
	"crew_gear":{"title":"工務櫃・休息炊具","family":Stock,"kinds":[Stock.KETTLE,Stock.CUP,Stock.JUG,Stock.COFFEE,Stock.GRATE,Stock.TRIPOD,NONE],"weights":[4,5,4,5,3,2,77],"draw":FRACTION},
	"daily_power":{"title":"民用櫃・電池與充電","family":Stock,"kinds":[Stock.BATTERY,Stock.CHARGER,Stock.ACCUMULATOR,NONE],"weights":[15,4,1,80],"draw":FRACTION},
	"site_power":{"title":"工務櫃・備援電力","family":Stock,"kinds":[Stock.BATTERY,Stock.CHARGER,Stock.ACCUMULATOR,NONE],"weights":[10,8,5,77],"draw":FRACTION},
	"daily_lights":{"title":"民用櫃・隨身照明","family":Stock,"kinds":[Stock.FLASHLIGHT,Stock.LANTERN,NONE],"weights":[10,6,84],"draw":FRACTION},
	"site_lights":{"title":"工務櫃・施工照明","family":Stock,"kinds":[Stock.FLASHLIGHT,Stock.WORK_LIGHT,NONE],"weights":[8,12,80],"draw":FRACTION},
	# Weights are percent of cabinets or rooms. Most of them were emptied long ago.
	"loose_daily":{"title":"住宅・散放物資","family":Stock,"kinds":[Stock.WOOD,Stock.FIBER,Stock.CAN,Stock.RAW,Stock.WATER,NONE],"weights":[14,6,2,4,2,72],"draw":FRACTION},
	"loose_works":{"title":"重工廠・散放物資","family":Stock,"kinds":[Stock.WOOD,Stock.IRON,Stock.CHARCOAL,Stock.RAW,NONE],"weights":[16,12,6,2,64],"draw":FRACTION},
	"loose_station":{"title":"轉運站・散放物資","family":Stock,"kinds":[Stock.WATER,Stock.RAW,Stock.CRACKER,Stock.CAN,Stock.FIBER,Stock.WOOD,NONE],"weights":[7,4,5,3,5,4,72],"draw":FRACTION},
	"loose_pump":{"title":"泵站・散放物資","family":Stock,"kinds":[Stock.RAW,Stock.WATER,Stock.IRON,Stock.ROPE,NONE],"weights":[24,5,3,4,64],"draw":FRACTION},
	"loose_power":{"title":"變電站・散放物資","family":Stock,"kinds":[Stock.REEL,Stock.IRON,Stock.CHARCOAL,Stock.WOOD,NONE],"weights":[10,9,6,5,70],"draw":FRACTION},
	"loose_market":{"title":"商場・散放物資","family":Stock,"kinds":[Stock.CRACKER,Stock.FRUIT,Stock.CAN,Stock.WATER,Stock.WOOD,NONE],"weights":[9,5,5,4,7,70],"draw":FRACTION},
	"loose_civic":{"title":"公共館舍・散放物資","family":Stock,"kinds":[Stock.WATER,Stock.CRACKER,Stock.WOOD,Stock.FIBER,NONE],"weights":[8,4,9,8,71],"draw":FRACTION},
	"loose_workshop":{"title":"維修廠・散放物資","family":Stock,"kinds":[Stock.IRON,Stock.MOTOR,Stock.WOOD,Stock.ROPE,NONE],"weights":[15,7,9,5,64],"draw":FRACTION},
	"loose_warehouse":{"title":"倉庫・散放物資","family":Stock,"kinds":[Stock.WOOD,Stock.ROPE,Stock.REEL,Stock.CAN,NONE],"weights":[16,9,8,3,64],"draw":FRACTION},
	"loose_plant":{"title":"機電站・散放物資","family":Stock,"kinds":[Stock.MOTOR,Stock.REEL,Stock.IRON,Stock.WOOD,NONE],"weights":[12,10,8,6,64],"draw":FRACTION},
	"loose_greenhouse":{"title":"溫室・散放物資","family":Stock,"kinds":[Stock.POTATO,Stock.FIBER,Stock.RAW,Stock.ROPE,Stock.FRUIT,NONE],"weights":[9,13,8,4,2,64],"draw":FRACTION},
	"home_food":{"title":"住宅櫃・食物","family":Stock,"kinds":[Stock.CAN,Stock.POTATO,NONE],"weights":[9,6,85],"draw":FRACTION},
	"home_drink":{"title":"住宅櫃・飲水","family":Stock,"kinds":[Stock.WATER,Stock.RAW,NONE],"weights":[6,9,85],"draw":FRACTION},
	"home_extra":{"title":"住宅櫃・日用品","family":Stock,"kinds":[Stock.FIBER,Stock.WOOD,Stock.POT,Stock.BLANKET,Stock.MAT,Stock.MATCHES,Stock.BANDAGE,NONE],"weights":[14,8,5,4,3,4,4,58],"draw":FRACTION},
	"works_stock":{"title":"工廠櫃・原料與燃料","family":Stock,"kinds":[Stock.IRON,Stock.ORE,Stock.WOOD,Stock.CHARCOAL,Stock.COAL,NONE],"weights":[22,4,14,10,4,46],"draw":FRACTION},
	"works_extra":{"title":"工廠櫃・工具與日用品","family":Stock,"kinds":[Stock.DRILL,Stock.AXE,Stock.MATCHES,Stock.POT,Stock.BLANKET,Stock.BAR,Stock.WRENCH,Stock.BANDAGE,NONE],"weights":[6,4,4,2,2,5,4,4,69],"draw":FRACTION},
	"works_ration":{"title":"工廠櫃・食水","family":Stock,"kinds":[Stock.CAN,Stock.WATER,Stock.RAW,Stock.POTATO,NONE],"weights":[5,4,6,2,83],"draw":FRACTION},
	"station_drink":{"title":"轉運站櫃・食水","family":Stock,"kinds":[Stock.WATER,Stock.RAW,Stock.CAN,NONE],"weights":[8,8,8,76],"draw":FRACTION},
	"station_extra":{"title":"轉運站櫃・日用品","family":Stock,"kinds":[Stock.FIBER,Stock.MATCHES,Stock.BLANKET,Stock.MAT,Stock.WOOD,Stock.BANDAGE,NONE],"weights":[18,4,3,3,6,5,61],"draw":FRACTION},
	"pump_drink":{"title":"泵站櫃・水源","family":Stock,"kinds":[Stock.RAW,Stock.WATER,NONE],"weights":[40,6,54],"draw":FRACTION},
	"power_fuel":{"title":"變電站櫃・燃料","family":Stock,"kinds":[Stock.COAL,Stock.CHARCOAL,NONE],"weights":[16,16,68],"draw":FRACTION},
	"market_food":{"title":"商場櫃・保存食品","family":Stock,"kinds":[Stock.CAN,Stock.CRACKER,Stock.FRUIT,NONE],"weights":[12,14,10,64],"draw":FRACTION},
	"market_goods":{"title":"商場櫃・日用品","family":Stock,"kinds":[Stock.POT,Stock.MATCHES,Stock.BLANKET,Stock.MAT,Stock.WOOD,Stock.BANDAGE,NONE],"weights":[8,7,5,3,6,5,66],"draw":FRACTION},
	"civic_aid":{"title":"公共館舍櫃・應急食水","family":Stock,"kinds":[Stock.WATER,Stock.RAW,Stock.CRACKER,Stock.CAN,NONE],"weights":[9,7,9,5,70],"draw":FRACTION},
	"civic_rest":{"title":"公共館舍櫃・避難物資","family":Stock,"kinds":[Stock.BLANKET,Stock.MAT,Stock.FIBER,Stock.WOOD,Stock.MATCHES,Stock.BANDAGE,NONE],"weights":[14,11,6,6,4,7,52],"draw":FRACTION},
	"workshop_parts":{"title":"維修廠櫃・零件","family":Stock,"kinds":[Stock.MOTOR,Stock.IRON,Stock.WOOD,Stock.ROPE,NONE],"weights":[14,24,10,6,46],"draw":FRACTION},
	"workshop_tools":{"title":"維修廠櫃・工具","family":Stock,"kinds":[Stock.AXE,Stock.DRILL,Stock.MATCHES,Stock.POT,Stock.BAR,Stock.WRENCH,Stock.BANDAGE,NONE],"weights":[12,10,6,2,14,17,4,35],"draw":FRACTION},
	"warehouse_goods":{"title":"倉庫櫃・包裝材料","family":Stock,"kinds":[Stock.WOOD,Stock.REEL,Stock.ROPE,Stock.FIBER,NONE],"weights":[23,13,16,6,42],"draw":FRACTION},
	"warehouse_stock":{"title":"倉庫櫃・封存品","family":Stock,"kinds":[Stock.CAN,Stock.BLANKET,Stock.POT,Stock.IRON,Stock.MATCHES,NONE],"weights":[7,5,4,9,3,72],"draw":FRACTION},
	"plant_parts":{"title":"機電站櫃・驅動設備","family":Stock,"kinds":[Stock.MOTOR,Stock.REEL,Stock.IRON,NONE],"weights":[24,13,14,49],"draw":FRACTION},
	"plant_stock":{"title":"機電站櫃・維護物資","family":Stock,"kinds":[Stock.WOOD,Stock.CHARCOAL,Stock.DRILL,Stock.MATCHES,Stock.ROPE,Stock.WRENCH,NONE],"weights":[14,7,4,4,6,10,55],"draw":FRACTION},
	"greenhouse_food":{"title":"溫室櫃・收成","family":Stock,"kinds":[Stock.POTATO,Stock.FRUIT,NONE],"weights":[18,8,74],"draw":FRACTION},
	"greenhouse_stock":{"title":"溫室櫃・栽培用品","family":Stock,"kinds":[Stock.FIBER,Stock.ROPE,Stock.WOOD,Stock.POT,NONE],"weights":[25,13,10,3,49],"draw":FRACTION},
	"traffic":{"title":"一般道路・廢車","family":S,"kinds":[S.VAN,S.CAR],"weights":[30,70],"draw":FRACTION},
	"freight":{"title":"工業道路・廢車","family":S,"kinds":[S.VAN,S.CAR],"weights":[63,37],"draw":FRACTION},
	"stop":{"title":"幹道・路邊設施","family":S,"kinds":[S.BENCH,S.VENDOR,S.BINS],"weights":[20,20,20],"draw":UNIFORM},
	"lane":{"title":"巷弄・街道設施","family":S,"kinds":[S.BENCH,S.VENDOR,S.BINS,S.PARCELS,S.HYDRANT],"weights":[20,20,20,20,20],"draw":UNIFORM},
	"domestic":{"title":"住宅與車站・散落物","family":F,"kinds":[F.RUBBLE,F.PAPER,F.CARTONS],"weights":[20,20,20],"draw":MODULO},
	"industrial":{"title":"其他室內・散落物","family":F,"kinds":[F.RUBBLE,F.SCRAP,F.CARTONS],"weights":[20,20,20],"draw":MODULO},
	"tint":{"title":"家具與設備・色調","family":F,"palette":["原色","灰綠","冷灰","暖米"],"weights":[25,25,25,25],"draw":UNIFORM},
	"paint":{"title":"車輛・車漆","family":S,"members":[S.CAR,S.VAN],"palette":["棕","藍灰","米白","磚紅","橄欖"],"weights":[20,20,20,20,20],"draw":UNIFORM},
	"monsoon":{"title":"季風林・林內樹種","family":Trees,"kinds":[Trees.BAMBOO,Trees.DRYLEAF],"weights":[42,58],"draw":FRACTION},
	"housing":{"title":"住宅樓・立面","family":Infill,"members":[Infill.FLATS],"palette":["A 店面","B","C","D","E"],"weights":[20,20,20,20,20],"draw":UNIFORM},
	"retail":{"title":"商店街・立面","family":Infill,"members":[Infill.SHOP,Infill.ARCADE],"palette":["A","B 騎樓候選","C","D","E"],"weights":[20,20,20,20,20],"draw":UNIFORM},
	"factory":{"title":"自律工廠・廠房型式","family":Factory,
		"kinds":[Factory.Style.MONOLITH,Factory.Style.COOLING,Factory.Style.PIPEWORK,Factory.Style.TWIN],
		"weights":[25,25,25,25],"draw":UNIFORM}
}
static var POOLS := _definitions()


static func _definitions() -> Dictionary:
	var all := BASE.duplicate()
	for family in [House,Building]:
		for kind in family.IDS.size():
			var key: String = family.IDS[kind]
			var palette := ["A","B","C","D","E"] if family==Building else House.STYLE_NAMES
			var weights := [20,20,20,20,20] if family==Building else [25,25,25,25]
			var members := [kind]
			for array in [palette,weights,members]:
				if not array.is_read_only(): array.make_read_only()
			all[key] = {"title":family.NAMES[kind]+"・建築型式","family":family,"members":members,
				"palette":palette,"weights":weights,"draw":UNIFORM}
			all[key].make_read_only()
	all.make_read_only()
	return all


# Publish one immutable profile at a time. An in-flight layout keeps its
# snapshot even if a new profile is applied from the main thread.
static var _lock := Mutex.new()
static var _current := {}
var _weights: Dictionary


static func snapshot() -> RefCounted:
	var profile = new()
	_lock.lock()
	profile._weights = _current
	_lock.unlock()
	return profile


## The same for equal weights.
func stamp() -> int: return hash(_weights)


static func apply(key: String, values: Array) -> bool:
	if not POOLS.has(key) or values.size()!=POOLS[key].weights.size(): return false
	var sum := 0
	for value in values:
		if not value is int or value<0 or value>100: return false
		sum += value
	if sum==0: return false
	var copy := values.duplicate()
	copy.make_read_only()
	_lock.lock()
	var next := _current.duplicate()
	if copy==POOLS[key].weights: next.erase(key)
	else: next[key] = copy
	_current = next
	_lock.unlock()
	return true


static func for_asset(id: String) -> Array[String]:
	var keys: Array[String] = []
	for key: String in POOLS:
		var pool: Dictionary = POOLS[key]
		var kind: int = pool.family.IDS.find(id)
		if kind<0: continue
		if pool.has("members") and kind not in pool.members: continue
		if pool.has("kinds") and kind not in pool.kinds: continue
		keys.append(key)
	return keys


static func names(key: String) -> Array:
	var pool: Dictionary = POOLS[key]
	if pool.has("palette"): return pool.palette
	var result := []
	for k in pool.kinds: result.append("無額外物資" if k==NONE else pool.family.NAMES[k])
	return result


func weights(key: String) -> Array:
	return _weights.get(key,POOLS[key].weights)


func pick(key: String, rng: RandomNumberGenerator) -> int:
	var pool: Dictionary = POOLS[key]
	var w := weights(key)
	var i := 0
	if not _weights.has(key) and pool.draw!=FRACTION:
		i = rng.randi()%w.size() if pool.draw==MODULO else rng.randi_range(0,w.size()-1)
	else:
		var total := 0
		for n: int in w: total += n
		var ticket: float
		match pool.draw:
			FRACTION: ticket = minf(rng.randf()*total,total-.00001)
			# Still advance the stream once when a single choice has weight 1.
			_: ticket = rng.randi()%total
		while ticket>=w[i]:
			ticket -= w[i]
			i += 1
	return i if pool.has("palette") else pool.kinds[i]
