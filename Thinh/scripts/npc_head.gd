extends CharacterBody2D

const C = preload("res://Thinh/scripts/npc_components.gd")
const PerceptionSys = preload("res://Thinh/scripts/npc_perception_sys.gd")
const MotionSys = preload("res://Thinh/scripts/npc_motion_sys.gd")
const CombatSys = preload("res://Thinh/scripts/npc_combat_sys.gd")

@onready var sound: AudioStreamPlayer2D = get_node_or_null("AudioStreamPlayer2D")
@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")

@export var shoot_interval_min := 1.8
@export var shoot_interval_max := 3.5
@export var shoot_range := 600.0
@export var one_shot_chance := 0.01
@export var min_body_parts := 6
@export var max_body_parts := 30
@export var player_head: CharacterBody2D = null
@export var base_speed := 170.0
@export var boost_speed := 260.0
@export var turn_speed := 5.0
@export var lead_distance := 130.0
@export var attack_range := 320.0
@export var avoid_distance := 90.0
@export_flags_2d_physics var danger_mask := 1

var ai_tier: int = C.AITier.DUMB
var entity_id := -1
var ecs_world: Node = null

var motion := C.MotionComp.new()
var ai := C.AIComp.new()
var body := C.BodyComp.new()
var weapon := C.WeaponComp.new()
var health := C.HealthComp.new()

var _tier_ready := false
var _ecs_managed := false
var _base_modulate := Color.WHITE
var _base_scale := Vector2.ONE

func _ready() -> void:
	add_to_group("npc_head")
	set_physics_process(true)
	if is_instance_valid(sprite):
		_base_modulate = sprite.modulate
		_base_scale = sprite.scale
	if not _tier_ready:
		set_ai_tier(ai_tier)

	_find_player()
	PerceptionSys.setup_eat_area(self)
	_spawn_initial_parts()
	restore_tier_visual()
	motion.pos = global_position
	motion.rot = rotation
	motion.desired_angle = rotation

	if not _ecs_managed:
		var spawner := get_tree().root.find_child("NpcSpawner", true, false)
		if is_instance_valid(spawner) and spawner.has_method("register_external_npc"):
			spawner.register_external_npc(self)

func _physics_process(delta: float) -> void:
	if _ecs_managed or health.is_dead:
		return
	_find_player()
	if not is_instance_valid(player_head):
		return
	var to_player := player_head.global_position - global_position
	rotation = rotate_toward(rotation, to_player.angle(), ai.turn_speed * delta)
	velocity = Vector2.RIGHT.rotated(rotation) * ai.base_speed
	move_and_slide()
	MotionSys.record_trail(self, global_position, rotation)
	MotionSys.sync_body_parts(self)

func bind_ecs(world: Node, assigned_id: int) -> void:
	ecs_world = world
	entity_id = assigned_id
	_ecs_managed = true

func set_ai_tier(tier: int) -> void:
	ai_tier = clampi(tier, C.AITier.DUMB, C.AITier.SMART)
	_tier_ready = true
	C.apply_tier(self, ai_tier)
	if is_inside_tree():
		restore_tier_visual()
		var deficit := min_body_parts - body.parts.size()
		if deficit > 0:
			grow(deficit)

func grow(amount: int = 1) -> void:
	if health.is_dead or amount <= 0:
		return
	for _i in range(amount):
		MotionSys.add_segment(self, C.BODY_SCENE, 1 if body.parts.size() > 0 else 0)
	MotionSys.sync_body_parts(self)

func grow_worm(amount: int = 1) -> void:
	grow.call_deferred(amount)

func take_damage(amount: int, instant_kill: bool = false, source: Node = null) -> void:
	if health.is_dead or source == self:
		return
	if _ecs_managed and is_instance_valid(ecs_world) and ecs_world.has_method("apply_npc_damage"):
		ecs_world.apply_npc_damage(entity_id, amount, instant_kill)
		return
	CombatSys.apply_damage(self, amount, instant_kill)

func remove_parts(count: int) -> void:
	MotionSys.remove_parts(self, count)

func die() -> void:
	if health.is_dead:
		return
	health.is_dead = true
	if _ecs_managed and is_instance_valid(ecs_world) and ecs_world.has_method("unregister_entity"):
		ecs_world.unregister_entity(entity_id)
	for part in body.parts:
		if is_instance_valid(part):
			part.queue_free()
	body.parts.clear()
	queue_free()

func play_hit_sound() -> void:
	if is_instance_valid(sound):
		sound.play()

func flash_hit(tint := Color(2.0, 1.8, 0.6, 1.0)) -> void:
	health.flash_timer = 0.12
	if is_instance_valid(sprite):
		sprite.modulate = tint

func restore_tier_visual() -> void:
	if not is_instance_valid(sprite):
		return
	var cfg: Dictionary = C.TIER_CFG[ai_tier]
	sprite.scale = _base_scale * cfg.vis_s
	sprite.modulate = _base_modulate * cfg.vis_c

func spawn_bullet(scene_idx: int, pos: Vector2, angle: float, spd: float, life: float, fatal: bool) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var b := C.BULLET_SCENES[scene_idx].instantiate()
	b.set("is_one_shot", fatal)
	b.set("speed", spd)
	b.set("max_lifetime", life)
	b.global_position = pos
	b.global_rotation = angle
	root.add_child(b)

func _spawn_initial_parts() -> void:
	body.scale_y = 0.85
	MotionSys.add_segment(self, C.TAIL_SCENE, 0)
	for _i in range(maxi(1, randi_range(min_body_parts, max_body_parts) - 1)):
		MotionSys.add_segment(self, C.BODY_SCENE, body.parts.size())
	MotionSys.reset_trail(self, global_position, rotation)
	MotionSys.sync_body_parts(self)

func _find_player() -> void:
	if not is_instance_valid(player_head):
		var found := get_tree().root.find_child("WormPlayer", true, false)
		if found is CharacterBody2D:
			player_head = found
