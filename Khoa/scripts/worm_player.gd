extends CharacterBody2D

signal size_changed(new_size: int)
signal self_collided(segment_index: int)
signal died(reason: String)
signal color_changed(new_color: String)

@export var shoot_cooldown: float = 1.5
@export var cooldown_ui: Control

# Tự va chạm
@export var self_collision_enabled: bool = true
@export var safe_segments: int = 2
@export var self_collision_distance: float = 22.0

var is_dead: bool = false

@export var move_speed: float = 140.0
@export var min_turn_radius: float = 80.0

var move_direction: Vector2 = Vector2.RIGHT

# Biến thân giun
@export var segment_count: int = 5
@export var segment_spacing: float = 18.0
@export var history_step: float = 2.0

const BODY_SEGMENT_SCENE: PackedScene = preload("res://Khoa/scenes/worm_segment.tscn")

const COLOR_NAMES: Array[String] = [
	"red", "blue", "green", "yellow", "orange", "white", "black"
]
const TEXTURE_COLORS: Array[String] = [
	"red", "blue", "green", "yellow", "orange", "white", "black", "rainbow"
]
const COLOR_WHEEL_SLOW_MOTION: float = 0.2
const COLOR_WHEEL_CENTER_DEAD_ZONE: float = 44.0
const COLOR_WHEEL_RADIUS_RATIO: float = 0.23
const COLOR_WHEEL_ICON_SCALE: float = 0.8

@export var current_color: String = "red"
var immortal_visual_active: bool = false
var _collision_mask_before_immortality: int = 0
var _speed_boost_remaining: float = 0.0
var _speed_before_boost: float = 0.0
var dash_unlocked: bool = false
var _dash_remaining: float = 0.0
var _dash_cooldown_remaining: float = 0.0
var _color_wheel_open: bool = false
var _color_wheel_previous_time_scale: float = 1.0
var _color_wheel_selected_color: String = ""
var _color_wheel_center: Vector2 = Vector2.ZERO
var _color_wheel_visible_colors: Array[String] = []
var _color_wheel_icons: Array[Sprite2D] = []
var _color_wheel_glows: Array[Sprite2D] = []
var _color_wheel_layer: CanvasLayer
var _color_wheel_center_icon: Sprite2D

@onready var head_pivot: Node2D = $HeadPivot
@onready var head_sprite: Sprite2D = $HeadPivot/HeadSprite
@onready var body_container: Node2D = $BodySegments
@onready var tail_pivot: Node2D = $TailPivot
@onready var tail_sprite: Sprite2D = $TailPivot/TailSprite
@onready var weapon_muzzle: Marker2D = $HeadPivot/WeaponMuzzle
@onready var arena_background: Sprite2D = $ArenaBackground
@onready var camera: Camera2D = $Camera2D

var body_parts: Array[Node2D] = []
var path_history: Array[Vector2] = []
var _textures: Dictionary = {}


func _ready() -> void:
	_preload_all_textures()

	for i in range(segment_count):
		var segment := BODY_SEGMENT_SCENE.instantiate() as Node2D
		body_container.add_child(segment)
		body_parts.append(segment)

	path_history.clear()
	for i in range(250):
		var point := global_position - Vector2.RIGHT * float(i) * history_step
		path_history.append(point)

	_update_body_positions()
	set_color(current_color)
	_fit_arena_background()
	_create_color_wheel()
	get_viewport().size_changed.connect(_fit_arena_background)
	get_viewport().size_changed.connect(_layout_color_wheel)


func _exit_tree() -> void:
	if _color_wheel_open:
		Engine.time_scale = _color_wheel_previous_time_scale
		_color_wheel_open = false


func _fit_arena_background() -> void:
	if arena_background.texture == null:
		return

	var texture_size := arena_background.texture.get_size()
	if texture_size.x <= 0.0 or texture_size.y <= 0.0:
		return

	var viewport_size := get_viewport_rect().size / camera.zoom
	var cover_scale := maxf(
		viewport_size.x / texture_size.x,
		viewport_size.y / texture_size.y
	)
	arena_background.scale = Vector2.ONE * cover_scale


