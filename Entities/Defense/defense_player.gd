class_name DefensePlayer
extends CharacterBody2D
## Top-down defender hero for the tower defense side (LeftViewport).
## Moves freely across raised buildable platforms with normalized diagonal speed,
## automatically jumps across sunken zombie path ledges, and carries a single upgrade item at a time.

## Emitted when the player begins an auto-jump across a sunken path gap.
signal jump_started(from_pos: Vector2, to_pos: Vector2)
## Emitted when the player lands on the opposite raised platform.
signal jump_landed(landing_pos: Vector2)
## Emitted when the player presses defense_interact to pick up, place, equip, or consume an item.
signal interact_requested(world_pos: Vector2)
## Emitted when a player consumable upgrade (health/speed) is applied.
signal consumable_applied(upgrade: UpgradeItemData)

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(20.0, 250.0, 5.0) var move_speed: float = 95.0
## Distance ahead of the player's footprint to probe for a ledge.
@export_range(2.0, 16.0, 0.5) var ledge_probe_distance: float = 7.5

@export_group("Auto-Jump")
## Maximum sunken path width (in cells) the player can auto-jump across.
@export_range(1, 4, 1) var max_jump_gap_cells: int = 2
## Distance inside the target platform cell to land so the ledge doesn't immediately re-trigger.
@export_range(2.0, 16.0, 0.5) var landing_inset: float = 7.5
## Base jump duration in seconds for a standard 1-cell gap (scales slightly for diagonal jumps).
@export_range(0.12, 0.6, 0.02) var base_jump_duration: float = 0.26
## Peak visual lift in pixels above the raised platform during a jump.
@export_range(4.0, 30.0, 1.0) var jump_height: float = 15.0
## Peak player sprite scale multiplier at the apex of a jump.
@export_range(1.0, 1.35, 0.01) var jump_peak_player_scale: float = 1.15
## Minimum shadow scale multiplier at the apex of a jump.
@export_range(0.25, 1.0, 0.05) var jump_peak_shadow_scale: float = 0.55

const JUMP_COOLDOWN_DURATION: float = 0.08

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var shadow: Polygon2D = $Shadow
@onready var health_component: HealthComponent = $HealthComponent
@onready var carried_tag_label: Label = $UILayer/CarriedTagLabel

## Last non-zero normalized facing direction (used for path-trap targeting and future melee attacks).
var facing_direction: Vector2 = Vector2.DOWN

var _grid: DefenseGrid = null
var _grid_scale: float = 1.0
var _platform_elevation: float = 0.0
var _is_jumping: bool = false
var _jump_start: Vector2 = Vector2.ZERO
var _jump_end: Vector2 = Vector2.ZERO
var _jump_elapsed: float = 0.0
var _jump_duration: float = 0.0
var _jump_cooldown: float = 0.0
var _land_tween: Tween = null
var _flash_tween: Tween = null
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _base_shadow_pos: Vector2 = Vector2.ZERO

var _permanent_speed_multiplier: float = 1.0
var _timed_speed_multiplier: float = 1.0
var _timed_speed_remaining: float = 0.0
var _carried_display_item: UpgradeItemData = null
var _base_carried_stylebox: StyleBox = null


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	if sprite != null:
		_base_sprite_pos = sprite.position
	if shadow != null:
		_base_shadow_pos = shadow.position
	if carried_tag_label != null:
		_base_carried_stylebox = carried_tag_label.get_theme_stylebox(&"normal")
	_apply_carried_tag_label()
	_apply_grounded_visuals()
	_update_animation(false)


## Binds the player to the active DefenseGrid for trench depth and ledge queries.
func configure_grid(grid: DefenseGrid) -> void:
	_grid = grid
	if _grid != null:
		_grid_scale = GridConfig.get_shared().get_entity_scale_factor()
		_platform_elevation = float(_grid.platform_elevation)
	else:
		_grid_scale = 1.0
	if not _is_jumping:
		_apply_grounded_visuals()


