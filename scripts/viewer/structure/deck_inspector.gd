extends PanelContainer
## Inline controls for the visible survey column. Item IDs are real elevations
## and plot indices, not offsets into a filtered list.
var detail
var label := Label.new()
var floors := OptionButton.new()
var up := Button.new()
var down := Button.new()
var release := Button.new()
var plots := OptionButton.new()
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
var links := OptionButton.new()
var profile := OptionButton.new()
var follow := Button.new()
var trip := HBoxContainer.new()
var stats := Label.new()
var bridge: Routes.Bridge
var tower: Routes.Tower
var path := PackedVector3Array()
var net: Routes
var after := false
var inside := Button.new()
var back := Button.new()
var fit := Button.new()
var explore := Button.new()


func _button(parent: Control, button: Button, caption: String, action: Callable) -> void:
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)


func setup(source) -> void:
	detail = source
	add_theme_stylebox_override("panel",detail.host.Hud.style(Color("#102937ec"),10,8))
	var column := VBoxContainer.new()
	add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	floors.size_flags_horizontal = SIZE_EXPAND_FILL
	floors.fit_to_longest_item = false
	floors.tooltip_text = "目前位置的樓板高程。Shift + 滾輪逐層切換"
	floors.item_selected.connect(func(i): detail.choose_height(floors.get_item_id(i)))
	row.add_child(floors)
	_button(row,down,"−Y",step.bind(-1))
	_button(row,up,"+Y",step.bind(1))
	down.tooltip_text = "下一片較低的樓板"
	up.tooltip_text = "下一片較高的樓板"
	label.add_theme_font_size_override("font_size",15)
	label.modulate = Color("#bce7e3")
	column.add_child(label)
	plots.fit_to_longest_item = false
	plots.item_selected.connect(func(i): detail.pick_plot(plots.get_item_id(i)-1))
	column.add_child(plots)
	links.fit_to_longest_item = false
	links.item_selected.connect(_select_route)
	column.add_child(links)
	stats.add_theme_font_size_override("font_size",14)
	stats.modulate = Color("#bce7e3")
	column.add_child(stats)
	column.add_child(trip)
	for caption in Routes.Vertical.PROFILES: profile.add_item(caption)
	profile.item_selected.connect(func(_i): _trace())
	trip.add_child(profile)
	follow.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(trip,follow,"前往另一端",_follow)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	for button in [inside,back,explore]: button.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(actions,inside,"檢視建築",_inside)
	_button(actions,back,"清除路線",_select_route.bind(0))
	_button(actions,explore,"進入實景",_explore)
	var bottom := HBoxContainer.new()
	column.add_child(bottom)
	for button in [fit,release]: button.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(bottom,fit,"路線全景",_fit_route)
	_button(bottom,release,"全部樓層",source.release_floor)
	release.tooltip_text = "解除鎖定，恢復上層顯示"
	hide()


func step(direction: int) -> void:
	var index := floors.selected+direction
	if index>=0 and index<floors.item_count: detail.choose_height(floors.get_item_id(index))


func display(key: Vector3i, heights: Array[int], routes: Routes, plot: int) -> void:
	if net!=routes:
		clear_route()
		net = routes
		_fill_routes()
	floors.clear()
	var code := "%s%02d"%[String.chr(65+key.x),key.z+1]
	for y in heights:
		floors.add_item("%s   %d m"%[code,y],y)
		if y==key.y: floors.select(floors.item_count-1)
	down.disabled = floors.selected<=0
	up.disabled = floors.selected>=floors.item_count-1
	release.disabled = detail.selected==detail.NONE
	inside.disabled = plot<0 or not net
	explore.disabled = not net
	plots.clear()
	plots.add_item("選取建築",0)
	if not net:
		plots.disabled = true
		return
	for i in net.deck.plots.size():
		var item = net.deck.plots[i]
		if detail.host.blocks.visible and not detail.host.blocks.shown[item.site.kind]: continue
		plots.add_item("%s  %s   ·   %d 層"%[String.chr(65+i),detail.View.Blocks.NAMES[item.site.kind],item.floors.size()],i+1)
		if plot==i: plots.select(plots.item_count-1)
	plots.disabled = plots.item_count<=1
	if plots.disabled: plots.set_item_text(0,"沒有可選建築")