func _create_color_wheel() -> void:
	_color_wheel_layer = CanvasLayer.new()
	_color_wheel_layer.layer = 10
	_color_wheel_layer.visible = false
	add_child(_color_wheel_layer)

	var dim_overlay := ColorRect.new()
	dim_overlay.color = Color(0.0, 0.0, 0.0, 0.35)
	dim_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim_overlay.z_index = -1
	dim_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_color_wheel_layer.add_child(dim_overlay)

	for color_name in COLOR_NAMES:
		var head_texture := _textures[color_name]["head"] as Texture2D

		var glow := Sprite2D.new()
		glow.texture = head_texture
		glow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		glow.scale = Vector2.ONE * COLOR_WHEEL_ICON_SCALE * 1.5
		glow.modulate = Color(1.0, 1.0, 1.0, 0.45)
		glow.visible = false
		glow.z_index = 0
		_color_wheel_layer.add_child(glow)
		_color_wheel_glows.append(glow)

		var icon := Sprite2D.new()
		icon.texture = head_texture
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.scale = Vector2.ONE * COLOR_WHEEL_ICON_SCALE
		icon.z_index = 1
		_color_wheel_layer.add_child(icon)
		_color_wheel_icons.append(icon)

	_color_wheel_center_icon = Sprite2D.new()
	_color_wheel_center_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_color_wheel_center_icon.scale = Vector2.ONE * COLOR_WHEEL_ICON_SCALE
	_color_wheel_center_icon.z_index = 2
	_color_wheel_layer.add_child(_color_wheel_center_icon)
	_layout_color_wheel()


func _layout_color_wheel() -> void:
	if _color_wheel_layer == null:
		return

	var viewport_size := get_viewport_rect().size
	_color_wheel_center = viewport_size * 0.5
	var ring_radius := minf(viewport_size.x, viewport_size.y) * COLOR_WHEEL_RADIUS_RATIO
	_color_wheel_visible_colors.clear()

	for color_index in range(COLOR_NAMES.size()):
		var color_name := COLOR_NAMES[color_index]
		var icon := _color_wheel_icons[color_index]
		var glow := _color_wheel_glows[color_index]
		if color_name == current_color:
			icon.visible = false
			glow.visible = false
			continue
		_color_wheel_visible_colors.append(color_name)

	for ring_index in range(_color_wheel_visible_colors.size()):
		var color_name := _color_wheel_visible_colors[ring_index]
		var color_index := COLOR_NAMES.find(color_name)
		var angle := -PI * 0.5 + TAU * float(ring_index) / float(_color_wheel_visible_colors.size())
		var icon_position := _color_wheel_center + Vector2(cos(angle), sin(angle)) * ring_radius

		_color_wheel_icons[color_index].position = icon_position
		_color_wheel_icons[color_index].visible = true
		_color_wheel_glows[color_index].position = icon_position

	_color_wheel_center_icon.texture = _textures[_display_color()]["head"] as Texture2D
	_color_wheel_center_icon.position = _color_wheel_center

	if _color_wheel_open:
		_update_color_wheel_selection()


func _update_color_wheel_selection() -> void:
	var pointer_offset := get_viewport().get_mouse_position() - _color_wheel_center
	var selected_color := current_color

	if (
		pointer_offset.length() > COLOR_WHEEL_CENTER_DEAD_ZONE
		and not _color_wheel_visible_colors.is_empty()
	):
		var angle_from_top := fposmod(pointer_offset.angle() + PI * 0.5, TAU)
		var sector_angle := TAU / float(_color_wheel_visible_colors.size())
		var selected_index := floori(angle_from_top / sector_angle + 0.5)
		selected_index %= _color_wheel_visible_colors.size()
		selected_color = _color_wheel_visible_colors[selected_index]

	_color_wheel_selected_color = selected_color

	for color_index in range(COLOR_NAMES.size()):
		var is_selected := (
			COLOR_NAMES[color_index] == selected_color
			and selected_color != current_color
		)
		_color_wheel_glows[color_index].visible = is_selected
		var icon_scale := COLOR_WHEEL_ICON_SCALE * (1.25 if is_selected else 1.0)
		_color_wheel_icons[color_index].scale = Vector2.ONE * icon_scale
		_color_wheel_icons[color_index].modulate = (
			Color(1.35, 1.35, 1.35, 1.0) if is_selected else Color.WHITE
		)

	_color_wheel_center_icon.scale = Vector2.ONE * (
		COLOR_WHEEL_ICON_SCALE * (1.1 if selected_color == current_color else 1.0)
	)


func _open_color_wheel() -> void:
	if _color_wheel_open:
		return

	_color_wheel_open = true
	_color_wheel_previous_time_scale = Engine.time_scale
	Engine.time_scale = _color_wheel_previous_time_scale * COLOR_WHEEL_SLOW_MOTION
	_color_wheel_selected_color = current_color
	_color_wheel_layer.visible = true
	_layout_color_wheel()


func _close_color_wheel(apply_selection: bool) -> void:
	if not _color_wheel_open:
		return

	_update_color_wheel_selection()
	var selected_color := _color_wheel_selected_color
	_color_wheel_open = false
	_color_wheel_layer.visible = false
	Engine.time_scale = _color_wheel_previous_time_scale

	if apply_selection and not is_dead and selected_color != current_color:
		set_color(selected_color)


