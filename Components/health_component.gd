@tool
class_name HealthComponent
extends Control
## Reusable health component for entities that can take damage and be destroyed.
## Communicates upward via signals (Signal UP, Call DOWN) and optionally renders
## a positioned, resizable WorldUI health bar overlay when `show_health_bar` is enabled.

## Emitted whenever health changes (damage, heal, or reset).
signal health_changed(current_health: int, max_health: int)
## Emitted when damage is applied.
signal damaged(amount: int, remaining_health: int)
## Emitted when health reaches zero.
signal depleted()

const DEFAULT_BG_STYLE: StyleBoxFlat = preload("res://Resources/UI/door_health_bg.tres")
const DEFAULT_FULL_FILL_STYLE: StyleBoxFlat = preload("res://Resources/UI/door_health_full.tres")
const DEFAULT_MED_FILL_STYLE: StyleBoxFlat = preload("res://Resources/UI/door_health_med.tres")
const DEFAULT_LOW_FILL_STYLE: StyleBoxFlat = preload("res://Resources/UI/door_health_low.tres")
const HEALTH_FULL_ALPHA_RATIO: float = 0.15
const BAR_TWEEN_DURATION: float = 0.22
const POPUP_DAMAGE_COLOR: Color = Color(1.0, 0.32, 0.32, 1.0)
const POPUP_HEAL_COLOR: Color = Color(0.35, 0.9, 0.45, 1.0)

## Maximum health value.
@export_range(1, 999, 1) var max_health: int = 3:
	set(value):
		max_health = maxi(1, value)
		if Engine.is_editor_hint() or not is_node_ready():
			current_health = max_health
		if Engine.is_editor_hint():
			_update_health_bar(false)

@export_group("Health Bar")
## When true, displays the child WorldUI health bar sized to this Control's rect.
@export var show_health_bar: bool = false:
	set(value):
		show_health_bar = value
		_sync_ui_visibility()

## When false, hides the health bar while at full health at runtime (always previewed in the 2D editor).
@export var show_health_bar_when_full: bool = true:
	set(value):
		show_health_bar_when_full = value
		_sync_ui_visibility()

## When true, displays the "current/max" label centered inside the health bar.
@export var show_health_text: bool = true:
	set(value):
		show_health_text = value
		_sync_ui_visibility()

## When true, spawns floating +/- health and +/- max health popups when health changes.
@export var show_health_popup: bool = false

## Background StyleBoxFlat behind the health bar fill.
@export var background_style: StyleBoxFlat = DEFAULT_BG_STYLE:
	set(value):
		_reconnect_style_changed(background_style, value)
		background_style = value
		_update_health_bar()

## Fill StyleBoxFlat at full health (default: transparent green).
@export var full_fill_style: StyleBoxFlat = DEFAULT_FULL_FILL_STYLE:
	set(value):
		_reconnect_style_changed(full_fill_style, value)
		full_fill_style = value
		_update_health_bar()

## Fill StyleBoxFlat at mid health (default: semi-transparent yellow).
@export var med_fill_style: StyleBoxFlat = DEFAULT_MED_FILL_STYLE:
	set(value):
		_reconnect_style_changed(med_fill_style, value)
		med_fill_style = value
		_update_health_bar()

## Fill StyleBoxFlat at low health <= 15% (default: opaque red).
@export var low_fill_style: StyleBoxFlat = DEFAULT_LOW_FILL_STYLE:
	set(value):
		_reconnect_style_changed(low_fill_style, value)
		low_fill_style = value
		_update_health_bar()

## Editor-only ratio (0.0 to 1.0) to preview Full -> Med -> Low transitions in the 2D viewport.
@export_range(0.0, 1.0, 0.01) var preview_ratio: float = 1.0:
	set(value):
		preview_ratio = clampf(value, 0.0, 1.0)
		if Engine.is_editor_hint():
			_update_health_bar(false)

## Current remaining health (initialized from max_health in _ready).
var current_health: int = 0

@onready var ui_layer: Node2D = $UILayer
@onready var health_bar: ProgressBar = $UILayer/HealthBar
@onready var health_label: Label = $UILayer/HealthBar/HealthLabel

var _displayed_value: float = 0.0
var _bar_tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	current_health = max_health

	if not resized.is_connected(_sync_bar_size):
		resized.connect(_sync_bar_size)
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_sync_bar_size):
		cfg.changed.connect(_sync_bar_size)

	_connect_style_changed(background_style)
	_connect_style_changed(full_fill_style)
	_connect_style_changed(med_fill_style)
	_connect_style_changed(low_fill_style)

	_sync_ui_visibility()
	_sync_bar_size()
	_update_health_bar(false)


