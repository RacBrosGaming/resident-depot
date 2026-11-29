class_name PuzzleLevel
extends Node2D
## Independently runnable right-side puzzle area.
## Coordinates PuzzleGrid (2-wide aisles + AStar2D + WallColliders) and PuzzlePlayer (CharacterBody2D):
## - Player moves smoothly along 2-wide corridors while directional keys are held (no wall damage).
## - Upgrades are picked up by entering lit dead-end branch tips.
## - Reaching the top-center door delivers collected upgrades to DefenseLevel via GameEvents.
## - Contact with a PuzzleZombie kills the zombie and emits GameEvents.puzzle_player_hit for Game to handle.

## Emitted when the cart reaches the top-center door with `upgrade_count` total upgrades.
signal upgrade_delivered(upgrade_count: int)
## Emitted when a puzzle level is completed and advances to the next difficulty tier.
signal puzzle_level_completed(completed_count: int, next_cell_size: int)
## Emitted when an upgrade is picked up from a dead-end branch tip.
signal branch_bonus_collected(branch_index: int, total_upgrades: int)
## Emitted when a PuzzleZombie spawns at the top-center door after escaping the defense side.
signal puzzle_zombie_spawned(zombie: PuzzleZombie)
## Emitted when a PuzzleZombie hits PuzzlePlayer (zombie is killed on contact).
signal puzzle_player_hit()
## Emitted when PuzzlePlayer's health reaches zero.
signal puzzle_player_died()

@export_group("Difficulty Scaling")
## Cell size change applied every cell_size_levels_per_step levels (0 keeps the fixed grid).
@export var cell_size_modifier: int = 0
## Number of completed levels before applying cell_size_modifier.
@export_range(1, 20, 1) var cell_size_levels_per_step: int = 2
## Minimum allowed cell size if cell_size_modifier is negative.
@export var min_cell_size: int = 16

## Starting number of dead-end branches on level 1 (always 4).
@export var starting_branch_count: int = 4
## Dead-end branches added each completed level.
@export var branch_count_modifier: int = 0
## Maximum allowed dead-end branches.
@export var max_branch_count: int = 4
## Number of branches activated (lit with an upgrade) on level 1.
@export_range(1, 6, 1) var starting_active_branches: int = 1
## Completed levels required before activating 1 additional branch (up to total branches).
@export_range(1, 20, 1) var active_branch_levels_per_step: int = 4

## Scales player and zombies visually to match the active cell size relative to grid_config.art_tile_size.
@export var scale_entities_to_cell_size: bool = true

@export_group("Upgrade Spawning")
## Pool of upgrades that can spawn on puzzle branch tips (grouped by UpgradeItemData.tier 0..5).
@export var upgrade_pool: Array[UpgradeItemData] = [
	preload("res://Resources/Upgrades/Junk/upgrade_broken_crate_small.tres"),
	preload("res://Resources/Upgrades/Junk/upgrade_broken_crate_large.tres"),
	preload("res://Resources/Turrets/turret_default.tres"),
	preload("res://Resources/Turrets/turret_sawblade.tres"),
	preload("res://Resources/Turrets/turret_vacuum.tres"),
	preload("res://Resources/Turrets/turret_flamethrower.tres"),
	preload("res://Resources/Turrets/turret_pressure_washer.tres"),
	preload("res://Resources/Turrets/turret_bug_zapper.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_spike_trap.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_barricade.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_recovery.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_increase.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_speed_boost.tres"),
]
## Per-wave tier spawn percentage table (index 0 = 0 defense waves cleared / Wave 1, index 1 = 1 wave cleared / Wave 2, etc.).
## Falls back to completed puzzle levels when running PuzzleLevel standalone. Leave empty to use built-in defaults.
@export var tier_spawn_odds: Array[TierOddsEntry] = []

## Scene instantiated when an escaped defense zombie enters the puzzle grid from the door.
@export var puzzle_zombie_scene: PackedScene = preload("res://Entities/Puzzle/puzzle_zombie.tscn")

@onready var puzzle_grid: PuzzleGrid = $PuzzleGrid
@onready var entities_container: Node2D = $Entities
@onready var player: PuzzlePlayer = $Entities/PuzzlePlayer

