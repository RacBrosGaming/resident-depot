class_name PuzzleLevel
extends Node2D
## Independently runnable right-side puzzle area.
## Coordinates PuzzleGrid (AStar2D), PuzzlePlayer, and UpgradeBox:
## - Any move onto a connected path tile is valid (including backtracking).
## - Upgrades must be picked up by visiting dead-end branch tips (upgrade spots).
## - Reaching a checkpoint locks in any currently carried (pending) upgrades onto that checkpoint.
## - Moving off the path damages the UpgradeBox; if destroyed, pending (unlocked) upgrades reset back
##   to their original spots while checkpoint-locked upgrades stay safe.
## - Crossing a checkpoint with a zombie (via break_checkpoint_at_cell / break_checkpoint_upgrades)
##   destroys the upgrades locked on that checkpoint.
## - Reaching the top-center door delivers all locked + pending upgrades to DefenseLevel via GameEvents.

## Emitted when the cart reaches the top-center door with `upgrade_count` total upgrades.
signal upgrade_delivered(upgrade_count: int)
## Emitted when a puzzle level is completed and advances to the next difficulty tier.
signal puzzle_level_completed(completed_count: int, next_cell_size: int)
## Emitted when an upgrade is picked up from a dead-end branch tip.
signal branch_bonus_collected(branch_index: int, total_upgrades: int)
## Emitted when the player reaches a checkpoint on the main path.
signal checkpoint_reached(checkpoint_step: int)
## Emitted when pending upgrades are locked in at a checkpoint.
signal upgrades_locked_at_checkpoint(checkpoint_step: int, locked_count: int)
## Emitted when a zombie crosses a checkpoint and breaks the upgrades locked on it.
signal checkpoint_upgrades_broken(checkpoint_step: int, broken_count: int)
## Emitted when a zombie destroys a checkpoint and takes it away from the player.
signal checkpoint_removed(checkpoint_step: int)
## Emitted when a PuzzleZombie spawns at the top-center door after escaping the defense side.
signal puzzle_zombie_spawned(zombie: PuzzleZombie)
## Emitted when the upgrade box breaks and resets to the last checkpoint or start.
signal upgrade_lost(reset_step: int)
## Emitted if zombie knockback pushes the puzzle all the way back to the start.
signal pushed_back_to_start()
## Emitted when a PuzzleZombie catches the PuzzlePlayer at the start tile, ending the game.
signal game_over()

@export_group("Difficulty Scaling")
## Cell size change applied every cell_size_levels_per_step levels (0 keeps the fixed 10x10 retro grid).
@export var cell_size_modifier: int = 0
## Number of completed levels before applying cell_size_modifier.
@export_range(1, 20, 1) var cell_size_levels_per_step: int = 2
## Minimum allowed cell size if cell_size_modifier is negative.
@export var min_cell_size: int = 16

## Starting main-path step count on level 1 (ignoring branches).
@export var starting_step_target: int = 14
## Steps added to the main-path target each completed level.
@export var step_target_modifier: int = 4
## Maximum capped step target (beyond this, minimum stays at max_step_target and maximum is uncapped).
@export var max_step_target: int = 34

## Starting number of dead-end branches (upgrade spots) on level 1.
@export var starting_branch_count: int = 1
## Dead-end branches added each completed level.
@export var branch_count_modifier: int = 1
## Maximum allowed dead-end branches.
@export var max_branch_count: int = 4

## Scales player and box visually to match the active cell size relative to grid_config.art_tile_size.
@export var scale_entities_to_cell_size: bool = true

@export_group("Upgrade Spawning")
## Pool of upgrades that can spawn on puzzle branch tips (grouped by UpgradeItemData.tier 1..5).
@export var upgrade_pool: Array[UpgradeItemData] = [
	preload("res://Resources/Turrets/turret_default.tres"),
	preload("res://Resources/Turrets/turret_sawblade.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_faster_bullets.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_more_bullets.tres"),
	preload("res://Resources/Upgrades/DoT/upgrade_fire_dot.tres"),
	preload("res://Resources/Upgrades/DoT/upgrade_poison_dot.tres"),
	preload("res://Resources/Upgrades/Modifiers/upgrade_aoe_splash.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_spike_trap.tres"),
	preload("res://Resources/Upgrades/Traps/upgrade_barricade.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_recovery.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_health_increase.tres"),
	preload("res://Resources/Upgrades/Player/upgrade_speed_boost.tres"),
]
## Per-level tier spawn percentage table (index 0 = Puzzle Level 1, index 1 = Level 2, etc.).
## Levels beyond the end of the array reuse the last entry. Leave empty to use built-in defaults.
@export var tier_spawn_odds: Array[TierOddsEntry] = []

