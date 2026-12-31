extends VBoxContainer
## All viewer controls share the same Range. Only the timeline advances time.
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const RATES := [1,2,3,5,10,15,20,30,45,60,90,120,180,240,300,450,600,900,
	1200,1800,2700,3600,5400,7200,10800,14400,21600,28800,43200,64800,86400]
const PRESETS := [1,60,600,3600,86400]
const INTERVALS := ["1 秒","1 分鐘","10 分鐘","1 小時","1 天"]
var slider := HSlider.new()
var readout := Label.new()
var presets := HBoxContainer.new()
var rate: int:
	get: return RATES[roundi(slider.value)]


func _init(compact := false) -> void:
	name = "PlaybackSpeed"
	add_theme_constant_override("separation",0 if compact else 4)
	var row := HBoxContainer.new()
	add_child(row)
	readout.custom_minimum_size.x = 58
	readout.add_theme_font_size_override("font_size",13 if compact else 15)
	readout.modulate = Color("#ffce82")
	row.add_child(readout)
	slider.max_value = RATES.size()-1
	slider.step = 1
	slider.value = RATES.find(600)
	slider.focus_mode = FOCUS_NONE
	slider.scrollable = false
	slider.custom_minimum_size.x = 136
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.tooltip_text = "日照播放速度　×1 同步現實時間，×86400 每秒一天"
	row.add_child(slider)
	presets.add_theme_constant_override("separation",3)
	add_child(presets)
	var group := ButtonGroup.new()
	var shades := {"normal":"#344d5dc0","hover":"#436173bd","pressed":"#986d32b0"}
	for i in PRESETS.size():
		var multiplier: int = PRESETS[i]
		var button := Button.new()
		button.focus_mode = FOCUS_NONE
		button.text = "×%d"%multiplier
		button.tooltip_text = "每秒推進 "+INTERVALS[i]
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_font_size_override("font_size",12 if compact else 14)
		button.add_theme_color_override("font_pressed_color",Color("#ffda95"))
		for state in shades:
			button.add_theme_stylebox_override(state,Hud.style(Color(shades[state]),1 if compact else 4,4))
		button.pressed.connect(select_rate.bind(multiplier))
		presets.add_child(button)
	slider.value_changed.connect(_display)
	_display(slider.value)


func select_rate(multiplier: int) -> void:
	var index := RATES.find(multiplier)
	if index>=0: slider.value = index


func _display(_value: float) -> void:
	readout.text = "×%d"%rate
	for i in PRESETS.size():
		presets.get_child(i).set_pressed_no_signal(PRESETS[i]==rate)