## Number of puzzle levels completed so far (controls difficulty and upgrade tier unlocks).
var completed_levels: int = 0
## Current total upgrades carried in the cart. Starts at 0 until picked up.
var current_upgrade_tier: int = 0

## Map of branch_index -> UpgradeItemData rolled for each branch tip on the current puzzle.
var _branch_upgrades: Dictionary = {}
## Branch indices picked up on the current run.
var _pending_branches: Array[int] = []
var _active_zombies: Array[PuzzleZombie] = []
var _is_game_over: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_ensure_default_tier_odds()
	if not GameEvents.zombie_escaped.is_connected(_on_defense_zombie_escaped):
		GameEvents.zombie_escaped.connect(_on_defense_zombie_escaped)
	if not GameEvents.game_over.is_connected(_on_game_over):
		GameEvents.game_over.connect(_on_game_over)
	if is_instance_valid(player) and not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
	_start_new_run(false)


func _physics_process(_delta: float) -> void:
	if _is_game_over or not is_instance_valid(player):
		return

	var player_cell: Vector2i = puzzle_grid.world_to_cell(player.position)
	if _handle_player_cell_events(player_cell):
		return
	_check_active_zombies_against_player(player_cell)


## Returns the active TierOddsEntry gated by defense waves completed (or completed_levels when running standalone).
func get_current_tier_odds() -> TierOddsEntry:
	_ensure_default_tier_odds()
	var progression_index: int = GameEvents.defense_waves_completed if GameEvents.defense_waves_completed >= 0 else completed_levels
	var idx: int = clampi(progression_index, 0, tier_spawn_odds.size() - 1)
	return tier_spawn_odds[idx]


func _ensure_default_tier_odds() -> void:
	if not tier_spawn_odds.is_empty():
		return
	tier_spawn_odds = [
		TierOddsEntry.create(0.0, 100.0, 0.0, 0.0, 0.0, 0.0),   # 0 waves cleared (Wave 1 - clean opener)
		TierOddsEntry.create(10.0, 65.0, 25.0, 0.0, 0.0, 0.0),  # 1 wave cleared  (Wave 2 - T2 Vacuum)
		TierOddsEntry.create(15.0, 40.0, 25.0, 20.0, 0.0, 0.0), # 2 waves cleared (Wave 3 - T3 Flamethrower)
		TierOddsEntry.create(15.0, 30.0, 25.0, 30.0, 0.0, 0.0), # 3 waves cleared (Wave 4)
		TierOddsEntry.create(20.0, 20.0, 20.0, 25.0, 15.0, 0.0),# 4 waves cleared (Wave 5 - T4 Pressure Washer)
		TierOddsEntry.create(20.0, 15.0, 15.0, 20.0, 30.0, 0.0),# 5 waves cleared (Wave 6)
		TierOddsEntry.create(25.0, 10.0, 15.0, 20.0, 20.0, 10.0),# 6 waves cleared (Wave 7 - T5 Bug Zapper)
		TierOddsEntry.create(25.0, 10.0, 10.0, 15.0, 20.0, 20.0),# 7+ waves cleared (Wave 8+)
	]


## Returns the target cell size for the current number of completed puzzle levels.
func get_current_difficulty_cell_size() -> int:
	var base_cell_size: int = GridConfig.get_shared().cell_size
	if cell_size_modifier == 0:
		return base_cell_size
	var steps: int = floori(float(completed_levels) / float(cell_size_levels_per_step))
	return maxi(min_cell_size, base_cell_size + steps * cell_size_modifier)


## Returns the target dead-end branch count for the current level.
func get_current_branch_count() -> int:
	return clampi(starting_branch_count + completed_levels * branch_count_modifier, 0, max_branch_count)


## Returns how many branches are activated (lit with an upgrade) for the current level.
## Starts at starting_active_branches and activates +1 every active_branch_levels_per_step levels up to the max.
func get_current_active_branch_count() -> int:
	var max_active: int = puzzle_grid.branches.size() if puzzle_grid != null and not puzzle_grid.branches.is_empty() else max_branch_count
	var bonus: int = floori(float(completed_levels) / float(maxi(1, active_branch_levels_per_step)))
	return clampi(starting_active_branches + bonus, 1, maxi(1, max_active))


## Returns the total number of upgrades currently held.
func get_total_upgrade_count() -> int:
	return _pending_branches.size()


