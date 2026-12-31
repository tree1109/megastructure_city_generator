extends RefCounted
## Places worth a look. X and Z in metres along and across the ring, `deck` the
## height of the storey, `eye` metres above it, `yaw` and `pitch` in degrees,
## `dark` where one arrives with the fill light on.
const LIST: Array[Dictionary] = [
	{"title":"大破洞","about":"上方塌了四層樓板，日光成束照進來","seed":114514,"x":2362055,"z":-127877,"deck":2896,"eye":4.,"yaw":-90.,"pitch":14.,"dark":false},
	{"title":"看海的板緣","about":"巨構最外側，往下是大平原，遠處是海","seed":114514,"x":-10299781,"z":-1376978,"deck":768,"eye":6.,"yaw":0.,"pitch":-12.,"dark":false},
	{"title":"交通樞紐","about":"地鐵、高架、高速公路、高鐵和巨構幹線都在附近","seed":114514,"x":2703900,"z":-67300,"deck":1536,"eye":18.,"yaw":-135.,"pitch":-10.,"dark":true},
	{"title":"中層街區","about":"住宅、廣場和遠處的發電廠","seed":61223,"x":2359680,"z":-130432,"deck":1136,"eye":24.,"yaw":35.,"pitch":-12.,"dark":false},
]
const HOUR := 10. # Local time on arrival.
