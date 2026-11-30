class_name StatusEffectComponent
extends Node
## Reusable component tracking active Damage-over-Time (DoT) and movement crowd-control
## (slow/stun) effects using typed inner structs. Automatically disables _process while idle.

## Emitted whenever an active DoT effect ticks damage.
signal dot_tick(damage: int, tint: Color, source_name: String)
## Emitted whenever any status effect is added, expires, or all effects are cleared.
signal active_effects_changed()


class DotEffect:
	var damage: int = 0
	var interval: float = 0.5
	var tick_timer: float = 0.5
	var remaining: float = 0.0
	var color: Color = Color(1.0, 0.45, 0.2, 1.0)
	var source_name: String = ""


class SpeedEffect:
	var multiplier: float = 1.0
	var remaining: float = 0.0
	var color: Color = Color(0.35, 0.78, 1.0, 1.0)


var _active_dots: Array[DotEffect] = []
var _active_speed_effects: Array[SpeedEffect] = []


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if _active_dots.is_empty() and _active_speed_effects.is_empty():
		set_process(false)
		return

	var expired_any: bool = false
	for i: int in range(_active_dots.size() - 1, -1, -1):
		var effect: DotEffect = _active_dots[i]
		effect.remaining -= delta
		effect.tick_timer -= delta

		if effect.tick_timer <= 0.0:
			effect.tick_timer = effect.interval
			dot_tick.emit(effect.damage, effect.color, effect.source_name)

		if effect.remaining <= 0.0:
			_active_dots.remove_at(i)
			expired_any = true

	for i: int in range(_active_speed_effects.size() - 1, -1, -1):
		var speed_effect: SpeedEffect = _active_speed_effects[i]
		speed_effect.remaining -= delta
		if speed_effect.remaining <= 0.0:
			_active_speed_effects.remove_at(i)
			expired_any = true

	if expired_any:
		active_effects_changed.emit()
	if _active_dots.is_empty() and _active_speed_effects.is_empty():
		set_process(false)


## Adds a new Damage-over-Time effect that ticks damage_per_tick every tick_interval seconds for duration seconds.
func apply_dot(
	damage_per_tick: int,
	tick_interval: float,
	duration: float,
	tint: Color = Color(1.0, 0.45, 0.2, 1.0),
	source_name: String = ""
) -> void:
	if damage_per_tick <= 0 or tick_interval <= 0.0 or duration <= 0.0:
		return
	var effect := DotEffect.new()
	effect.damage = damage_per_tick
	effect.interval = tick_interval
	effect.tick_timer = tick_interval
	effect.remaining = duration
	effect.color = tint
	effect.source_name = source_name
	_active_dots.append(effect)
	set_process(true)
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
	for effect: SpeedEffect in _active_speed_effects:
		if is_equal_approx(effect.multiplier, clamped_mult):
			effect.remaining = maxf(effect.remaining, duration)
			effect.color = tint
			active_effects_changed.emit()
			return
	var speed_effect := SpeedEffect.new()
	speed_effect.multiplier = clamped_mult
	speed_effect.remaining = duration
	speed_effect.color = tint
	_active_speed_effects.append(speed_effect)
	set_process(true)
	active_effects_changed.emit()


## Applies a full movement stun (speed multiplier 0.0) for duration seconds.
func apply_stun(duration: float, tint: Color = Color(0.45, 0.95, 1.0, 1.0)) -> void:
	apply_slow(0.0, duration, tint)


## Returns the lowest active movement speed multiplier (0.0 if stunned, 1.0 if unaffected).
func get_speed_multiplier() -> float:
	var result: float = 1.0
	for effect: SpeedEffect in _active_speed_effects:
		result = minf(result, effect.multiplier)
	return result


## Returns true if at least one DoT or movement status effect is currently active.
func has_active_effects() -> bool:
	return not _active_dots.is_empty() or not _active_speed_effects.is_empty()


## Returns the average color of all currently active status effects (Color.WHITE if none).
func get_blended_tint() -> Color:
	var total_count: int = _active_dots.size() + _active_speed_effects.size()
	if total_count == 0:
		return Color.WHITE
	var r: float = 0.0
	var g: float = 0.0
	var b: float = 0.0
	for effect: DotEffect in _active_dots:
		r += effect.color.r
		g += effect.color.g
		b += effect.color.b
	for effect: SpeedEffect in _active_speed_effects:
		r += effect.color.r
		g += effect.color.g
		b += effect.color.b
	var inv: float = 1.0 / float(total_count)
	return Color(r * inv, g * inv, b * inv, 1.0)


## Removes all active status effects.
func clear_effects() -> void:
	if _active_dots.is_empty() and _active_speed_effects.is_empty():
		return
	_active_dots.clear()
	_active_speed_effects.clear()
	set_process(false)
	active_effects_changed.emit()