func _physics_process(delta: float) -> void:
	if _speed_boost_remaining > 0.0:
		_speed_boost_remaining = maxf(0.0, _speed_boost_remaining - delta)
		if _speed_boost_remaining == 0.0:
			move_speed = _speed_before_boost
	_dash_remaining = maxf(0.0, _dash_remaining - delta)
	_dash_cooldown_remaining = maxf(0.0, _dash_cooldown_remaining - delta)

	if is_dead:
		velocity = Vector2.ZERO
		return

	_update_move_direction(delta)
	var speed_multiplier := 3.0 if _dash_remaining > 0.0 else 1.0
	velocity = move_direction * move_speed * speed_multiplier
	head_pivot.global_rotation = move_direction.angle()

	move_and_slide()
	_record_path()
	_update_body_positions()
	_check_self_collision()


func _update_move_direction(delta: float) -> void:
	if _color_wheel_open:
		return

	var cursor_direction := get_global_mouse_position() - head_pivot.global_position
	if cursor_direction.is_zero_approx():
		return

	var turn_angle := move_direction.angle_to(cursor_direction.normalized())
	if is_zero_approx(turn_angle):
		return

	var safe_radius := maxf(min_turn_radius, 1.0)
	var max_angle_change := (move_speed / safe_radius) * delta
	move_direction = move_direction.rotated(
		clampf(turn_angle, -max_angle_change, max_angle_change)
	).normalized()


func _record_path() -> void:
	if path_history.is_empty():
		return

	var last_point: Vector2 = path_history[0]
	var distance := last_point.distance_to(global_position)
	if distance < history_step:
		return

	var direction := (global_position - last_point).normalized()
	var steps := int(distance / history_step)

	for i in range(1, steps + 1):
		var new_point := last_point + direction * history_step * float(i)
		path_history.push_front(new_point)

	var max_history_points := maxi(
		200,
		int(ceil(((body_parts.size() + 3) * segment_spacing + 64.0) / history_step))
	)

	while path_history.size() > max_history_points:
		path_history.pop_back()


func _get_position_at_distance(target_distance: float) -> Vector2:
	var remaining := target_distance

	for i in range(path_history.size() - 1):
		var newer: Vector2 = path_history[i]
		var older: Vector2 = path_history[i + 1]
		var segment_length := newer.distance_to(older)

		if segment_length <= 0.001:
			continue

		if remaining <= segment_length:
			var t := remaining / segment_length
			return newer.lerp(older, t)

		remaining -= segment_length

	return path_history.back()


func _update_body_positions() -> void:
	for i in range(body_parts.size()):
		var distance := segment_spacing * float(i + 1)
		body_parts[i].global_position = _get_position_at_distance(distance)

	var tail_distance := segment_spacing * float(body_parts.size() + 1)
	tail_pivot.global_position = _get_position_at_distance(tail_distance)

	var tail_front := _get_position_at_distance(maxf(0.0, tail_distance - 4.0))
	var tail_back := _get_position_at_distance(tail_distance + 4.0)
	var tail_direction := tail_front - tail_back

	if not tail_direction.is_zero_approx():
		tail_pivot.global_rotation = tail_direction.angle()


func _preload_all_textures() -> void:
	for c in TEXTURE_COLORS:
		var base := "res://Khoa/assets/worms/%s/%s_worm_" % [c, c]
		_textures[c] = {
			"head": load(base + "head.png") as Texture2D,
			"body": load(base + "body.png") as Texture2D,
			"tail": load(base + "tail.png") as Texture2D
		}


func set_color(color_name: String) -> void:
	var key := color_name.to_lower()
	if not COLOR_NAMES.has(key):
		push_warning("WormPlayer: Unknown color '%s'" % color_name)
		return

	current_color = key
	_update_appearance()
	color_changed.emit(current_color)


func set_immortal_visual(active: bool) -> void:
	if active and not immortal_visual_active:
		_collision_mask_before_immortality = collision_mask
		collision_mask = 0
	elif not active and immortal_visual_active:
		collision_mask = _collision_mask_before_immortality

	immortal_visual_active = active
	_update_appearance()


func apply_timed_speed_boost(duration: float, multiplier: float) -> void:
	if duration <= 0.0 or multiplier <= 0.0:
		return

	if _speed_boost_remaining <= 0.0:
		_speed_before_boost = move_speed

	_speed_boost_remaining = duration
	move_speed = _speed_before_boost * multiplier


func apply_permanent_speed_upgrade(multiplier: float) -> void:
	if multiplier > 1.0:
		move_speed *= multiplier
		if _speed_boost_remaining > 0.0:
			_speed_before_boost *= multiplier


