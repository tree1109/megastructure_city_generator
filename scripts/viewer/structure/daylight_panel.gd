extends PanelContainer
## Local-only preview. The player clock belongs to this SubViewport.
signal inspect_star(enabled: bool)
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const SKY := Color("#9ad9ef")
const SUN := Color("#ffce82")
const MUTED := Color("#b5ced9")
const YEAR := Clock.DAY*Clock.DAYS_PER_YEAR
var clock: Clock
var timeline
var toggle := Button.new()
var title := Label.new()
var phase := Label.new()
var hours := Label.new()
var date := Label.new()
var timing := Label.new()
var disk := Control.new()
var band := Control.new()
var date_slider := HSlider.new()
var time_slider := HSlider.new()
var speed := preload("res://scripts/viewer/preview_speed.gd").new()
var run_clock: Button
var zenith: Button
var local_weather: Button
var _last_sample := {}


func setup(row: HBoxContainer, source: Clock) -> void:
	clock = source
	name = "DaylightPanel"
	add_theme_stylebox_override("panel",Hud.style(Color("#091e2cf2"),14,9))
	set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	grow_horizontal = GROW_DIRECTION_BEGIN
	offset_top = 76
	offset_left = -334
	offset_right = -14
	toggle.name = "DaylightToggle"
	toggle.focus_mode = FOCUS_NONE
	toggle.toggle_mode = true
	toggle.add_theme_color_override("font_color",SUN)
	toggle.tooltip_text = "選擇季節與當地時間，觀察遮光陣列"
	toggle.toggled.connect(_show_panel)
	row.add_child(toggle)

	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 292
	box.add_theme_constant_override("separation",9)
	add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation",12)
	box.add_child(top)
	disk.custom_minimum_size = Vector2(52,52)
	disk.draw.connect(_draw_disk)
	top.add_child(disk)
	var headline := VBoxContainer.new()
	top.add_child(headline)
	_label(headline,title,SUN,19)
	_label(headline,phase,MUTED,14)
	box.add_child(HSeparator.new())
	_label(box,date,SKY)
	_slider(box,date_slider,Clock.DAYS_PER_YEAR-1,_seek_day)
	date_slider.tooltip_text = "依當地正午所在的環帶日期選擇採光日。每一日從當地午夜開始。"
	var seasons := _row(box)
	var names := ["Winter","Spring","Summer","Autumn"]
	var captions := ["冬至","春分","夏至","秋分"]
	for i in 4:
		var day := i*Clock.DAYS_PER_SEASON+Clock.DAYS_PER_SEASON*.5
		_button(seasons,names[i],captions[i],_seek_day.bind(day))

	_label(box,hours,SKY)
	band.custom_minimum_size.y = 20.
	band.draw.connect(_draw_band)
	box.add_child(band)
	_slider(band,time_slider,Clock.DAY-1,_seek_time)
	time_slider.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	time_slider.tooltip_text = "金色為當地採光區間，從左至右為 0 至 24 時。"
	for style in ["slider","grabber_area","grabber_area_highlight"]:
		time_slider.add_theme_stylebox_override(style,StyleBoxEmpty.new())
	var phases := _row(box)
	_button(phases,"Dawn","晨半影",func(): _seek_time(clock.sunrise*3600.))
	_button(phases,"Noon","正午",func(): _seek_time(Clock.DAY*.5))
	_button(phases,"Dusk","暮半影",func(): _seek_time(clock.sunset*3600.))
	_button(phases,"Midnight","午夜",func(): _seek_time(0.))
	_label(box,timing,MUTED,14)
	box.add_child(speed)
	if timeline: timeline.speed.slider.share(speed.slider)
	var actions := _row(box)
	run_clock = _button(actions,"RunClock","播放日照   P",_rate)
	run_clock.toggle_mode = true
	if timeline:
		run_clock.button_pressed = timeline.playing
		_rate()
	zenith = _button(actions,"Zenith","仰望恆星",_inspect)
	zenith.toggle_mode = true
	zenith.tooltip_text = "飛行時放大天頂星盤。雲和樓板仍可能遮住視線。"
	local_weather = _button(box,"LocalWeather","套用當地天候",Callable(self,"refresh"))
	local_weather.toggle_mode = true
	local_weather.tooltip_text = "依此刻與所在座標顯示雷雨、雲底和雨幕。關閉時只保留環境雲量。"
	hide()
	refresh()


