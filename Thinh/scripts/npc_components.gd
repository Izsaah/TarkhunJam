class_name NpcComponents
extends RefCounted

const BODY_SCENE: PackedScene = preload("res://Thinh/scenes/body.tscn")
const TAIL_SCENE: PackedScene = preload("res://Thinh/scenes/tail.tscn")
const BULLET_SCENES: Array[PackedScene] = [
	preload("res://Thinh/scenes/bullet/black.tscn"),
	preload("res://Thinh/scenes/bullet/white.tscn"),
	preload("res://Thinh/scenes/bullet/blue.tscn"),
	preload("res://Thinh/scenes/bullet/green.tscn"),
	preload("res://Thinh/scenes/bullet/red.tscn"),
	preload("res://Thinh/scenes/bullet/yellow.tscn"),
	preload("res://Thinh/scenes/bullet/orange.tscn")
]
const BULLET_COLORS: Array[String] = ["black", "white", "blue", "green", "red", "yellow", "orange"]

const HEAD_RADIUS := 23.0
const BODY_RADIUS := 18.0
const SEGMENT_SPACING := 16.0
const HISTORY_STEP := 4.0

enum AITier { DUMB, NORMAL, SMART }
enum AIState { INTERCEPT, FLANK, ENCIRCLE, EVADE }

const TIER_CFG: Array[Dictionary] = [
	{ # DUMB
		"base": 140.0, "boost": 205.0, "turn": 3.8, "lead": 60.0, "atk": 240.0, "avoid": 65.0,
		"imin": 2.4, "imax": 4.0, "srange": 480.0, "os": 0.0, "pmin": 6, "pmax": 14,
		"mrad": 52.0, "alead": 0.0, "brad": 0.0, "bw": 0.0, "drad": 0.0, "dw": 0.0,
		"sscale": 0.0, "dash": false, "bspd": 300.0, "ccol": false,
		"armor": 0, "mdmg": 99, "grace": 0.0, "scap": 99.0, "thick": 0.9,
		"vis_s": 0.92, "vis_c": Color.WHITE
	},
	{ # NORMAL
		"base": 200.0, "boost": 290.0, "turn": 6.0, "lead": 135.0, "atk": 340.0, "avoid": 105.0,
		"imin": 1.5, "imax": 2.6, "srange": 650.0, "os": 0.01, "pmin": 12, "pmax": 22,
		"mrad": 38.0, "alead": 0.6, "brad": 100.0, "bw": 1.6, "drad": 150.0, "dw": 0.9,
		"sscale": 0.55, "dash": false, "bspd": 400.0, "ccol": false,
		"armor": 0, "mdmg": 99, "grace": 0.0, "scap": 99.0, "thick": 1.0,
		"vis_s": 1.0, "vis_c": Color(1.05, 0.95, 0.95, 1.0)
	},
	{ # SMART
		"base": 330.0, "boost": 480.0, "turn": 11.0, "lead": 190.0, "atk": 480.0, "avoid": 150.0,
		"imin": 0.75, "imax": 1.45, "srange": 1050.0, "os": 0.03, "pmin": 22, "pmax": 36,
		"mrad": 30.0, "alead": 1.0, "brad": 145.0, "bw": 2.6, "drad": 320.0, "dw": 2.8,
		"sscale": 1.08, "dash": true, "bspd": 540.0, "ccol": true,
		"armor": 2, "mdmg": 3, "grace": 0.07, "scap": 0.25, "thick": 1.15,
		"vis_s": 1.18, "vis_c": Color(1.5, 0.45, 0.45, 1.0)
	}
]


class MotionComp extends RefCounted:
	var pos := Vector2.ZERO
	var rot := 0.0
	var vel := Vector2.ZERO
	var desired_angle := 0.0
	var desired_speed := 140.0
	var dash_timer := 0.0
	var dash_cooldown := 0.0
	var trigger_dash := false


