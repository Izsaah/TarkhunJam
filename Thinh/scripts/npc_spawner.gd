extends Node2D

const C = preload("res://Thinh/scripts/npc_components.gd")
const NpcHead = preload("res://Thinh/scripts/npc_head.gd")
const PerceptionSys = preload("res://Thinh/scripts/npc_perception_sys.gd")
const SteeringSys = preload("res://Thinh/scripts/npc_steering_sys.gd")
const MotionSys = preload("res://Thinh/scripts/npc_motion_sys.gd")
const CombatSys = preload("res://Thinh/scripts/npc_combat_sys.gd")
const WaveSys = preload("res://Thinh/scripts/npc_wave_sys.gd")

signal time_updated(seconds_left: int)
signal game_ended(is_win: bool, message: String)

@export var npc_head_scene: PackedScene
@export var player_head: Node2D
@export var player: Node = null

@export_group("Spawning")
@export var total_npcs := 30
@export var spawn_area_size := Vector2(2000, 2000)
@export var min_dist_from_player := 350.0

@export_group("Match & Waves")
@export_range(0.0, 1.0) var normal_tier_start := 0.4
@export_range(0.0, 1.0) var smart_tier_start := 0.8
@export var smart_time_left_seconds := 60.0
@export var match_duration_seconds := 300.0
@export var wave_interval_seconds := 60.0

@onready var match_timer: Timer = get_node_or_null("MatchTimer")

var _next_id := 1
var _nodes: Dictionary = {}
var _active: Array[NpcHead] = []
var _intel := C.PlayerIntel.new()
var _tick := 0
var _player_head_node: Node2D = null

var _spawned := 0
var _alive := 0
var _game_over := false
var _wave_idx := -1
var _total_waves := 1
var _wave_elapsed := 0.0
var _last_second := -1

func _ready() -> void:
	if not npc_head_scene or not player_head:
		push_error("NPCSpawner: Assign npc_head_scene and player_head in the Inspector!")
		return
	if not is_instance_valid(player):
		player = get_tree().root.find_child("WormPlayer", true, false)
	if is_instance_valid(player) and player.has_signal("died"):
		player.died.connect(_on_player_died)
	if not is_instance_valid(match_timer):
		match_timer = Timer.new()
		match_timer.name = "MatchTimer"
		add_child(match_timer)

	_player_head_node = PerceptionSys.resolve_player_head(player_head, get_tree().root)
	_total_waves = maxi(1, int(ceil(match_duration_seconds / maxf(1.0, wave_interval_seconds))))
	match_timer.one_shot = true
	match_timer.timeout.connect(_end_game.bind(true, "YOU SURVIVED!"))
	match_timer.start(match_duration_seconds)
	trigger_next_wave.call_deferred()

func _process(delta: float) -> void:
	if _game_over or not is_instance_valid(match_timer):
		return
	var time_left := match_timer.time_left
	var sec := ceili(time_left)
	if sec != _last_second:
		_last_second = sec
		time_updated.emit(sec)
	if _wave_idx + 1 < _total_waves:
		_wave_elapsed += delta
		if WaveSys.should_advance_wave(_wave_idx + 1, _total_waves, smart_tier_start, time_left, smart_time_left_seconds, _wave_elapsed, wave_interval_seconds):
			trigger_next_wave()

func _physics_process(delta: float) -> void:
	if _game_over:
		return
	_tick += 1
	_player_head_node = PerceptionSys.resolve_player_head(player_head, get_tree().root)
	PerceptionSys.update(delta, _player_head_node, get_tree().current_scene, _intel)
	MotionSys.relocate_stragglers(_active, _intel, spawn_area_size, _get_safe_spawn_pos)
	if not _intel.valid or _intel.is_dead:
		return
	SteeringSys.update_pack_tactics(_active, _intel)
	SteeringSys.update_steering(_active, _intel, get_world_2d().direct_space_state, _tick)
	MotionSys.update_movement(delta, _active)
	MotionSys.update_trails(_active)
	CombatSys.update_combat(delta, _active, _intel)
	CombatSys.update_collisions(_active, _intel, WaveSys.kill_player.bind(_player_head_node))
	CombatSys.update_timers(delta, _active)

