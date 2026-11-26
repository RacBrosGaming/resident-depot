class_name StatusEffectComponent
extends Node
## Reusable component that tracks active Damage-over-Time (DoT) effects on an entity.
## Emits dot_tick and active_effects_changed upward (Signal UP, Call DOWN).

## Emitted whenever an active DoT effect ticks damage.
signal dot_tick(damage: int, tint: Color)
## Emitted whenever a DoT is added, expires, or all effects are cleared.
signal active_effects_changed()

var _active_dots: Array[Dictionary] = []


func _process(delta: float) -> void:
	if _active_dots.is_empty():
		return

	var expired_any: bool = false
	for i: int in range(_active_dots.size() - 1, -1, -1):
		var effect: Dictionary = _active_dots[i]
		effect["remaining"] = float(effect["remaining"]) - delta
		effect["tick_timer"] = float(effect["tick_timer"]) - delta

		if float(effect["tick_timer"]) <= 0.0:
			effect["tick_timer"] = float(effect["interval"])
			dot_tick.emit(int(effect["damage"]), effect["color"] as Color)

		if float(effect["remaining"]) <= 0.0:
			_active_dots.remove_at(i)
			expired_any = true

	if expired_any:
		active_effects_changed.emit()


## Adds a new Damage-over-Time effect that ticks damage_per_tick every tick_interval seconds for duration seconds.
func apply_dot(
	damage_per_tick: int,
	tick_interval: float,
	duration: float,
	tint: Color = Color(1.0, 0.45, 0.2, 1.0)
) -> void:
	if damage_per_tick <= 0 or tick_interval <= 0.0 or duration <= 0.0:
		return
	_active_dots.append({
		"damage": damage_per_tick,
		"interval": tick_interval,
		"tick_timer": tick_interval,
		"remaining": duration,
		"color": tint,
	})
	active_effects_changed.emit()


## Returns true if at least one DoT effect is currently active.
func has_active_dots() -> bool:
	return not _active_dots.is_empty()


## Returns the average color of all currently active DoT effects (Color.WHITE if none).
func get_blended_tint() -> Color:
	if _active_dots.is_empty():
		return Color.WHITE
	var r: float = 0.0
	var g: float = 0.0
	var b: float = 0.0
	for effect: Dictionary in _active_dots:
		var col: Color = effect["color"] as Color
		r += col.r
		g += col.g
		b += col.b
	var inv: float = 1.0 / float(_active_dots.size())
	return Color(r * inv, g * inv, b * inv, 1.0)


## Removes all active status effects.
func clear_effects() -> void:
	if _active_dots.is_empty():
		return
	_active_dots.clear()
	active_effects_changed.emit()
