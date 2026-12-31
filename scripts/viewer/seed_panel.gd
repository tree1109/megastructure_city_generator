extends ColorRect

signal closed
const GOLD := Color("#f0c58b")
const MUTED := Color("#a0b7bf")
var field := LineEdit.new()
var summary := Label.new()
var status := Label.new()
var detail := Label.new()
var active := -1
var panel := VBoxContainer.new()


func _text(parent: Control, caption: String, pixels := 16, tint := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size",pixels)
	label.modulate = tint
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn


func _seed_inputs(initial: int, caption: String) -> void:
	_text(panel,caption,16,MUTED)
	field.text = str(initial)
	field.placeholder_text = "0 – 2147483647"
	field.custom_minimum_size.y = 40
	panel.add_child(field)
	field.text_changed.connect(_edited)
	field.text_submitted.connect(func(_s): _generate())
	var row := HBoxContainer.new()
	panel.add_child(row)
	_button(row,"重新預覽",_generate).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(row,"隨機種子",_randomize_seed).size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_child(status)
	panel.add_child(HSeparator.new())


func _randomize_seed() -> void:
	field.text = str(RandomNumberGenerator.new().randi_range(0,2147483647))
	_generate()


func _valid(value: String) -> bool:
	return value.length()<=10 and value.is_valid_int() and value.to_int()>=0 and value.to_int()<=2147483647


func _edited(_value: String) -> void:
	pass


func _generate() -> void:
	pass