## Scene instantiated when an escaped defense zombie enters the puzzle grid from the door.
@export var puzzle_zombie_scene: PackedScene = preload("res://Entities/Puzzle/puzzle_zombie.tscn")

@onready var puzzle_grid: PuzzleGrid = $PuzzleGrid
@onready var entities_container: Node2D = $Entities
@onready var player: PuzzlePlayer = $Entities/PuzzlePlayer
@onready var upgrade_box: UpgradeBox = $Entities/UpgradeBox

## Number of puzzle levels completed so far (controls difficulty and upgrade tier unlocks).
var completed_levels: int = 0
## Current total upgrades (locked at checkpoints + pending in cart). Starts at 0 until picked up.
var current_upgrade_tier: int = 0

var _last_checkpoint_step: int = 1
## Sorted main_path indices of checkpoints the player has reached and still owns.
var _reached_checkpoints: Array[int] = []
## Map of branch_index -> UpgradeItemData rolled for each branch tip on the current puzzle.
var _branch_upgrades: Dictionary = {}
## Branch indices picked up since the last checkpoint (reset to their original spots if the box breaks).
var _pending_branches: Array[int] = []
## Map of checkpoint main_path index -> Array[int] of branch indices locked in at that checkpoint.
var _checkpoint_locked_branches: Dictionary = {}
## Branch indices whose locked upgrades were broken by a zombie crossing their checkpoint.
var _broken_branches: Array[int] = []
var _move_history: Array[Dictionary] = []
var _active_zombies: Array[PuzzleZombie] = []
var _is_game_over: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_ensure_default_tier_odds()
	player.move_requested.connect(_on_player_move_requested)
	upgrade_box.box_destroyed.connect(_on_upgrade_box_destroyed)
	if not GameEvents.zombie_escaped.is_connected(_on_defense_zombie_escaped):
		GameEvents.zombie_escaped.connect(_on_defense_zombie_escaped)
	_start_new_run(false)


## Returns the active TierOddsEntry for the current puzzle level (completed_levels == 0 is Level 1).
func get_current_tier_odds() -> TierOddsEntry:
	_ensure_default_tier_odds()
	var idx: int = clampi(completed_levels, 0, tier_spawn_odds.size() - 1)
	return tier_spawn_odds[idx]


func _ensure_default_tier_odds() -> void:
	if not tier_spawn_odds.is_empty():
		return
	tier_spawn_odds = [
		TierOddsEntry.create(100.0, 0.0, 0.0, 0.0, 0.0),  # Level 1
		TierOddsEntry.create(90.0, 10.0, 0.0, 0.0, 0.0),  # Level 2
		TierOddsEntry.create(70.0, 20.0, 10.0, 0.0, 0.0), # Level 3
		TierOddsEntry.create(50.0, 25.0, 15.0, 10.0, 0.0),# Level 4
		TierOddsEntry.create(35.0, 25.0, 20.0, 15.0, 5.0),# Level 5
		TierOddsEntry.create(25.0, 25.0, 20.0, 20.0, 10.0),# Level 6
		TierOddsEntry.create(15.0, 20.0, 25.0, 25.0, 15.0),# Level 7+
	]


## Returns the target cell size for the current number of completed puzzle levels.
func get_current_difficulty_cell_size() -> int:
	var base_cell_size: int = GridConfig.get_shared().cell_size
	if cell_size_modifier == 0:
		return base_cell_size
	var steps: int = floori(float(completed_levels) / float(cell_size_levels_per_step))
	return maxi(min_cell_size, base_cell_size + steps * cell_size_modifier)


## Returns Vector2i(min_steps, max_steps) for the current level (-1 max_steps means uncapped).
func get_current_step_bounds() -> Vector2i:
	var target: int = starting_step_target + completed_levels * step_target_modifier
	if target <= max_step_target:
		return Vector2i(target, target)
	return Vector2i(max_step_target, -1)


