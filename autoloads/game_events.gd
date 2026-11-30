extends Node
## Global autoload signal bus for decoupled cross-mode communication (Defense <-> Puzzle)
## and linked door synchronization. Both DefenseLevel and PuzzleLevel remain independently
## runnable without direct node-path coupling.

## Emitted when a zombie reaches the bottom-center exit on the defense side.
## PuzzleLevel listens to this signal and spawns a PuzzleZombie at the puzzle door.
@warning_ignore("unused_signal")
signal zombie_escaped()

## Emitted when the puzzle player delivers upgrade boxes through the puzzle door.
## DefenseLevel listens to this signal and spawns those exact upgrade boxes in the bottom staging bays.
@warning_ignore("unused_signal")
signal upgrades_delivered(items: Array[UpgradeItemData])

## Emitted when PuzzlePlayer's health reaches zero.
## Game listens to this signal to trigger game over.
@warning_ignore("unused_signal")
signal puzzle_player_died()

## Emitted when the game ends.
@warning_ignore("unused_signal")
signal game_over()

## Emitted whenever a synced door channel transitions between closed (false) and open (true).
signal door_state_changed(channel: StringName, is_open: bool)

## Emitted whenever a synced door channel's health changes (damage, heal, max_health, or initial sync).
signal door_health_changed(channel: StringName, current_health: int, max_health: int, reason: StringName)

## Emitted whenever the defense side's completed wave count changes (0 at run start, incremented on each wave clear).
signal defense_waves_completed_changed(waves_completed: int)

## Current number of defense waves completed (-1 when DefenseLevel is not active, e.g. standalone PuzzleLevel).
var defense_waves_completed: int = -1

var _door_channel_holders: Dictionary = {}
var _door_channel_health: Dictionary = {}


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


## Clears per-run cached cross-mode state before restarting a run.
func reset_run_state() -> void:
	defense_waves_completed = -1
	_door_channel_holders.clear()
	_door_channel_health.clear()
