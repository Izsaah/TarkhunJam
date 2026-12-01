extends Control

@export_file("*.tscn") var game_scene_path: String

# Gán nút từ Inspector hoặc để script tự tìm
@export var start_button: Button
@export var options_button: Button
@export var exit_button: Button

@onready var options_panel: PanelContainer = $PanelContainer
@onready var mute_toggle: CheckButton = $PanelContainer/VBoxContainer/MuteToggle
@onready var volume_slider: HSlider = $PanelContainer/VBoxContainer/VolumeSlider
@onready var close_button: Button = $PanelContainer/VBoxContainer/CloseButton

var master_bus: int

func _ready() -> void:
	master_bus = AudioServer.get_bus_index("Master")
	
	# Kết nối các nút Menu chính
	if start_button:
		start_button.pressed.connect(_on_start_pressed)
	if options_button:
		options_button.pressed.connect(_on_options_pressed)
	if exit_button:
		exit_button.pressed.connect(_on_exit_pressed)
		
	# Khởi tạo trạng thái âm thanh và kết nối Options UI
	if options_panel:
		options_panel.visible = false
		
	if mute_toggle:
		mute_toggle.button_pressed = not AudioServer.is_bus_mute(master_bus)
		mute_toggle.toggled.connect(_on_mute_toggled)
		
	if volume_slider:
		volume_slider.value = db_to_linear(AudioServer.get_bus_volume_db(master_bus))
		volume_slider.editable = mute_toggle.button_pressed if mute_toggle else true
		volume_slider.value_changed.connect(_on_volume_changed)
		
	if close_button:
		close_button.pressed.connect(func(): options_panel.visible = false)

func _on_start_pressed() -> void:
	if game_scene_path != "":
		get_tree().change_scene_to_file(game_scene_path)
	else:
		push_warning("Game Scene Path is not set in the Inspector!")

func _on_options_pressed() -> void:
	if options_panel:
		options_panel.visible = true

func _on_exit_pressed() -> void:
	get_tree().quit()

func _on_mute_toggled(sound_on: bool) -> void:
	AudioServer.set_bus_mute(master_bus, not sound_on)
	if volume_slider:
		volume_slider.editable = sound_on

func _on_volume_changed(value: float) -> void:
	AudioServer.set_bus_volume_db(master_bus, linear_to_db(value))
