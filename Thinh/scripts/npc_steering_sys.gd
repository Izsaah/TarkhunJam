class_name NpcSteeringSys
extends RefCounted

const C = preload("res://Thinh/scripts/npc_components.gd")

const STEER_COUNT := 12
const RAY_ANGLES: Array[float] = [-1.0, -0.45, 0.0, 0.45, 1.0]

static var _steer_dirs: Array[Vector2] = []


static func _get_dirs() -> Array[Vector2]:
	if _steer_dirs.is_empty():
		for i in range(STEER_COUNT):
			var a := TAU * float(i) / float(STEER_COUNT)
			_steer_dirs.append(Vector2(cos(a), sin(a)))
	return _steer_dirs


static func update_pack_tactics(active: Array, intel: C.PlayerIntel) -> void:
	var smarts: Array = []
	for npc in active:
		if is_instance_valid(npc) and not npc.health.is_dead and npc.ai.tier == C.AITier.SMART:
			smarts.append(npc)
	if smarts.is_empty():
		return

	smarts.sort_custom(func(a, b) -> bool:
		return a.motion.pos.distance_squared_to(intel.pos) < b.motion.pos.distance_squared_to(intel.pos)
	)

	for rank in range(smarts.size()):
		var ai: C.AIComp = smarts[rank].ai
		if intel.immortal:
			ai.state = C.AIState.EVADE
		elif rank <= 1 and (rank == 0 or smarts.size() >= 5):
			ai.state = C.AIState.INTERCEPT
		elif rank <= 4:
			ai.state = C.AIState.FLANK
			ai.flank_side = -1.0 if (rank % 2 == 0) else 1.0
		else:
			ai.state = C.AIState.ENCIRCLE
			ai.slot = rank


static func update_steering(active: Array, intel: C.PlayerIntel, space: PhysicsDirectSpaceState2D, tick: int) -> void:
	var crowd_stagger := active.size() > 28
	for npc in active:
		if not is_instance_valid(npc) or npc.health.is_dead:
			continue
		if npc.ai.tier != C.AITier.SMART and crowd_stagger and (tick + npc.entity_id) % 2 != 0:
			continue
		if npc.ai.tier == C.AITier.DUMB:
			_steer_dumb(npc, intel, space)
		else:
			_steer_tactical(npc, active, intel, space, tick)


static func _steer_dumb(npc, intel: C.PlayerIntel, space: PhysicsDirectSpaceState2D) -> void:
	var m: C.MotionComp = npc.motion
	var ai: C.AIComp = npc.ai
	var wall_hits := _cast_wall_rays(npc, m.pos, m.rot, ai.avoid_dist, space)
	if not wall_hits.is_empty():
		var away := Vector2.ZERO
		for hit in wall_hits:
			away -= (hit.dir as Vector2) * float(hit.weight)
		if not away.is_zero_approx():
			m.desired_angle = away.angle()
			m.desired_speed = ai.base_speed
			return

	var to_target := (intel.pos + intel.heading * ai.lead_dist) - m.pos
	if not to_target.is_zero_approx():
		m.desired_angle = to_target.angle()
	var dist := to_target.length()
	m.desired_speed = ai.boost_speed if (dist < ai.attack_range and dist > 40.0) else ai.base_speed


