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
## Game listens to this signal to track hits or trigger game over.
signal puzzle_player_hit()

## Emitted when the game ends.
signal game_over()

## Emitted whenever a synced door channel transitions between closed (false) and open (true).
signal door_state_changed(channel: StringName, is_open: bool)

var _door_channel_holders: Dictionary = {}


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
