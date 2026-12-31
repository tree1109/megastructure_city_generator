extends RefCounted
## Pools of place names. Each has a share of eastern, western and Chinese
## flavour. The flavour of the land drifts over one or two ring sections, and
## a realm draws its names from a pool that suits the place.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const WAVE := 8192000 # Metres over which the flavour turns.
const SPREAD := .34 # Wider lets less fitting pools in.
const FOREIGN := .08 # Share of realms with a pool from anywhere.
const SEA := 0
const HILLS := 1
const PLAIN := 2
# Well known places, which would sound out of place.
const TAKEN := ["長安","長野","千葉","清水","青森","深川","霞浦","柏原","白川","雲南","河州","定州","青州","雲州","寧州","衡州","雁門關","玉門關","白鹿原","松原","寒山寺","星野","石川","早川","千川","清里","白濱","青野原","馬爾他","東加","帕勞","薩摩亞","托巴湖","石塘","長嶺","竹塘","清溪","蘭溪","桂嶺","玉溪","鳴門","風津","塔什干","卡塔赫納","里瓦","雪川","鎮關","鐵嶺","平定","平塞","葉城","武城","威關","金塔","波爾","奧斯特里亞","科斯塔里卡","埃森","維也納","漢堡","阿爾巴","清原","清關","白塘","青溪","沙城","定關","懷安","青陽","丹陽","蘭陵","長陵","黑城","靖城","雲陽","石嶺","碧溪","赤道","長溪","武關","金港","鎮州","燕國","燕州","冀州","朔州","涼州","肅州","遼國","澄州","昭州"]


class Pool:
	var name: String
	var flavour: Vector3 # East, west, China.
	var realms: PackedStringArray # First and second part of a realm.
	var orders: PackedStringArray
	var stems: PackedStringArray
	var ends: Array[PackedStringArray] = [] # On the coast, in the hills, on the plain.
	var lands: PackedStringArray # Turn a stem into a district.
	var directions := false # Districts of short realms go by their direction.


static var all: Array[Pool] = _all()


static func _pool(name: String,flavour: Vector3,realms: String,orders: String,stems: String,sea: String,hills: String,plain: String,lands: String,directions := false) -> Pool:
	var pool := Pool.new()
	pool.name = name
	pool.flavour = flavour
	pool.realms = realms.split(" ")
	pool.orders = orders.split(" ")
	pool.stems = stems.split(" ")
	for ends in [sea,hills,plain]: pool.ends.append(ends.split(" "))
	pool.lands = lands.split(" ")
	pool.directions = directions
	return pool


