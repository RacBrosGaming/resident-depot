class_name DefensePlayer
extends CharacterBody2D
## Top-down defender hero for the tower defense side (LeftViewport).
## Uses native CharacterBody2D.move_and_slide() against DefenseGrid/TopPlatformLayer edge physics,
## disables collision_mask while mid-air during auto-jumps across sunken path trenches,
## and drives hammer combat & input events upward via signals.

## Emitted when the player presses defense_interact to pick up, place, or consume an item.
signal interact_requested(world_pos: Vector2)
## Emitted when the player presses defense_attack outside Break Mode with empty hands.
signal attack_requested(world_pos: Vector2)
## Emitted when Break Mode is toggled on or off.
signal break_mode_changed(active: bool)
## Emitted when the player presses defense_break outside Break Mode.
signal break_requested(world_pos: Vector2)
## Emitted in Break Mode when the player presses defense_break or defense_attack.
signal break_action_requested(world_pos: Vector2, from_attack_key: bool)

enum State {
	NORMAL,
	JUMPING,
	ATTACKING,
}

const BREAK_BADGE_COLOR: Color = Color(1.0, 0.32, 0.32, 1.0)
const FLOATING_TEXT_SCENE: PackedScene = preload("res://shared/floating_text.tscn")

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(20.0, 250.0, 5.0) var move_speed: float = 95.0
## Distance ahead of the player's footprint to probe for a jumpable sunken-path ledge.
## Must exceed the 2px TopPlatformLayer edge wall + foot CollisionShape2D radius (7px) + safe_margin.
@export_range(2.0, 16.0, 0.5) var ledge_probe_distance: float = 11.0

@export_group("Auto-Jump")
## Maximum sunken path width (in cells) the player can auto-jump across.
@export_range(1, 4, 1) var max_jump_gap_cells: int = 2
## Distance inside the target platform cell to land so turning around doesn't immediately re-trigger a ledge.
@export_range(2.0, 16.0, 0.5) var landing_inset: float = 10.5
## Seconds the player must push into a ledge before auto-jumping.
@export_range(0.0, 0.5, 0.01) var ledge_jump_hold_delay: float = 0.12
## Base jump duration in seconds for a standard 1-cell gap.
@export_range(0.12, 0.6, 0.02) var base_jump_duration: float = 0.26
## Peak visual lift in pixels above the raised platform during a jump.
@export_range(4.0, 30.0, 1.0) var jump_height: float = 15.0
## Peak player sprite scale multiplier at the apex of a jump.
@export_range(1.0, 1.35, 0.01) var jump_peak_player_scale: float = 1.15
## Minimum shadow scale multiplier at the apex of a jump.
@export_range(0.25, 1.0, 0.05) var jump_peak_shadow_scale: float = 0.55

@export_group("Hammer Combat")
## Fraction of each zombie's max HP dealt per hammer swing (clamped to at least 1 damage).
@export_range(0.01, 1.0, 0.01) var hammer_damage_percent: float = 0.10
## Knockback distance in pixels pushed backward along the zombie's path on hit.
@export_range(0.0, 32.0, 1.0) var hammer_knockback_px: float = 6.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var shadow: Polygon2D = $Shadow
@onready var carried_tag_label: Label = $UILayer/CarriedTagLabel
@onready var hammer_audio_player: AudioStreamPlayer2D = $HammerAudioPlayer
@onready var hammer_pivot: Node2D = $HammerPivot
@onready var hammer_hitbox: Area2D = $HammerPivot/HammerHitbox
@onready var jump_cooldown_timer: Timer = $JumpCooldownTimer
@onready var double_tap_timer: Timer = $DoubleTapTimer
@onready var attack_lock_timer: Timer = $AttackLockTimer
@onready var attack_cooldown_timer: Timer = $AttackCooldownTimer
@onready var speed_boost_timer: Timer = $SpeedBoostTimer

## Last non-zero normalized facing direction.
var facing_direction: Vector2 = Vector2.DOWN

