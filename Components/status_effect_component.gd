class_name StatusEffectComponent
extends Node
## Reusable component that tracks active Damage-over-Time (DoT) effects on an entity.
## Emits dot_tick upward so the owning entity routes damage to its HealthComponent (Signal UP, Call DOWN).

## Emitted whenever an active DoT effect ticks damage.
signal dot_tick(damage: int)

var _active_dots: Array[Dictionary] = []


func _process(delta: float) -> void:
	if _active_dots.is_empty():
		return

	for i: int in range(_active_dots.size() - 1, -1, -1):
		var effect: Dictionary = _active_dots[i]
		effect["remaining"] = float(effect["remaining"]) - delta
		effect["tick_timer"] = float(effect["tick_timer"]) - delta

		if float(effect["tick_timer"]) <= 0.0:
			effect["tick_timer"] = float(effect["interval"])
			dot_tick.emit(int(effect["damage"]))

		if float(effect["remaining"]) <= 0.0:
			_active_dots.remove_at(i)


## Adds a new Damage-over-Time effect that ticks damage_per_tick every tick_interval seconds for duration seconds.
func apply_dot(damage_per_tick: int, tick_interval: float, duration: float) -> void:
	if damage_per_tick <= 0 or tick_interval <= 0.0 or duration <= 0.0:
		return
	_active_dots.append({
		"damage": damage_per_tick,
		"interval": tick_interval,
		"tick_timer": tick_interval,
		"remaining": duration,
	})


## Removes all active status effects.
func clear_effects() -> void:
	_active_dots.clear()
