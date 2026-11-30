@tool
class_name HealthBarUI
extends Control
## Optional HD world-space health bar + floating popup overlay bound to a HealthComponent.
## Caches a single per-instance StyleBoxFlat so bar tweens allocate zero resources per frame.

const FLOATING_TEXT_SCENE: PackedScene = preload("res://shared/floating_text.tscn")
const DEFAULT_BG_STYLE: StyleBoxFlat = preload("res://data/theme/health_bars/door_health_bg.tres")
const DEFAULT_FULL_FILL_STYLE: StyleBoxFlat = preload("res://data/theme/health_bars/door_health_full.tres")
const DEFAULT_MED_FILL_STYLE: StyleBoxFlat = preload("res://data/theme/health_bars/door_health_med.tres")
const DEFAULT_LOW_FILL_STYLE: StyleBoxFlat = preload("res://data/theme/health_bars/door_health_low.tres")
const HEALTH_FULL_ALPHA_RATIO: float = 0.15
const BAR_TWEEN_DURATION: float = 0.22
const POPUP_DAMAGE_COLOR: Color = Color(1.0, 0.32, 0.32, 1.0)
const POPUP_HEAL_COLOR: Color = Color(0.35, 0.9, 0.45, 1.0)

## HealthComponent that drives this health bar (assign in Inspector or via bind_health_component()).
@export var health_component: HealthComponent = null:
	set(value):
		if health_component == value:
			return
		_disconnect_health_component()
		health_component = value
		if is_node_ready():
			_connect_health_component()
			_refresh_from_component(false)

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

## When true, spawns reusable FloatingText popups on damage, heal, and max-health changes.
@export var show_health_popup: bool = false

## Background StyleBoxFlat behind the health bar fill.
@export var background_style: StyleBoxFlat = DEFAULT_BG_STYLE:
	set(value):
		_reconnect_style_changed(background_style, value)
		background_style = value
		_apply_static_styles()
		_refresh_from_component(false)

## Fill StyleBoxFlat at full health.
@export var full_fill_style: StyleBoxFlat = DEFAULT_FULL_FILL_STYLE:
	set(value):
		_reconnect_style_changed(full_fill_style, value)
		full_fill_style = value
		_refresh_from_component(false)

## Fill StyleBoxFlat at mid health.
@export var med_fill_style: StyleBoxFlat = DEFAULT_MED_FILL_STYLE:
	set(value):
		_reconnect_style_changed(med_fill_style, value)
		med_fill_style = value
		_refresh_from_component(false)

## Fill StyleBoxFlat at low health (<= 15%).
@export var low_fill_style: StyleBoxFlat = DEFAULT_LOW_FILL_STYLE:
	set(value):
		_reconnect_style_changed(low_fill_style, value)
		low_fill_style = value
		_refresh_from_component(false)

## Editor-only ratio (0.0 to 1.0) to preview Full -> Med -> Low transitions in the 2D viewport.
@export_range(0.0, 1.0, 0.01) var preview_ratio: float = 1.0:
	set(value):
		preview_ratio = clampf(value, 0.0, 1.0)
		if Engine.is_editor_hint():
			_refresh_from_component(false)

@onready var ui_layer: Node2D = $UILayer
@onready var health_bar: ProgressBar = $UILayer/HealthBar
@onready var health_label: Label = $UILayer/HealthBar/HealthLabel

var _displayed_value: float = 0.0
var _last_max_health: int = 1
var _last_current_health: int = 1
var _bar_tween: Tween = null
var _cached_fill_style: StyleBoxFlat = null
var _cached_fill_template: StyleBoxFlat = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not resized.is_connected(_sync_bar_size):
		resized.connect(_sync_bar_size)
	if Engine.is_editor_hint():
		var cfg: GridConfig = GridConfig.get_shared()
		if not cfg.changed.is_connected(_sync_bar_size):
			cfg.changed.connect(_sync_bar_size)
		_connect_style_changed(background_style)
		_connect_style_changed(full_fill_style)
		_connect_style_changed(med_fill_style)
		_connect_style_changed(low_fill_style)

	_connect_health_component()
	_apply_static_styles()
	_sync_bar_size()
	_refresh_from_component(false)


## Binds this bar to a HealthComponent at runtime and immediately syncs its visuals.
func bind_health_component(comp: HealthComponent) -> void:
	health_component = comp


func _connect_health_component() -> void:
	if Engine.is_editor_hint() or health_component == null:
		return
	if not health_component.health_changed.is_connected(_on_health_changed):
		health_component.health_changed.connect(_on_health_changed)
	if not health_component.damaged.is_connected(_on_damaged):
		health_component.damaged.connect(_on_damaged)
	if not health_component.healed.is_connected(_on_healed):
		health_component.healed.connect(_on_healed)
	if not health_component.max_health_changed.is_connected(_on_max_health_changed):
		health_component.max_health_changed.connect(_on_max_health_changed)


func _disconnect_health_component() -> void:
	if Engine.is_editor_hint() or health_component == null:
		return
	if health_component.health_changed.is_connected(_on_health_changed):
		health_component.health_changed.disconnect(_on_health_changed)
	if health_component.damaged.is_connected(_on_damaged):
		health_component.damaged.disconnect(_on_damaged)
	if health_component.healed.is_connected(_on_healed):
		health_component.healed.disconnect(_on_healed)
	if health_component.max_health_changed.is_connected(_on_max_health_changed):
		health_component.max_health_changed.disconnect(_on_max_health_changed)