static func _all() -> Array[Pool]:
	return [
		_pool("中國山水",Vector3(1.,0.,1.),
			"岑 臨 蒼 雲 澄 鶴 玄 靖 桐 昭 寧 衡 沅 芷 曦 瀾 穎 睦 瑤 嵐","國 州 府",
			"青 雲 鶴 松 玉 寒 白 桂 石 長 清 梧 望 棲 臥 鳴 碧 幽 蘭 竹 晴 秋 靈 曉 丹 素 紫 漱 聽 荻 煙 映","津 浦 汀 灣 渡","嶺 關 巖 岫 嶂","陵 溪 陽 塘 原","道",true),
		_pool("中國邊塞",Vector3(.9,.1,.85),
			"朔 隴 涼 燕 伏 鎮 戍 鄯 肅 固 烽 冀 磧 驍 遼 翰","國 州 鎮",
			"鐵 雁 朔 黑 金 飛 武 懷 威 定 沙 烽 駝 霜 飲 戰 赤 孤 靖 鎮 渭 鳴 斷 橫 蒼 射 銅 狼","港 堡 渡 口","關 嶺 隘 塞","堡 城 屯 驛 營","道 路",true),
		_pool("日式",Vector3(1.,0.,.45),
			"千瀨 霧島 朝凪 白波 深山 葦原 時雨 遠野 夕張 雪野 花宮 水無瀨 篠原 月代 浦風 雲居","連 國 藩 諸島",
			"潮 霧 朝 夕 白 深 千 葦 篠 楓 雪 若 磯 早 月 星 青 柏 梅 風 霞 浪 鹿 鳴 葉 清 藤 榊 椿 凪","浦 崎 濱 津","岳 峰 谷 嶺","野 原 川 森 里","州 野 內"),
		_pool("南島",Vector3(.75,.1,0.),
			"蘇拉 巴魯 盧瑪 提穆 瓦南 卡楊 塔里 馬努 希瓦 諾庫 拉羅 奧塔 薩瓦 莫圖 納武 埃法","揚聯邦 丹聯盟 納 雅諸島",
			"塞拉 巴魯 瓦南 提穆 盧帕 卡里 馬努 拉揚 希瓦 比南 索羅 納圖 梅拉 卡揚 西古 莫圖 馬拉 塔羅 隆加 維蒂 薩武 甘比 諾庫 拉羅","坦 灣 加港 圖","貢 瑪山 揚","卡塔 丹 加 普拉"," 區 尼"),
		_pool("波斯草原",Vector3(.5,.5,0.),
			"沙赫 達里 米赫 法爾 阿勒 古爾 圖蘭 薩曼 巴赫 希林 魯茲 扎格 胡爾 納希 帕爾 賈姆","斯坦 汗國 蘭 王領",
			"巴赫 法爾 庫赫 達里 米赫 沙拉 古爾 塔什 薩曼 阿勒 胡爾 納希 帕爾 梅爾 扎格 卡維 希林 魯茲 塔赫 伊姆 賈姆 索赫","亞港 雅布 達爾","塔格 山口 隘口","沙德 巴德 塔爾 罕 市集","省 草原"),
		_pool("斯拉夫",Vector3(.25,.8,0.),
			"沃洛 別洛 茲拉 切爾 維什 諾夫 拉多 斯特 莫羅 克拉 托波 雅羅 波洛 科洛 扎列 布良","尼亞 根共和國 夫公國 戈里亞",
			"別洛 茲拉 莫羅 諾沃 切爾 維什 奧斯 克拉 拉多 斯特 沃洛 托波 維亞 雅羅 波洛 涅瓦 科洛 米爾 扎列 索科 布良 德維","港 莫爾 莫爾斯克","戈爾 戈里 卡緬","格勒 托夫 斯克 波爾","州 邊區"),
		_pool("地中海",Vector3(0.,1.,0.),
			"維拉 薩利 卡斯 蒙塔 科拉 埃斯 里瓦 索拉 貝拉 托雷 菲奧 洛雷 佩薩 坎波 奧利 特拉","諾諸港 尼亞 泰拉 共和國",
			"波多 里瓦 薩利 索拉 蒙特 維拉 卡薩 科斯 阿爾 貝拉 托雷 菲奧 瑪雷 洛雷 塞拉 佩薩 坎波 奧利 馬爾 特拉 卡斯 維尼","維羅 馬雷 維亞 港","蒙特 羅卡 阿爾塔","諾 諾瓦 爾塔 里瓦 納","省 納"),
		_pool("中北歐",Vector3(0.,1.,0.),
			"赫爾 諾德 艾森 瓦爾 格倫 斯滕 霍恩 蘭德 溫特 格勞 林德 布倫 羅森 法爾 韋斯 埃申","登邦聯 馬克 堡公國 海姆",
			"斯滕 哈根 諾德 溫特 格勞 艾森 林德 瓦爾 霍恩 布倫 奧斯特 施泰 羅森 法爾 韋斯 海德 埃申 克萊 岑霍 布萊 弗里 魏森","港 哈芬 維克","堡 貝格 費爾斯","瓦爾 霍夫 海姆 多夫 施塔特","蘭 邊區")]


static func named(name: String) -> Pool:
	for pool in all: if pool.name==name: return pool
	return null


# Eastern, western and Chinese flavour of a place, each from 0 to 1.
static func flavour(world: Ring,x: int,z: int) -> Vector3:
	var east := clampf(.5+world._field(x,z,WAVE,31)*2.4,0.,1.)
	var china := clampf(.45+world._field(x,z,WAVE,32)*2.4,0.,1.)*clampf(east*1.6-.35,0.,1.)
	return Vector3(east,1.-east,china)


# Roll is from 0 to 1.
static func choose(taste: Vector3,roll: float) -> Pool:
	var weights := PackedFloat32Array()
	var sum := 0.
	for pool in all:
		weights.append(exp(-taste.distance_squared_to(pool.flavour)/(2.*SPREAD*SPREAD))+1e-6)
		sum += weights[-1]
	for n in all.size():
		roll -= (1.-FOREIGN)*weights[n]/sum+FOREIGN/all.size()
		if roll<0.: return all[n]
	return all[-1]


# Reads well: no character twice, nothing well known.
static func sound(name: String) -> bool:
	for n in name.length(): if name.find(name[n],n+1)>=0: return false
	return not name in TAKEN
