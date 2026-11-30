class_name PuzzleLevel
extends Node2D
## Independently runnable right-side puzzle area.
## Coordinates PuzzleGrid, PuzzlePlayer, and PuzzleZombies purely via Area2D overlap signals:
## - PuzzlePlayer emits pickup_touched / zombie_touched / died upward.
## - PuzzleGrid.ExitDoor emits player_reached_door when the cart reaches the doorway.
## - Escaped defense zombies arrive via GameEvents.zombie_escaped and navigate via NavigationAgent2D.

const ROLLED_TOWER_TIER_WEIGHT: float = 1.0

@export_group("Difficulty Scaling")
## Number of branches activated (lit with an upgrade) on level 1.
@export_range(1, 6, 1) var starting_active_branches: int = 1
## Completed levels required before activating 1 additional branch (up to total branches).
@export_range(1, 20, 1) var active_branch_levels_per_step: int = 4

@export_group("Upgrade Spawning")
## Pool of upgrades that can spawn on puzzle branch tips (grouped by UpgradeItemData.tier 0..5).
@export var upgrade_pool: Array[UpgradeItemData] = [
	preload("res://data/upgrades/junk/upgrade_broken_crate_small.tres"),
	preload("res://data/upgrades/junk/upgrade_broken_crate_large.tres"),
	preload("res://data/upgrades/towers/tower_nailgun.tres"),
	preload("res://data/upgrades/towers/tower_sawblade.tres"),
	preload("res://data/upgrades/towers/tower_vacuum.tres"),
	preload("res://data/upgrades/towers/tower_flamethrower.tres"),
	preload("res://data/upgrades/towers/tower_pressure_washer.tres"),
	preload("res://data/upgrades/towers/tower_bug_zapper.tres"),
	preload("res://data/upgrades/traps/upgrade_spike_trap.tres"),
	preload("res://data/upgrades/traps/upgrade_barricade.tres"),
	preload("res://data/upgrades/consumables/upgrade_health_recovery.tres"),
	preload("res://data/upgrades/consumables/upgrade_health_increase.tres"),
	preload("res://data/upgrades/consumables/upgrade_speed_boost.tres"),
]
## Wave-gated tier odds table resource.
@export var tier_progression: TierProgression = preload("res://data/config/tier_progression.tres")
## Scene instantiated when an escaped defense zombie enters the puzzle grid from the door.
@export var puzzle_zombie_scene: PackedScene = preload("res://puzzle/puzzle_zombie.tscn")

@onready var puzzle_grid: PuzzleGrid = $PuzzleGrid
@onready var entities_container: Node2D = $Entities
@onready var player: PuzzlePlayer = $Entities/PuzzlePlayer

## Number of puzzle levels completed so far.
var completed_levels: int = 0

var _branch_upgrades: Dictionary = {}
var _pending_branches: Array[int] = []
var _active_zombies: Array[PuzzleZombie] = []
var _is_game_over: bool = false
var _is_transitioning_run: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	if not GameEvents.zombie_escaped.is_connected(_on_defense_zombie_escaped):
		GameEvents.zombie_escaped.connect(_on_defense_zombie_escaped)
	if not GameEvents.game_over.is_connected(_on_game_over):
		GameEvents.game_over.connect(_on_game_over)
	if is_instance_valid(player):
		if not player.pickup_touched.is_connected(_on_player_pickup_touched):
			player.pickup_touched.connect(_on_player_pickup_touched)
		if not player.zombie_touched.is_connected(_on_player_zombie_touched):
			player.zombie_touched.connect(_on_player_zombie_touched)
		if not player.died.is_connected(_on_player_died):
			player.died.connect(_on_player_died)
	if puzzle_grid != null and puzzle_grid.exit_door != null:
		if not puzzle_grid.exit_door.player_reached_door.is_connected(_on_exit_door_player_reached):
			puzzle_grid.exit_door.player_reached_door.connect(_on_exit_door_player_reached)

	_start_new_run(false)