## Returns the target dead-end branch count for the current level.
func get_current_branch_count() -> int:
	return clampi(starting_branch_count + completed_levels * branch_count_modifier, 0, max_branch_count)


## Returns the total number of upgrades currently held (checkpoint-locked + pending).
func get_total_upgrade_count() -> int:
	var total: int = _pending_branches.size()
	for cp_variant: Variant in _checkpoint_locked_branches.values():
		var locked: Array = cp_variant
		total += locked.size()
	return total


## Breaks any upgrades locked on the checkpoint at `cell` (called when a zombie crosses a checkpoint).
## Returns the number of locked upgrades broken.
func break_checkpoint_at_cell(cell: Vector2i) -> int:
	var main_idx: int = puzzle_grid.get_main_path_index(cell)
	if main_idx == -1:
		return 0
	return break_checkpoint_upgrades(main_idx)


## Breaks any upgrades locked on `checkpoint_step` (main_path index).
## Returns the number of locked upgrades broken.
func break_checkpoint_upgrades(checkpoint_step: int) -> int:
	if not _checkpoint_locked_branches.has(checkpoint_step):
		return 0
	var locked: Array = _checkpoint_locked_branches[checkpoint_step]
	var broken_count: int = locked.size()
	if broken_count <= 0:
		return 0
	for b_variant: Variant in locked:
		var b_idx: int = int(b_variant)
		if not _broken_branches.has(b_idx):
			_broken_branches.append(b_idx)
	_checkpoint_locked_branches.erase(checkpoint_step)
	current_upgrade_tier = get_total_upgrade_count()
	_sync_grid_upgrade_visuals()
	checkpoint_upgrades_broken.emit(checkpoint_step, broken_count)
	return broken_count


## Breaks any upgrades locked on the checkpoint at `cell` and removes that checkpoint from the player.
## Returns true if a checkpoint existed at `cell` and was removed.
func destroy_checkpoint_at_cell(cell: Vector2i) -> bool:
	var main_idx: int = puzzle_grid.get_main_path_index(cell)
	if main_idx == -1 or not puzzle_grid.is_checkpoint_cell(cell):
		return false

	break_checkpoint_upgrades(main_idx)
	puzzle_grid.remove_checkpoint(main_idx)
	_reached_checkpoints.erase(main_idx)
	if _reached_checkpoints.is_empty():
		_last_checkpoint_step = 1
	else:
		_last_checkpoint_step = _reached_checkpoints[_reached_checkpoints.size() - 1]
	_sync_grid_upgrade_visuals()
	checkpoint_removed.emit(main_idx)
	return true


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


## Reverses one recorded move (used when an escaped zombie bumps into the puzzle side).
## Returns false and emits pushed_back_to_start if already at the beginning.
func knock_back_one_step() -> bool:
	if _move_history.is_empty():
		pushed_back_to_start.emit()
		return false

	var previous: Dictionary = _move_history.pop_back()
	var prev_player: Vector2i = previous["player_cell"]
	var prev_box: Vector2i = previous["box_cell"]
	player.move_to_cell(prev_player)
	upgrade_box.move_to_cell(prev_box)
	_update_player_occlusion(prev_player, prev_box)
	return true


func _start_new_run(regenerate_grid: bool) -> void:
	_clear_puzzle_zombies()

	var target_cell_size: int = get_current_difficulty_cell_size()
	var step_bounds: Vector2i = get_current_step_bounds()
	var target_branches: int = get_current_branch_count()
	var needs_config: bool = (
		puzzle_grid.cell_size != target_cell_size
		or puzzle_grid.min_main_steps != step_bounds.x
		or puzzle_grid.max_main_steps != step_bounds.y
		or puzzle_grid.branch_count != target_branches
	)
	if needs_config or regenerate_grid:
		puzzle_grid.configure_difficulty(target_cell_size, step_bounds.x, step_bounds.y, target_branches)

	_sync_entities_to_grid()

	_last_checkpoint_step = 1
	_reached_checkpoints.clear()
	_branch_upgrades.clear()
	_pending_branches.clear()
	_checkpoint_locked_branches.clear()
	_broken_branches.clear()
	_move_history.clear()
	current_upgrade_tier = 0
	_roll_branch_upgrades()
	_sync_grid_upgrade_visuals()

	var start_player: Vector2i = puzzle_grid.get_start_player_cell()
	var start_box: Vector2i = puzzle_grid.get_start_box_cell()
	if is_instance_valid(player):
		player.set_grid_position(start_player)
	upgrade_box.reset_box(start_box)
	_update_player_occlusion(start_player, start_box)