class AIComp extends RefCounted:
	var tier: int = AITier.DUMB
	var state: int = AIState.INTERCEPT
	var flank_side := 1.0
	var slot := 0
	var base_speed := 140.0
	var boost_speed := 205.0
	var turn_speed := 3.8
	var min_turn_radius := 52.0
	var lead_dist := 60.0
	var attack_range := 240.0
	var avoid_dist := 65.0
	var aim_lead := 0.0
	var body_avoid_rad := 0.0
	var body_avoid_weight := 0.0
	var bullet_dodge_rad := 0.0
	var bullet_dodge_weight := 0.0
	var speed_scale := 0.0
	var dash_enabled := false


class BodyComp extends RefCounted:
	var parts: Array[Node2D] = []
	var trail: Array[Vector2] = []
	var scale_y := 0.85
	var thickness := 1.0
	var reset_trail_next := false


class WeaponComp extends RefCounted:
	var timer := 2.5
	var interval_min := 2.4
	var interval_max := 4.0
	var shoot_range := 480.0
	var bullet_speed := 300.0
	var one_shot_chance := 0.0
	var burst_left := 0
	var burst_timer := 0.0
	var counter_color := false


class HealthComp extends RefCounted:
	var is_dead := false
	var armor := 0
	var max_hit_dmg := 99
	var hit_grace := 0.0
	var hit_grace_cd := 0.0
	var flash_timer := 0.0
	var stun_elapsed := 0.0
	var stun_cap := 99.0
	var stun_immune_cd := 0.0
	var was_stunned := false


class PlayerIntel extends RefCounted:
	var valid := false
	var is_dead := false
	var ready := false
	var pos := Vector2.ZERO
	var last_pos := Vector2.ZERO
	var vel := Vector2.ZERO
	var accel := Vector2.ZERO
	var heading := Vector2.RIGHT
	var speed := 140.0
	var immortal := false
	var color := "red"
	var threat := 0.0
	var body_positions := PackedVector2Array()
	var tail_pos := Vector2.ZERO
	var has_tail := false
	var bullets: Array[Dictionary] = []


static func apply_tier(head: CharacterBody2D, tier: int) -> void:
	var c: Dictionary = TIER_CFG[tier]
	head.base_speed = c.base
	head.boost_speed = c.boost
	head.turn_speed = c.turn
	head.lead_distance = c.lead
	head.attack_range = c.atk
	head.avoid_distance = c.avoid
	head.shoot_interval_min = c.imin
	head.shoot_interval_max = c.imax
	head.shoot_range = c.srange
	head.one_shot_chance = c.os
	head.min_body_parts = c.pmin
	head.max_body_parts = c.pmax

	var ai: AIComp = head.ai
	ai.tier = tier
	ai.base_speed = c.base
	ai.boost_speed = c.boost
	ai.turn_speed = c.turn
	ai.lead_dist = c.lead
	ai.attack_range = c.atk
	ai.avoid_dist = c.avoid
	ai.min_turn_radius = c.mrad
	ai.aim_lead = c.alead
	ai.body_avoid_rad = c.brad
	ai.body_avoid_weight = c.bw
	ai.bullet_dodge_rad = c.drad
	ai.bullet_dodge_weight = c.dw
	ai.speed_scale = c.sscale
	ai.dash_enabled = c.dash

	var w: WeaponComp = head.weapon
	w.interval_min = c.imin
	w.interval_max = c.imax
	w.shoot_range = c.srange
	w.one_shot_chance = c.os
	w.bullet_speed = c.bspd
	w.counter_color = c.ccol
	w.timer = randf_range(c.imin, c.imax) + 1.0

	var h: HealthComp = head.health
	h.armor = c.armor
	h.max_hit_dmg = c.mdmg
	h.hit_grace = c.grace
	h.stun_cap = c.scap

	head.body.thickness = c.thick
	head.motion.desired_speed = c.base