func spawn_npc(tier: int = 0) -> void:
	if not is_instance_valid(npc_head_scene):
		return
	var npc := npc_head_scene.instantiate() as NpcHead
	if npc == null:
		return
	if not is_instance_valid(_player_head_node):
		_player_head_node = PerceptionSys.resolve_player_head(player_head, get_tree().root)
	npc.global_position = _get_safe_spawn_pos(tier == C.AITier.SMART)
	npc.rotation = randf_range(0.0, TAU)
	if _player_head_node is CharacterBody2D:
		npc.player_head = _player_head_node
	npc.set_ai_tier(tier)
	var eid := _register_entity(npc)
	npc.name = "Npc_%d" % eid
	_alive += 1
	npc.tree_exited.connect(_on_npc_removed.bind(eid))
	add_child(npc)

func register_external_npc(npc_node: Node) -> void:
	var npc := npc_node as NpcHead
	if not is_instance_valid(npc) or npc.entity_id >= 0:
		return
	var eid := _register_entity(npc)
	_alive += 1
	npc.tree_exited.connect(_on_npc_removed.bind(eid))

func _register_entity(npc: NpcHead) -> int:
	var eid := _next_id
	_next_id += 1
	WaveSys.register_entity(self, npc, _nodes, _active, eid)
	return eid

func unregister_entity(eid: int) -> void:
	WaveSys.unregister_entity(_nodes, _active, eid)

func apply_npc_damage(eid: int, amount: int, instant_kill: bool) -> void:
	CombatSys.apply_damage(_nodes.get(eid), amount, instant_kill)

func trigger_next_wave() -> void:
	if _game_over or _wave_idx + 1 >= _total_waves:
		return
	var next_idx := _wave_idx + 1
	var time_left := match_timer.time_left if is_instance_valid(match_timer) else match_duration_seconds
	if WaveSys.is_smart_wave(next_idx, _total_waves, smart_tier_start) and time_left >= smart_time_left_seconds:
		return
	_wave_idx = next_idx
	_wave_elapsed = 0.0
	var count := WaveSys.calc_wave_count(_wave_idx, _total_waves, total_npcs, _spawned)
	var tier := WaveSys.resolve_wave_tier(_wave_idx, _total_waves, time_left, smart_time_left_seconds, normal_tier_start, smart_tier_start)
	for _i in range(count):
		spawn_npc(tier)
		_spawned += 1
	if _alive == 0 and _spawned >= total_npcs:
		win_game("ENEMIES CLEARED!")

func _on_npc_removed(eid: int) -> void:
	unregister_entity(eid)
	if not is_inside_tree() or _game_over or is_queued_for_deletion():
		return
	_alive = maxi(0, _alive - 1)
	if _alive > 0 or get_tree().paused:
		return
	if _spawned >= total_npcs:
		win_game("ENEMIES CLEARED!")
		return
	var time_left := match_timer.time_left if is_instance_valid(match_timer) else 0.0
	if WaveSys.is_smart_wave(_wave_idx + 1, _total_waves, smart_tier_start) and time_left >= smart_time_left_seconds:
		for _i in range(WaveSys.calc_filler_count(total_npcs, _spawned)):
			spawn_npc(C.AITier.NORMAL)
			_spawned += 1
		return
	trigger_next_wave()

func win_game(message := "YOU WIN!") -> void:
	_end_game(true, message)

func _on_player_died(_reason: String) -> void:
	_end_game(false, "GAME OVER")

func _end_game(is_win: bool, message: String) -> void:
	if _game_over:
		return
	_game_over = true
	if is_instance_valid(match_timer):
		match_timer.stop()
	game_ended.emit(is_win, message)
	get_tree().paused = true

func _get_safe_spawn_pos(bias_fwd: bool) -> Vector2:
	var center := _player_head_node.global_position if is_instance_valid(_player_head_node) else global_position
	return WaveSys.get_safe_spawn_pos(center, _intel, min_dist_from_player, spawn_area_size, bias_fwd)