## Spawns a PuzzleZombie at the top-center door that navigates the AStar2D grid toward the player.
func spawn_puzzle_zombie() -> PuzzleZombie:
	if _is_game_over or puzzle_zombie_scene == null or not is_instance_valid(player):
		return null

	var zombie: PuzzleZombie = puzzle_zombie_scene.instantiate() as PuzzleZombie
	entities_container.add_child(zombie)
	_sync_zombie_to_grid(zombie)
	zombie.step_requested.connect(_on_puzzle_zombie_step_requested)
	zombie.cell_entered.connect(_on_puzzle_zombie_cell_entered)

	var door_cell: Vector2i = puzzle_grid.get_door_cell()
	zombie.set_grid_position(door_cell)
	puzzle_grid.open_exit_door()
	_active_zombies.append(zombie)
	puzzle_zombie_spawned.emit(zombie)
	_handle_zombie_at_cell(zombie, door_cell)
	return zombie


func _start_new_run(regenerate_grid: bool) -> void:
	_clear_puzzle_zombies()

	var target_cell_size: int = get_current_difficulty_cell_size()
	var target_branches: int = get_current_branch_count()
	var needs_config: bool = (
		puzzle_grid.cell_size != target_cell_size
		or puzzle_grid.branch_count != target_branches
	)
	if needs_config or regenerate_grid:
		puzzle_grid.configure_difficulty(target_cell_size, target_branches)

	_sync_entities_to_grid()

	_branch_upgrades.clear()
	_pending_branches.clear()
	current_upgrade_tier = 0
	_roll_branch_upgrades()
	_sync_grid_upgrade_visuals()

	if is_instance_valid(player):
		player.reset_to_position(puzzle_grid.get_start_world_position())


func _sync_entities_to_grid() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if scale_entities_to_cell_size:
		var scale_factor: float = cfg.get_entity_scale_factor(puzzle_grid.cell_size)
		var entity_scale: Vector2 = Vector2(scale_factor, scale_factor)
		if is_instance_valid(player):
			player.scale = entity_scale
	else:
		if is_instance_valid(player):
			player.scale = Vector2.ONE

	for zombie: PuzzleZombie in _active_zombies:
		if is_instance_valid(zombie):
			_sync_zombie_to_grid(zombie)


func _sync_zombie_to_grid(zombie: PuzzleZombie) -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	var override_size: int = puzzle_grid.cell_size if puzzle_grid.cell_size != cfg.cell_size else 0
	zombie.configure_grid(puzzle_grid.grid_offset, override_size)
	if scale_entities_to_cell_size:
		var scale_factor: float = cfg.get_entity_scale_factor(puzzle_grid.cell_size)
		zombie.scale = Vector2(scale_factor, scale_factor)
	else:
		zombie.scale = Vector2.ONE


func _is_branch_available(branch_index: int) -> bool:
	if not _branch_upgrades.has(branch_index):
		return false
	return not _pending_branches.has(branch_index)


func _is_branch_collectible(branch_index: int) -> bool:
	if not _is_branch_available(branch_index):
		return false
	var item: UpgradeItemData = _branch_upgrades.get(branch_index, null) as UpgradeItemData
	return item != null and item.can_pickup


const ROLLED_TURRET_TIER_WEIGHT: float = 1.0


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
	var weights: Array[float] = odds.get_weights().duplicate() if odds != null else [0.0, 100.0, 0.0, 0.0, 0.0, 0.0]
	var rolled_turret_ids: Dictionary = {}

	var active_count: int = mini(get_current_active_branch_count(), total_branches)
	for k: int in range(active_count):
		# Guarantee at least 1 real (Tier 1-5) upgrade per puzzle; T0 junk can only roll on extra branches.
		var allow_tier_zero: bool = (k > 0)
		var pick: UpgradeItemData = _roll_upgrade_by_tier_odds(weights, rolled_turret_ids, allow_tier_zero)
		if pick != null:
			_branch_upgrades[indices[k]] = pick.clone_item()
			if pick is TurretData:
				var turret_pick: TurretData = pick as TurretData
				rolled_turret_ids[turret_pick.get_turret_id()] = true
				var tier_slot: int = clampi(pick.tier, 0, 5)
				if tier_slot < weights.size():
					weights[tier_slot] = minf(weights[tier_slot], ROLLED_TURRET_TIER_WEIGHT)


