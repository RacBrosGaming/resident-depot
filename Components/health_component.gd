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


## Restores health back to max_health.
func reset_health() -> void:
	current_health = max_health
	health_changed.emit(current_health, max_health)


## Returns true if health has reached zero.
func is_depleted() -> bool:
	return current_health <= 0