func _sync_entities_to_grid() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	var override_size: int = puzzle_grid.cell_size if puzzle_grid.cell_size != cfg.cell_size else 0
	if is_instance_valid(player):
		player.grid_movement.cell_size_override = override_size
		player.grid_movement.grid_offset = puzzle_grid.grid_offset
	upgrade_box.grid_movement.cell_size_override = override_size
	upgrade_box.grid_movement.grid_offset = puzzle_grid.grid_offset

	if scale_entities_to_cell_size:
		var scale_factor: float = cfg.get_entity_scale_factor(puzzle_grid.cell_size)
		var entity_scale: Vector2 = Vector2(scale_factor, scale_factor)
		if is_instance_valid(player):
			player.scale = entity_scale
		upgrade_box.scale = entity_scale
	else:
		if is_instance_valid(player):
			player.scale = Vector2.ONE
		upgrade_box.scale = Vector2.ONE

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


func _reset_to_checkpoint() -> void:
	if _is_game_over or not is_instance_valid(player):
		return
	# Pending (unlocked) upgrades reset back to their original upgrade spots.
	# Checkpoint-locked upgrades remain safely locked at their checkpoints.
	_pending_branches.clear()
	_move_history.clear()
	current_upgrade_tier = get_total_upgrade_count()
	_sync_grid_upgrade_visuals()

	var box_step: int = clampi(_last_checkpoint_step, 1, puzzle_grid.main_path.size() - 1)
	var player_step: int = maxi(0, box_step - 1)
	var player_cell: Vector2i = puzzle_grid.main_path[player_step]
	var box_cell: Vector2i = puzzle_grid.main_path[box_step]
	player.set_grid_position(player_cell)
	upgrade_box.reset_box(box_cell)
	_update_player_occlusion(player_cell, box_cell)


func _is_branch_available(branch_index: int) -> bool:
	if _pending_branches.has(branch_index) or _broken_branches.has(branch_index):
		return false
	for cp_variant: Variant in _checkpoint_locked_branches.values():
		var locked: Array = cp_variant
		if locked.has(branch_index):
			return false
	return true


func _roll_branch_upgrades() -> void:
	_branch_upgrades.clear()
	for i: int in range(puzzle_grid.branches.size()):
		var pick: UpgradeItemData = _roll_upgrade_by_tier_odds()
		if pick != null:
			_branch_upgrades[i] = pick.clone_item()


func _roll_upgrade_by_tier_odds() -> UpgradeItemData:
	var buckets: Dictionary = {}
	var all_valid: Array[UpgradeItemData] = []
	for item: UpgradeItemData in upgrade_pool:
		if item == null:
			continue
		all_valid.append(item)
		var t: int = clampi(item.tier, 1, 5)
		if not buckets.has(t):
			buckets[t] = []
		(buckets[t] as Array).append(item)

	if all_valid.is_empty():
		return null

	var odds: TierOddsEntry = get_current_tier_odds()
	var weights: Array[float] = odds.get_weights() if odds != null else [100.0, 0.0, 0.0, 0.0, 0.0]

	var total_weight: float = 0.0
	for tier_idx: int in range(1, 6):
		var w: float = maxf(0.0, weights[tier_idx - 1])
		if w > 0.0 and buckets.has(tier_idx):
			total_weight += w

	if total_weight <= 0.0:
		return all_valid[_rng.randi_range(0, all_valid.size() - 1)]

	var roll: float = _rng.randf() * total_weight
	var cumulative: float = 0.0
	for tier_idx: int in range(1, 6):
		var w: float = maxf(0.0, weights[tier_idx - 1])
		if w <= 0.0 or not buckets.has(tier_idx):
			continue
		cumulative += w
		if roll <= cumulative:
			var tier_items: Array = buckets[tier_idx]
			return tier_items[_rng.randi_range(0, tier_items.size() - 1)] as UpgradeItemData

	return all_valid[_rng.randi_range(0, all_valid.size() - 1)]