func unlock_dash() -> void:
	dash_unlocked = true


func _try_dash() -> void:
	if dash_unlocked and _dash_cooldown_remaining <= 0.0:
		_dash_remaining = 0.2
		_dash_cooldown_remaining = 2.0


func _update_appearance() -> void:
	var tex_set: Dictionary = _textures[_display_color()]

	if head_sprite:
		head_sprite.texture = tex_set["head"]
	if tail_sprite:
		tail_sprite.texture = tex_set["tail"]

	for segment in body_parts:
		_apply_body_texture(segment)


func _display_color() -> String:
	return "rainbow" if immortal_visual_active else current_color


func cycle_next_color() -> void:
	var current_idx := COLOR_NAMES.find(current_color)
	var next_idx := (current_idx + 1) % COLOR_NAMES.size()
	set_color(COLOR_NAMES[next_idx])


func _apply_body_texture(segment: Node2D) -> void:
	var display_color := _display_color()
	if not _textures.has(display_color) or not is_instance_valid(segment):
		return

	var body_tex: Texture2D = _textures[display_color]["body"]
	if segment is Sprite2D:
		segment.texture = body_tex
	else:
		var spr := segment.find_child("*", true, false)
		if spr is Sprite2D:
			spr.texture = body_tex


func grow_worm(amount: int = 1) -> void:
	if amount <= 0:
		return

	for i in range(amount):
		var segment := BODY_SEGMENT_SCENE.instantiate() as Node2D
		if segment == null:
			push_error("Failed to instantiate WormSegment!")
			return

		_apply_body_texture(segment)
		body_container.add_child(segment)
		body_parts.append(segment)

	_update_body_positions()
	size_changed.emit(body_parts.size())


func _check_self_collision() -> void:
	if not self_collision_enabled or is_dead:
		return

	if body_parts.size() <= safe_segments:
		return

	var head_position: Vector2 = head_pivot.global_position

	for i in range(safe_segments, body_parts.size()):
		var segment: Node2D = body_parts[i]
		if not is_instance_valid(segment):
			continue

		var distance := head_position.distance_to(segment.global_position)
		if distance <= self_collision_distance:
			_handle_self_collision(i)
			return

	if is_instance_valid(tail_pivot):
		var tail_distance := head_position.distance_to(tail_pivot.global_position)
		if tail_distance <= self_collision_distance:
			_handle_self_collision(-1)


func _handle_self_collision(segment_index: int) -> void:
	if is_dead:
		return

	print("WORM SELF COLLISION!")
	print("Hit segment index: ", segment_index)
	self_collided.emit(segment_index)
	_die("self_collision")


func _unhandled_input(event: InputEvent) -> void:
	if is_dead:
		return

	if event is InputEventMouseMotion:
		if _color_wheel_open:
			_update_color_wheel_selection()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_open_color_wheel()
		else:
			_close_color_wheel(true)
		return

	if _color_wheel_open:
		return

	# Mouse inputs
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if cooldown_ui and not cooldown_ui.is_ready():
				return

			weapon_muzzle.call("shoot_forward")

			if cooldown_ui:
				cooldown_ui.start_cooldown(shoot_cooldown)

	# Phím 1 đến 7 để chọn trực tiếp màu
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: _try_dash()
			KEY_1: set_color("red")
			KEY_2: set_color("blue")
			KEY_3: set_color("green")
			KEY_4: set_color("yellow")
			KEY_5: set_color("orange")
			KEY_6: set_color("white")
			KEY_7: set_color("black")

func take_damage(
	amount: int = 0,
	instant_kill: bool = false,
	source: Node = null
) -> void:
	if is_dead:
		return

	# Ignore damage if the damage source is a bullet matching player color
	if is_instance_valid(source) and "bullet_color" in source:
		if source.bullet_color.to_lower() == current_color.to_lower():
			return

	if body_parts.is_empty():
		_die("bullet")
		return

	var segments_to_remove := body_parts.size() if instant_kill else mini(
		body_parts.size(),
		maxi(0, amount)
	)

	for i in range(segments_to_remove):
		var last_segment: Node2D = body_parts.pop_back()
		if is_instance_valid(last_segment):
			last_segment.queue_free()

	if segments_to_remove == 0:
		return

	_update_body_positions()
	size_changed.emit(body_parts.size())

	if body_parts.is_empty():
		_die("bullet")

func _die(reason: String) -> void:
	if is_dead:
		return

	_close_color_wheel(false)
	is_dead = true
	velocity = Vector2.ZERO
	print("WORM DIED: ", reason)
	died.emit(reason)