var _state: State = State.NORMAL
var _grid: DefenseGrid = null
var _grid_scale: float = 1.0
var _platform_elevation: float = 0.0
var _jump_start: Vector2 = Vector2.ZERO
var _jump_end: Vector2 = Vector2.ZERO
var _jump_elapsed: float = 0.0
var _jump_duration: float = 0.0
var _move_hold_elapsed: float = 0.0
var _move_hold_dir: Vector2 = Vector2.ZERO
var _last_tap_dir: Vector2 = Vector2.ZERO
var _double_tap_jump_ready: bool = false
var _land_tween: Tween = null
var _flash_tween: Tween = null
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _base_shadow_pos: Vector2 = Vector2.ZERO
var _base_z_index: int = 0

var _permanent_speed_multiplier: float = 1.0
var _timed_speed_multiplier: float = 1.0
var _carried_display_item: UpgradeItemData = null
var _cached_carried_stylebox: StyleBoxFlat = null
var _is_break_mode: bool = false
var _hammer_swing_hits_zombies: bool = false
var _swing_hit_zombie_ids: Dictionary = {}


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	_base_z_index = z_index
	if sprite != null:
		_base_sprite_pos = sprite.position
	if shadow != null:
		_base_shadow_pos = shadow.position
	if carried_tag_label != null:
		var base_sb: StyleBox = carried_tag_label.get_theme_stylebox(&"normal")
		if base_sb is StyleBoxFlat:
			_cached_carried_stylebox = base_sb.duplicate() as StyleBoxFlat
			carried_tag_label.add_theme_stylebox_override(&"normal", _cached_carried_stylebox)
	if hammer_hitbox != null:
		hammer_hitbox.monitoring = false
		if not hammer_hitbox.area_entered.is_connected(_on_hammer_hitbox_area_entered):
			hammer_hitbox.area_entered.connect(_on_hammer_hitbox_area_entered)
	if attack_lock_timer != null:
		attack_lock_timer.timeout.connect(_on_attack_lock_timeout)
	if speed_boost_timer != null:
		speed_boost_timer.timeout.connect(_on_speed_boost_timeout)

	_sync_hammer_pivot_rotation()
	_apply_carried_tag_label()
	_apply_grounded_visuals()
	_update_animation(false)


## Binds the player to the active DefenseGrid for trench depth and jump landing queries.
func configure_grid(grid: DefenseGrid) -> void:
	_grid = grid
	if _grid != null:
		_grid_scale = GridConfig.get_shared().get_entity_scale_factor()
		_platform_elevation = float(_grid.platform_elevation)
	else:
		_grid_scale = 1.0
	if _state != State.JUMPING:
		_apply_grounded_visuals()


## Places the player directly onto a logical grid cell center and cancels any active jump.
func set_grid_cell(cell: Vector2i) -> void:
	_state = State.NORMAL
	collision_mask = 1
	if jump_cooldown_timer != null:
		jump_cooldown_timer.stop()
	if double_tap_timer != null:
		double_tap_timer.stop()
	_move_hold_elapsed = 0.0
	_move_hold_dir = Vector2.ZERO
	_last_tap_dir = Vector2.ZERO
	_double_tap_jump_ready = false
	velocity = Vector2.ZERO
	if _grid != null:
		global_position = _grid.cell_to_world(cell)
	_apply_grounded_visuals()


## Returns true while the player is mid-air jumping across a sunken path gap.
func is_jumping() -> bool:
	return _state == State.JUMPING


## Returns true while Break Mode is active.
func is_break_mode() -> bool:
	return _is_break_mode


## Enters Break Mode (requires empty hands).
func enter_break_mode() -> void:
	if _carried_display_item != null or _is_break_mode:
		return
	_is_break_mode = true
	_apply_carried_tag_label()
	_swap_hammer_animation_variant()
	break_mode_changed.emit(true)


## Exits Break Mode.
func exit_break_mode() -> void:
	if not _is_break_mode:
		return
	_is_break_mode = false
	_apply_carried_tag_label()
	_swap_hammer_animation_variant()
	break_mode_changed.emit(false)


