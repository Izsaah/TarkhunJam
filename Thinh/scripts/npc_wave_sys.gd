class_name NpcWaveSys
extends RefCounted

const C = preload("res://Thinh/scripts/npc_components.gd")


static func register_entity(world: Node, npc: CharacterBody2D, nodes: Dictionary, active: Array, eid: int) -> void:
	npc.call("bind_ecs", world, eid)
	var ai: C.AIComp = npc.get("ai")
	ai.flank_side = -1.0 if (eid % 2 == 0) else 1.0
	ai.slot = eid
	nodes[eid] = npc
	active.append(npc)


static func unregister_entity(nodes: Dictionary, active: Array, eid: int) -> void:
	if not nodes.has(eid):
		return
	var raw: Variant = nodes[eid]
	nodes.erase(eid)
	if is_instance_valid(raw):
		active.erase(raw)
	else:
		for i in range(active.size() - 1, -1, -1):
			if not is_instance_valid(active[i]):
				active.remove_at(i)


static func get_safe_spawn_pos(center: Vector2, intel: C.PlayerIntel, min_dist: float, area_size: Vector2, bias_fwd: bool) -> Vector2:
	var min_rad := maxf(240.0, min_dist)
	var max_rad := maxf(min_rad + 280.0, area_size.length() * 0.52)
	var heading_angle := intel.heading.angle() if intel.valid else 0.0
	var candidate := center + Vector2.RIGHT.rotated(randf_range(0.0, TAU)) * min_rad

	for attempt in range(20):
		var angle := heading_angle + randf_range(-1.35, 1.35) if (bias_fwd and attempt < 12 and intel.valid) else randf_range(0.0, TAU)
		candidate = center + Vector2(cos(angle), sin(angle)) * randf_range(min_rad, max_rad)
		if _is_clear_of_player(candidate, min_rad, intel):
			return candidate
	return candidate


static func _is_clear_of_player(pos: Vector2, min_rad: float, intel: C.PlayerIntel) -> bool:
	if intel.valid and pos.distance_to(intel.pos) < min_rad * 0.85:
		return false
	for seg in intel.body_positions:
		if pos.distance_to(seg) < 160.0:
			return false
	return not (intel.has_tail and pos.distance_to(intel.tail_pos) < 160.0)


static func is_smart_wave(wave_idx: int, total_waves: int, smart_start: float) -> bool:
	return float(wave_idx) / float(total_waves) >= smart_start or wave_idx >= total_waves - 1


static func should_advance_wave(next_idx: int, total_waves: int, smart_start: float, time_left: float, smart_limit: float, elapsed: float, interval: float) -> bool:
	if is_smart_wave(next_idx, total_waves, smart_start):
		return time_left < smart_limit and (elapsed >= interval or next_idx == total_waves - 1)
	return elapsed >= interval


static func resolve_wave_tier(wave_idx: int, total_waves: int, time_left: float, smart_limit: float, normal_start: float, smart_start: float) -> int:
	if time_left < smart_limit and is_smart_wave(wave_idx, total_waves, smart_start):
		return C.AITier.SMART
	return C.AITier.NORMAL if float(wave_idx) / float(total_waves) >= normal_start else C.AITier.DUMB


static func calc_wave_count(wave_idx: int, total_waves: int, total_npcs: int, spawned: int) -> int:
	if spawned >= total_npcs:
		return 0
	if wave_idx >= total_waves - 1:
		return total_npcs - spawned
	var weight_sum := float(total_waves * (total_waves + 1)) / 2.0
	return clampi(int(round(float(total_npcs) * (float(wave_idx + 1) / weight_sum))), 0, total_npcs - spawned)


static func calc_filler_count(total_npcs: int, spawned: int) -> int:
	return maxi(0, mini(5, total_npcs - spawned - 12))


static func kill_player(killer: Node, head: Variant) -> void:
	if not is_instance_valid(head):
		return
	if head.has_method("take_damage"):
		head.take_damage(0, true, killer)
	elif head.has_method("die"):
		head.die()
	else:
		head.queue_free()
