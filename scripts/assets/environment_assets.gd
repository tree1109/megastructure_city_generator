extends RefCounted
## Parameterized world assets share kind indices with their generators.
## Their occupied volume comes from a plot, climate or facility plan.

class Trees:
	enum { ICE, TUNDRA, TAIGA, COLD_STEPPE, TEMPERATE, GRASSLAND, RAINFOREST, MONSOON, SAVANNA, DESERT }
	enum { BROADLEAF, CONIFER, EMERGENT, UNDERSTORY, UMBRELLA, DRYLEAF, BAMBOO }
	const IDS := ["tree.broadleaf","tree.conifer","tree.emergent","tree.understory","tree.umbrella","tree.dryleaf","tree.bamboo"]
	const NAMES := ["闊葉樹","針葉樹","雨林突出樹","雨林中層樹","傘形樹","季風落葉樹","竹叢"]
	const HEIGHTS := [17.,24.,36.,16.,12.,14.,12.]
	const SOURCE := "scripts/world/view/flora_mesh.gd"
	const RULE := "樹種依氣候與林層配置，保留林間小徑。"


class Grass:
	const ZONES := [Trees.COLD_STEPPE,Trees.GRASSLAND,Trees.SAVANNA,Trees.TEMPERATE,Trees.MONSOON]
	const IDS := ["grass.steppe","grass.grassland","grass.savanna","grass.temperate","grass.monsoon"]
	const NAMES := ["寒草原","溫帶草原","稀樹草原","溫帶林","季風林"]
	const SOURCE := "scripts/world/view/meadow.gd"
	const RULE := "草叢密度與顏色由氣候混合決定，展示範圍為 6 × 6 m。"


class Infill:
	enum { SHOP, FLATS, SHED, ARCADE, GARAGE, DEPOT }
	const IDS := ["infill.shop","infill.flats","infill.shed","infill.arcade","infill.garage","infill.depot"]
	const NAMES := ["店鋪","住宅樓","工棚","騎樓","維修車庫","物流倉庫"]
	const SOURCE := "scripts/world/view/street_infill_view.gd"
	const RULE := "依街區用途配置，寬度超過 7 m 的商用店面才可形成騎樓。"


class Yard:
	enum Kind { TANKS, DEPOT, RUINS, SEWAGE }
	const IDS := ["yard.tanks","yard.depot","yard.ruins","yard.sewage"]
	const NAMES := ["儲罐場","維修廠","廢樓","污水處理廠"]
	const SOURCE := "scripts/world/ring/industrial_yard.gd"
	const RULE := "依地面淨高、道路和破壞程度配置，污水處理單元由管網指定。"


class Factory:
	enum Style { MONOLITH, COOLING, PIPEWORK, TWIN }
	const IDS := ["factory.monolith","factory.cooling","factory.pipework","factory.twin"]
	const NAMES := ["整塊巨牆","冷卻塔群","管線外掛","雙塊夾縫"]
	const SOURCE := "scripts/world/ring/autofactory.gd"
	const RULE := "自律工廠依基地和道路選址，展示採用 2 × 1 街廓。"


class Special:
	enum { RESERVOIR, FARM, UNFINISHED, RECYCLING, DATA, MEMORIAL }
	const IDS := ["special.reservoir","special.farm","special.unfinished","special.recycling","special.data","special.memorial"]
	const NAMES := ["蓄水庫","農場","未完工區","回收廠","資料中心","紀念墓園"]
	const SOURCE := "scripts/world/ring/special_works.gd"
	const RULE := "按用途、日照與基礎設施選址，展示同一樓板的四個分區。"


class House:
	const IDS := ["house.home","house.tower"]
	const NAMES := ["路邊民宅","路邊塔樓"]
	const STYLE_NAMES := ["A 紅瓦","B 藍灰","C 棕瓦","D 深灰"]
	const SOURCE := "scripts/world/ring/ground_routes.gd"
	const RULE := "入口塔樓由道路指定，外觀權重不改變房屋位置與尺寸。"


class Building:
	enum { HOUSING, WORKS, STATION, PUMP, SUBSTATION, MARKET, CIVIC, WORKSHOP, WAREHOUSE, PLANT, GREENHOUSE }
	const IDS := ["building.housing","building.works","building.station","building.pump","building.substation",
		"building.market","building.civic","building.workshop","building.warehouse","building.plant","building.greenhouse"]
	const NAMES := ["住宅","重工廠","轉運站","泵站","變電站","商場","公共館舍","維修廠","倉庫","機電站","溫室"]
	const SOURCE := "scripts/world/ring/city_blocks.gd"
	const RULE := "用途依分區及管網決定。各型式仍須符合樓板淨高與交通淨空。"
