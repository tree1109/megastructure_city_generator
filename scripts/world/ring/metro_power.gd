extends RefCounted
## Which underground stations have no current, and which of those the traveller
## has mended. Trains run by themselves and halt everywhere, but only a station
## with current opens their doors. Once mended, a station stays so.
const COST := {"cable":2,"iron":2}
var fixed: Dictionary[int,bool] = {} # By station. The numbers are the same in every run.


## As found. A third of them, so that most journeys can begin at once.
static func faulty(station: int) -> bool: return absi(hash(Vector2i(station,911)))%3==0


func live(station: int) -> bool: return not faulty(station) or fixed.has(station)


func mend(station: int) -> void: fixed[station] = true


# Continue a saved journey. Older ones know nothing of this.
func restore(saved: Dictionary) -> void: fixed.assign(saved)
