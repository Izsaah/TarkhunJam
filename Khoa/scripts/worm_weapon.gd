extends Marker2D

signal ammo_changed(current_ammo: int)

@export var bullet_scene: PackedScene

@export var bullet_damage: int = 1
@export var bullet_count: int = 20
@export var bullet_speed: float = 500.0

@export var bullet_instakill: bool = false

@export var fire_interval: float = 0.25
@export var projectile_lifetime: float = 2.5

@export var actor_path: NodePath = NodePath("../..")

var spread_shot_count: int = 1
var sniper_multiplier: float = 1.0
var critical_chance: float = 0.0
var instant_kill_chance: float = 0.0
var actor: Node = null
var cooldown_remaining: float = 0.0

@onready var shoot_sound=$AudioStreamPlayer2D
func _ready() -> void:
	actor = get_node_or_null(actor_path)

	if bullet_scene == null:
		push_error("WormWeapon: Bullet Scene is missing!")

	if actor == null:
		push_error("WormWeapon: Actor reference is missing!")
	

func _process(delta: float) -> void:
	cooldown_remaining = maxf(
		0.0,
		cooldown_remaining - delta
	)


func shoot_towards(target_position: Vector2) -> bool:

	if bullet_scene == null:
		return false

	if not is_instance_valid(actor):
		return false

	if bullet_count <= 0:
		print("Out of ammunition!")
		return false

	if cooldown_remaining > 0.0:
		return false

	var direction := global_position.direction_to(
		target_position
	)

	if direction.is_zero_approx():
		return false

	var scene_root := get_tree().current_scene

	if scene_root == null:
		return false

	var projectiles: Array[Area2D] = []
	for i in range(spread_shot_count):
		var projectile := bullet_scene.instantiate() as Area2D
		if projectile == null:
			for created_projectile in projectiles:
				created_projectile.free()
			push_error("WormWeapon: Invalid Bullet Scene!")
			return false
		projectiles.append(projectile)

	for i in range(projectiles.size()):
		var spread_step := float(i) - float(projectiles.size() - 1) / 2.0
		var shot_direction := direction.rotated(deg_to_rad(12.0 * spread_step))
		var shot_damage := bullet_damage
		if randf() < critical_chance:
			shot_damage *= 2
		var instant_kill := bullet_instakill or randf() < instant_kill_chance

		projectiles[i].call(
			"setup",
			shot_direction,
			bullet_speed * sniper_multiplier,
			shot_damage,
			instant_kill,
			actor,
			projectile_lifetime * sniper_multiplier
		)
		scene_root.add_child(projectiles[i])
		projectiles[i].global_position = global_position

	bullet_count -= 1
	ammo_changed.emit(bullet_count)

	cooldown_remaining = fire_interval

	print("Ammo remaining: ", bullet_count)
	shoot_sound.play()
	return true


func set_insta_kill_enabled(enabled: bool) -> void:
	bullet_instakill = enabled

	print("Insta Kill: ", bullet_instakill)


func add_ammo(amount: int) -> void:
	if amount <= 0:
		return

	bullet_count += amount
	ammo_changed.emit(bullet_count)


func upgrade_spread_shot() -> void:
	spread_shot_count = mini(spread_shot_count + 2, 9)


func upgrade_sniper() -> void:
	sniper_multiplier *= 1.5


func upgrade_critical_chance() -> void:
	critical_chance = minf(1.0, critical_chance + 0.2)


func upgrade_one_shot_chance() -> void:
	instant_kill_chance = minf(0.9, instant_kill_chance + 0.1)