## Places the player directly onto a logical grid cell center and cancels any active jump.
func set_grid_cell(cell: Vector2i) -> void:
	_is_jumping = false
	_jump_cooldown = 0.0
	velocity = Vector2.ZERO
	if _grid != null:
		global_position = _grid.cell_to_world(cell)
	_apply_grounded_visuals()


## Returns true while the player is mid-air jumping across a sunken path gap.
func is_jumping() -> bool:
	return _is_jumping


## Updates the floating carried-item badge shown above the player (null clears it).
func set_carried_item_display(item: UpgradeItemData) -> void:
	_carried_display_item = item
	_apply_carried_tag_label()


## Applies an UpgradePlayerData consumable (health recovery, max health increase, and/or speed boost).
func apply_consumable_upgrade(upgrade: UpgradePlayerData) -> bool:
	if upgrade == null:
		return false

	if health_component != null:
		if upgrade.max_health_bonus > 0:
			health_component.increase_max_health(upgrade.max_health_bonus, upgrade.heal_amount)
		elif upgrade.heal_amount > 0:
			health_component.heal(upgrade.heal_amount)

	if upgrade.speed_boost_multiplier > 1.0:
		apply_speed_boost(upgrade.speed_boost_multiplier, upgrade.speed_boost_duration)

	_play_buff_flash(upgrade.accent_color)
	_spawn_floating_text(_format_consumable_text(upgrade), upgrade.accent_color)
	consumable_applied.emit(upgrade)
	return true


## Applies a permanent (duration <= 0) or timed movement speed multiplier.
func apply_speed_boost(multiplier: float, duration: float = 0.0) -> void:
	if multiplier <= 1.0:
		return
	if duration <= 0.0:
		_permanent_speed_multiplier = minf(2.5, _permanent_speed_multiplier * multiplier)
	else:
		_timed_speed_multiplier = maxf(_timed_speed_multiplier, multiplier)
		_timed_speed_remaining = maxf(_timed_speed_remaining, duration)


func _physics_process(delta: float) -> void:
	if _jump_cooldown > 0.0:
		_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	if _timed_speed_remaining > 0.0:
		_timed_speed_remaining = maxf(0.0, _timed_speed_remaining - delta)
		if _timed_speed_remaining <= 0.0:
			_timed_speed_multiplier = 1.0

	if _is_jumping:
		_process_jump(delta)
		_update_animation(true)
		return

	if Input.is_action_just_pressed(&"defense_interact"):
		interact_requested.emit(global_position)

	# Input.get_vector normalizes diagonal input so speed never exceeds move_speed.
	var input_dir: Vector2 = Input.get_vector(
		&"defense_left",
		&"defense_right",
		&"defense_up",
		&"defense_down"
	)

	if input_dir.is_zero_approx():
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	facing_direction = input_dir.normalized()

	if _grid == null:
		velocity = input_dir * _get_effective_move_speed()
		move_and_slide()
		_update_animation(not velocity.is_zero_approx())
		return

	var prev_pos: Vector2 = global_position
	_move_on_platforms(input_dir, delta)
	var moved: bool = _is_jumping or not global_position.is_equal_approx(prev_pos)
	_update_animation(moved)


func _get_effective_move_speed() -> float:
	var boost: float = _permanent_speed_multiplier * _timed_speed_multiplier
	return move_speed * lerpf(1.0, _grid_scale, 0.5) * boost


func _get_effective_probe_distance() -> float:
	return ledge_probe_distance * _grid_scale


func _get_effective_landing_inset() -> float:
	return landing_inset * _grid_scale


func _get_local_platform_elevation() -> float:
	return _platform_elevation / maxf(0.01, scale.y)


