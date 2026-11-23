class_name DefensePlayer
extends CharacterBody2D
## Top-down defender hero for the tower defense side (LeftViewport).
## Moves freely across raised buildable platforms with normalized diagonal speed,
## and automatically jumps across sunken zombie path ledges with a parabolic height/shadow/scale arc.

## Emitted when the player begins an auto-jump across a sunken path gap.
signal jump_started(from_pos: Vector2, to_pos: Vector2)
## Emitted when the player lands on the opposite raised platform.
signal jump_landed(landing_pos: Vector2)

@export_group("Movement")
## Top-down walking speed in pixels per second (diagonals are normalized).
@export_range(40.0, 400.0, 5.0) var move_speed: float = 150.0
## Distance ahead of the player's footprint to probe for a ledge.
@export_range(4.0, 24.0, 1.0) var ledge_probe_distance: float = 10.0

@export_group("Auto-Jump")
## Maximum sunken path width (in cells) the player can auto-jump across.
@export_range(1, 4, 1) var max_jump_gap_cells: int = 2
## Distance inside the target platform cell to land so the ledge doesn't immediately re-trigger.
@export_range(4.0, 16.0, 1.0) var landing_inset: float = 10.0
## Base jump duration in seconds for a standard 1-cell gap (scales slightly for diagonal jumps).
@export_range(0.12, 0.6, 0.02) var base_jump_duration: float = 0.26
## Peak visual lift in pixels above the raised platform during a jump.
@export_range(6.0, 40.0, 1.0) var jump_height: float = 20.0
## Peak player sprite scale multiplier at the apex of a jump.
@export_range(1.0, 1.35, 0.01) var jump_peak_player_scale: float = 1.15
## Minimum shadow scale multiplier at the apex of a jump.
@export_range(0.25, 1.0, 0.05) var jump_peak_shadow_scale: float = 0.55

const BASE_SPRITE_Y: float = -16.0
const BASE_SHADOW_Y: float = 10.0
const JUMP_COOLDOWN_DURATION: float = 0.08

@onready var sprite: Sprite2D = $Sprite2D
@onready var shadow: Polygon2D = $Shadow

## Last non-zero normalized facing direction (useful for future aiming/shooting).
var facing_direction: Vector2 = Vector2.DOWN

var _grid: DefenseGrid = null
var _platform_elevation: float = 20.0
var _is_jumping: bool = false
var _jump_start: Vector2 = Vector2.ZERO
var _jump_end: Vector2 = Vector2.ZERO
var _jump_elapsed: float = 0.0
var _jump_duration: float = 0.26
var _jump_cooldown: float = 0.0
var _land_tween: Tween = null


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	_apply_grounded_visuals()


## Binds the player to the active DefenseGrid for platform elevation and ledge queries.
func configure_grid(grid: DefenseGrid) -> void:
	_grid = grid
	if _grid != null:
		_platform_elevation = float(_grid.platform_elevation)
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

	if _is_jumping:
		_process_jump(delta)
		return

	# Input.get_vector normalizes diagonal input so speed never exceeds move_speed.
	var input_dir: Vector2 = Input.get_vector(
		&"defense_left",
		&"defense_right",
		&"defense_up",
		&"defense_down"
	)

	if input_dir.is_zero_approx():
		velocity = Vector2.ZERO
		return

	facing_direction = input_dir.normalized()

	if _grid == null:
		velocity = input_dir * move_speed
		move_and_slide()
		return

	_move_on_platforms(input_dir, delta)


func _move_on_platforms(input_dir: Vector2, delta: float) -> void:
	var probe_pos: Vector2 = global_position + input_dir * ledge_probe_distance
	if _grid.is_buildable_world_pos(probe_pos):
		var prev_pos: Vector2 = global_position
		velocity = input_dir * move_speed
		move_and_slide()
		if not _grid.is_buildable_world_pos(global_position):
			global_position = prev_pos
		return

	# Approached a ledge or border: try auto-jumping across a sunken path gap first.
	if _jump_cooldown <= 0.0:
		var jump_info: Dictionary = _grid.find_jump_landing(
			global_position,
			input_dir,
			ledge_probe_distance,
			max_jump_gap_cells,
			landing_inset
		)
		if jump_info["can_jump"]:
			_start_jump(jump_info["landing_pos"])
			return

	# Unjumpable edge (screen boundary or lengthwise corridor): slide smoothly along free axis.
	var slide_vel: Vector2 = Vector2.ZERO
	if not is_zero_approx(input_dir.x):
		var x_probe: Vector2 = global_position + Vector2(signf(input_dir.x) * ledge_probe_distance, 0.0)
		if _grid.is_buildable_world_pos(x_probe):
			slide_vel.x = input_dir.x * move_speed
	if not is_zero_approx(input_dir.y):
		var y_probe: Vector2 = global_position + Vector2(0.0, signf(input_dir.y) * ledge_probe_distance)
		if _grid.is_buildable_world_pos(y_probe):
			slide_vel.y = input_dir.y * move_speed

	if not slide_vel.is_zero_approx():
		var prev_pos: Vector2 = global_position
		velocity = slide_vel
		move_and_slide()
		if not _grid.is_buildable_world_pos(global_position):
			global_position = prev_pos
	else:
		# Allow tiny approach up to the ledge margin without crossing onto the path.
		var tiny_next: Vector2 = global_position + input_dir * move_speed * delta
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
	var reference_dist: float = float(_grid.cell_size) + landing_inset * 2.0
	var dist_ratio: float = clampf(jump_dist / maxf(1.0, reference_dist), 0.85, 1.45)
	_jump_duration = base_jump_duration * dist_ratio

	jump_started.emit(_jump_start, _jump_end)


func _process_jump(delta: float) -> void:
	_jump_elapsed += delta
	var t: float = clampf(_jump_elapsed / maxf(0.01, _jump_duration), 0.0, 1.0)
	var arc: float = 4.0 * t * (1.0 - t)

	global_position = _jump_start.lerp(_jump_end, t)

	# Raise the player sprite in a smooth arc and scale slightly up at the apex.
	sprite.position = Vector2(0.0, BASE_SPRITE_Y - _platform_elevation - arc * jump_height)
	var p_scale: float = lerpf(1.0, jump_peak_player_scale, arc)
	sprite.scale = Vector2(p_scale, p_scale)

	# Drop shadow slightly when directly over the sunken path and shrink/fade with jump height.
	var over_trench: bool = _grid != null and _grid.is_path_cell(_grid.world_to_cell(global_position))
	var target_shadow_y: float = BASE_SHADOW_Y - _platform_elevation + (_platform_elevation * 0.65 if over_trench else 0.0)
	shadow.position = Vector2(0.0, lerpf(shadow.position.y, target_shadow_y, minf(1.0, delta * 24.0)))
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
		sprite.position = Vector2(0.0, BASE_SPRITE_Y - _platform_elevation)
		sprite.scale = Vector2.ONE
	if shadow != null:
		shadow.position = Vector2(0.0, BASE_SHADOW_Y - _platform_elevation)
		shadow.scale = Vector2.ONE
		shadow.modulate.a = 1.0
