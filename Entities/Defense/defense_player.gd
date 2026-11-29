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
## Emitted when a player consumable upgrade (speed boost) is applied.
signal consumable_applied(upgrade: UpgradeItemData)
## Emitted when Break Mode is toggled on or off.
signal break_mode_changed(active: bool)
## Emitted when the player presses break outside Break Mode so DefenseLevel can pick up a nearby box or enter Break Mode.
signal break_requested(world_pos: Vector2)
## Emitted in Break Mode when the player presses break or defense_attack so DefenseLevel can break a targeted turret.
signal break_action_requested(world_pos: Vector2, from_attack_key: bool)

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(20.0, 250.0, 5.0) var move_speed: float = 95.0
## Distance ahead of the player's footprint to probe for a ledge.
@export_range(2.0, 16.0, 0.5) var ledge_probe_distance: float = 7.5

@export_group("Auto-Jump")
## Maximum sunken path width (in cells) the player can auto-jump across.
@export_range(1, 4, 1) var max_jump_gap_cells: int = 2
## Distance inside the target platform cell to land so turning around doesn't immediately re-trigger a ledge.
@export_range(2.0, 16.0, 0.5) var landing_inset: float = 10.5
## Seconds the player must push into a ledge before auto-jumping, allowing quick taps to turn and attack at edges.
@export_range(0.0, 0.5, 0.01) var ledge_jump_hold_delay: float = 0.12
## Time window in seconds for a double-tap in the same direction to immediately jump (ignoring hold delay and cooldown).
@export_range(0.1, 0.6, 0.02) var double_tap_jump_window: float = 0.28
## Cooldown in seconds after landing before another auto-jump can trigger.
@export_range(0.0, 1.0, 0.02) var jump_cooldown_duration: float = 0.25
## Base jump duration in seconds for a standard 1-cell gap (scales slightly for diagonal jumps).
@export_range(0.12, 0.6, 0.02) var base_jump_duration: float = 0.26
## Peak visual lift in pixels above the raised platform during a jump.
@export_range(4.0, 30.0, 1.0) var jump_height: float = 15.0
## Peak player sprite scale multiplier at the apex of a jump.
@export_range(1.0, 1.35, 0.01) var jump_peak_player_scale: float = 1.15
## Minimum shadow scale multiplier at the apex of a jump.
@export_range(0.25, 1.0, 0.05) var jump_peak_shadow_scale: float = 0.55

@export_group("Hammer Combat")
## Fraction of each zombie's max HP dealt per hammer swing (clamped to at least 1 damage).
@export_range(0.01, 1.0, 0.01) var hammer_damage_percent: float = 0.15
## Knockback distance in pixels pushed backward along the zombie's path on hit.
@export_range(0.0, 32.0, 1.0) var hammer_knockback_px: float = 10.0
## Duration in seconds the player is locked in place while swinging the hammer.
@export_range(0.1, 1.0, 0.02) var hammer_attack_lock_duration: float = 0.28
## Minimum time in seconds between consecutive hammer swings.
@export_range(0.1, 1.5, 0.05) var hammer_attack_cooldown: float = 0.45
## Seconds the player keeps the hammer in hand after swinging or exiting Break Mode before putting it away.
@export_range(0.5, 10.0, 0.25) var hammer_hold_duration: float = 3.0
## Sound effect played when swinging the hammer.
@export var hammer_sfx: AudioStream = preload("res://Music/SFX/hammer.wav")
## Volume in dB for the hammer swing SFX.
@export_range(-40.0, 12.0, 0.5) var hammer_sfx_volume_db: float = -4.0
## Random pitch jitter (+/-) applied to hammer swing SFX.
@export_range(0.0, 0.3, 0.01) var hammer_sfx_pitch_variation: float = 0.08