## Applies damage and emits damaged/health_changed, plus depleted if health reaches zero.
func take_damage(amount: int = 1) -> void:
	if amount <= 0 or current_health <= 0:
		return
	var prev_health: int = current_health
	current_health = maxi(0, current_health - amount)
	var actual_damage: int = prev_health - current_health
	_update_health_bar(true)
	if actual_damage > 0:
		_spawn_health_popup("-%d" % actual_damage, POPUP_DAMAGE_COLOR)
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
	var actual_heal: int = next_health - current_health
	if actual_heal > 0:
		current_health = next_health
		_update_health_bar(true)
		_spawn_health_popup("+%d" % actual_heal, POPUP_HEAL_COLOR)
		health_changed.emit(current_health, max_health)


## Increases max_health permanently and optionally heals by `heal_by`.
func increase_max_health(amount: int, heal_by: int = 0) -> void:
	if amount <= 0:
		return
	max_health += amount
	if heal_by > 0:
		current_health = mini(max_health, current_health + heal_by)
	_update_health_bar(true)
	_spawn_health_popup("+%d Max" % amount, POPUP_HEAL_COLOR)
	health_changed.emit(current_health, max_health)


## Directly sets current and max health (used for syncing mirrored health components).
func set_health_values(new_current: int, new_max: int, emit_popup: bool = false) -> void:
	var clamped_max: int = maxi(1, new_max)
	var clamped_current: int = clampi(new_current, 0, clamped_max)
	var changed: bool = (clamped_max != max_health or clamped_current != current_health)
	if not changed:
		return
	var prev_max: int = max_health
	var prev_current: int = current_health
	var was_full: bool = prev_current >= prev_max
	var now_full: bool = clamped_current >= clamped_max
	max_health = clamped_max
	current_health = clamped_current
	_update_health_bar(not (was_full and now_full))
	if emit_popup:
		var max_delta: int = clamped_max - prev_max
		var cur_delta: int = clamped_current - prev_current
		if max_delta > 0:
			_spawn_health_popup("+%d Max" % max_delta, POPUP_HEAL_COLOR)
		elif max_delta < 0:
			_spawn_health_popup("%d Max" % max_delta, POPUP_DAMAGE_COLOR)
		elif cur_delta > 0:
			_spawn_health_popup("+%d" % cur_delta, POPUP_HEAL_COLOR)
		elif cur_delta < 0:
			_spawn_health_popup("%d" % cur_delta, POPUP_DAMAGE_COLOR)
	health_changed.emit(current_health, max_health)


## Restores health back to max_health.
func reset_health() -> void:
	current_health = max_health
	_update_health_bar(false)
	health_changed.emit(current_health, max_health)


## Returns true if health has reached zero.
func is_depleted() -> bool:
	return current_health <= 0


func _connect_style_changed(style: StyleBoxFlat) -> void:
	if style != null and not style.changed.is_connected(_on_fill_style_changed):
		style.changed.connect(_on_fill_style_changed)


func _reconnect_style_changed(old_style: StyleBoxFlat, new_style: StyleBoxFlat) -> void:
	if old_style != null and old_style != new_style and old_style.changed.is_connected(_on_fill_style_changed):
		old_style.changed.disconnect(_on_fill_style_changed)
	_connect_style_changed(new_style)


func _on_fill_style_changed() -> void:
	_update_health_bar()


func _sync_ui_visibility() -> void:
	if not is_node_ready():
		return
	if ui_layer != null:
		if Engine.is_editor_hint():
			var preview_cur: int = roundi(preview_ratio * float(maxi(1, max_health)))
			ui_layer.visible = show_health_bar and preview_cur > 0
		else:
			var visible_at_health: bool = current_health > 0 and (show_health_bar_when_full or current_health < max_health)
			ui_layer.visible = show_health_bar and visible_at_health
	if health_label != null:
		health_label.visible = show_health_text


func _sync_bar_size() -> void:
	if not is_node_ready() or health_bar == null:
		return
	var logical_h: float = float(maxi(1, GridConfig.get_shared().get_half_viewport_size().y))
	var ref_h: float = maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080)))
	var inv_ui_scale: float = ref_h / logical_h
	health_bar.position = Vector2.ZERO
	health_bar.size = size * inv_ui_scale


