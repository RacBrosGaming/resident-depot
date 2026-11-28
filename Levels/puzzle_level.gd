class_name PuzzleLevel
extends Node2D
## Independently runnable right-side puzzle area.
## Coordinates PuzzleGrid (AStar2D), PuzzlePlayer, and UpgradeBox:
## - Any move onto a connected path tile is valid (including backtracking).
## - Upgrades must be picked up by visiting the lit dead-end branch tip (upgrade spot).
## - Moving off the path damages the UpgradeBox; if destroyed, collected upgrades reset back
##   to their original spot and the player resets to the start.
## - Reaching the top-center door delivers collected upgrades to DefenseLevel via GameEvents.

## Emitted when the cart reaches the top-center door with `upgrade_count` total upgrades.
signal upgrade_delivered(upgrade_count: int)
## Emitted when a puzzle level is completed and advances to the next difficulty tier.
signal puzzle_level_completed(completed_count: int, next_cell_size: int)
## Emitted when an upgrade is picked up from a dead-end branch tip.
signal branch_bonus_collected(branch_index: int, total_upgrades: int)
## Emitted when a PuzzleZombie spawns at the top-center door after escaping the defense side.
signal puzzle_zombie_spawned(zombie: PuzzleZombie)
## Emitted when the upgrade box breaks and resets to the start.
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

## Starting number of dead-end branches on level 1 (always 4).
@export var starting_branch_count: int = 4
## Dead-end branches added each completed level.
@export var branch_count_modifier: int = 0
## Maximum allowed dead-end branches.
@export var max_branch_count: int = 4
## Number of branches activated (lit with an upgrade) on level 1.
@export_range(1, 6, 1) var starting_active_branches: int = 1
## Completed levels required before activating 1 additional branch (up to total branches).
@export_range(1, 20, 1) var active_branch_levels_per_step: int = 2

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
@onready var camera: Camera2D = $Camera2D

## Number of puzzle levels completed so far (controls difficulty and upgrade tier unlocks).
var completed_levels: int = 0
## Current total upgrades carried in the cart. Starts at 0 until picked up.
var current_upgrade_tier: int = 0

## Map of branch_index -> UpgradeItemData rolled for each branch tip on the current puzzle.
var _branch_upgrades: Dictionary = {}
## Branch indices picked up on the current run (reset to their original spots if the box breaks).
var _pending_branches: Array[int] = []
var _move_history: Array[Dictionary] = []
var _active_zombies: Array[PuzzleZombie] = []
var _is_game_over: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_sync_camera_zoom):
		cfg.changed.connect(_sync_camera_zoom)
	_sync_camera_zoom()
	_rng.randomize()
	_ensure_default_tier_odds()
	player.move_requested.connect(_on_player_move_requested)
	upgrade_box.box_destroyed.connect(_on_upgrade_box_destroyed)
	if not GameEvents.zombie_escaped.is_connected(_on_defense_zombie_escaped):
		GameEvents.zombie_escaped.connect(_on_defense_zombie_escaped)
	_start_new_run(false)


func _sync_camera_zoom() -> void:
	if camera == null:
		return
	var zoom_val: float = float(maxi(1, GridConfig.get_shared().viewport_pixel_scale))
	camera.zoom = Vector2(zoom_val, zoom_val)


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


func _reset_to_start() -> void:
	if _is_game_over or not is_instance_valid(player):
		return
	# Collected upgrades reset back to their original upgrade spot.
	_pending_branches.clear()
	_move_history.clear()
	current_upgrade_tier = get_total_upgrade_count()
	_sync_grid_upgrade_visuals()

	var player_cell: Vector2i = puzzle_grid.get_start_player_cell()
	var box_cell: Vector2i = puzzle_grid.get_start_box_cell()
	player.set_grid_position(player_cell)
	upgrade_box.reset_box(box_cell)
	_update_player_occlusion(player_cell, box_cell)


func _is_branch_available(branch_index: int) -> bool:
	if not _branch_upgrades.has(branch_index):
		return false
	return not _pending_branches.has(branch_index)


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

	var active_count: int = mini(get_current_active_branch_count(), total_branches)
	for k: int in range(active_count):
		var pick: UpgradeItemData = _roll_upgrade_by_tier_odds()
		if pick != null:
			_branch_upgrades[indices[k]] = pick.clone_item()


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

	puzzle_grid.set_upgrade_visual_state(available_items)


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

	# 2. Check if the cart reached the top-center door.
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
	upgrade_lost.emit(1)
	_reset_to_start()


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
