extends RefCounted
## Plan-space metres, independent of rendering and of the structural slab generator.
## Each unit fronts the transverse corridor. The entire rear service bay stays
## available for the original stair and freight routes, including their aprons.
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const Vertical := Routes.Vertical
const Space := Routes.Space
const City := Space.City
const DOOR := 2.1
const PARTITION := .18
const DEPTH := Space.Layout.SKIN

class Room:
	var area: Rect2
	var door: Vector2
	var width := 0. # None if the room has no door of its own.
	var tall := 0. # As usual for its kind.
	var first: bool
	var kind: int

var rooms: Array[Room] = []
var portals: Array[Routes.Portal] = []
var slabs: Array[Rect2] = []
var wells: Array[Vertical.Link] = []
var climbs: Array[Vertical.Link] = []
var floor_data: Space.Floor
var local: Rect2
var cross: Rect2
var hall: Rect2
var plot: Space.Plot
var index: int
var clear: Array[Rect2] = [] # Nothing may stand here, apart from the usual ways.


func _init(net: Routes, building: int, level: int, after: bool) -> void:
	index = level
	plot = net.deck.plots[building]
	floor_data = plot.floors[level]
	if not net.interiors.has(building):
		net.interiors[building] = Vertical.new(plot)
	var paths: Vertical = net.interiors[building]
	local = paths._local(floor_data.outline)
	cross = paths._local(floor_data.routes[1])
	hall = paths._local(floor_data.routes[0])
	for bridge in net.bridges:
		for port: Routes.Portal in [bridge.a,bridge.b]:
			if port.plot==building and port.floor_id==level:
				portals.append(port)
	if level>0:
		# The lower footprint also supplies the roof terrace at a setback.
		slabs.append(plot.floors[level-1].outline)
		for edge: Vertical.Link in paths.links[level-1]:
			if _usable(edge,after):
				wells.append(edge)
				slabs = cut(slabs,edge.opening)
	if level<paths.links.size():
		for edge: Vertical.Link in paths.links[level]:
			if _usable(edge,after): climbs.append(edge)
	_rooms(local.position.x+DEPTH,hall.position.x)
	_rooms(hall.end.x,local.end.x-DEPTH)


# How the storey looks from outside. None where the walls are solid.
func wall() -> Space.Facade: return Space.Facade.block(plot.site,floor_data.part)


# Open doorways to the street: outward side, middle and width.
func gates() -> Array: return [[Vector2(0,1),0.,floor_data.width]] if index==0 else []


# Outward directions of the storey as the facade counts them, and in the world.
func aspect(out: Vector3) -> Vector3: return out
func compass(out: Vector3) -> Vector3: return out


static func _usable(edge: Vertical.Link, after: bool) -> bool:
	return edge.kind!=Vertical.LADDER and edge.blocked(Vertical.WALK,after).is_empty()


func _rooms(left: float, right: float) -> void:
	var depth := local.end.y-DEPTH-cross.end.y
	var count := Space.Layout.rooms(floor_data.kind,right-left,depth)
	if not count: return
	var span := (right-left)/count
	for i in count:
		var r := Room.new()
		r.area = Rect2(left+i*span,cross.end.y,span,depth)
		r.kind = floor_data.kind
		r.width = DOOR if r.kind==City.HOUSING else minf(span*.5,3.6)
		r.door = Vector2(r.area.get_center().x,cross.end.y)
		r.first = i==0
		rooms.append(r)


# Keep rectangular pieces disjoint. Cutting only the well behind the apron
# preserves the full landing on the receiving storey.
static func cut(parts: Array[Rect2], hole: Rect2) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for r in parts:
		var h := r.intersection(hole)
		if not h.has_area():
			result.append(r)
			continue
		for rect: Rect2 in [
			Rect2(r.position,Vector2(r.size.x,h.position.y-r.position.y)),
			Rect2(r.position.x,h.end.y,r.size.x,r.end.y-h.end.y),
			Rect2(r.position.x,h.position.y,h.position.x-r.position.x,h.size.y),
			Rect2(h.end.x,h.position.y,r.end.x-h.end.x,h.size.y)]:
			if rect.size.x>.001 and rect.size.y>.001: result.append(rect)
	return result
