extends RefCounted
## Global history and the 120-day management cycle use elapsed world time.
## Passing a shadow boundary can change the local hour, never the age of a save.
const DAY := 86400.0
const START := 7.0*3600
const DAYS_PER_SEASON := 30
const SEASONS := ["冬季", "春季", "夏季", "秋季"]
const DAYS_PER_YEAR := DAYS_PER_SEASON * 4

var seconds := START
var day: int:
	get: return 1 + floori(seconds/DAY)
var year: int:
	get: return 1 + floori(float(day-1)/DAYS_PER_YEAR)
var season_index: int:
	get: return floori(float((day-1)%DAYS_PER_YEAR)/DAYS_PER_SEASON)
var season_day: int:
	get: return 1 + (day-1)%DAYS_PER_SEASON
var season_name: String:
	get: return SEASONS[season_index]


func date_label() -> String:
	return "第 %d 年 · %s第 %d 天" % [year,season_name,season_day]
