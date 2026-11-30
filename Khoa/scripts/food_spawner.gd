extends Node2D

@export var food_scene: PackedScene
@export var worm: Node2D

@export_range(0, 200, 1) var max_food_count: int = 200
@export var respawn_delay: float = 2.0

@export var spawn_area_size: Vector2 = Vector2(1600, 900)

# khoảng cách tối thiểu
@export var min_distance_from_worm: float = 140.0
@export var min_distance_between_foods: float = 65.0
@export var max_spawn_attempts: int = 30

const SPAWN_ZONE_COLUMNS: int = 6
const SPAWN_ZONE_ROWS: int = 4

var rng := RandomNumberGenerator.new()
var active_foods: Array[Area2D] = []
var _spawn_area_center: Vector2 = Vector2.ZERO


func _ready() -> void:
	rng.randomize()

	if food_scene == null:
		push_error("FoodSpawner: Food Scene is not assigned!")
		return

	if worm == null:
		push_error("FoodSpawner: Worm reference is missing!")
		return

	if spawn_area_size.x <= 0.0 or spawn_area_size.y <= 0.0:
		push_error("FoodSpawner: Invalid spawn boundaries!")
		return

	max_food_count = clampi(max_food_count, 0, 200)
	_spawn_area_center = to_local(worm.global_position)

	for i in range(max_food_count):
		if not _spawn_food():
			push_warning("FoodSpawner: Could not spawn all initial foods.")
			break


func _process(_delta: float) -> void:
	if not is_instance_valid(worm):
		return

	_spawn_area_center = to_local(worm.global_position)
	_despawn_food_outside_area()


func _spawn_food() -> bool:
	var zone_counts: Array[int] = []
	var zone_count := SPAWN_ZONE_COLUMNS * SPAWN_ZONE_ROWS
	var max_zone_food_count := 0

	for initial_zone_index in range(zone_count):
		zone_counts.append(0)

	for food in active_foods:
		if not is_instance_valid(food):
			continue

		var food_zone_index := _get_spawn_zone_index(to_local(food.global_position))
		zone_counts[food_zone_index] += 1
		max_zone_food_count = maxi(max_zone_food_count, zone_counts[food_zone_index])

	for candidate_count in range(max_zone_food_count + 1):
		var zones: Array[int] = []
		for candidate_zone_index in range(zone_count):
			if zone_counts[candidate_zone_index] == candidate_count:
				zones.append(candidate_zone_index)
		zones.shuffle()

		for spawn_zone_index in zones:
			for attempt in range(max_spawn_attempts):
				var spawn_position := to_global(
					_get_random_position_in_zone(spawn_zone_index)
				)
				if not _is_valid_spawn_position(spawn_position):
					continue

				var food := food_scene.instantiate() as Area2D
				if food == null:
					push_error("FoodSpawner: Food scene root must be Area2D!")
					return false

				food.connect("eaten", _on_food_eaten)
				add_child(food)
				food.global_position = spawn_position
				active_foods.append(food)
				return true

	return false


func _get_spawn_zone_index(local_position: Vector2) -> int:
	var zone_size := Vector2(
		spawn_area_size.x / float(SPAWN_ZONE_COLUMNS),
		spawn_area_size.y / float(SPAWN_ZONE_ROWS)
	)
	var position_in_area := local_position - _spawn_area_center
	var half_area := spawn_area_size * 0.5
	var zone_x := clampi(
		int(floor((position_in_area.x + half_area.x) / zone_size.x)),
		0,
		SPAWN_ZONE_COLUMNS - 1
	)
	var zone_y := clampi(
		int(floor((position_in_area.y + half_area.y) / zone_size.y)),
		0,
		SPAWN_ZONE_ROWS - 1
	)
	return zone_y * SPAWN_ZONE_COLUMNS + zone_x


func _despawn_food_outside_area() -> void:
	var half_area := spawn_area_size * 0.5
	var despawned_count := 0

	for food_index in range(active_foods.size() - 1, -1, -1):
		var food := active_foods[food_index]
		if not is_instance_valid(food):
			active_foods.remove_at(food_index)
			continue

		var relative_position := to_local(food.global_position) - _spawn_area_center
		if absf(relative_position.x) <= half_area.x and absf(relative_position.y) <= half_area.y:
			continue

		active_foods.remove_at(food_index)
		food.queue_free()
		despawned_count += 1

	for i in range(despawned_count):
		_respawn_food()


func _get_random_position_in_zone(zone_index: int) -> Vector2:
	var zone_x := zone_index % SPAWN_ZONE_COLUMNS
	var zone_y := floori(float(zone_index) / float(SPAWN_ZONE_COLUMNS))
	var zone_size := Vector2(
		spawn_area_size.x / float(SPAWN_ZONE_COLUMNS),
		spawn_area_size.y / float(SPAWN_ZONE_ROWS)
	)
	var zone_origin := Vector2(
		_spawn_area_center.x - spawn_area_size.x * 0.5 + float(zone_x) * zone_size.x,
		_spawn_area_center.y - spawn_area_size.y * 0.5 + float(zone_y) * zone_size.y
	)
	return zone_origin + Vector2(
		rng.randf_range(0.0, zone_size.x),
		rng.randf_range(0.0, zone_size.y)
	)


func _is_valid_spawn_position(candidate_position: Vector2) -> bool:

	# food không được spawn gần đầu giun
	if is_instance_valid(worm):
		if candidate_position.distance_to(worm.global_position) < min_distance_from_worm:
			return false

	# các food không được spawn gần nhau
	for food in active_foods:
		if not is_instance_valid(food):
			continue

		if candidate_position.distance_to(food.global_position) < min_distance_between_foods:
			return false

	return true


func _on_food_eaten(food: Area2D) -> void:

	active_foods.erase(food)

	print("Food consumed. Remaining: ", active_foods.size())

	_respawn_food()


func _respawn_food() -> void:

	await get_tree().create_timer(respawn_delay).timeout

	if not is_inside_tree():
		return

	if not _spawn_food():
		push_warning("FoodSpawner: Failed to respawn Food.")
