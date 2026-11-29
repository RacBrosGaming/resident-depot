class_name StatusEffectComponent
extends Node
## Reusable component that tracks active Damage-over-Time (DoT) and movement crowd-control
## (slow/stun) effects on an entity. Emits dot_tick and active_effects_changed upward (Signal UP, Call DOWN).

## Emitted whenever an active DoT effect ticks damage.
signal dot_tick(damage: int, tint: Color)
## Emitted whenever any status effect is added, expires, or all effects are cleared.
signal active_effects_changed()

var _active_dots: Array[Dictionary] = []
var _active_speed_effects: Array[Dictionary] = []


func _process(delta: float) -> void:
	if _active_dots.is_empty() and _active_speed_effects.is_empty():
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

	for i: int in range(_active_speed_effects.size() - 1, -1, -1):
		var speed_effect: Dictionary = _active_speed_effects[i]
		speed_effect["remaining"] = float(speed_effect["remaining"]) - delta
		if float(speed_effect["remaining"]) <= 0.0:
			_active_speed_effects.remove_at(i)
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


## Applies or refreshes a movement speed multiplier (0.0 = stunned, < 1.0 = slowed) for duration seconds.
func apply_slow(
	speed_multiplier: float,
	duration: float,
	tint: Color = Color(0.35, 0.78, 1.0, 1.0)
) -> void:
	var clamped_mult: float = clampf(speed_multiplier, 0.0, 1.0)
	if duration <= 0.0 or clamped_mult >= 1.0:
		return
	for effect: Dictionary in _active_speed_effects:
		if is_equal_approx(float(effect["multiplier"]), clamped_mult):
			effect["remaining"] = maxf(float(effect["remaining"]), duration)
			effect["color"] = tint
			active_effects_changed.emit()
			return
	_active_speed_effects.append({
		"multiplier": clamped_mult,
		"remaining": duration,
		"color": tint,
	})
	active_effects_changed.emit()


## Applies a full movement stun (speed multiplier 0.0) for duration seconds.
func apply_stun(duration: float, tint: Color = Color(0.45, 0.95, 1.0, 1.0)) -> void:
	apply_slow(0.0, duration, tint)


## Returns the lowest active movement speed multiplier (0.0 if stunned, 1.0 if unaffected).
func get_speed_multiplier() -> float:
	var result: float = 1.0
	for effect: Dictionary in _active_speed_effects:
		result = minf(result, float(effect["multiplier"]))
	return result


## Returns true if at least one DoT or movement status effect is currently active.
func has_active_dots() -> bool:
	return not _active_dots.is_empty() or not _active_speed_effects.is_empty()


## Returns the average color of all currently active status effects (Color.WHITE if none).
func get_blended_tint() -> Color:
	var total_count: int = _active_dots.size() + _active_speed_effects.size()
	if total_count == 0:
		return Color.WHITE
	var r: float = 0.0
	var g: float = 0.0
	var b: float = 0.0
	for effect: Dictionary in _active_dots:
		var col: Color = effect["color"] as Color
		r += col.r
		g += col.g
		b += col.b
	for effect: Dictionary in _active_speed_effects:
		var col: Color = effect["color"] as Color
		r += col.r
		g += col.g
		b += col.b
	var inv: float = 1.0 / float(total_count)
	return Color(r * inv, g * inv, b * inv, 1.0)


## Removes all active status effects.
func clear_effects() -> void:
	if _active_dots.is_empty() and _active_speed_effects.is_empty():
		return
	_active_dots.clear()
	_active_speed_effects.clear()
	active_effects_changed.emit()