func _roll_upgrade_by_tier_odds(
	weights: Array[float],
	excluded_turret_ids: Dictionary,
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
		if item is TurretData and excluded_turret_ids.has((item as TurretData).get_turret_id()):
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


## Checks branch tip collection and ExitDoor delivery. Returns true if a new run started.
func _handle_player_cell_events(player_cell: Vector2i) -> bool:
	# 1. Check if the player entered an available, pickable upgrade spot (dead-end branch 2x2 tip).
	var tip_branch: int = puzzle_grid.get_branch_at_tip(player_cell)
	if tip_branch != -1 and _is_branch_collectible(tip_branch):
		_pending_branches.append(tip_branch)
		current_upgrade_tier = get_total_upgrade_count()
		if is_instance_valid(player):
			player.set_carried_upgrade_count(current_upgrade_tier)
		_sync_grid_upgrade_visuals()
		branch_bonus_collected.emit(tip_branch, current_upgrade_tier)

	# 2. Check if the player reached the top-center ExitDoor.
	if player_cell == puzzle_grid.get_door_cell():
		puzzle_grid.open_exit_door()
		var delivered_items: Array[UpgradeItemData] = _collect_delivered_items()
		var delivered_count: int = delivered_items.size()
		completed_levels += 1
		var next_cell_size: int = get_current_difficulty_cell_size()
		upgrade_delivered.emit(delivered_count)
		if delivered_count > 0:
			GameEvents.upgrades_delivered.emit(delivered_items)
		puzzle_level_completed.emit(completed_levels, next_cell_size)
		_start_new_run(true)
		return true

	return false


func _on_defense_zombie_escaped() -> void:
	spawn_puzzle_zombie()


func _on_puzzle_zombie_step_requested(zombie: PuzzleZombie) -> void:
	if _is_game_over or not is_instance_valid(zombie) or not is_instance_valid(player):
		return

	var zombie_cell: Vector2i = zombie.get_grid_position()
	var target_cell: Vector2i = puzzle_grid.world_to_cell(player.position)
	var path: Array[Vector2i] = puzzle_grid.find_cell_path(zombie_cell, target_cell)
	if path.size() >= 2:
		zombie.move_to_cell(path[1])
	elif path.size() == 1:
		_handle_zombie_at_cell(zombie, zombie_cell)


func _on_puzzle_zombie_cell_entered(zombie: PuzzleZombie, cell: Vector2i) -> void:
	if _is_game_over or not is_instance_valid(zombie):
		return
	_handle_zombie_at_cell(zombie, cell)


func _handle_zombie_at_cell(zombie: PuzzleZombie, cell: Vector2i) -> void:
	if _is_game_over or not is_instance_valid(zombie) or not is_instance_valid(player):
		return

	var player_cell: Vector2i = puzzle_grid.world_to_cell(player.position)
	var hit_radius: float = float(puzzle_grid.cell_size) * 0.75
	if cell == player_cell or zombie.position.distance_to(player.position) <= hit_radius:
		_hit_player_with_zombie(zombie)


func _check_active_zombies_against_player(player_cell: Vector2i) -> void:
	if _is_game_over or not is_instance_valid(player):
		return

	var hit_radius: float = float(puzzle_grid.cell_size) * 0.75
	for zombie: PuzzleZombie in _active_zombies.duplicate():
		if not is_instance_valid(zombie):
			_active_zombies.erase(zombie)
			continue
		var z_cell: Vector2i = zombie.get_grid_position()
		if z_cell == player_cell or zombie.position.distance_to(player.position) <= hit_radius:
			_hit_player_with_zombie(zombie)
			return


func _hit_player_with_zombie(zombie: PuzzleZombie) -> void:
	_remove_puzzle_zombie(zombie)
	puzzle_player_hit.emit()
	GameEvents.puzzle_player_hit.emit()
	if is_instance_valid(player):
		player.take_damage(1)


func _on_player_died() -> void:
	puzzle_player_died.emit()
	GameEvents.puzzle_player_died.emit()


func _remove_puzzle_zombie(zombie: PuzzleZombie) -> void:
	_active_zombies.erase(zombie)
	if is_instance_valid(zombie):
		zombie.queue_free()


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