static func _steer_tactical(npc, active: Array, intel: C.PlayerIntel, space: PhysicsDirectSpaceState2D, tick: int) -> void:
	var m: C.MotionComp = npc.motion
	var ai: C.AIComp = npc.ai
	var is_smart: bool = ai.tier == C.AITier.SMART
	var base_spd := clampf(maxf(ai.base_speed, intel.speed * ai.speed_scale + (intel.threat * 32.0 if is_smart else 0.0)), ai.base_speed, 4000.0 if is_smart else 750.0)
	var boost_spd := clampf(maxf(ai.boost_speed, intel.speed * (1.32 if is_smart else 0.72) + (intel.threat * 48.0 if is_smart else 0.0)), ai.boost_speed, 4800.0 if is_smart else 920.0)

	var dist := m.pos.distance_to(intel.pos)
	var target := _get_tactical_target(m.pos, ai, intel, boost_spd, dist, tick)
	var fwd := Vector2.RIGHT.rotated(m.rot)
	var seek := (target - m.pos).normalized() if target.distance_squared_to(m.pos) > 4.0 else fwd

	var look_dist := clampf(boost_spd * 0.27, 85.0, 200.0)
	var seg_rad_sq := pow(look_dist + ai.body_avoid_rad, 2.0)
	var nearby_segs: Array[Vector2] = []
	for seg in intel.body_positions:
		if m.pos.distance_squared_to(seg) <= seg_rad_sq:
			nearby_segs.append(seg)
	if intel.has_tail and m.pos.distance_squared_to(intel.tail_pos) <= seg_rad_sq:
		nearby_segs.append(intel.tail_pos)

	var nearby_allies: Array[Vector2] = []
	for other in active:
		if other != npc and is_instance_valid(other) and m.pos.distance_squared_to(other.motion.pos) < 6400.0:
			nearby_allies.append(other.motion.pos)

	var bullet_evade := Vector2.ZERO
	var wants_dash := false
	var dodge_rad_sq := ai.bullet_dodge_rad * ai.bullet_dodge_rad
	for b in intel.bullets:
		var to_npc := m.pos - (b.pos as Vector2)
		if to_npc.length_squared() > dodge_rad_sq:
			continue
		var b_dir := b.dir as Vector2
		var fwd_proj := to_npc.dot(b_dir)
		if fwd_proj < -10.0 or fwd_proj > ai.bullet_dodge_rad:
			continue
		var perp := to_npc - b_dir * fwd_proj
		var p_dist := perp.length()
		var tti := fwd_proj / float(b.speed)
		if p_dist < 54.0 and tti <= 0.55:
			var side := (perp / p_dist) if p_dist > 2.0 else (b_dir.orthogonal() * ai.flank_side)
			bullet_evade += side * (2.0 - p_dist / 54.0)
			if tti < 0.24 and ai.dash_enabled:
				wants_dash = true

	var wall_hits := _cast_wall_rays(npc, m.pos, m.rot, ai.avoid_dist, space)
	var best_dir := seek
	var best_score := -99999.0
	for d in _get_dirs():
		var score := d.dot(seek) * 1.4 + d.dot(fwd) * 0.22
		for hit in wall_hits:
			var align := d.dot(hit.dir as Vector2)
			if align > 0.15:
				score -= float(hit.weight) * align * 3.6
		for seg in nearby_segs:
			var to_seg := seg - m.pos
			var proj := clampf(to_seg.dot(d), 0.0, look_dist)
			var clear := (to_seg - d * proj).length()
			if clear < 46.0:
				score -= (1.0 - clear / 46.0) * (1.0 - proj / (look_dist + 40.0)) * ai.body_avoid_weight * 2.2
		if intel.immortal and dist > 1.0 and dist < 280.0:
			score += d.dot((m.pos - intel.pos) / dist) * (1.0 - dist / 280.0) * 4.5
		if not bullet_evade.is_zero_approx():
			score += d.dot(bullet_evade.normalized()) * ai.bullet_dodge_weight * minf(2.0, bullet_evade.length())
		for ally_pos in nearby_allies:
			var to_ally := ally_pos - m.pos
			var d_ally := to_ally.length()
			if d_ally > 0.5:
				score -= maxf(0.0, d.dot(to_ally / d_ally)) * (1.0 - d_ally / 80.0) * 1.2
		if score > best_score:
			best_score = score
			best_dir = d

	m.desired_angle = best_dir.angle()
	var wants_boost := (ai.state == C.AIState.EVADE and dist < 270.0) or (dist < ai.attack_range * 1.35 and target.distance_to(m.pos) > 36.0) or not bullet_evade.is_zero_approx()
	m.desired_speed = boost_spd if wants_boost else base_spd
	if ai.dash_enabled and not wants_dash and dist > 85.0 and dist < 260.0:
		var ahead := intel.heading.dot((m.pos - intel.pos).normalized())
		wants_dash = ahead > 0.2 and ahead < 0.85
	m.trigger_dash = wants_dash


static func _get_tactical_target(pos: Vector2, ai: C.AIComp, intel: C.PlayerIntel, spd: float, dist: float, tick: int) -> Vector2:
	if ai.state == C.AIState.EVADE:
		var away := (pos - intel.pos).normalized() if dist > 1.0 else Vector2.RIGHT
		return intel.pos + away * 300.0 + away.orthogonal() * (ai.flank_side * 130.0)
	if ai.state == C.AIState.ENCIRCLE:
		var angle := float(ai.slot % 6) * (TAU / 6.0) + float(tick) * 0.008
		return intel.pos + Vector2(cos(angle), sin(angle)) * clampf(dist * 0.7, 140.0, 230.0)

	var future_p := intel.pos + intel.vel * clampf(dist / maxf(spd, 140.0), 0.05, 0.8)
	var ahead_proj := intel.heading.dot(pos - intel.pos)
	if ai.state == C.AIState.FLANK:
		var lat := (130.0 if ahead_proj < 65.0 else -42.0) * ai.flank_side
		return future_p + intel.heading * maxf(ai.lead_dist * 0.85, intel.speed * 0.25) + intel.heading.orthogonal() * lat

	var side := signf(intel.heading.cross((pos - intel.pos).normalized())) if dist > 1.0 else ai.flank_side
	if side == 0.0:
		side = ai.flank_side
	return future_p + intel.heading * maxf(ai.lead_dist, intel.speed * 0.30) - intel.heading.orthogonal() * (side * (25.0 if ahead_proj > 35.0 else 58.0))


static func _cast_wall_rays(npc, pos: Vector2, rot: float, avoid_dist: float, space: PhysicsDirectSpaceState2D) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	var excl: Array[RID] = [npc.get_rid()]
	for offset in RAY_ANGLES:
		var dir := Vector2.RIGHT.rotated(rot + offset)
		var q := PhysicsRayQueryParameters2D.create(pos, pos + dir * avoid_dist, npc.danger_mask)
		q.exclude = excl
		q.collide_with_areas = false
		var res := space.intersect_ray(q)
		if res:
			hits.append({"dir": dir, "weight": 1.0 - pos.distance_to(res.position as Vector2) / avoid_dist})
	return hits
