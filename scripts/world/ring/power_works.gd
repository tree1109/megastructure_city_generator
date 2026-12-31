extends "res://scripts/world/ring/airport.gd"
## Fittings that every substation is put together from.
const PORCELAIN := "7a4a35"
const COPPER := "8f6a48"
const FRAME := "5a686b"
const TANK := "5f6f6d"
const MODULE := "b3b09f"
const LINE := "2f3638"


func _post(at: Vector3,d: float,high: float,ink: String,coarse := false,solid := true) -> void:
	_box(at+UP*high*.5,Vector3(d,high,d),ink,METAL,coarse,solid,Basis.IDENTITY,true)


func _wire(a: Vector3,b: Vector3,d := .16,ink := LINE,coarse := false) -> void:
	var way := (b-a).normalized()
	_box((a+b)*.5,Vector3(d,d,a.distance_to(b)),ink,METAL,coarse,false,Basis.looking_at(way,UP if absf(way.y)<.99 else Vector3.RIGHT))


# A hanging wire in a few straight lengths.
func _span(a: Vector3,b: Vector3,sag: float,d := .3) -> void:
	var from := a
	for i in range(1,7):
		var u := i/6.
		var to := a.lerp(b,u)-UP*sag*4.*u*(1.-u)
		_wire(from,to,d)
		from = to


# A porcelain column with its rings.
func _insulator(at: Vector3,high: float,d := .8,turn := Basis.IDENTITY) -> void:
	_box(at+turn*UP*high*.5,Vector3(d*.55,high,d*.55),PORCELAIN,METAL,false,false,turn,true)
	for i in maxi(2,floori(high/.7)):
		_box(at+turn*UP*(.4+i*.7),Vector3(d,.2,d),PORCELAIN,METAL,false,false,turn,true)
