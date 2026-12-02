class_name NpcCombatSys
extends RefCounted

const C = preload("res://Thinh/scripts/npc_components.gd")


static func update_combat(delta: float, active: Array, intel: C.PlayerIntel) -> void:
	var smart_count := 0
	for npc in active:
		if is_instance_valid(npc) and npc.ai.tier == C.AITier.SMART:
			smart_count += 1
	var crowd_scale := 1.0 + clampf(float(smart_count - 6) * 0.06, 0.0, 0.55)

	for npc in active:
		if not is_instance_valid(npc) or npc.health.is_dead:
			continue
		var w: C.WeaponComp = npc.weapon
		var h: C.HealthComp = npc.health
		if not npc.is_physics_processing() and h.stun_immune_cd <= 0.0 and h.stun_elapsed < h.stun_cap:
			continue

		var dist: float = npc.motion.pos.distance_to(intel.pos)
		if w.burst_left > 0:
			w.burst_timer -= delta
			if w.burst_timer <= 0.0:
				w.burst_left -= 1
				w.burst_timer = 0.13
				if dist <= w.shoot_range * 1.15:
					_fire_volley(npc, intel, 1)
			continue

		w.timer -= delta
		if w.timer > 0.0:
			continue
		w.timer = randf_range(w.interval_min, w.interval_max) * (crowd_scale if npc.ai.tier == C.AITier.SMART else 1.0)
		if dist > w.shoot_range:
			continue

		var pellets := 1
		if npc.ai.tier == C.AITier.SMART:
			pellets = 3 if (intel.threat >= 1.25 and dist < 520.0) else (2 if (intel.threat >= 0.45 or dist < 420.0) else 1)
			if intel.threat >= 0.35:
				w.burst_left = 1
				w.burst_timer = 0.13
		_fire_volley(npc, intel, pellets)


static func _fire_volley(npc, intel: C.PlayerIntel, pellets: int) -> void:
	var m: C.MotionComp = npc.motion
	var ai: C.AIComp = npc.ai
	var w: C.WeaponComp = npc.weapon
	var b_speed := w.bullet_speed
	if ai.tier == C.AITier.SMART:
		b_speed = clampf(maxf(w.bullet_speed, intel.speed * 1.32), w.bullet_speed, 4500.0)
	elif ai.tier == C.AITier.NORMAL:
		b_speed = clampf(maxf(w.bullet_speed, intel.speed * 1.1), w.bullet_speed, 700.0)

	var aim := _solve_lead(m.pos, intel, b_speed, ai.aim_lead, ai.tier == C.AITier.SMART)
	var base_angle := (aim - m.pos).angle() if aim.distance_squared_to(m.pos) > 1.0 else m.rot
	var life := maxf(2.8, (w.shoot_range * 1.25) / maxf(b_speed, 100.0))
	var used: Array[int] = []

	for i in range(pellets):
		var angle := base_angle + (float(i) - float(pellets - 1) * 0.5) * 0.14
		var idx := _pick_bullet_idx(intel.color, w.counter_color, ai.tier == C.AITier.SMART, used)
		used.append(idx)
		npc.spawn_bullet(idx, m.pos + Vector2.RIGHT.rotated(angle) * 28.0, angle, b_speed, life, randf() < w.one_shot_chance)


static func _solve_lead(shooter_pos: Vector2, intel: C.PlayerIntel, proj_speed: float, lead: float, use_accel: bool) -> Vector2:
	if lead <= 0.001 or proj_speed <= 1.0:
		return intel.pos
	var d := intel.pos - shooter_pos
	var a := intel.vel.length_squared() - proj_speed * proj_speed
	var b := 2.0 * d.dot(intel.vel)
	var c := d.length_squared()
	var t := d.length() / proj_speed

	if absf(a) < 0.001:
		if b < -0.001:
			t = -c / b
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var s := sqrt(disc)
			var t1 := (-b - s) / (2.0 * a)
			var t2 := (-b + s) / (2.0 * a)
			var best := minf(t1 if t1 > 0.0 else INF, t2 if t2 > 0.0 else INF)
			if best < INF:
				t = best

	t = clampf(t, 0.0, 1.15) * lead
	return intel.pos + intel.vel * t + (intel.accel * (0.12 * t * t) if use_accel else Vector2.ZERO)


