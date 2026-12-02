class_name NpcPerceptionSys
extends RefCounted

const C = preload("res://Thinh/scripts/npc_components.gd")


static func update(delta: float, head: Node2D, scene_root: Node, intel: C.PlayerIntel) -> void:
	if not is_instance_valid(head):
		intel.valid = false
		return

	intel.valid = true
	intel.is_dead = bool(head.get("is_dead")) if "is_dead" in head else false
	intel.pos = head.global_position

	if not intel.ready or delta <= 0.0001:
		intel.last_pos = intel.pos
		intel.vel = Vector2.ZERO
		intel.accel = Vector2.ZERO
		intel.ready = true
	else:
		var step := intel.pos - intel.last_pos
		if step.length() > 350.0:
			step = Vector2.ZERO
		var prev := intel.vel
		intel.vel = prev.lerp(step / delta, clampf(delta * 10.0, 0.0, 1.0))
		intel.accel = (intel.vel - prev) / delta
		intel.last_pos = intel.pos

	var declared_spd := float(head.get("move_speed")) if "move_speed" in head else 140.0
	intel.speed = maxf(declared_spd, intel.vel.length())
	if intel.vel.length_squared() > 16.0:
		intel.heading = intel.vel.normalized()
	else:
		var hp := head.get_node_or_null("HeadPivot") as Node2D
		intel.heading = Vector2.RIGHT.rotated(hp.global_rotation if hp else head.global_rotation)

	intel.immortal = bool(head.get("immortal_visual_active")) if "immortal_visual_active" in head else false
	intel.color = str(head.get("current_color")).to_lower() if "current_color" in head else "red"

	var segs := PackedVector2Array()
	if "body_parts" in head:
		for p in head.get("body_parts"):
			if is_instance_valid(p):
				segs.append((p as Node2D).global_position)
	intel.body_positions = segs

	var tail := head.get("tail_pivot") as Node2D if "tail_pivot" in head else null
	intel.has_tail = is_instance_valid(tail)
	if intel.has_tail:
		intel.tail_pos = tail.global_position

	var w := head.get_node_or_null("HeadPivot/WeaponMuzzle")
	var spread := int(w.get("spread_shot_count")) if (is_instance_valid(w) and "spread_shot_count" in w) else 1
	var sniper := float(w.get("sniper_multiplier")) if (is_instance_valid(w) and "sniper_multiplier" in w) else 1.0
	var crit := float(w.get("critical_chance")) if (is_instance_valid(w) and "critical_chance" in w) else 0.0
	var oneshot := float(w.get("instant_kill_chance")) if (is_instance_valid(w) and "instant_kill_chance" in w) else 0.0
	var has_dash := bool(head.get("dash_unlocked")) if "dash_unlocked" in head else false
	intel.threat = (
		clampf((intel.speed - 140.0) / 340.0, 0.0, 2.0)
		+ float(spread - 1) * 0.14
		+ (sniper - 1.0) * 0.25
		+ crit * 0.45
		+ oneshot * 0.65
		+ (0.25 if has_dash else 0.0)
	)

	intel.bullets.clear()
	if is_instance_valid(scene_root):
		for child in scene_root.get_children():
			if child is Area2D and "bullet_speed" in child and "direction" in child and "shooter" in child:
				if child.get("has_hit") == true or child.get("shooter") != head:
					continue
				var dir := Vector2(child.get("direction")).normalized()
				if not dir.is_zero_approx():
					intel.bullets.append({
						"pos": (child as Node2D).global_position,
						"dir": dir,
						"speed": maxf(100.0, float(child.get("bullet_speed")))
					})


static func resolve_player_head(assigned_head: Node2D, tree_root: Window) -> Node2D:
	if is_instance_valid(assigned_head):
		var inner := assigned_head.get_node_or_null("%Head") as Node2D
		return inner if is_instance_valid(inner) else assigned_head
	if not is_instance_valid(tree_root):
		return null
	var found := tree_root.find_child("WormPlayer", true, false)
	if is_instance_valid(found):
		var inner := found.get_node_or_null("%Head") as Node2D
		return inner if is_instance_valid(inner) else (found as Node2D)
	return null


static func setup_eat_area(npc: CharacterBody2D) -> void:
	var area := Area2D.new()
	area.name = "EatDetector"
	area.collision_layer = 0
	area.collision_mask = 2
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 16.0
	shape.shape = circle
	area.add_child(shape)
	npc.add_child(area)
	area.area_entered.connect(_on_food_touched.bind(npc))


static func _on_food_touched(area: Area2D, npc: Variant) -> void:
	if not is_instance_valid(npc) or not is_instance_valid(area):
		return
	var h: C.HealthComp = npc.get("health")
	if h == null or h.is_dead or area.has_signal("eaten") or "consumed" in area:
		return
	if area.collision_layer & 2 or "food" in area.name.to_lower():
		npc.call("grow_worm", 1)
		if area.has_method("consume"):
			area.consume()
		elif area.has_method("collect"):
			area.collect()
		else:
			area.queue_free()