## Returns the active TierOddsEntry gated by defense waves completed (or completed_levels standalone).
func get_current_tier_odds() -> TierOddsEntry:
	if tier_progression == null:
		return null
	var progression_index: int = GameEvents.defense_waves_completed if GameEvents.defense_waves_completed >= 0 else completed_levels
	return tier_progression.get_entry(progression_index)


## Returns how many branches are activated (lit with an upgrade) for the current level.
func get_current_active_branch_count() -> int:
	var max_active: int = puzzle_grid.branches.size() if puzzle_grid != null and not puzzle_grid.branches.is_empty() else 4
	var bonus: int = floori(float(completed_levels) / float(maxi(1, active_branch_levels_per_step)))
	return clampi(starting_active_branches + bonus, 1, maxi(1, max_active))


## Spawns a PuzzleZombie at the top-center door that navigates toward the player.
func spawn_puzzle_zombie() -> PuzzleZombie:
	if _is_game_over or puzzle_zombie_scene == null or not is_instance_valid(player):
		return null

	var zombie: PuzzleZombie = puzzle_zombie_scene.instantiate() as PuzzleZombie
	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(puzzle_grid.cell_size)
	zombie.scale = Vector2(scale_factor, scale_factor)
	zombie.position = puzzle_grid.get_door_world_position()
	entities_container.add_child(zombie)
	zombie.set_target(player)

	puzzle_grid.open_exit_door()
	_active_zombies.append(zombie)
	return zombie


func _start_new_run(regenerate_grid: bool) -> void:
	_is_transitioning_run = false
	_clear_puzzle_zombies()

	if regenerate_grid:
		puzzle_grid.regenerate(-1, false)

	var scale_factor: float = GridConfig.get_shared().get_entity_scale_factor(puzzle_grid.cell_size)
	if is_instance_valid(player):
		player.scale = Vector2(scale_factor, scale_factor)

	_branch_upgrades.clear()
	_pending_branches.clear()
	_roll_branch_upgrades()
	_sync_grid_upgrade_visuals()

	if is_instance_valid(player):
		player.reset_to_position(puzzle_grid.get_start_world_position())


func _is_branch_available(branch_index: int) -> bool:
	return _branch_upgrades.has(branch_index) and not _pending_branches.has(branch_index)


