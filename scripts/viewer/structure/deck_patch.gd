extends RefCounted
## Shared 4 × 4 live scene patch. No camera, HUD or preview lifecycle.
const MeshView := preload("res://scripts/viewer/structure/deck_mesh.gd")
const Ground := preload("res://scripts/viewer/structure/deck_ground.gd")
const Routes := MeshView.Routes
const Space := Routes.Space
const Volume := Space.Volume
const History := Space.History
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const GOLD := MeshView.GOLD
const MINT := MeshView.MINT
const DIM := Color("#b3cdd8")
const SIDE := 4
const SPAN := SIDE*Volume.BAY


static func routes_for(net: Routes, corner: Vector2i, cached: Dictionary) -> Dictionary[Vector3i,Routes]:
	var next: Dictionary[Vector3i,Routes] = {}
	var data := net.deck
	for dz in SIDE:
		for dx in SIDE:
			var p := Vector3i(corner.x+dx,data.key.y,corner.y+dz)
			if p==data.key: next[p] = net
			elif cached.has(p): next[p] = cached[p]
			else: next[p] = Routes.new(Space.new(data.history,p))
	return next
