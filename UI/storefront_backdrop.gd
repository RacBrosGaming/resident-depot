class_name StorefrontBackdrop
extends Control
## Reusable pixel-art "Abandoned Storefront" backdrop featuring the flickering RESIDENT DEPOT
## sign, broken doorway, barricades, cones, and shadowy creeping zombies on a solid black background.
## Shared by SplashScreen (staggered reveal) and GameOverScreen (immediate atmospheric backdrop).

@onready var sign_group: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/SignGroup
@onready var sign_glow: Sprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/SignGroup/SignGlow
@onready var props_layer: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/PropsLayer
@onready var zombies_layer: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer
@onready var zombie_left_far: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieLeftFar
@onready var zombie_left_near: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieLeftNear
@onready var zombie_right_far: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieRightFar
@onready var zombie_doorway: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieDoorway
@onready var flicker_timer: Timer = $FlickerTimer

var _reveal_tween: Tween = null
var _flicker_tween: Tween = null
var _glow_tween: Tween = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _is_stopped: bool = false


func _ready() -> void:
	_rng.randomize()
	if not flicker_timer.timeout.is_connected(_on_flicker_timeout):
		flicker_timer.timeout.connect(_on_flicker_timeout)


func _exit_tree() -> void:
	stop_effects()


## Plays the staggered horror reveal (sign -> props -> creeping zombies + flickering).
func play_staggered_reveal(
	sign_fade_delay: float = 0.2,
	sign_fade_duration: float = 1.4,
	props_fade_delay: float = 1.6,
	props_fade_duration: float = 1.4,
	zombies_fade_delay: float = 2.8,
	zombies_fade_duration: float = 1.8,
	creep_duration: float = 6.0
) -> void:
	_is_stopped = false
	sign_group.modulate.a = 0.0
	props_layer.modulate.a = 0.0
	zombies_layer.modulate.a = 0.0

	_reveal_tween = create_tween()
	_reveal_tween.set_parallel(true)

	_reveal_tween.tween_property(sign_group, "modulate:a", 1.0, sign_fade_duration) \
		.set_delay(sign_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_reveal_tween.tween_callback(_start_sign_flicker).set_delay(sign_fade_delay + sign_fade_duration)

	_reveal_tween.tween_property(props_layer, "modulate:a", 1.0, props_fade_duration) \
		.set_delay(props_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)

	_reveal_tween.tween_property(zombies_layer, "modulate:a", 1.0, zombies_fade_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_reveal_tween.tween_callback(_start_zombie_animations).set_delay(zombies_fade_delay)

	_add_zombie_creep_tracks(_reveal_tween, zombies_fade_delay, creep_duration)


## Displays the full storefront immediately with flickering sign and slowly creeping zombies.
func show_immediately(creep_duration: float = 10.0) -> void:
	_is_stopped = false
	sign_group.modulate.a = 1.0
	props_layer.modulate.a = 1.0
	zombies_layer.modulate.a = 1.0

	_start_zombie_animations()
	_start_sign_flicker()

	_reveal_tween = create_tween()
	_reveal_tween.set_parallel(true)
	_add_zombie_creep_tracks(_reveal_tween, 0.0, creep_duration)


## Stops flickering timers and kills active backdrop tweens.
func stop_effects() -> void:
	_is_stopped = true
	if flicker_timer != null:
		flicker_timer.stop()
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()
	if _flicker_tween != null and _flicker_tween.is_valid():
		_flicker_tween.kill()
	if _glow_tween != null and _glow_tween.is_valid():
		_glow_tween.kill()


func _add_zombie_creep_tracks(tween: Tween, delay: float, duration: float) -> void:
	tween.tween_property(zombie_left_far, "position:x", zombie_left_far.position.x + 30.0, duration) \
		.set_delay(delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(zombie_left_near, "position:x", zombie_left_near.position.x + 22.0, duration) \
		.set_delay(delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(zombie_right_far, "position:x", zombie_right_far.position.x - 30.0, duration) \
		.set_delay(delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(zombie_doorway, "position:y", zombie_doorway.position.y + 18.0, duration) \
		.set_delay(delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(zombie_doorway, "scale", Vector2(1.85, 1.85), duration) \
		.set_delay(delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)


func _start_zombie_animations() -> void:
	zombie_left_far.play(&"walk")
	zombie_left_near.play(&"walk")
	zombie_right_far.play(&"walk")
	zombie_doorway.play(&"walk")


func _start_sign_flicker() -> void:
	if _is_stopped:
		return
	_play_sign_flicker_burst()
	flicker_timer.start(_rng.randf_range(0.9, 1.8))


func _play_sign_flicker_burst() -> void:
	if _is_stopped:
		return
	if _flicker_tween != null and _flicker_tween.is_valid():
		_flicker_tween.kill()
	_flicker_tween = create_tween()
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.35, 0.05)
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.95, 0.06)
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.2, 0.04)
	_flicker_tween.tween_property(sign_group, "modulate:a", 1.0, 0.09)
	if sign_glow != null:
		if _glow_tween != null and _glow_tween.is_valid():
			_glow_tween.kill()
		_glow_tween = create_tween()
		_glow_tween.tween_property(sign_glow, "modulate:a", 0.25, 0.05)
		_glow_tween.tween_property(sign_glow, "modulate:a", 1.0, 0.06)
		_glow_tween.tween_property(sign_glow, "modulate:a", 0.15, 0.04)
		_glow_tween.tween_property(sign_glow, "modulate:a", 0.9, 0.09)


func _on_flicker_timeout() -> void:
	if _is_stopped:
		return
	_play_sign_flicker_burst()
	flicker_timer.start(_rng.randf_range(1.1, 2.3))