func _on_health_changed(current_hp: int, max_hp: int) -> void:
	var was_full: bool = _last_current_health >= _last_max_health
	var now_full: bool = current_hp >= max_hp
	_last_current_health = current_hp
	_last_max_health = maxi(1, max_hp)
	_update_bar(current_hp, max_hp, not (was_full and now_full))


func _on_damaged(amount: int, _remaining: int) -> void:
	if amount > 0:
		_spawn_popup("-%d" % amount, POPUP_DAMAGE_COLOR)


func _on_healed(amount: int, _new_health: int) -> void:
	if amount > 0:
		_spawn_popup("+%d" % amount, POPUP_HEAL_COLOR)


func _on_max_health_changed(delta: int, _new_max: int) -> void:
	if delta > 0:
		_spawn_popup("+%d Max" % delta, POPUP_HEAL_COLOR)
	elif delta < 0:
		_spawn_popup("%d Max" % delta, POPUP_DAMAGE_COLOR)


func _refresh_from_component(animate: bool) -> void:
	if not is_node_ready():
		return
	var max_hp: int = 3
	var cur_hp: int = max_hp
	if health_component != null:
		if Engine.is_editor_hint():
			var raw_max: Variant = health_component.get(&"max_health")
			max_hp = maxi(1, int(raw_max)) if raw_max != null else 3
			cur_hp = max_hp
		else:
			max_hp = health_component.max_health
			cur_hp = health_component.current_health
	_last_max_health = maxi(1, max_hp)
	_last_current_health = cur_hp
	_update_bar(cur_hp, max_hp, animate)


func _connect_style_changed(style: StyleBoxFlat) -> void:
	if Engine.is_editor_hint() and style != null and not style.changed.is_connected(_on_style_changed):
		style.changed.connect(_on_style_changed)


func _reconnect_style_changed(old_style: StyleBoxFlat, new_style: StyleBoxFlat) -> void:
	if old_style != null and old_style != new_style and old_style.changed.is_connected(_on_style_changed):
		old_style.changed.disconnect(_on_style_changed)
	_connect_style_changed(new_style)


func _on_style_changed() -> void:
	_cached_fill_template = null
	_apply_static_styles()
	_refresh_from_component(false)


func _apply_static_styles() -> void:
	if not is_node_ready() or health_bar == null:
		return
	var bg_s: StyleBoxFlat = background_style if background_style != null else DEFAULT_BG_STYLE
	health_bar.add_theme_stylebox_override(&"background", bg_s)


func _sync_ui_visibility() -> void:
	if not is_node_ready():
		return
	if ui_layer != null:
		if Engine.is_editor_hint():
			var preview_cur: int = roundi(preview_ratio * float(_last_max_health))
			ui_layer.visible = preview_cur > 0
		else:
			ui_layer.visible = _last_current_health > 0 and (show_health_bar_when_full or _last_current_health < _last_max_health)
	if health_label != null:
		health_label.visible = show_health_text


func _sync_bar_size() -> void:
	if not is_node_ready() or health_bar == null:
		return
	health_bar.position = Vector2.ZERO
	health_bar.size = size * WorldUI.get_inverse_ui_scale()


func _update_bar(current_hp: int, max_hp: int, animate: bool) -> void:
	var clamped_max: int = maxi(1, max_hp)
	var display_cur: int = clampi(current_hp, 0, clamped_max)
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
		_bar_tween.tween_method(_apply_bar_visuals, start_value, target_value, BAR_TWEEN_DURATION) \
			.set_trans(Tween.TRANS_CUBIC) \
			.set_ease(Tween.EASE_OUT)
		_bar_tween.finished.connect(_sync_ui_visibility)
	else:
		_sync_ui_visibility()
		_apply_bar_visuals(target_value)


func _apply_bar_visuals(displayed_val: float) -> void:
	_displayed_value = displayed_val
	if health_bar == null:
		return

	var clamped_max: int = maxi(1, _last_max_health)
	health_bar.value = displayed_val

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

	if _cached_fill_style == null or _cached_fill_template != template:
		_cached_fill_template = template
		_cached_fill_style = template.duplicate() as StyleBoxFlat
		health_bar.add_theme_stylebox_override(&"fill", _cached_fill_style)

	if color_t >= 0.5:
		var seg_t: float = (color_t - 0.5) * 2.0
		_cached_fill_style.bg_color = med_s.bg_color.lerp(full_s.bg_color, seg_t)
		_cached_fill_style.border_color = med_s.border_color.lerp(full_s.border_color, seg_t)
	else:
		var seg_t: float = color_t * 2.0
		_cached_fill_style.bg_color = low_s.bg_color.lerp(med_s.bg_color, seg_t)
		_cached_fill_style.border_color = low_s.border_color.lerp(med_s.border_color, seg_t)


func _spawn_popup(text: String, color: Color) -> void:
	if not show_health_popup or Engine.is_editor_hint() or text.is_empty() or not is_inside_tree():
		return
	var popup_host: Node = get_viewport()
	if popup_host == null:
		return
	var popup: FloatingText = FLOATING_TEXT_SCENE.instantiate() as FloatingText
	if popup == null:
		return
	popup_host.add_child(popup)
	popup.global_position = global_position + Vector2(size.x * 0.5, -2.0)
	popup.show_popup(text, color, 36)