func _row(box: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	box.add_child(row)
	return row


func _label(parent: Control, label: Label, tint: Color, font_size := 15) -> void:
	parent.add_child(label)
	label.modulate = tint
	label.add_theme_font_size_override("font_size",font_size)


func _slider(box: Control, slider: HSlider, limit: float, seek: Callable) -> void:
	slider.max_value = limit
	slider.step = 1.
	slider.focus_mode = FOCUS_NONE
	slider.scrollable = false
	slider.custom_minimum_size.y = 20.
	box.add_child(slider)
	slider.value_changed.connect(seek)


func _button(row: Control, id: String, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = text
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.focus_mode = FOCUS_NONE
	button.pressed.connect(callback)
	row.add_child(button)
	return button


func _show_panel(on: bool) -> void:
	visible = on
	if not on: reset_lens()
	refresh()


func reset_lens() -> void:
	if zenith.button_pressed:
		zenith.button_pressed = false
		_inspect()


func _inspect() -> void:
	zenith.text = "還原視角" if zenith.button_pressed else "仰望恆星"
	inspect_star.emit(zenith.button_pressed)


func _rate() -> void:
	if timeline and timeline.playing!=run_clock.button_pressed: timeline._pause()
	run_clock.text = "暫停日照   P" if run_clock.button_pressed else "播放日照   P"


func _lighting_day() -> int:
	# The date of local noon stays fixed across the entire aperture,
	# even when X=0 crosses midnight halfway through a preview.
	return posmod(floori((clock.seconds-clock.local_seconds)/Clock.DAY+.5),Clock.DAYS_PER_YEAR)


func _seek_day(index: float) -> void:
	clock.seconds = clock.seconds+(index-_lighting_day())*Clock.DAY
	if clock.seconds<0.: clock.seconds += YEAR
	if not timeline: clock.seconds = fposmod(clock.seconds,YEAR)
	_stop()


func _seek_time(second: float) -> void:
	# Seek within the same aperture, even when its noon and X=0 noon
	# fall on opposite sides of a date boundary.
	clock.seconds = clock.seconds-clock.local_seconds+second
	if clock.seconds<0.: clock.seconds += YEAR
	if not timeline: clock.seconds = fposmod(clock.seconds,YEAR)
	_stop()


func _stop() -> void:
	run_clock.button_pressed = false
	_rate()
	refresh()


func tick(delta: float) -> void:
	if timeline:
		if timeline.playing!=run_clock.button_pressed:
			run_clock.button_pressed = timeline.playing
			_rate()
	elif run_clock.button_pressed:
		clock.seconds = fposmod(clock.seconds+delta*speed.rate,YEAR)
	if not is_same(_last_sample,clock.illumination):
		refresh()


func refresh() -> void:
	_last_sample = clock.illumination
	toggle.text = "日照   "+clock.display_time()
	if not visible: return
	var s := _last_sample
	title.text = "當地  "+Clock.format_time(s.local_s,true)
	phase.text = "陣列%s   ·   透光 %.1f%%"%[clock.period(),s.visible*100.]
	var index := _lighting_day()
	date.text = "%s  %02d 日     /     採光日 %d"%[Clock.SEASONS[index/Clock.DAYS_PER_SEASON],index%Clock.DAYS_PER_SEASON+1,index+1]
	hours.text = "日照 %.2f h     ·     %s"%[s.day_h,clock.daylight_window()]
	timing.text = "X = 0   %s   ·   半影  %d 分 %02d 秒"%[Clock.format_time(clock.seconds,true),floori(clock.array_model.transit/60.),roundi(clock.array_model.transit)%60]
	date_slider.set_value_no_signal(index)
	time_slider.set_value_no_signal(floor(s.local_s))
	band.queue_redraw()
	disk.queue_redraw()


func _draw_band() -> void:
	var inset := time_slider.get_theme_icon("grabber").get_width()*.5
	var start := Vector2(inset,band.size.y*.5)
	var span := Vector2(band.size.x-inset*2.,0.)
	band.draw_line(start,start+span,Color("#395d78"),6.,true)
	band.draw_line(start+span*(clock.sunrise/24.),start+span*(clock.sunset/24.),SUN,6.,true)


func _draw_disk() -> void:
	# Uniform stellar disk clipped by the same straight edge as the sky shader.
	var center := disk.size*.5
	var r := 22.
	disk.draw_circle(center,r,Color("#08121a"))
	var s := clock.illumination
	if s.edge>=1.:
		disk.draw_circle(center,r,SUN,true,-1.,true)
	elif s.edge>-.999:
		var arc := acos(-float(s.edge))
		var lit := PackedVector2Array()
		for i in 65:
			var p := Vector2.from_angle(arc*(i/32.-1.))
			if not s.opening: p.x = -p.x
			lit.append(center+r*p)
		disk.draw_colored_polygon(lit,SUN)
	disk.draw_arc(center,r,0.,TAU,80,MUTED,1.2,true)