func _move_on_platforms(input_dir: Vector2, delta: float) -> void:
	var eff_speed: float = _get_effective_move_speed()
	var eff_probe: float = _get_effective_probe_distance()
	var eff_inset: float = _get_effective_landing_inset()

	var probe_pos: Vector2 = global_position + input_dir * eff_probe
	if _grid.is_buildable_world_pos(probe_pos):
		var prev_pos: Vector2 = global_position
		velocity = input_dir * eff_speed
		move_and_slide()
		if not _grid.is_buildable_world_pos(global_position):
			global_position = prev_pos
		return

	# Approached a ledge or border: try auto-jumping across a sunken path gap first.
	if _jump_cooldown <= 0.0:
		var jump_info: Dictionary = _grid.find_jump_landing(
			global_position,
			input_dir,
			eff_probe,
			max_jump_gap_cells,
			eff_inset
		)
		if jump_info["can_jump"]:
			_start_jump(jump_info["landing_pos"])
			return

	# Unjumpable edge (screen boundary or lengthwise corridor): slide smoothly along free axis.
	var slide_vel: Vector2 = Vector2.ZERO
	if not is_zero_approx(input_dir.x):
		var x_probe: Vector2 = global_position + Vector2(signf(input_dir.x) * eff_probe, 0.0)
		if _grid.is_buildable_world_pos(x_probe):
			slide_vel.x = input_dir.x * eff_speed
	if not is_zero_approx(input_dir.y):
		var y_probe: Vector2 = global_position + Vector2(0.0, signf(input_dir.y) * eff_probe)
		if _grid.is_buildable_world_pos(y_probe):
			slide_vel.y = input_dir.y * eff_speed

	if not slide_vel.is_zero_approx():
		var prev_pos: Vector2 = global_position
		velocity = slide_vel
		move_and_slide()
		if not _grid.is_buildable_world_pos(global_position):
			global_position = prev_pos
	else:
		# Allow tiny approach up to the ledge margin without crossing onto the path.
		var tiny_next: Vector2 = global_position + input_dir * eff_speed * delta
		if _grid.is_buildable_world_pos(tiny_next):
			global_position = tiny_next
		velocity = Vector2.ZERO


func _start_jump(landing_pos: Vector2) -> void:
	if _land_tween != null and _land_tween.is_valid():
		_land_tween.kill()

	_is_jumping = true
	_jump_start = global_position
	_jump_end = landing_pos
	_jump_elapsed = 0.0
	velocity = Vector2.ZERO

	# Scale jump duration gently for longer diagonal leaps so air speed feels consistent.
	var jump_dist: float = _jump_start.distance_to(_jump_end)
	var reference_dist: float = float(_grid.cell_size) + _get_effective_landing_inset() * 2.0
	var dist_ratio: float = clampf(jump_dist / maxf(1.0, reference_dist), 0.85, 1.45)
	_jump_duration = base_jump_duration * dist_ratio

	jump_started.emit(_jump_start, _jump_end)


func _process_jump(delta: float) -> void:
	_jump_elapsed += delta
	var t: float = clampf(_jump_elapsed / maxf(0.01, _jump_duration), 0.0, 1.0)
	var arc: float = 4.0 * t * (1.0 - t)
	var local_elev: float = _get_local_platform_elevation()

	global_position = _jump_start.lerp(_jump_end, t)

	# Raise the player sprite in a smooth arc and scale slightly up at the apex.
	sprite.position = _base_sprite_pos + Vector2(0.0, -arc * jump_height)
	var p_scale: float = lerpf(1.0, jump_peak_player_scale, arc)
	sprite.scale = Vector2(p_scale, p_scale)

	# Drop shadow into the sunken trench when directly over a path and shrink/fade with jump height.
	var over_trench: bool = _grid != null and _grid.is_path_cell(_grid.world_to_cell(global_position))
	var target_shadow_y: float = _base_shadow_pos.y + (local_elev * 0.65 if over_trench else 0.0)
	shadow.position = Vector2(_base_shadow_pos.x, lerpf(shadow.position.y, target_shadow_y, minf(1.0, delta * 24.0)))
	var s_scale: float = lerpf(1.0, jump_peak_shadow_scale, arc)
	shadow.scale = Vector2(s_scale, s_scale)
	shadow.modulate.a = lerpf(1.0, 0.45, arc)

	if t >= 1.0:
		_finish_jump()