func _collect_delivered_items() -> Array[UpgradeItemData]:
	var delivered: Array[UpgradeItemData] = []
	for cp_variant: Variant in _checkpoint_locked_branches.values():
		var locked: Array = cp_variant
		for b_variant: Variant in locked:
			var item: UpgradeItemData = _branch_upgrades.get(int(b_variant), null) as UpgradeItemData
			if item != null:
				delivered.append(item)
	for b_idx: int in _pending_branches:
		var item: UpgradeItemData = _branch_upgrades.get(b_idx, null) as UpgradeItemData
		if item != null:
			delivered.append(item)
	return delivered


func _sync_grid_upgrade_visuals() -> void:
	var available_items: Dictionary = {}
	for i: int in range(puzzle_grid.branches.size()):
		if _is_branch_available(i) and _branch_upgrades.has(i):
			available_items[i] = _branch_upgrades[i]

	var cp_colors: Dictionary = {}
	for cp_key: Variant in _checkpoint_locked_branches.keys():
		var locked: Array = _checkpoint_locked_branches[cp_key]
		if locked.is_empty():
			continue
		var colors: Array[Color] = []
		for b_variant: Variant in locked:
			var item: UpgradeItemData = _branch_upgrades.get(int(b_variant), null) as UpgradeItemData
			colors.append(item.accent_color if item != null else PuzzleGrid.COLOR_BRANCH_TIP)
		cp_colors[int(cp_key)] = colors

	puzzle_grid.set_upgrade_visual_state(available_items, cp_colors)


func _on_player_move_requested(direction: Vector2i) -> void:
	if _is_game_over or not is_instance_valid(player):
		return
	if player.is_moving() or upgrade_box.is_moving():
		return

	var player_cell: Vector2i = player.get_grid_position()
	var box_cell: Vector2i = upgrade_box.get_grid_position()
	var target_box: Vector2i = box_cell + direction

	# Only moves off the connected AStar2D path are wrong moves.
	if not puzzle_grid.are_cells_connected(box_cell, target_box):
		upgrade_box.apply_damage(1)
		return

	var next_player: Vector2i
	var next_box: Vector2i

	if target_box == player_cell:
		# Backtracking: pull the box back onto player_cell and step player onto the tile behind.
		var behind_cell: Vector2i = _resolve_backtrack_player_cell(player_cell, box_cell)
		if behind_cell == Vector2i(-1, -1):
			# Already at the start of the path with no tile behind the player.
			upgrade_box.apply_damage(1)
			return
		next_player = behind_cell
		next_box = player_cell
	else:
		# Pushing forward or turning into a connected branch.
		_move_history.append({
			"player_cell": player_cell,
			"box_cell": box_cell,
		})
		next_player = box_cell
		next_box = target_box

	player.move_to_cell(next_player)
	upgrade_box.move_to_cell(next_box)
	_update_player_occlusion(next_player, next_box)
	_handle_post_move_events(next_box)
	_check_active_zombies_against_player()


func _resolve_backtrack_player_cell(player_cell: Vector2i, box_cell: Vector2i) -> Vector2i:
	if not _move_history.is_empty():
		var last_state: Dictionary = _move_history[_move_history.size() - 1]
		if last_state["box_cell"] == player_cell:
			_move_history.pop_back()
			return last_state["player_cell"]
	return puzzle_grid.get_backtrack_cell_behind(player_cell, box_cell)


func _update_player_occlusion(player_cell: Vector2i, box_cell: Vector2i) -> void:
	if is_instance_valid(player):
		player.set_occluding_box(player_cell == box_cell + Vector2i.DOWN)


