extends RefCounted
## Shared colour key, visibility and inspection for both projections.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const NAMES := ["住宅區","重工業區","交通樞紐","自然區","保留地","商業區","公共設施區","輕工業區","倉儲物流區","基礎設施區","農業區"]
const SHORT := ["住宅","重工","樞紐","自然","保留","商業","公共","輕工","物流","基建","農業"]
const COLORS := [Color("#61bcfe"),Color("#f07849"),Color("#ff79bb"),Color("#66ca83"),Color("#93a2b0"),
	Color("#ffda61"),Color("#53e1d7"),Color("#ffb678"),Color("#b599ff"),Color("#91a0e5"),Color("#c7e65e")]
enum Mode { PRIMARY, MIXED, TRANSITION }
const RAMP := [Color("#28435c"),Color("#37b6b1"),Color("#ffe277")]
const FRAME := Color("#45606b")
const BAND := 38.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
var landform: Terrain
var plan: Plan
var enabled := true
var mode := Mode.PRIMARY
var shown: Array[bool] = []


func _init() -> void:
	shown.resize(Plan.USES)
	shown.fill(true)


static func tint(lot: Plan.Parcel, display: int) -> Color:
	var ink: Color = COLORS[lot.primary]
	if display==Mode.MIXED:
		ink = Color.BLACK
		for i in lot.uses.size(): ink += COLORS[lot.uses[i]]*(lot.shares[i]*.01)
		ink.a = 1.
	elif display==Mode.TRANSITION:
		var other := 100-lot.shares[0]
		ink = RAMP[0].lerp(RAMP[1],other/33.) if other<33 else RAMP[1].lerp(RAMP[2],(other-33)/33.)
	return ink


func describe(lot: Plan.Parcel) -> String:
	var items := PackedStringArray()
	for i in lot.uses.size(): items.append("%s %d%%"%[NAMES[lot.uses[i]],lot.shares[i]])
	return "%s  ·  Y %.0f m  ·  %s  ·  鄰接 %d  採光 %.0f%%  %.1f°C  濕潤 %.0f%%"%[
		" / ".join(items),lot.y,lot.reason,lot.links,lot.light*100.,lot.temperature,lot.moisture]


# Visual annotation only. The physical plan retains its original slab dimensions.
func band_box(box: AABB) -> AABB:
	return AABB(box.position,box.size+Vector3.UP*BAND)


func ground_tint(i: int, k: int, fallback: Color) -> Color:
	if enabled and shown[Plan.NATURE] and plan.land.has(Vector2i(i,k)):
		return COLORS[Plan.NATURE].darkened(.21)
	return fallback


func inspect(origin: Vector3, direction: Vector3, axis: int, limit: float, decks := true, terrain := true) -> String:
	var nearest := INF
	var selected: Plan.Parcel
	for part in plan.volume.pieces:
		if not decks: break
		if part.kind!=Volume.DECK: continue
		var box := band_box(part.box)
		if box.position[axis]>=limit: continue
		var lot := plan.on_deck(part.box)
		if not shown[lot.primary]: continue
		box.size[axis] = minf(box.size[axis],limit-box.position[axis])
		var hit = box.intersects_ray(origin,direction)
		if hit!=null and origin.distance_squared_to(hit)<nearest:
			var key := Vector3i(roundi(box.position.x/Volume.BAY),roundi(part.box.end.y),roundi(box.position.z/Volume.BAY))
			if plan.volume.has_cutout(key) and not plan.volume.contains_deck_xz(key,hit): continue
			nearest = origin.distance_squared_to(hit)
			selected = lot
	if terrain and shown[Plan.NATURE] and landform:
		for p: Vector2i in plan.land:
			var low := Vector3(p.x*Volume.BAY,plan.volume.bottom,p.y*Volume.BAY)
			var bounds := AABB(low,Vector3(Volume.BAY,plan.volume.top-low.y,Volume.BAY))
			if bounds.intersects_ray(origin,direction)==null: continue
			var distance := landform.pick_bay(origin,direction,p,nearest)
			if distance<nearest:
				nearest = distance
				selected = plan.land[p]
	return describe(selected) if selected else ""