func _finish_jump() -> void:
	_is_jumping = false
	_jump_cooldown = JUMP_COOLDOWN_DURATION
	global_position = _jump_end
	_apply_grounded_visuals()

	# Subtle landing squash for tactile jump feedback.
	sprite.scale = Vector2(1.12, 0.88)
	_land_tween = create_tween()
	_land_tween.tween_property(sprite, "scale", Vector2.ONE, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	jump_landed.emit(_jump_end)


func _apply_grounded_visuals() -> void:
	if sprite != null:
		sprite.position = _base_sprite_pos
		sprite.scale = Vector2.ONE
	if shadow != null:
		shadow.position = _base_shadow_pos
		shadow.scale = Vector2.ONE
		shadow.modulate.a = 1.0


func _play_buff_flash(color: Color) -> void:
	if sprite == null:
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	sprite.modulate = color
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, "modulate", Color.WHITE, 0.25)


func _format_consumable_text(upgrade: UpgradePlayerData) -> String:
	var parts: Array[String] = []
	if upgrade.max_health_bonus > 0:
		parts.append("+%d Max HP" % upgrade.max_health_bonus)
	elif upgrade.heal_amount > 0:
		parts.append("+%d HP" % upgrade.heal_amount)
	if upgrade.speed_boost_multiplier > 1.0:
		parts.append("+Speed")
	if parts.is_empty():
		return upgrade.short_tag
	return " ".join(parts)


func _spawn_floating_text(text: String, color: Color) -> void:
	var ui_layer: WorldCanvasLayer = WorldCanvasLayer.new()
	ui_layer.layer = 20

	var ui_ref_scale: float = float(maxi(1, GridConfig.get_shared().viewport_pixel_scale))
	var label: Label = Label.new()
	label.text = text
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	label.offset_left = -80.0
	label.offset_top = -58.0 * ui_ref_scale - 12.0
	label.offset_right = 80.0
	label.offset_bottom = -58.0 * ui_ref_scale + 12.0
	label.add_theme_font_size_override(&"font_size", 18)
	label.add_theme_color_override(&"font_color", color)
	ui_layer.add_child(label)
	add_child(ui_layer)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 22.0 * ui_ref_scale, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.4)
	tween.chain().tween_callback(ui_layer.queue_free)


func _apply_carried_tag_label() -> void:
	if carried_tag_label == null:
		return
	if _carried_display_item == null or _carried_display_item.short_tag.is_empty():
		carried_tag_label.visible = false
		return

	carried_tag_label.visible = true
	carried_tag_label.text = _carried_display_item.short_tag
	carried_tag_label.add_theme_color_override(&"font_color", _carried_display_item.accent_color)
	if _base_carried_stylebox is StyleBoxFlat:
		var tinted_style: StyleBoxFlat = _base_carried_stylebox.duplicate() as StyleBoxFlat
		tinted_style.border_color = _carried_display_item.accent_color
		carried_tag_label.add_theme_stylebox_override(&"normal", tinted_style)


func _update_animation(is_moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var anim_name: StringName
	if absf(facing_direction.x) > absf(facing_direction.y):
		anim_name = &"walk_left" if is_moving else &"idle_left"
		sprite.flip_h = facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		if facing_direction.y < 0.0:
			anim_name = &"walk_up" if is_moving else &"idle_up"
		else:
			anim_name = &"walk_down" if is_moving else &"idle_down"

	if sprite.sprite_frames.has_animation(anim_name) and (sprite.animation != anim_name or not sprite.is_playing()):
		sprite.play(anim_name)