static func _pick_bullet_idx(player_color: String, avoid_color: bool, distinct: bool, used: Array[int]) -> int:
	var pool: Array[int] = []
	for idx in range(C.BULLET_SCENES.size()):
		if (avoid_color and C.BULLET_COLORS[idx] == player_color) or (distinct and used.has(idx)):
			continue
		pool.append(idx)
	if pool.is_empty():
		for idx in range(C.BULLET_SCENES.size()):
			if not (avoid_color and C.BULLET_COLORS[idx] == player_color):
				pool.append(idx)
	return pool.pick_random() if not pool.is_empty() else randi_range(0, C.BULLET_SCENES.size() - 1)


static func update_collisions(active: Array, intel: C.PlayerIntel, kill_player: Callable) -> void:
	var dead: Array = []
	var player_hit := false
	var head_r_sq := C.HEAD_RADIUS * C.HEAD_RADIUS
	var body_r_sq := C.BODY_RADIUS * C.BODY_RADIUS

	for npc in active:
		if not is_instance_valid(npc) or npc.health.is_dead:
			continue
		var pos: Vector2 = npc.motion.pos
		if pos.distance_squared_to(intel.pos) <= head_r_sq:
			if not intel.immortal and not player_hit:
				kill_player.call(npc)
				player_hit = true
			dead.append(npc)
			continue

		var hit_body := intel.has_tail and pos.distance_squared_to(intel.tail_pos) <= body_r_sq
		if not hit_body:
			for seg in intel.body_positions:
				if pos.distance_squared_to(seg) <= body_r_sq:
					hit_body = true
					break
		if hit_body:
			dead.append(npc)
			continue

		for part in npc.body.parts:
			if is_instance_valid(part) and intel.pos.distance_squared_to(part.global_position) <= body_r_sq:
				if intel.immortal:
					dead.append(npc)
				elif not player_hit:
					kill_player.call(npc)
					player_hit = true
				break

	for npc in dead:
		if is_instance_valid(npc):
			npc.die()


static func update_timers(delta: float, active: Array) -> void:
	for npc in active:
		if not is_instance_valid(npc) or npc.health.is_dead:
			continue
		var h: C.HealthComp = npc.health
		h.hit_grace_cd = maxf(0.0, h.hit_grace_cd - delta)
		h.stun_immune_cd = maxf(0.0, h.stun_immune_cd - delta)
		if h.flash_timer > 0.0:
			h.flash_timer = maxf(0.0, h.flash_timer - delta)
			if h.flash_timer <= 0.0:
				npc.restore_tier_visual()


static func apply_damage(npc, amount: int, instant_kill: bool) -> void:
	if not is_instance_valid(npc) or npc.health.is_dead:
		return
	var h: C.HealthComp = npc.health
	if instant_kill:
		if h.armor > 0:
			h.armor -= 1
			h.hit_grace_cd = h.hit_grace
			npc.play_hit_sound()
			npc.flash_hit(Color(2.2, 1.8, 0.5, 1.0))
			npc.remove_parts(mini(4, maxi(1, npc.body.parts.size() - 1)))
			return
		npc.die()
		return
	if h.hit_grace_cd > 0.0:
		return
	h.hit_grace_cd = h.hit_grace
	npc.play_hit_sound()
	if h.armor > 0:
		npc.flash_hit(Color(1.9, 1.1, 1.1, 1.0))
	npc.remove_parts(clampi(maxi(1, amount), 1, h.max_hit_dmg))
