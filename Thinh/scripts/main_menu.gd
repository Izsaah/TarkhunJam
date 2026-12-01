extends Control

@export_file("*.tscn") var game_scene_path: String

# Assign your 3 existing buttons in the Inspector
@export var start_button: Button
@export var options_button: Button
@export var exit_button: Button

var master_bus: int = AudioServer.get_bus_index("Master")
var options_panel: PanelContainer
var volume_slider: HSlider


func _ready() -> void:
	_create_options_popup()
	
	if start_button:
		start_button.pressed.connect(_on_start_pressed)
	if options_button:
		options_button.pressed.connect(_on_options_pressed)
	if exit_button:
		exit_button.pressed.connect(_on_exit_pressed)


func _create_options_popup() -> void:
	# Small centered panel
	options_panel = PanelContainer.new()
	options_panel.custom_minimum_size = Vector2(280, 170)
	options_panel.set_anchors_preset(Control.PRESET_CENTER)
	options_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	options_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	options_panel.visible = false
	add_child(options_panel)
	
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	options_panel.add_child(margin)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)
	
	# Title
	var title := Label.new()
	title.text = "Volume Settings"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	
	# Volume On/Off Toggle
	var mute_toggle := CheckButton.new()
	mute_toggle.text = "Volume On/Off"
	mute_toggle.button_pressed = not AudioServer.is_bus_mute(master_bus)
	mute_toggle.toggled.connect(_on_mute_toggled)
	vbox.add_child(mute_toggle)
	
	# Volume Big/Small Slider
	volume_slider = HSlider.new()
	volume_slider.min_value = 0.0
	volume_slider.max_value = 1.0
	volume_slider.step = 0.05
	volume_slider.value = db_to_linear(AudioServer.get_bus_volume_db(master_bus))
	volume_slider.editable = mute_toggle.button_pressed
	volume_slider.value_changed.connect(_on_volume_changed)
	vbox.add_child(volume_slider)
	
	# Close Button
	var close_button := Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(func(): options_panel.visible = false)
	vbox.add_child(close_button)


func _on_start_pressed() -> void:
	if game_scene_path != "":
		get_tree().change_scene_to_file(game_scene_path)
	else:
		push_warning("Game Scene Path is not set in the Inspector!")


func _on_options_pressed() -> void:
	options_panel.visible = true


func _on_exit_pressed() -> void:
	get_tree().quit()


func _on_mute_toggled(sound_on: bool) -> void:
	AudioServer.set_bus_mute(master_bus, not sound_on)
	volume_slider.editable = sound_on


func _on_volume_changed(value: float) -> void:
	AudioServer.set_bus_volume_db(master_bus, linear_to_db(value))
