class_name DefensePlayer
extends CharacterBody2D
## Top-down defender hero for the tower defense side (LeftViewport).
## Moves freely across raised buildable platforms with normalized diagonal speed,
## and automatically jumps across sunken zombie path ledges with a parabolic height/shadow/scale arc.

## Emitted when the player begins an auto-jump across a sunken path gap.
signal jump_started(from_pos: Vector2, to_pos: Vector2)
## Emitted when the player lands on the opposite raised platform.
signal jump_landed(landing_pos: Vector2)
## Emitted when the player presses defense_attack to place a turret at their current position.
signal place_turret_requested(world_pos: Vector2)
## Emitted when the player presses defense_interact to pick up a nearby turret.
signal pickup_turret_requested(world_pos: Vector2)
## Emitted when the player fires their held weapon so DefenseLevel spawns the projectile.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://Entities/Towers/turret_projectile.tscn")

@export_group("Weapon")
## Active WeaponData resource used when the player has no turrets left to place.
@export var weapon_data: WeaponData = preload("res://Resources/default_gun.tres")
## Inward X offset (in pixels) applied to HandAnchor when walking/idling left or right in side profile.
@export_range(0.0, 12.0, 0.5) var side_hand_inset: float = 8.0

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
const GUN_SWITCH_DELAY: float = 0.15
const AIM_FLIP_HYSTERESIS: float = 6.0
const RETICLE_RADIUS: float = 9.0
const RETICLE_COLOR: Color = Color(1.0, 0.2, 0.2, 0.92)

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var shadow: Polygon2D = $Shadow
@onready var hand_anchor: Marker2D = $AnimatedSprite2D/HandAnchor
@onready var weapon_sprite: Sprite2D = $AnimatedSprite2D/HandAnchor/WeaponSprite
@onready var muzzle: Marker2D = $AnimatedSprite2D/HandAnchor/WeaponSprite/Muzzle
@onready var attack_component: TurretAttackComponent = $TurretAttackComponent

## Last non-zero normalized facing direction (useful for future aiming/shooting).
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
var _gun_active: bool = false
var _gun_switch_timer: float = 0.0
var _current_target: Node2D = null
var _aiming_left: bool = false
var _hand_anchor_base_pos: Vector2 = Vector2.ZERO
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _base_shadow_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	if sprite != null:
		_base_sprite_pos = sprite.position
	if shadow != null:
		_base_shadow_pos = shadow.position
	if hand_anchor != null:
		_hand_anchor_base_pos = hand_anchor.position
	attack_component.fire_requested.connect(_on_weapon_fire_requested)
	apply_weapon_data(weapon_data)
	_apply_grounded_visuals()
	_update_animation(false)


## Applies a new or upgraded WeaponData resource to the player's gun.
func apply_weapon_data(data: WeaponData) -> void:
	if data == null:
		return
	weapon_data = data
	if attack_component != null:
		attack_component.configure_from_weapon_data(data)
	if weapon_sprite != null:
		if data.texture != null:
			weapon_sprite.texture = data.texture
		weapon_sprite.modulate = data.tint


## Enables or disables the player's gun (active when no turrets remain to place).
func set_gun_active(active: bool) -> void:
	if active and not _gun_active:
		_gun_switch_timer = GUN_SWITCH_DELAY
	_gun_active = active
	if weapon_sprite != null:
		weapon_sprite.visible = _gun_active
	if not _gun_active:
		_current_target = null
	queue_redraw()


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


func _physics_process(delta: float) -> void:
	if _jump_cooldown > 0.0:
		_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	if _gun_switch_timer > 0.0:
		_gun_switch_timer = maxf(0.0, _gun_switch_timer - delta)

	attack_component.tick_cooldown(delta)
	_update_gun_targeting()

	if _is_jumping:
		_process_jump(delta)
		_update_animation(true)
		return

	if Input.is_action_just_pressed(&"defense_interact"):
		pickup_turret_requested.emit(global_position)
	elif _gun_active:
		if _gun_switch_timer <= 0.0 and Input.is_action_pressed(&"defense_attack"):
			attack_component.try_fire(_current_target)
	elif Input.is_action_just_pressed(&"defense_attack"):
		place_turret_requested.emit(global_position)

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
		velocity = input_dir * move_speed
		move_and_slide()
		_update_animation(not velocity.is_zero_approx())
		return

	var prev_pos: Vector2 = global_position
	_move_on_platforms(input_dir, delta)
	var moved: bool = _is_jumping or not global_position.is_equal_approx(prev_pos)
	_update_animation(moved)


