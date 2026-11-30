class_name HealthComponent
extends Node
## Pure health state component for damageable entities (DefenseZombie, ExitDoor, PuzzlePlayer).
## Emits signals upward (Signal UP, Call DOWN) and pairs with optional HealthBarUI when a visual bar is desired.

## Emitted whenever current or max health changes (damage, heal, max-health increase, sync, or reset).
signal health_changed(current_health: int, max_health: int)
## Emitted when damage is applied.
signal damaged(amount: int, remaining_health: int)
## Emitted when health is restored.
signal healed(amount: int, new_health: int)
## Emitted when max_health changes by delta (positive or negative).
signal max_health_changed(delta: int, new_max: int)
## Emitted when health reaches zero.
signal depleted()

## Maximum health value.
@export_range(1, 999, 1) var max_health: int = 3:
	set(value):
		max_health = maxi(1, value)
		if not is_node_ready():
			current_health = max_health

## Current remaining health (initialized from max_health in _ready).
var current_health: int = 0


func _ready() -> void:
	current_health = max_health


## Applies damage and emits damaged/health_changed, plus depleted if health reaches zero.
func take_damage(amount: int = 1) -> void:
	if amount <= 0 or current_health <= 0:
		return
	var prev_health: int = current_health
	current_health = maxi(0, current_health - amount)
	var actual_damage: int = prev_health - current_health
	damaged.emit(actual_damage, current_health)
	health_changed.emit(current_health, max_health)
	if current_health == 0:
		depleted.emit()


## Restores up to `amount` health without exceeding max_health.
## Set `allow_revive = true` to permit healing back from 0 health.
func heal(amount: int, allow_revive: bool = false) -> void:
	if amount <= 0 or (current_health <= 0 and not allow_revive):
		return
	var next_health: int = mini(max_health, current_health + amount)
	var actual_heal: int = next_health - current_health
	if actual_heal > 0:
		current_health = next_health
		healed.emit(actual_heal, current_health)
		health_changed.emit(current_health, max_health)


## Increases max_health permanently and optionally heals by `heal_by`.
func increase_max_health(amount: int, heal_by: int = 0) -> void:
	if amount <= 0:
		return
	max_health += amount
	if heal_by > 0:
		current_health = mini(max_health, current_health + heal_by)
	max_health_changed.emit(amount, max_health)
	health_changed.emit(current_health, max_health)


## Directly sets current and max health (used for syncing mirrored health components or wave scaling).
func set_health_values(new_current: int, new_max: int, emit_deltas: bool = false) -> void:
	var clamped_max: int = maxi(1, new_max)
	var clamped_current: int = clampi(new_current, 0, clamped_max)
	if clamped_max == max_health and clamped_current == current_health:
		return
	var prev_max: int = max_health
	var prev_current: int = current_health
	max_health = clamped_max
	current_health = clamped_current
	if emit_deltas:
		var max_delta: int = clamped_max - prev_max
		var cur_delta: int = clamped_current - prev_current
		if max_delta != 0:
			max_health_changed.emit(max_delta, max_health)
		elif cur_delta > 0:
			healed.emit(cur_delta, current_health)
		elif cur_delta < 0:
			damaged.emit(-cur_delta, current_health)
	health_changed.emit(current_health, max_health)


## Restores health back to max_health.
func reset_health() -> void:
	current_health = max_health
	health_changed.emit(current_health, max_health)


## Returns true if health has reached zero.
func is_depleted() -> bool:
	return current_health <= 0