func _fill_routes() -> void:
	links.clear()
	links.add_item("連橋與交通塔")
	links.disabled = true
	if not net: return
	after = detail.cells[net.deck.key].after
	for b in net.bridges:
		if not visible_bridge(b): continue
		links.add_item("連橋   %s %02dF  ↔  %s %02dF"%[String.chr(65+b.a.plot),b.a.floor_id+1,String.chr(65+b.b.plot),b.b.floor_id+1])
		links.set_item_metadata(links.item_count-1,b)
	for t in net.towers:
		var y := t.other(net.deck.key).y
		links.add_item("交通塔   %s   %d m"%["↑" if y>net.deck.key.y else "↓",y])
		links.set_item_metadata(links.item_count-1,t)
	links.disabled = links.item_count==1
	if links.disabled: links.set_item_text(0,"此處沒有連橋或交通塔")


func visible_bridge(b: Routes.Bridge) -> bool:
	if not detail.host.blocks.visible: return true
	var shown: Array = detail.host.blocks.shown
	return shown[net.deck.plots[b.a.plot].site.kind] and shown[net.deck.plots[b.b.plot].site.kind]


func clear_route() -> void:
	if links.item_count: links.select(0)
	if tower: detail.tower_mesh.hide()
	bridge = null
	tower = null
	path.clear()
	_route_mode(false)


func _route_mode(active: bool) -> void:
	for item in [stats,trip,back,fit]: item.visible = active
	for item in [plots,label,inside]: item.visible = not active


func _fit_route() -> void:
	if not bridge and not tower: return
	var ui = detail.host
	var center: Vector3
	if tower:
		center = tower.center.lerp(detail._center(net.deck.key),.4)
		center.y = (tower.hi.y+tower.lo.y)*.5
		ui.tilt = minf(ui.tilt,.48)
		ui.camera.size = clampf((tower.hi.y-tower.lo.y+70.)*1.55,300.,detail.ENTER)
	else:
		center = bridge.a.door.lerp(bridge.b.door,.5)
		ui.camera.size = clampf(bridge.span+170.,210.,400.)
	ui.pan = center-Vector3(ui.volume.HALF,(ui.volume.bottom+ui.volume.top)*.5,ui.volume.HALF)
	ui._orbit()


func _select_route(i: int) -> void:
	if not net or net.deck.key!=detail.target: return
	clear_route()
	links.select(i)
	var link = links.get_item_metadata(i)
	bridge = link as Routes.Bridge
	tower = link as Routes.Tower
	if tower:
		detail.tower_mesh.show_tower(tower,after)
	if bridge or tower:
		detail.pick_plot(-1,true)
		_trace()
	else:
		detail.outline.queue_redraw()


func _trace() -> void:
	if not bridge and not tower: return
	var result: Dictionary
	if bridge:
		result = net.bridge_route(bridge,profile.selected,after)
		stats.text = "跨度 %.1f m   ·   坡度 %.1f%%"%[bridge.span,bridge.grade*100.]
		follow.text = "到 %s 棟 %02dF"%[String.chr(65+bridge.b.plot),bridge.b.floor_id+1]
	else:
		result = net.tower_route(tower,after)
		stats.text = "落差 %d m   ·   %d 梯段"%[tower.hi.y-tower.lo.y,tower.flights.size()]
		follow.text = "前往 %d m"%tower.other(net.deck.key).y
	follow.disabled = result.reason!=""
	path = result.get("path",PackedVector3Array())
	stats.modulate = Color("#ff9685") if follow.disabled else Color("#8fe8d7")
	stats.text += "\n"+("中斷 · "+str(result.reason) if follow.disabled else "可通行   ·   淨寬 %.1f m"%Routes.WIDTH)
	profile.visible = bridge!=null
	_route_mode(true)
	if tower and detail.host.tilt>1.35: _fit_route()
	detail.outline.queue_redraw()


func _follow() -> void:
	if follow.disabled: return
	if tower:
		detail.choose_height(tower.other(net.deck.key).y)
	elif bridge:
		var door := bridge.b
		detail.host._open_local(net.deck,net.deck.plots[door.plot].site,after,door.floor_id)


func _inside() -> void:
	if detail.site():
		var cell = detail.cells[detail.target]
		detail.host._open_local(cell.active.deck,detail.site(),cell.after,0)


func _explore() -> void:
	if detail.cells.has(detail.target):
		detail.host.explore_nearby(detail.cells[detail.target],detail.plot,bridge,tower)