const BREAK_BADGE_COLOR: Color = Color(1.0, 0.32, 0.32, 1.0)

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var shadow: Polygon2D = $Shadow
@onready var carried_tag_label: Label = $UILayer/CarriedTagLabel
@onready var hammer_audio_player: AudioStreamPlayer2D = $HammerAudioPlayer
@onready var hammer_pivot: Node2D = $HammerPivot
@onready var hammer_hitbox: Area2D = $HammerPivot/HammerHitbox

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
var _move_hold_elapsed: float = 0.0
var _move_hold_dir: Vector2 = Vector2.ZERO
var _last_tap_dir: Vector2 = Vector2.ZERO
var _last_tap_time_remaining: float = 0.0
var _double_tap_jump_ready: bool = false
var _land_tween: Tween = null
var _flash_tween: Tween = null
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _base_shadow_pos: Vector2 = Vector2.ZERO

var _permanent_speed_multiplier: float = 1.0
var _timed_speed_multiplier: float = 1.0
var _timed_speed_remaining: float = 0.0
var _carried_display_item: UpgradeItemData = null
var _base_carried_stylebox: StyleBox = null

var _is_break_mode: bool = false
var _has_hammer_out: bool = false
var _hammer_hold_remaining: float = 0.0
var _is_attacking: bool = false
var _hammer_swing_hits_zombies: bool = false
var _swing_hit_zombie_ids: Dictionary = {}
var _attack_lock_remaining: float = 0.0
var _attack_cooldown_remaining: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	_rng.randomize()
	if sprite != null:
		_base_sprite_pos = sprite.position
	if shadow != null:
		_base_shadow_pos = shadow.position
	if carried_tag_label != null:
		_base_carried_stylebox = carried_tag_label.get_theme_stylebox(&"normal")
	if hammer_hitbox != null:
		hammer_hitbox.monitoring = false
		if not hammer_hitbox.area_entered.is_connected(_on_hammer_hitbox_area_entered):
			hammer_hitbox.area_entered.connect(_on_hammer_hitbox_area_entered)
	_sync_hammer_pivot_rotation()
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
	_move_hold_elapsed = 0.0
	_move_hold_dir = Vector2.ZERO
	_last_tap_dir = Vector2.ZERO
	_last_tap_time_remaining = 0.0
	_double_tap_jump_ready = false
	velocity = Vector2.ZERO
	if _grid != null:
		global_position = _grid.cell_to_world(cell)
	_apply_grounded_visuals()


## Returns true while the player is mid-air jumping across a sunken path gap.
func is_jumping() -> bool:
	return _is_jumping


## Returns true while Break Mode is active.
func is_break_mode() -> bool:
	return _is_break_mode


## Returns true while the player is holding the hammer out.
func has_hammer_out() -> bool:
	return _has_hammer_out


## Returns true while the player is locked in a hammer swing animation.
func is_attacking() -> bool:
	return _is_attacking


## Enters Break Mode (requires empty hands), keeping the hammer out until a turret is broken or cancelled.
func enter_break_mode() -> void:
	if _carried_display_item != null or _is_break_mode:
		return
	_is_break_mode = true
	_has_hammer_out = true
	_hammer_hold_remaining = hammer_hold_duration
	_apply_carried_tag_label()
	break_mode_changed.emit(true)


## Exits Break Mode, either keeping the hammer out for hammer_hold_duration or putting it away immediately.
func exit_break_mode(keep_hammer_briefly: bool = true) -> void:
	var was_break: bool = _is_break_mode
	_is_break_mode = false
	if keep_hammer_briefly and _has_hammer_out and _carried_display_item == null:
		_hammer_hold_remaining = hammer_hold_duration
	else:
		_has_hammer_out = false
		_hammer_hold_remaining = 0.0
	_apply_carried_tag_label()
	if was_break:
		break_mode_changed.emit(false)


## Plays the hammer swing animation + SFX, optionally damaging zombies in front of facing_direction.
## Returns true if the swing started.
func perform_hammer_swing(hit_zombies: bool = true, face_target: Vector2 = Vector2.ZERO) -> bool:
	if _carried_display_item != null or _is_jumping or _is_attacking or _attack_cooldown_remaining > 0.0:
		return false

	if not face_target.is_zero_approx():
		var to_target: Vector2 = face_target - global_position
		if not to_target.is_zero_approx():
			facing_direction = to_target.normalized()

	_is_attacking = true
	_hammer_swing_hits_zombies = hit_zombies
	_swing_hit_zombie_ids.clear()
	_attack_lock_remaining = hammer_attack_lock_duration
	_attack_cooldown_remaining = maxf(hammer_attack_cooldown, hammer_attack_lock_duration)
	_has_hammer_out = true
	_hammer_hold_remaining = hammer_hold_duration
	velocity = Vector2.ZERO

	_sync_hammer_pivot_rotation()
	_play_attack_animation()
	_play_hammer_sfx()
	if hit_zombies and hammer_hitbox != null:
		hammer_hitbox.monitoring = true
		_check_hammer_hitbox_overlaps()
	return true


