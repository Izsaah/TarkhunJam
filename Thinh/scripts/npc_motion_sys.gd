class_name NpcMotionSys
extends RefCounted

const C = preload("res://Thinh/scripts/npc_components.gd")


static func relocate_stragglers(active: Array, intel: C.PlayerIntel, spawn_area_size: Vector2, get_safe_pos: Callable) -> void:
	if not intel.valid:
		return
	var leash_sq := pow(maxf(2100.0, spawn_area_size.length() * 1.9), 2.0)
	for npc in active:
		if not is_instance_valid(npc) or npc.global_position.distance_squared_to(intel.pos) <= leash_sq:
			continue
		var new_pos: Vector2 = get_safe_pos.call(npc.ai.tier == C.AITier.SMART)
		var new_rot := (intel.pos - new_pos).angle()
		npc.global_position = new_pos
		npc.rotation = new_rot
		npc.motion.pos = new_pos
		npc.motion.rot = new_rot
		npc.motion.desired_angle = new_rot
		npc.body.reset_trail_next = true


static func update_movement(delta: float, active: Array) -> void:
	for npc in active:
		if not is_instance_valid(npc) or npc.health.is_dead:
			continue
		var m: C.MotionComp = npc.motion
		var ai: C.AIComp = npc.ai
		var h: C.HealthComp = npc.health
		m.dash_timer = maxf(0.0, m.dash_timer - delta)
		m.dash_cooldown = maxf(0.0, m.dash_cooldown - delta)

		var stunned: bool = not npc.is_physics_processing()
		if stunned:
			if not h.was_stunned:
				h.was_stunned = true
				h.stun_elapsed = 0.0
			h.stun_elapsed += delta
			if h.stun_immune_cd <= 0.0:
				if ai.tier != C.AITier.SMART:
					npc.velocity = Vector2.ZERO
					m.vel = Vector2.ZERO
					continue
				if h.stun_elapsed < h.stun_cap:
					npc.velocity = Vector2.RIGHT.rotated(npc.rotation) * (m.desired_speed * 0.22)
					npc.move_and_slide()
					m.pos = npc.global_position
					continue
		elif h.was_stunned:
			h.was_stunned = false
			h.stun_elapsed = 0.0
			if ai.tier == C.AITier.SMART:
				h.stun_immune_cd = 1.6

		if ai.dash_enabled and m.trigger_dash and m.dash_cooldown <= 0.0:
			m.dash_timer = 0.22
			m.dash_cooldown = 2.4
		m.trigger_dash = false

		var spd := m.desired_speed
		if stunned and ai.tier == C.AITier.SMART and h.stun_immune_cd <= 0.0:
			spd *= 0.68
		elif m.dash_timer > 0.0:
			spd *= 2.05

		var turn := maxf(ai.turn_speed, spd / maxf(ai.min_turn_radius, 18.0))
		npc.rotation = rotate_toward(npc.rotation, m.desired_angle, turn * delta)
		npc.velocity = Vector2.RIGHT.rotated(npc.rotation) * spd
		npc.move_and_slide()

		m.pos = npc.global_position
		m.rot = npc.rotation
		m.vel = npc.velocity


static func update_trails(active: Array) -> void:
	for npc in active:
		if is_instance_valid(npc) and not npc.health.is_dead:
			record_trail(npc, npc.motion.pos, npc.motion.rot)
			sync_body_parts(npc)


static func reset_trail(npc, head_pos: Vector2, head_rot: float) -> void:
	var b: C.BodyComp = npc.body
	b.trail.clear()
	var back := -Vector2.RIGHT.rotated(head_rot)
	for i in range(_max_trail_points(b)):
		b.trail.append(head_pos + back * (float(i) * C.HISTORY_STEP))
	b.reset_trail_next = false


static func record_trail(npc, head_pos: Vector2, head_rot: float) -> void:
	var b: C.BodyComp = npc.body
	if b.trail.is_empty() or b.reset_trail_next:
		reset_trail(npc, head_pos, head_rot)
		return
	var dist := b.trail[0].distance_to(head_pos)
	if dist < C.HISTORY_STEP:
		return
	if dist > 400.0:
		reset_trail(npc, head_pos, head_rot)
		return
	var dir := (head_pos - b.trail[0]) / dist
	for _i in range(mini(48, int(dist / C.HISTORY_STEP))):
		b.trail.push_front(b.trail[0] + dir * C.HISTORY_STEP)
	var max_pts := _max_trail_points(b)
	while b.trail.size() > max_pts:
		b.trail.pop_back()


static func sync_body_parts(npc) -> void:
	var parts: Array[Node2D] = npc.body.parts
	var trail: Array[Vector2] = npc.body.trail
	if parts.is_empty() or trail.is_empty():
		return
	var seg_idx := parts.size() - 1
	var target_dist := C.SEGMENT_SPACING
	var accum := 0.0
	var t_idx := 0
	var last_rot: float = npc.rotation

	while seg_idx >= 0 and t_idx < trail.size() - 1:
		var seg_vec := trail[t_idx] - trail[t_idx + 1]
		var seg_len := seg_vec.length()
		if seg_len <= 0.001:
			t_idx += 1
			continue
		last_rot = seg_vec.angle()
		while seg_idx >= 0 and accum + seg_len >= target_dist:
			var part := parts[seg_idx]
			if is_instance_valid(part):
				part.global_position = trail[t_idx].lerp(trail[t_idx + 1], (target_dist - accum) / seg_len)
				part.global_rotation = last_rot
			seg_idx -= 1
			target_dist += C.SEGMENT_SPACING
		accum += seg_len
		t_idx += 1

	var tail_pos := trail[-1]
	while seg_idx >= 0:
		if is_instance_valid(parts[seg_idx]):
			parts[seg_idx].global_position = tail_pos
			parts[seg_idx].global_rotation = last_rot
		seg_idx -= 1


static func add_segment(npc, scene: PackedScene, insert_idx: int) -> void:
	var seg := scene.instantiate() as Node2D
	if seg == null:
		return
	seg.top_level = true
	seg.visible = true
	seg.add_to_group("npc_body")
	npc.add_child(seg)
	npc.body.parts.insert(insert_idx, seg)
	seg.scale = Vector2(npc.body.thickness, npc.body.scale_y * npc.body.thickness)
	npc.body.scale_y = minf(npc.body.scale_y + 0.01, 1.0)


static func remove_parts(npc, count: int) -> void:
	for _i in range(count):
		if npc.body.parts.size() <= 1:
			npc.die()
			return
		var part: Node2D = npc.body.parts.pop_at(1)
		if is_instance_valid(part):
			part.queue_free()


static func _max_trail_points(b: C.BodyComp) -> int:
	return maxi(48, int(ceil(((b.parts.size() + 4) * C.SEGMENT_SPACING + 64.0) / C.HISTORY_STEP)))
