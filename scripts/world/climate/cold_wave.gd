extends RefCounted
## The cold wave that closes the first week. Only its start is stored, so any
## moment reads the same air whether the clock ran there or jumped.
const Clock := preload("res://scripts/world/climate/world_calendar.gd")
const DAY := Clock.DAY
const HOUR := 3600.
const EVE := 5 # Midnights between the arrival and the evening it comes.
const COMES := 18.*HOUR # Local time.
const LASTS := DAY
const TURN := 2.5*HOUR # From ordinary winter air to the worst, and back.
const CELSIUS := -20. # In winter. Less in the warmer half of the year.
# Cloud, humidity, wind m/s and precipitation. Snow falls only as it arrives.
const FRONT := [.86,.74,20.,.3]
const SNOW := 6.*HOUR
const NEVER := INF


# The evening for somebody who arrives now.
static func after(clock) -> float:
	return clock.seconds-clock.local_seconds+EVE*DAY+COMES


# 0 in ordinary weather, 1 in the middle of it.
static func strength(seconds: float, start: float) -> float:
	if seconds<=start or seconds>=start+LASTS+TURN: return 0.
	return smoothstep(start,start+TURN,seconds)*(1.-smoothstep(start+LASTS,start+LASTS+TURN,seconds))


# Its share of a front of WorldWeather, in the same order.
static func over(front: Array, seconds: float, start: float) -> Array:
	var share := strength(seconds,start)
	if share<=0.: return front
	var snow: float = FRONT[3]*(1.-smoothstep(start+SNOW-HOUR,start+SNOW,seconds))
	return [lerpf(front[0],FRONT[0],share),lerpf(front[1],FRONT[1],share),lerpf(front[2],FRONT[2],share),
		front[3],lerpf(front[4],snow,share),lerpf(front[5],0.,share)]


# Air of the cold region. Milder regions add their usual difference.
static func celsius(clock) -> float:
	return CELSIUS+20.*smoothstep(.3,1.,clock.seasonal_warmth)