## Updates the floating carried-item badge shown above the player (null clears it).
func set_carried_item_display(item: UpgradeItemData) -> void:
	_carried_display_item = item
	if _carried_display_item != null:
		if _is_break_mode:
			exit_break_mode(false)
		else:
			_has_hammer_out = false
			_hammer_hold_remaining = 0.0
	_apply_carried_tag_label()


## Applies an UpgradePlayerData speed-boost consumable to DefensePlayer.
func apply_consumable_upgrade(upgrade: UpgradePlayerData) -> bool:
	if upgrade == null or upgrade.speed_boost_multiplier <= 1.0:
		return false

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
	if _last_tap_time_remaining > 0.0:
		_last_tap_time_remaining = maxf(0.0, _last_tap_time_remaining - delta)
	if _attack_cooldown_remaining > 0.0:
		_attack_cooldown_remaining = maxf(0.0, _attack_cooldown_remaining - delta)
	if _timed_speed_remaining > 0.0:
		_timed_speed_remaining = maxf(0.0, _timed_speed_remaining - delta)
		if _timed_speed_remaining <= 0.0:
			_timed_speed_multiplier = 1.0

	if _has_hammer_out and not _is_break_mode and not _is_attacking:
		_hammer_hold_remaining = maxf(0.0, _hammer_hold_remaining - delta)
		if _hammer_hold_remaining <= 0.0:
			_has_hammer_out = false

	# Track double-taps in the same direction so a quick double-press jumps immediately.
	var just_pressed_dir: Vector2 = Vector2(
		(1.0 if Input.is_action_just_pressed(&"defense_right") else 0.0) - (1.0 if Input.is_action_just_pressed(&"defense_left") else 0.0),
		(1.0 if Input.is_action_just_pressed(&"defense_down") else 0.0) - (1.0 if Input.is_action_just_pressed(&"defense_up") else 0.0)
	)
	if not just_pressed_dir.is_zero_approx():
		just_pressed_dir = just_pressed_dir.normalized()
		if _last_tap_time_remaining > 0.0 and _last_tap_dir.dot(just_pressed_dir) > 0.7:
			_double_tap_jump_ready = true
			_last_tap_time_remaining = 0.0
		else:
			_double_tap_jump_ready = false
			_last_tap_dir = just_pressed_dir
			_last_tap_time_remaining = double_tap_jump_window

	# Input.get_vector normalizes diagonal input so speed never exceeds move_speed.
	var input_dir: Vector2 = Input.get_vector(
		&"defense_left",
		&"defense_right",
		&"defense_up",
		&"defense_down"
	)
	if input_dir.is_zero_approx():
		_move_hold_elapsed = 0.0
		_move_hold_dir = Vector2.ZERO
		_double_tap_jump_ready = false
	elif _move_hold_dir.dot(input_dir) > 0.5:
		_move_hold_elapsed += delta
		_move_hold_dir = input_dir
	else:
		_move_hold_elapsed = delta
		_move_hold_dir = input_dir

	if _is_jumping:
		_process_jump(delta)
		_update_animation(true)
		return

	if _is_attacking:
		_attack_lock_remaining = maxf(0.0, _attack_lock_remaining - delta)
		velocity = Vector2.ZERO
		if _hammer_swing_hits_zombies:
			_check_hammer_hitbox_overlaps()
		if _attack_lock_remaining <= 0.0:
			_end_hammer_swing()
			_update_animation(false)
		return

	var interacted_this_frame: bool = false
	if Input.is_action_just_pressed(&"defense_interact"):
		if _is_break_mode:
			exit_break_mode(true)
		interact_requested.emit(global_position)
		interacted_this_frame = true

	if _carried_display_item != null:
		if not interacted_this_frame and (Input.is_action_just_pressed(&"defense_attack") or Input.is_action_just_pressed(&"break")):
			interact_requested.emit(global_position)
	else:
		if Input.is_action_just_pressed(&"break"):
			if _is_break_mode:
				break_action_requested.emit(global_position, false)
			else:
				break_requested.emit(global_position)
		elif Input.is_action_just_pressed(&"defense_attack"):
			if _is_break_mode:
				break_action_requested.emit(global_position, true)
			else:
				perform_hammer_swing(true)

	if _is_attacking:
		return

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


