extends Area2D

var direction: Vector2 = Vector2.RIGHT
var bullet_speed: float = 500.0
var bullet_damage: int = 1
var bullet_instakill: bool = false
var shooter: Node = null

@export_range(0.0, 60.0, 0.1) var npc_stun_duration: float = 1.0

var lifetime_remaining: float = 2.5
var has_hit: bool = false


func setup(
	shoot_direction: Vector2,
	speed: float,
	damage: int,
	instakill: bool,
	actor: Node,
	projectile_lifetime: float
) -> void:
	direction = shoot_direction.normalized()
	bullet_speed = speed
	bullet_damage = maxi(0, damage)
	bullet_instakill = instakill
	shooter = actor
	lifetime_remaining = projectile_lifetime


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1

	monitoring = true
	monitorable = false

	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)

	queue_redraw()


func _physics_process(delta: float) -> void:
	if has_hit:
		return

	global_position += direction * bullet_speed * delta

	lifetime_remaining -= delta

	if lifetime_remaining <= 0.0:
		queue_free()


func _draw() -> void:
	var points := PackedVector2Array([
		Vector2(5, 0),
		Vector2(0, 3),
		Vector2(-5, 0),
		Vector2(0, -3)
	])

	draw_colored_polygon(points, Color("#FFE082"))


func _on_body_entered(body: Node2D) -> void:
	_apply_damage(body)


func _on_area_entered(area: Area2D) -> void:
	if area.name == "Shield" and area.get_parent() == shooter:
		return

	_apply_damage(area)


func _apply_damage(hit_object: Node) -> void:
	if has_hit:
		return

	var target := _find_damageable(hit_object)

	if target == null:
		return

	if target == shooter and target.is_in_group("Player"):
		return

	has_hit = true

	target.call(
		"take_damage",
		bullet_damage,
		bullet_instakill,
		shooter
	)

	if is_instance_valid(target) and not target.is_queued_for_deletion():
		_stun_npc(target)

	print("Projectile hit: ", target.name)
	queue_free()


func _stun_npc(target: Node) -> void:
	if npc_stun_duration <= 0.0 or not target.has_method("set_ai_tier"):
		return

	var stun_timer := target.get_node_or_null("KhoaBulletStunTimer") as Timer
	if stun_timer == null:
		stun_timer = Timer.new()
		stun_timer.name = "KhoaBulletStunTimer"
		stun_timer.one_shot = true
		var resume_physics := target.is_physics_processing()
		stun_timer.timeout.connect(
			Callable(target, "set_physics_process").bind(resume_physics)
		)
		target.add_child(stun_timer)

	target.set_physics_process(false)
	stun_timer.start(npc_stun_duration)


func _find_damageable(start_node: Node) -> Node:
	var current: Node = start_node

	while current != null:
		if current.has_method("take_damage"):
			return current

		current = current.get_parent()

	return null