func _get_effective_move_speed() -> float:
	return move_speed * lerpf(1.0, _grid_scale, 0.5)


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
	# HandAnchor and WeaponSprite inherit AnimatedSprite2D's position and scale automatically.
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
	if weapon_sprite != null:
		weapon_sprite.visible = _gun_active
	if shadow != null:
		shadow.position = _base_shadow_pos
		shadow.scale = Vector2.ONE
		shadow.modulate.a = 1.0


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


func _update_gun_targeting() -> void:
	if not _gun_active:
		return

	# Use the player's stable body center (not the moving HandAnchor) for target acquisition
	# and left/right hand-side selection with hysteresis so targets directly above/below don't jitter.
	var body_origin: Vector2 = sprite.global_position if sprite != null else global_position
	_current_target = attack_component.find_nearest_target(body_origin)

	if _current_target != null and is_instance_valid(_current_target):
		var target_pos: Vector2 = _get_target_world_pos(_current_target)
		var dx: float = target_pos.x - body_origin.x
		if _aiming_left and dx > AIM_FLIP_HYSTERESIS:
			_aiming_left = false
		elif not _aiming_left and dx < -AIM_FLIP_HYSTERESIS:
			_aiming_left = true
	else:
		if _aiming_left and facing_direction.x > 0.2:
			_aiming_left = false
		elif not _aiming_left and facing_direction.x < -0.2:
			_aiming_left = true

	if hand_anchor != null:
		var side_profile: bool = absf(facing_direction.x) > absf(facing_direction.y)
		if side_profile:
			# Keep the gun anchored on the visible side arm rather than flipping sides with aim.
			var side_x: float = maxf(0.0, absf(_hand_anchor_base_pos.x) - side_hand_inset)
			hand_anchor.position = Vector2(
				-side_x if facing_direction.x > 0.0 else side_x,
				_hand_anchor_base_pos.y
			)
		else:
			hand_anchor.position = Vector2(
				-absf(_hand_anchor_base_pos.x) if _aiming_left else absf(_hand_anchor_base_pos.x),
				_hand_anchor_base_pos.y
			)

	var aim_origin: Vector2 = hand_anchor.global_position if hand_anchor != null else body_origin
	var aim_dir: Vector2 = facing_direction
	if _current_target != null and is_instance_valid(_current_target):
		var to_target: Vector2 = _get_target_world_pos(_current_target) - aim_origin
		if not to_target.is_zero_approx():
			aim_dir = to_target.normalized()

	if weapon_sprite != null:
		weapon_sprite.rotation = aim_dir.angle()
		weapon_sprite.flip_v = false
		weapon_sprite.scale = Vector2(1.0, -1.0 if _aiming_left else 1.0)

	queue_redraw()


func _on_weapon_fire_requested(target: Node2D, proj_data: ProjectileData) -> void:
	if target == null or not is_instance_valid(target):
		return

	var target_pos: Vector2 = _get_target_world_pos(target)
	var spawn_pos: Vector2 = muzzle.global_position if muzzle != null else global_position
	var fire_dir: Vector2 = (target_pos - spawn_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = facing_direction

	var scene_to_spawn: PackedScene = DEFAULT_PROJECTILE_SCENE
	if weapon_data != null and weapon_data.projectile_scene != null:
		scene_to_spawn = weapon_data.projectile_scene

	projectile_fired.emit(scene_to_spawn, proj_data, spawn_pos, fire_dir)


func _get_target_world_pos(target: Node2D) -> Vector2:
	if target.has_method(&"get_target_position"):
		return target.call(&"get_target_position")
	return target.global_position


func _draw() -> void:
	if not _gun_active or _current_target == null or not is_instance_valid(_current_target):
		return

	var local_target: Vector2 = to_local(_get_target_world_pos(_current_target))
	draw_arc(local_target, RETICLE_RADIUS, 0.0, TAU, 24, RETICLE_COLOR, 2.0, true)
	draw_circle(local_target, 2.0, RETICLE_COLOR)
	# Subtle cardinal crosshair ticks around the targeting circle.
	var tick_in: float = RETICLE_RADIUS - 3.0
	var tick_out: float = RETICLE_RADIUS + 3.0
	draw_line(local_target + Vector2(tick_in, 0.0), local_target + Vector2(tick_out, 0.0), RETICLE_COLOR, 1.5)
	draw_line(local_target + Vector2(-tick_in, 0.0), local_target + Vector2(-tick_out, 0.0), RETICLE_COLOR, 1.5)
	draw_line(local_target + Vector2(0.0, tick_in), local_target + Vector2(0.0, tick_out), RETICLE_COLOR, 1.5)
	draw_line(local_target + Vector2(0.0, -tick_in), local_target + Vector2(0.0, -tick_out), RETICLE_COLOR, 1.5)