func _move_on_platforms(input_dir: Vector2, _delta: float) -> void:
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

	# Approached a ledge or border: double-tapping or holding a direction past ledge_jump_hold_delay
	# jumps immediately (ignoring jump_cooldown), while single quick taps stay grounded to turn and hammer.
	var can_instant_jump: bool = _double_tap_jump_ready or _move_hold_elapsed >= ledge_jump_hold_delay
	if can_instant_jump or (_jump_cooldown <= 0.0 and ledge_jump_hold_delay <= 0.0):
		var jump_info: Dictionary = _grid.find_jump_landing(
			global_position,
			input_dir,
			eff_probe,
			max_jump_gap_cells,
			eff_inset
		)
		if jump_info["can_jump"]:
			_double_tap_jump_ready = false
			_start_jump(jump_info["landing_pos"])
			return

	# Unjumpable edge (or quick tap at a ledge): slide smoothly along any free axis while keeping feet inside the tile.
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
		velocity = Vector2.ZERO


func _start_jump(landing_pos: Vector2) -> void:
	if _land_tween != null and _land_tween.is_valid():
		_land_tween.kill()

	_is_jumping = true
	z_index = 1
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
	_jump_cooldown = jump_cooldown_duration
	global_position = _jump_end
	_apply_grounded_visuals()

	# Subtle landing squash for tactile jump feedback.
	sprite.scale = Vector2(1.12, 0.88)
	_land_tween = create_tween()
	_land_tween.tween_property(sprite, "scale", Vector2.ONE, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	jump_landed.emit(_jump_end)


func _apply_grounded_visuals() -> void:
	z_index = 0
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
	if upgrade.speed_boost_multiplier > 1.0:
		return "+Speed"
	return upgrade.short_tag


func _spawn_floating_text(text: String, color: Color) -> void:
	var ui_node: WorldUI = WorldUI.new()
	ui_node.z_as_relative = false
	ui_node.z_index = 20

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
	ui_node.add_child(label)
	add_child(ui_node)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 22.0 * ui_ref_scale, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.4)
	tween.chain().tween_callback(ui_node.queue_free)


func _apply_carried_tag_label() -> void:
	if carried_tag_label == null:
		return
	if _carried_display_item != null and not _carried_display_item.short_tag.is_empty():
		carried_tag_label.visible = true
		carried_tag_label.text = _carried_display_item.short_tag
		carried_tag_label.add_theme_color_override(&"font_color", _carried_display_item.accent_color)
		if _base_carried_stylebox is StyleBoxFlat:
			var tinted_style: StyleBoxFlat = _base_carried_stylebox.duplicate() as StyleBoxFlat
			tinted_style.border_color = _carried_display_item.accent_color
			carried_tag_label.add_theme_stylebox_override(&"normal", tinted_style)
		return

	if _is_break_mode:
		carried_tag_label.visible = true
		carried_tag_label.text = "BREAK"
		carried_tag_label.add_theme_color_override(&"font_color", BREAK_BADGE_COLOR)
		if _base_carried_stylebox is StyleBoxFlat:
			var break_style: StyleBoxFlat = _base_carried_stylebox.duplicate() as StyleBoxFlat
			break_style.border_color = BREAK_BADGE_COLOR
			carried_tag_label.add_theme_stylebox_override(&"normal", break_style)
		return

	carried_tag_label.visible = false


func _end_hammer_swing() -> void:
	_is_attacking = false
	_hammer_swing_hits_zombies = false
	_swing_hit_zombie_ids.clear()
	if hammer_hitbox != null:
		hammer_hitbox.monitoring = false