## Plays the hammer swing animation + SFX, optionally damaging zombies in front of facing_direction.
func perform_hammer_swing(hit_zombies: bool = true, face_target: Vector2 = Vector2.ZERO) -> bool:
	if _carried_display_item != null or _state != State.NORMAL:
		return false
	if attack_cooldown_timer != null and not attack_cooldown_timer.is_stopped():
		return false

	if not face_target.is_zero_approx():
		var to_target: Vector2 = face_target - global_position
		if not to_target.is_zero_approx():
			facing_direction = to_target.normalized()

	_state = State.ATTACKING
	_hammer_swing_hits_zombies = hit_zombies
	_swing_hit_zombie_ids.clear()
	velocity = Vector2.ZERO

	if attack_lock_timer != null:
		attack_lock_timer.start()
	if attack_cooldown_timer != null:
		attack_cooldown_timer.start()

	_sync_hammer_pivot_rotation()
	_play_attack_animation()
	if hammer_audio_player != null and hammer_audio_player.stream != null:
		hammer_audio_player.play()
	if hit_zombies and hammer_hitbox != null:
		hammer_hitbox.monitoring = true
		_check_hammer_hitbox_overlaps()
	return true


## Updates the floating carried-item badge shown above the player (null clears it).
func set_carried_item_display(item: UpgradeItemData) -> void:
	_carried_display_item = item
	if _carried_display_item != null and _is_break_mode:
		exit_break_mode()
	_apply_carried_tag_label()


## Applies an UpgradeConsumableData speed-boost consumable to DefensePlayer.
func apply_consumable_upgrade(upgrade: UpgradeConsumableData) -> bool:
	if upgrade == null or upgrade.speed_boost_multiplier <= 1.0:
		return false

	apply_speed_boost(upgrade.speed_boost_multiplier, upgrade.speed_boost_duration)
	_play_buff_flash(upgrade.accent_color)
	_spawn_floating_text("+Speed", upgrade.accent_color)
	return true


## Applies a permanent (duration <= 0) or timed movement speed multiplier.
func apply_speed_boost(multiplier: float, duration: float = 0.0) -> void:
	if multiplier <= 1.0:
		return
	if duration <= 0.0:
		_permanent_speed_multiplier = minf(2.5, _permanent_speed_multiplier * multiplier)
	else:
		_timed_speed_multiplier = maxf(_timed_speed_multiplier, multiplier)
		if speed_boost_timer != null:
			var next_duration: float = maxf(speed_boost_timer.time_left, duration)
			speed_boost_timer.start(next_duration)


func _physics_process(delta: float) -> void:
	# Track double-taps in the same direction so a quick double-press jumps immediately.
	var just_pressed_dir: Vector2 = Vector2(
		(1.0 if Input.is_action_just_pressed(&"defense_right") else 0.0) - (1.0 if Input.is_action_just_pressed(&"defense_left") else 0.0),
		(1.0 if Input.is_action_just_pressed(&"defense_down") else 0.0) - (1.0 if Input.is_action_just_pressed(&"defense_up") else 0.0)
	)
	if not just_pressed_dir.is_zero_approx():
		just_pressed_dir = just_pressed_dir.normalized()
		if double_tap_timer != null and not double_tap_timer.is_stopped() and _last_tap_dir.dot(just_pressed_dir) > 0.7:
			_double_tap_jump_ready = true
			double_tap_timer.stop()
		else:
			_double_tap_jump_ready = false
			_last_tap_dir = just_pressed_dir
			if double_tap_timer != null:
				double_tap_timer.start()

	var input_dir: Vector2 = Input.get_vector(&"defense_left", &"defense_right", &"defense_up", &"defense_down")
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

	if _state == State.JUMPING:
		_process_jump(delta)
		_update_animation(true)
		return

	if _state == State.ATTACKING:
		velocity = Vector2.ZERO
		if _hammer_swing_hits_zombies:
			_check_hammer_hitbox_overlaps()
		return

	_handle_action_inputs()
	if _state != State.NORMAL:
		return

	if input_dir.is_zero_approx():
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	facing_direction = input_dir.normalized()
	var prev_pos: Vector2 = global_position
	_move_on_platforms(input_dir)
	var moved: bool = _state == State.JUMPING or not global_position.is_equal_approx(prev_pos)
	_update_animation(moved)