func _handle_post_move_events(new_box_cell: Vector2i) -> void:
	# 1. Check if the cart reached an available upgrade spot (dead-end branch tip).
	var tip_branch: int = puzzle_grid.get_branch_at_tip(new_box_cell)
	if tip_branch != -1 and _is_branch_available(tip_branch):
		_pending_branches.append(tip_branch)
		current_upgrade_tier = get_total_upgrade_count()
		_sync_grid_upgrade_visuals()
		branch_bonus_collected.emit(tip_branch, current_upgrade_tier)
		return

	# 2. Check if the cart reached a checkpoint on the main path.
	if puzzle_grid.is_checkpoint_cell(new_box_cell):
		var main_idx: int = puzzle_grid.get_main_path_index(new_box_cell)
		if not _reached_checkpoints.has(main_idx):
			_reached_checkpoints.append(main_idx)
			_reached_checkpoints.sort()
		if main_idx > _last_checkpoint_step:
			_last_checkpoint_step = main_idx
			checkpoint_reached.emit(main_idx)
		if not _pending_branches.is_empty():
			var locked_here: Array = _checkpoint_locked_branches.get(main_idx, [])
			for b_idx: int in _pending_branches:
				if not locked_here.has(b_idx):
					locked_here.append(b_idx)
			_checkpoint_locked_branches[main_idx] = locked_here
			var newly_locked: int = _pending_branches.size()
			_pending_branches.clear()
			current_upgrade_tier = get_total_upgrade_count()
			_sync_grid_upgrade_visuals()
			upgrades_locked_at_checkpoint.emit(main_idx, newly_locked)

	# 3. Check if the cart reached the top-center door.
	if new_box_cell == puzzle_grid.get_door_cell():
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


func _on_upgrade_box_destroyed() -> void:
	if _is_game_over:
		return
	upgrade_lost.emit(_last_checkpoint_step)
	_reset_to_checkpoint()


func _on_defense_zombie_escaped() -> void:
	spawn_puzzle_zombie()


func _on_puzzle_zombie_step_requested(zombie: PuzzleZombie) -> void:
	if _is_game_over or not is_instance_valid(zombie) or not is_instance_valid(player):
		return

	var zombie_cell: Vector2i = zombie.get_grid_position()
	var target_cell: Vector2i = player.get_grid_position()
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
	if _is_game_over or not is_instance_valid(zombie):
		return

	if puzzle_grid.is_checkpoint_cell(cell):
		destroy_checkpoint_at_cell(cell)

	if not is_instance_valid(player):
		return

	var player_cell: Vector2i = player.get_grid_position()
	var box_cell: Vector2i = upgrade_box.get_grid_position()
	var start_cell: Vector2i = puzzle_grid.get_start_player_cell()

	if cell == player_cell:
		if player_cell == start_cell:
			_trigger_game_over()
		else:
			_hit_player_with_zombie(zombie)
	elif cell == box_cell and player_cell != start_cell:
		_hit_player_with_zombie(zombie)


func _check_active_zombies_against_player() -> void:
	if _is_game_over or not is_instance_valid(player):
		return

	var player_cell: Vector2i = player.get_grid_position()
	var box_cell: Vector2i = upgrade_box.get_grid_position()
	var start_cell: Vector2i = puzzle_grid.get_start_player_cell()

	for zombie: PuzzleZombie in _active_zombies.duplicate():
		if not is_instance_valid(zombie):
			_active_zombies.erase(zombie)
			continue
		var z_cell: Vector2i = zombie.get_grid_position()
		var z_prev: Vector2i = zombie.previous_grid_position
		var hit_player: bool = z_cell == player_cell or (zombie.is_moving() and z_prev == player_cell)
		var hit_box: bool = z_cell == box_cell or (zombie.is_moving() and z_prev == box_cell)
		if hit_player:
			if player_cell == start_cell:
				_trigger_game_over()
			else:
				_hit_player_with_zombie(zombie)
			return
		if hit_box and player_cell != start_cell:
			_hit_player_with_zombie(zombie)
			return


func _hit_player_with_zombie(zombie: PuzzleZombie) -> void:
	_remove_puzzle_zombie(zombie)
	var remaining_hp: int = maxi(1, upgrade_box.health_component.current_health)
	upgrade_box.apply_damage(remaining_hp)


func _remove_puzzle_zombie(zombie: PuzzleZombie) -> void:
	_active_zombies.erase(zombie)
	if is_instance_valid(zombie):
		zombie.queue_free()


func _clear_puzzle_zombies() -> void:
	for zombie: PuzzleZombie in _active_zombies:
		if is_instance_valid(zombie):
			zombie.queue_free()
	_active_zombies.clear()


func _trigger_game_over() -> void:
	if _is_game_over:
		return
	_is_game_over = true
	for zombie: PuzzleZombie in _active_zombies:
		if is_instance_valid(zombie):
			zombie.set_active(false)
	if is_instance_valid(player):
		player.queue_free()
		player = null
	game_over.emit()
	GameEvents.game_over.emit()
