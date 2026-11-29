extends Node
## Global autoload signal bus for decoupled cross-mode communication (Defense <-> Puzzle).
## Both DefenseLevel and PuzzleLevel remain independently runnable without direct node-path coupling.

## Emitted when a zombie reaches the bottom-center exit on the defense side.
## PuzzleLevel listens to this signal and spawns a PuzzleZombie at the puzzle door.
signal zombie_escaped()

## Emitted when the puzzle player delivers upgrade boxes through the puzzle door.
## DefenseLevel listens to this signal and spawns those exact upgrade boxes in the bottom staging rows.
signal upgrades_delivered(items: Array[UpgradeItemData])

## Emitted when a PuzzleZombie makes contact with PuzzlePlayer (the zombie is killed on contact).
signal puzzle_player_hit()

## Emitted when PuzzlePlayer's health reaches zero.
## Game listens to this signal to trigger game over.
signal puzzle_player_died()

## Emitted when the game ends.
signal game_over()

## Emitted whenever a synced door channel transitions between closed (false) and open (true).
signal door_state_changed(channel: StringName, is_open: bool)

## Emitted whenever a synced door channel's health changes (damage, heal, max_health, or initial sync).
signal door_health_changed(channel: StringName, current_health: int, max_health: int, reason: StringName)

## Emitted whenever the defense side's completed wave count changes (0 at run start, incremented on each wave clear).
signal defense_waves_completed_changed(waves_completed: int)

## Current number of defense waves completed (-1 when DefenseLevel is not active, e.g. standalone PuzzleLevel).
var defense_waves_completed: int = -1
## Total unpaused gameplay seconds elapsed in the current run.
var run_elapsed_seconds: float = 0.0
## Total defense zombies killed in the current run.
var total_zombies_killed: int = 0
## Total defense zombies that escaped to the puzzle side in the current run.
var total_zombies_escaped: int = 0
## Kill counts keyed by source name (turret item_name, trap item_name, or "Employee Hammer").
var kills_by_source: Dictionary = {}
## Total upgrade items delivered from the puzzle side in the current run.
var total_items_delivered: int = 0
## Delivered item counts keyed by UpgradeItemData.item_name.
var delivered_items_by_name: Dictionary = {}

var _door_channel_holders: Dictionary = {}
var _door_channel_health: Dictionary = {}


func _ready() -> void:
	if not zombie_escaped.is_connected(_on_zombie_escaped):
		zombie_escaped.connect(_on_zombie_escaped)
	if not upgrades_delivered.is_connected(_on_upgrades_delivered):
		upgrades_delivered.connect(_on_upgrades_delivered)


## Records a killed defense zombie attributed to source_name (turret, trap, or melee).
func record_zombie_kill(source_name: String = "") -> void:
	total_zombies_killed += 1
	var key: String = source_name.strip_edges()
	if key.is_empty():
		key = "Unknown"
	kills_by_source[key] = int(kills_by_source.get(key, 0)) + 1


## Accumulates unpaused gameplay time for the current run.
func add_run_elapsed_time(delta: float) -> void:
	if delta > 0.0:
		run_elapsed_seconds += delta


## Returns a snapshot dictionary of all tracked stats for the current/ended run.
func get_run_stats_snapshot() -> Dictionary:
	return {
		"waves_completed": maxi(0, defense_waves_completed),
		"elapsed_seconds": run_elapsed_seconds,
		"total_zombies_killed": total_zombies_killed,
		"total_zombies_escaped": total_zombies_escaped,
		"kills_by_source": kills_by_source.duplicate(),
		"total_items_delivered": total_items_delivered,
		"delivered_items_by_name": delivered_items_by_name.duplicate(),
	}


func _on_zombie_escaped() -> void:
	total_zombies_escaped += 1


func _on_upgrades_delivered(items: Array[UpgradeItemData]) -> void:
	for item: UpgradeItemData in items:
		if item == null:
			continue
		total_items_delivered += 1
		var key: String = item.item_name.strip_edges()
		if key.is_empty():
			key = "Upgrade"
		delivered_items_by_name[key] = int(delivered_items_by_name.get(key, 0)) + 1


## Updates and broadcasts the defense side's completed wave count (used by PuzzleLevel to gate upgrade tiers).
func set_defense_waves_completed(waves_completed: int) -> void:
	var clamped: int = maxi(-1, waves_completed)
	if defense_waves_completed == clamped:
		return
	defense_waves_completed = clamped
	defense_waves_completed_changed.emit(defense_waves_completed)


## Updates whether a door (identified by its instance_id) currently wants `channel` held open.
## Emits door_state_changed only when the combined open state of all doors on `channel` changes.
func set_door_channel_hold(channel: StringName, holder_id: int, held_open: bool) -> void:
	if channel == &"":
		return
	var holders: Dictionary = _door_channel_holders.get(channel, {})
	var was_open: bool = not holders.is_empty()
	if held_open:
		holders[holder_id] = true
	else:
		holders.erase(holder_id)
	_door_channel_holders[channel] = holders
	var now_open: bool = not holders.is_empty()
	if now_open != was_open:
		door_state_changed.emit(channel, now_open)


## Returns true if any door on `channel` is currently holding it open.
func is_door_channel_open(channel: StringName) -> bool:
	if channel == &"":
		return false
	var holders: Dictionary = _door_channel_holders.get(channel, {})
	return not holders.is_empty()


## Updates and broadcasts the shared health state for all doors on `channel`.
func set_door_channel_health(
	channel: StringName,
	current_health: int,
	max_health: int,
	reason: StringName = &"sync"
) -> void:
	if channel == &"":
		return
	var clamped_max: int = maxi(1, max_health)
	var clamped_current: int = clampi(current_health, 0, clamped_max)
	_door_channel_health[channel] = {
		"current": clamped_current,
		"max": clamped_max,
	}
	door_health_changed.emit(channel, clamped_current, clamped_max, reason)


## Returns the cached health dictionary (`{"current": int, "max": int}`) for `channel`, or `{}` if unset.
func get_door_channel_health(channel: StringName) -> Dictionary:
	if channel == &"":
		return {}
	return _door_channel_health.get(channel, {})


## Clears per-run cached cross-mode state and run statistics before restarting a run.
func reset_run_state() -> void:
	defense_waves_completed = -1
	run_elapsed_seconds = 0.0
	total_zombies_killed = 0
	total_zombies_escaped = 0
	kills_by_source.clear()
	total_items_delivered = 0
	delivered_items_by_name.clear()
	_door_channel_holders.clear()
	_door_channel_health.clear()
