class_name HealthComponent
extends Node
## Reusable health component for entities that can take damage and be destroyed.
## Communicates upward via signals (Signal UP, Call DOWN).

## Emitted whenever health changes (damage, heal, or reset).
signal health_changed(current_health: int, max_health: int)
## Emitted when damage is applied.
signal damaged(amount: int, remaining_health: int)
## Emitted when health reaches zero.
signal depleted()

## Maximum health value.
@export_range(1, 100, 1) var max_health: int = 3

## Current remaining health (initialized from max_health in _ready).
var current_health: int = 0


func _ready() -> void:
	current_health = max_health


## Applies damage and emits damaged/health_changed, plus depleted if health reaches zero.
func take_damage(amount: int = 1) -> void:
	if amount <= 0 or current_health <= 0:
		return
	current_health = maxi(0, current_health - amount)
	damaged.emit(amount, current_health)
	health_changed.emit(current_health, max_health)
	if current_health == 0:
		depleted.emit()


## Restores up to `amount` health without exceeding max_health.
## Set `allow_revive = true` to permit healing back from 0 health.
func heal(amount: int, allow_revive: bool = false) -> void:
	if amount <= 0 or (current_health <= 0 and not allow_revive):
		return
	var next_health: int = mini(max_health, current_health + amount)
	if next_health != current_health:
		current_health = next_health
		health_changed.emit(current_health, max_health)


## Increases max_health permanently and optionally heals by `heal_by`.
func increase_max_health(amount: int, heal_by: int = 0) -> void:
	if amount <= 0:
		return
	max_health += amount
	if heal_by > 0:
		current_health = mini(max_health, current_health + heal_by)
	health_changed.emit(current_health, max_health)


## Directly sets current and max health (used for syncing mirrored health components).
func set_health_values(new_current: int, new_max: int) -> void:
	var clamped_max: int = maxi(1, new_max)
	var clamped_current: int = clampi(new_current, 0, clamped_max)
	var changed: bool = (clamped_max != max_health or clamped_current != current_health)
	max_health = clamped_max
	current_health = clamped_current
	if changed:
		health_changed.emit(current_health, max_health)


## Restores health back to max_health.
func reset_health() -> void:
	current_health = max_health
	health_changed.emit(current_health, max_health)


## Returns true if health has reached zero.
func is_depleted() -> bool:
	return current_health <= 0