func _handle_action_inputs() -> void:
	var interacted_this_frame: bool = false
	if Input.is_action_just_pressed(&"defense_interact"):
		if _is_break_mode:
			exit_break_mode()
		interact_requested.emit(global_position)
		interacted_this_frame = true

	if _carried_display_item != null:
		if not interacted_this_frame and (Input.is_action_just_pressed(&"defense_attack") or Input.is_action_just_pressed(&"defense_break")):
			interact_requested.emit(global_position)
	else:
		if Input.is_action_just_pressed(&"defense_break"):
			if _is_break_mode:
				break_action_requested.emit(global_position, false)
			else:
				break_requested.emit(global_position)
		elif Input.is_action_just_pressed(&"defense_attack"):
			if _is_break_mode:
				break_action_requested.emit(global_position, true)
			elif attack_requested.get_connections().is_empty():
				perform_hammer_swing(true)
			else:
				attack_requested.emit(global_position)


func _get_effective_move_speed() -> float:
	return move_speed * lerpf(1.0, _grid_scale, 0.5) * _permanent_speed_multiplier * _timed_speed_multiplier


func _move_on_platforms(input_dir: Vector2) -> void:
	var eff_speed: float = _get_effective_move_speed()
	if _grid == null:
		velocity = input_dir * eff_speed
		move_and_slide()
		return

	var move_dir: Vector2 = input_dir.normalized()
	var axis_scale: float = 1.0 / maxf(absf(move_dir.x), absf(move_dir.y))
	var eff_probe: float = ledge_probe_distance * _grid_scale * axis_scale
	var eff_inset: float = landing_inset * _grid_scale * axis_scale
	var probe_pos: Vector2 = global_position + move_dir * eff_probe

	if not _grid.is_buildable_world_pos(probe_pos):
		var cooldown_ready: bool = jump_cooldown_timer == null or jump_cooldown_timer.is_stopped()
		var can_instant_jump: bool = _double_tap_jump_ready or _move_hold_elapsed >= ledge_jump_hold_delay
		if can_instant_jump or (cooldown_ready and ledge_jump_hold_delay <= 0.0):
			var jump_info: Dictionary = _grid.find_jump_landing(
				global_position,
				move_dir,
				eff_probe,
				max_jump_gap_cells,
				eff_inset
			)
			if bool(jump_info["can_jump"]):
				_double_tap_jump_ready = false
				_start_jump(jump_info["landing_pos"] as Vector2)
				return

	# Native CharacterBody2D collision slides smoothly along TopPlatformLayer's 2px edge walls.
	velocity = input_dir * eff_speed
	move_and_slide()


func _start_jump(landing_pos: Vector2) -> void:
	if _land_tween != null and _land_tween.is_valid():
		_land_tween.kill()

	_state = State.JUMPING
	collision_mask = 0
	z_index = _base_z_index + 1
	_jump_start = global_position
	_jump_end = landing_pos
	_jump_elapsed = 0.0
	velocity = Vector2.ZERO

	var jump_dist: float = _jump_start.distance_to(_jump_end)
	var reference_dist: float = float(_grid.cell_size) + landing_inset * _grid_scale * 2.0
	var dist_ratio: float = clampf(jump_dist / maxf(1.0, reference_dist), 0.85, 1.45)
	_jump_duration = base_jump_duration * dist_ratio


func _process_jump(delta: float) -> void:
	_jump_elapsed += delta
	var t: float = clampf(_jump_elapsed / maxf(0.01, _jump_duration), 0.0, 1.0)
	var arc: float = 4.0 * t * (1.0 - t)
	var local_elev: float = _platform_elevation / maxf(0.01, scale.y)

	global_position = _jump_start.lerp(_jump_end, t)

	sprite.position = _base_sprite_pos + Vector2(0.0, -arc * jump_height)
	var p_scale: float = lerpf(1.0, jump_peak_player_scale, arc)
	sprite.scale = Vector2(p_scale, p_scale)

	var over_trench: bool = _grid != null and _grid.is_path_cell(_grid.world_to_cell(global_position))
	var target_shadow_y: float = _base_shadow_pos.y + (local_elev * 0.65 if over_trench else 0.0)
	shadow.position = Vector2(_base_shadow_pos.x, lerpf(shadow.position.y, target_shadow_y, minf(1.0, delta * 24.0)))
	var s_scale: float = lerpf(1.0, jump_peak_shadow_scale, arc)
	shadow.scale = Vector2(s_scale, s_scale)
	shadow.modulate.a = lerpf(1.0, 0.45, arc)

	if t >= 1.0:
		_finish_jump()