func _update_health_bar(animate: bool = false) -> void:
	if not is_node_ready():
		return

	var clamped_max: int = maxi(1, max_health)
	var display_cur: int = clampi(current_health, 0, clamped_max)
	var target_value: float = float(display_cur)
	if Engine.is_editor_hint():
		target_value = preview_ratio * float(clamped_max)
		display_cur = roundi(target_value)

	if health_bar != null:
		health_bar.max_value = float(clamped_max)

	if health_label != null:
		health_label.text = "%d/%d" % [display_cur, clamped_max]

	if _bar_tween != null and _bar_tween.is_valid():
		_bar_tween.kill()

	var should_animate: bool = (
		animate
		and not Engine.is_editor_hint()
		and is_inside_tree()
		and show_health_bar
		and not is_equal_approx(_displayed_value, target_value)
	)

	if should_animate:
		if ui_layer != null:
			ui_layer.visible = true
		if health_label != null:
			health_label.visible = show_health_text
		var start_value: float = clampf(_displayed_value, 0.0, float(clamped_max))
		_apply_bar_visuals(start_value)
		_bar_tween = create_tween()
		_bar_tween.tween_method(_apply_bar_visuals, start_value, target_value, BAR_TWEEN_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_bar_tween.finished.connect(_sync_ui_visibility)
	else:
		_sync_ui_visibility()
		_apply_bar_visuals(target_value)


func _apply_bar_visuals(displayed_val: float) -> void:
	_displayed_value = displayed_val
	if health_bar == null:
		return

	var clamped_max: int = maxi(1, max_health)
	health_bar.value = displayed_val

	var bg_s: StyleBoxFlat = background_style if background_style != null else DEFAULT_BG_STYLE
	health_bar.add_theme_stylebox_override(&"background", bg_s)

	var full_s: StyleBoxFlat = full_fill_style if full_fill_style != null else DEFAULT_FULL_FILL_STYLE
	var med_s: StyleBoxFlat = med_fill_style if med_fill_style != null else DEFAULT_MED_FILL_STYLE
	var low_s: StyleBoxFlat = low_fill_style if low_fill_style != null else DEFAULT_LOW_FILL_STYLE

	var ratio: float = clampf(displayed_val / float(clamped_max), 0.0, 1.0)
	var color_t: float = clampf((ratio - HEALTH_FULL_ALPHA_RATIO) / (1.0 - HEALTH_FULL_ALPHA_RATIO), 0.0, 1.0)
	var template: StyleBoxFlat = full_s
	if color_t < 0.34:
		template = low_s
	elif color_t < 0.67:
		template = med_s

	var fill_style: StyleBoxFlat = template.duplicate() as StyleBoxFlat
	if color_t >= 0.5:
		var seg_t: float = (color_t - 0.5) * 2.0
		fill_style.bg_color = med_s.bg_color.lerp(full_s.bg_color, seg_t)
		fill_style.border_color = med_s.border_color.lerp(full_s.border_color, seg_t)
	else:
		var seg_t: float = color_t * 2.0
		fill_style.bg_color = low_s.bg_color.lerp(med_s.bg_color, seg_t)
		fill_style.border_color = low_s.border_color.lerp(med_s.border_color, seg_t)

	health_bar.add_theme_stylebox_override(&"fill", fill_style)


func _spawn_health_popup(text: String, color: Color) -> void:
	if not show_health_popup or Engine.is_editor_hint() or text.is_empty() or not is_inside_tree():
		return
	var popup_host: Node = get_viewport()
	if popup_host == null:
		return

	var ui_node: WorldUI = WorldUI.new()
	ui_node.z_as_relative = false
	ui_node.z_index = 20
	ui_node.global_position = global_position + Vector2(size.x * 0.5, -2.0)

	var ui_ref_scale: float = float(maxi(1, GridConfig.get_shared().viewport_pixel_scale))
	var label: Label = Label.new()
	label.text = text
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	label.offset_left = -80.0
	label.offset_top = -12.0
	label.offset_right = 80.0
	label.offset_bottom = 12.0
	label.add_theme_font_size_override(&"font_size", 36)
	label.add_theme_color_override(&"font_color", color)
	ui_node.add_child(label)
	popup_host.add_child(ui_node)

	var tween: Tween = ui_node.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 20.0 * ui_ref_scale, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.4)
	tween.chain().tween_callback(ui_node.queue_free)