func _roll_branch_upgrades() -> void:
	_branch_upgrades.clear()
	var total_branches: int = puzzle_grid.branches.size()
	if total_branches <= 0:
		return

	var indices: Array[int] = []
	for i: int in range(total_branches):
		indices.append(i)
	for i: int in range(indices.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: int = indices[i]
		indices[i] = indices[j]
		indices[j] = tmp

	var odds: TierOddsEntry = get_current_tier_odds()
	var weights: Array[float] = [0.0, 100.0, 0.0, 0.0, 0.0, 0.0]
	if odds != null:
		weights = odds.get_weights().duplicate()
	var rolled_tower_ids: Dictionary = {}

	var active_count: int = mini(get_current_active_branch_count(), total_branches)
	for k: int in range(active_count):
		var allow_tier_zero: bool = (k > 0)
		var pick: UpgradeItemData = _roll_upgrade_by_tier_odds(weights, rolled_tower_ids, allow_tier_zero)
		if pick != null:
			_branch_upgrades[indices[k]] = pick.clone_item()
			if pick is TowerData:
				var tower_pick: TowerData = pick as TowerData
				rolled_tower_ids[tower_pick.get_tower_id()] = true
				var tier_slot: int = clampi(pick.tier, 0, 5)
				if tier_slot < weights.size():
					weights[tier_slot] = minf(weights[tier_slot], ROLLED_TOWER_TIER_WEIGHT)


func _roll_upgrade_by_tier_odds(
	weights: Array[float],
	excluded_tower_ids: Dictionary,
	allow_tier_zero: bool = true
) -> UpgradeItemData:
	var buckets: Dictionary = {}
	var all_valid: Array[UpgradeItemData] = []
	for item: UpgradeItemData in upgrade_pool:
		if item == null:
			continue
		var t: int = clampi(item.tier, 0, 5)
		if t == 0 and not allow_tier_zero:
			continue
		if item is TowerData and excluded_tower_ids.has((item as TowerData).get_tower_id()):
			continue
		all_valid.append(item)
		if not buckets.has(t):
			buckets[t] = []
		(buckets[t] as Array).append(item)

	if all_valid.is_empty():
		return null

	var start_tier: int = 0 if allow_tier_zero else 1
	var total_weight: float = 0.0
	for tier_idx: int in range(start_tier, 6):
		var w: float = maxf(0.0, weights[tier_idx]) if tier_idx < weights.size() else 0.0
		if w > 0.0 and buckets.has(tier_idx):
			total_weight += w

	if total_weight <= 0.0:
		return all_valid[_rng.randi_range(0, all_valid.size() - 1)]

	var roll: float = _rng.randf() * total_weight
	var cumulative: float = 0.0
	for tier_idx: int in range(start_tier, 6):
		var w: float = maxf(0.0, weights[tier_idx]) if tier_idx < weights.size() else 0.0
		if w <= 0.0 or not buckets.has(tier_idx):
			continue
		cumulative += w
		if roll <= cumulative:
			var tier_items: Array = buckets[tier_idx]
			return tier_items[_rng.randi_range(0, tier_items.size() - 1)] as UpgradeItemData

	return all_valid[_rng.randi_range(0, all_valid.size() - 1)]


func _collect_delivered_items() -> Array[UpgradeItemData]:
	var delivered: Array[UpgradeItemData] = []
	for b_idx: int in _pending_branches:
		var item: UpgradeItemData = _branch_upgrades.get(b_idx, null) as UpgradeItemData
		if item != null and item.can_pickup:
			delivered.append(item)
	return delivered


func _sync_grid_upgrade_visuals() -> void:
	var available_items: Dictionary = {}
	var active_indices: Array[int] = []
	for i: int in range(puzzle_grid.branches.size()):
		if _branch_upgrades.has(i):
			active_indices.append(i)
			if _is_branch_available(i):
				available_items[i] = _branch_upgrades[i]
	puzzle_grid.set_upgrade_visual_state(available_items, active_indices)


func _on_player_pickup_touched(pickup: UpgradePickup) -> void:
	if _is_game_over or _is_transitioning_run or pickup == null:
		return
	var b_idx: int = pickup.branch_index
	if b_idx < 0 or not _is_branch_available(b_idx):
		return
	var item: UpgradeItemData = _branch_upgrades.get(b_idx, null) as UpgradeItemData
	if item == null or not item.can_pickup:
		return

	_pending_branches.append(b_idx)
	if is_instance_valid(player):
		player.set_carried_upgrade_count(_pending_branches.size())
	_sync_grid_upgrade_visuals()


func _on_exit_door_player_reached() -> void:
	if _is_game_over or _is_transitioning_run:
		return
	_is_transitioning_run = true

	var delivered_items: Array[UpgradeItemData] = _collect_delivered_items()
	completed_levels += 1
	_finish_delivery_transition.call_deferred(delivered_items)


func _finish_delivery_transition(delivered_items: Array[UpgradeItemData]) -> void:
	if _is_game_over:
		return
	if not delivered_items.is_empty():
		GameEvents.upgrades_delivered.emit(delivered_items)
	_start_new_run(true)


func _on_defense_zombie_escaped() -> void:
	spawn_puzzle_zombie()


func _on_player_zombie_touched(zombie: PuzzleZombie) -> void:
	if _is_game_over or not is_instance_valid(zombie) or not _active_zombies.has(zombie):
		return
	_active_zombies.erase(zombie)
	zombie.queue_free()
	if is_instance_valid(player):
		player.take_damage(1)


func _on_player_died() -> void:
	GameEvents.puzzle_player_died.emit()


func _clear_puzzle_zombies() -> void:
	for zombie: PuzzleZombie in _active_zombies:
		if is_instance_valid(zombie):
			zombie.queue_free()
	_active_zombies.clear()


func _on_game_over() -> void:
	if _is_game_over:
		return
	_is_game_over = true
	for zombie: PuzzleZombie in _active_zombies:
		if is_instance_valid(zombie):
			zombie.set_active(false)
	if is_instance_valid(player):
		player.set_movement_enabled(false)
