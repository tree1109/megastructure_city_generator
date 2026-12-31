extends "res://scripts/world/ring/metro_power.gd"
## The same for stations of the high-speed railway, by the id of their line.
## The lifts have a supply of their own, so nobody is ever left up there.


## As found. A third of them, and not the one beside the quick start of the usual seed.
static func dead(station: int) -> bool: return absi(hash(Vector2i(station,577)))%3==0


func live(station: int) -> bool: return not dead(station) or fixed.has(station)
