class_name PuzzleZombie
extends CharacterBody2D
## Zombie enemy that navigates the puzzle aisles toward PuzzlePlayer using
## Godot's NavigationAgent2D backed by PuzzleGrid's PuzzlePathLayer navigation mesh.

## Walking speed in pixels per second along the navigation path.
@export_range(10.0, 200.0, 5.0) var move_speed: float = 52.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var navigation_agent: NavigationAgent2D = $NavigationAgent2D
@onready var repath_timer: Timer = $RepathTimer

## Last non-zero cardinal direction the zombie faced.
var facing_direction: Vector2 = Vector2.DOWN

var _target: Node2D = null
var _active: bool = true
var _nav_ready: bool = false


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	if repath_timer != null and not repath_timer.timeout.is_connected(_on_repath_timer_timeout):
		repath_timer.timeout.connect(_on_repath_timer_timeout)
	_update_animation(false)
	_await_navigation_sync()


func _await_navigation_sync() -> void:
	await get_tree().physics_frame
	if not is_instance_valid(self):
		return
	_nav_ready = true
	_refresh_target_position()


func _physics_process(_delta: float) -> void:
	if not _active or not _nav_ready or not is_instance_valid(_target) or navigation_agent == null:
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	if navigation_agent.is_navigation_finished():
		_refresh_target_position()
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	var next_pos: Vector2 = navigation_agent.get_next_path_position()
	var to_next: Vector2 = next_pos - global_position
	if to_next.length_squared() <= 1.0:
		velocity = Vector2.ZERO
		_update_animation(false)
		return

	var dir: Vector2 = to_next.normalized()
	facing_direction = dir
	velocity = dir * move_speed
	move_and_slide()
	_update_animation(true)


## Assigns the Node2D target (PuzzlePlayer) that this zombie continuously pursues.
func set_target(target_node: Node2D) -> void:
	_target = target_node
	if _nav_ready:
		_refresh_target_position()


## Enables or pauses autonomous navigation (e.g. disabled on game over).
func set_active(active: bool) -> void:
	_active = active
	if repath_timer != null:
		if _active:
			repath_timer.start()
		else:
			repath_timer.stop()
	if not _active:
		velocity = Vector2.ZERO
		_update_animation(false)


func _on_repath_timer_timeout() -> void:
	if _active and _nav_ready:
		_refresh_target_position()


func _refresh_target_position() -> void:
	if navigation_agent != null and is_instance_valid(_target):
		navigation_agent.target_position = _target.global_position


func _update_animation(moving: bool) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return

	var anim_name: StringName
	if absf(facing_direction.x) > absf(facing_direction.y):
		anim_name = &"walk_left" if moving else &"idle_left"
		sprite.flip_h = facing_direction.x > 0.0
	else:
		sprite.flip_h = false
		if facing_direction.y < 0.0:
			anim_name = &"walk_up" if moving else &"idle_up"
		else:
			anim_name = &"walk_down" if moving else &"idle_down"

	if sprite.sprite_frames.has_animation(anim_name) and (sprite.animation != anim_name or not sprite.is_playing()):
		sprite.play(anim_name)