func _sync_hammer_pivot_rotation() -> void:
	if hammer_pivot == null:
		return
	if absf(facing_direction.x) > absf(facing_direction.y):
		hammer_pivot.rotation = -PI * 0.5 if facing_direction.x > 0.0 else PI * 0.5
	else:
		hammer_pivot.rotation = PI if facing_direction.y < 0.0 else 0.0


func _check_hammer_hitbox_overlaps() -> void:
	if hammer_hitbox == null or not hammer_hitbox.monitoring:
		return
	for area: Area2D in hammer_hitbox.get_overlapping_areas():
		_try_hit_zombie_area(area)


func _on_hammer_hitbox_area_entered(area: Area2D) -> void:
	if not _is_attacking or not _hammer_swing_hits_zombies:
		return
	_try_hit_zombie_area(area)


func _try_hit_zombie_area(area: Area2D) -> void:
	if area == null:
		return
	var zombie: Zombie = area.get_parent() as Zombie
	if zombie == null or not is_instance_valid(zombie):
		return
	var z_id: int = zombie.get_instance_id()
	if _swing_hit_zombie_ids.has(z_id):
		return
	_swing_hit_zombie_ids[z_id] = true

	var max_hp: int = zombie.health_component.max_health if zombie.health_component != null else 1
	var damage: int = maxi(1, roundi(float(max_hp) * hammer_damage_percent))
	zombie.take_damage(damage, "Employee Hammer")
	if is_instance_valid(zombie) and hammer_knockback_px > 0.0:
		zombie.apply_knockback(hammer_knockback_px * _grid_scale)


func _play_hammer_sfx() -> void:
	if hammer_audio_player == null or hammer_sfx == null:
		return
	hammer_audio_player.stream = hammer_sfx
	hammer_audio_player.volume_db = hammer_sfx_volume_db
	if hammer_sfx_pitch_variation > 0.0:
		hammer_audio_player.pitch_scale = _rng.randf_range(
			maxf(0.1, 1.0 - hammer_sfx_pitch_variation),
			1.0 + hammer_sfx_pitch_variation
		)
	else:
		hammer_audio_player.pitch_scale = 1.0
	hammer_audio_player.play()


func _play_attack_animation() -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var anim_name: StringName
	if absf(facing_direction.x) > absf(facing_direction.y):
		anim_name = &"attack_left"
		sprite.flip_h = facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		anim_name = &"attack_up" if facing_direction.y < 0.0 else &"attack_down"

	if sprite.sprite_frames.has_animation(anim_name):
		sprite.play(anim_name)
		sprite.frame = 0
		sprite.frame_progress = 0.0


func _update_animation(is_moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null or _is_attacking:
		return

	var base_anim: StringName
	if absf(facing_direction.x) > absf(facing_direction.y):
		base_anim = &"walk_left" if is_moving else &"idle_left"
		sprite.flip_h = facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		if facing_direction.y < 0.0:
			base_anim = &"walk_up" if is_moving else &"idle_up"
		else:
			base_anim = &"walk_down" if is_moving else &"idle_down"

	var target_anim: StringName = base_anim
	if _has_hammer_out:
		var hammer_anim: StringName = StringName("hammer_" + String(base_anim))
		if sprite.sprite_frames.has_animation(hammer_anim):
			target_anim = hammer_anim

	if not sprite.sprite_frames.has_animation(target_anim):
		return

	if sprite.animation != target_anim or not sprite.is_playing():
		var prev_str: String = String(sprite.animation)
		var next_str: String = String(target_anim)
		var sync_frame: bool = (
			prev_str != next_str
			and prev_str.trim_prefix("hammer_") == next_str.trim_prefix("hammer_")
		)
		var saved_frame: int = sprite.frame
		var saved_progress: float = sprite.frame_progress
		sprite.play(target_anim)
		if sync_frame:
			var frame_count: int = sprite.sprite_frames.get_frame_count(target_anim)
			if frame_count > 0:
				sprite.set_frame_and_progress(mini(saved_frame, frame_count - 1), saved_progress)