func _finish_jump() -> void:
	_state = State.NORMAL
	collision_mask = 1
	if jump_cooldown_timer != null:
		jump_cooldown_timer.start()
	global_position = _jump_end
	_apply_grounded_visuals()

	sprite.scale = Vector2(1.12, 0.88)
	_land_tween = create_tween()
	_land_tween.tween_property(sprite, ^"scale", Vector2.ONE, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _apply_grounded_visuals() -> void:
	z_index = _base_z_index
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
	_flash_tween.tween_property(sprite, ^"modulate", Color.WHITE, 0.25)


func _spawn_floating_text(text: String, color: Color) -> void:
	var popup: FloatingText = FLOATING_TEXT_SCENE.instantiate() as FloatingText
	if popup == null:
		return
	add_child(popup)
	popup.position = Vector2(0.0, -66.0)
	popup.show_popup(text, color)


func _apply_carried_tag_label() -> void:
	if carried_tag_label == null:
		return
	if _carried_display_item != null and not _carried_display_item.short_tag.is_empty():
		carried_tag_label.visible = true
		carried_tag_label.text = _carried_display_item.short_tag
		carried_tag_label.add_theme_color_override(&"font_color", _carried_display_item.accent_color)
		if _cached_carried_stylebox != null:
			_cached_carried_stylebox.border_color = _carried_display_item.accent_color
		return

	if _is_break_mode:
		carried_tag_label.visible = true
		carried_tag_label.text = "BREAK"
		carried_tag_label.add_theme_color_override(&"font_color", BREAK_BADGE_COLOR)
		if _cached_carried_stylebox != null:
			_cached_carried_stylebox.border_color = BREAK_BADGE_COLOR
		return

	carried_tag_label.visible = false


func _on_attack_lock_timeout() -> void:
	if _state != State.ATTACKING:
		return
	_state = State.NORMAL
	_hammer_swing_hits_zombies = false
	_swing_hit_zombie_ids.clear()
	if hammer_hitbox != null:
		hammer_hitbox.monitoring = false
	_update_animation(false)


func _on_speed_boost_timeout() -> void:
	_timed_speed_multiplier = 1.0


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
	if _state != State.ATTACKING or not _hammer_swing_hits_zombies:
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


func _strip_hammer_prefix(anim_name: StringName) -> StringName:
	var anim_str: String = String(anim_name)
	if anim_str.begins_with("hammer_"):
		return StringName(anim_str.substr(7))
	return anim_name


func _resolve_movement_animation(base_anim: StringName) -> StringName:
	if _is_break_mode and sprite != null and sprite.sprite_frames != null:
		var hammer_anim: StringName = StringName("hammer_" + String(base_anim))
		if sprite.sprite_frames.has_animation(hammer_anim):
			return hammer_anim
	return base_anim


func _swap_hammer_animation_variant() -> void:
	if sprite == null or sprite.sprite_frames == null or _state == State.ATTACKING:
		return
	var base_anim: StringName = _strip_hammer_prefix(sprite.animation)
	var target_anim: StringName = _resolve_movement_animation(base_anim)
	if target_anim == sprite.animation or not sprite.sprite_frames.has_animation(target_anim):
		return
	var prev_frame: int = sprite.frame
	var prev_progress: float = sprite.frame_progress
	var was_playing: bool = sprite.is_playing()
	sprite.play(target_anim)
	var frame_count: int = sprite.sprite_frames.get_frame_count(target_anim)
	if frame_count > 0:
		sprite.set_frame_and_progress(mini(prev_frame, frame_count - 1), prev_progress)
	if not was_playing:
		sprite.pause()


func _update_animation(is_moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null or _state == State.ATTACKING:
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

	var target_anim: StringName = _resolve_movement_animation(base_anim)
	if sprite.sprite_frames.has_animation(target_anim) and (sprite.animation != target_anim or not sprite.is_playing()):
		var preserve_frame: bool = _strip_hammer_prefix(sprite.animation) == base_anim and sprite.is_playing()
		var prev_frame: int = sprite.frame
		var prev_progress: float = sprite.frame_progress
		sprite.play(target_anim)
		if preserve_frame:
			var frame_count: int = sprite.sprite_frames.get_frame_count(target_anim)
			if frame_count > 0:
				sprite.set_frame_and_progress(mini(prev_frame, frame_count - 1), prev_progress)
