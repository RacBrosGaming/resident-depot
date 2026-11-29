class_name SplashScreen
extends Control
## Atmospheric horror-themed splash screen featuring the RESIDENT DEPOT storefront sign,
## broken doorway, barricades, and creeping zombies synced to splash_theme.ogg.
## Auto-advances into the main game scene when the theme finishes, or on skip input.

@export_file("*.tscn") var next_scene_path: String = "res://Levels/game.tscn"
@export var skip_grace_period: float = 0.5
@export var sign_fade_delay: float = 0.2
@export var sign_fade_duration: float = 1.4
@export var props_fade_delay: float = 1.6
@export var props_fade_duration: float = 1.4
@export var zombies_fade_delay: float = 2.8
@export var zombies_fade_duration: float = 1.8
@export var groan_delay: float = 3.0
@export var creep_duration: float = 6.0
@export var end_fade_out_duration: float = 0.85
@export var skip_fade_out_duration: float = 0.45

@onready var sign_group: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/SignGroup
@onready var sign_glow: Sprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/SignGroup/SignGlow
@onready var props_layer: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/PropsLayer
@onready var zombies_layer: Node2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer
@onready var zombie_left_far: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieLeftFar
@onready var zombie_left_near: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieLeftNear
@onready var zombie_right_far: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieRightFar
@onready var zombie_doorway: AnimatedSprite2D = $StageContainer/StageViewportContainer/StageViewport/StageRoot/ZombiesLayer/ZombieDoorway
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var splash_music: AudioStreamPlayer = $SplashMusic
@onready var zombie_groan_player: AudioStreamPlayer = $ZombieGroanPlayer
@onready var skip_grace_timer: Timer = $SkipGraceTimer
@onready var groan_timer: Timer = $GroanTimer
@onready var flicker_timer: Timer = $FlickerTimer

var _can_skip: bool = false
var _is_transitioning: bool = false
var _reveal_tween: Tween = null
var _flicker_tween: Tween = null
var _transition_tween: Tween = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()

	sign_group.modulate.a = 0.0
	props_layer.modulate.a = 0.0
	zombies_layer.modulate.a = 0.0
	fade_overlay.visible = true
	fade_overlay.modulate.a = 0.0

	splash_music.finished.connect(_on_splash_music_finished)
	skip_grace_timer.timeout.connect(_on_skip_grace_timeout)
	groan_timer.timeout.connect(_on_groan_timeout)
	flicker_timer.timeout.connect(_on_flicker_timeout)

	skip_grace_timer.start(skip_grace_period)
	groan_timer.start(groan_delay)

	if splash_music.stream != null:
		splash_music.play()
	else:
		_schedule_fallback_finish()

	_start_reveal_sequence()


func _exit_tree() -> void:
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()
	if _flicker_tween != null and _flicker_tween.is_valid():
		_flicker_tween.kill()
	if _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
	if splash_music != null:
		splash_music.stop()
		splash_music.stream = null
	if zombie_groan_player != null:
		zombie_groan_player.stop()
		zombie_groan_player.stream = null


func _input(event: InputEvent) -> void:
	if not _can_skip or _is_transitioning:
		return
	var is_skip_input: bool = false
	if event is InputEventKey:
		var key_event: InputEventKey = event
		is_skip_input = key_event.pressed and not key_event.echo
	elif event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event
		is_skip_input = mouse_event.pressed
	elif event is InputEventJoypadButton:
		var joy_event: InputEventJoypadButton = event
		is_skip_input = joy_event.pressed

	if is_skip_input:
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()
		_begin_transition(true)


func _start_reveal_sequence() -> void:
	_reveal_tween = create_tween()
	_reveal_tween.set_parallel(true)

	# 1. RESIDENT DEPOT sign fades in first, then begins flickering like a dying neon/fluorescent sign.
	_reveal_tween.tween_property(sign_group, "modulate:a", 1.0, sign_fade_duration) \
		.set_delay(sign_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_reveal_tween.tween_callback(_start_sign_flicker).set_delay(sign_fade_delay + sign_fade_duration)

	# 2. Storefront props (busted door, barricades, cones) emerge from the dark below the sign.
	_reveal_tween.tween_property(props_layer, "modulate:a", 1.0, props_fade_duration) \
		.set_delay(props_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)

	# 3. Shadowy zombies fade in and slowly shamble inward from the edges and out of the doorway.
	_reveal_tween.tween_property(zombies_layer, "modulate:a", 1.0, zombies_fade_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_reveal_tween.tween_callback(_start_zombie_animations).set_delay(zombies_fade_delay)

	_reveal_tween.tween_property(zombie_left_far, "position:x", zombie_left_far.position.x + 30.0, creep_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	_reveal_tween.tween_property(zombie_left_near, "position:x", zombie_left_near.position.x + 22.0, creep_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	_reveal_tween.tween_property(zombie_right_far, "position:x", zombie_right_far.position.x - 30.0, creep_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	_reveal_tween.tween_property(zombie_doorway, "position:y", zombie_doorway.position.y + 18.0, creep_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)
	_reveal_tween.tween_property(zombie_doorway, "scale", Vector2(1.85, 1.85), creep_duration) \
		.set_delay(zombies_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN_OUT)


func _start_zombie_animations() -> void:
	zombie_left_far.play(&"walk")
	zombie_left_near.play(&"walk")
	zombie_right_far.play(&"walk")
	zombie_doorway.play(&"walk")


func _start_sign_flicker() -> void:
	if _is_transitioning:
		return
	_play_sign_flicker_burst()
	flicker_timer.start(_rng.randf_range(0.9, 1.8))


func _play_sign_flicker_burst() -> void:
	if _is_transitioning:
		return
	if _flicker_tween != null and _flicker_tween.is_valid():
		_flicker_tween.kill()
	_flicker_tween = create_tween()
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.35, 0.05)
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.95, 0.06)
	_flicker_tween.tween_property(sign_group, "modulate:a", 0.2, 0.04)
	_flicker_tween.tween_property(sign_group, "modulate:a", 1.0, 0.09)
	if sign_glow != null:
		var glow_tween: Tween = create_tween()
		glow_tween.tween_property(sign_glow, "modulate:a", 0.25, 0.05)
		glow_tween.tween_property(sign_glow, "modulate:a", 1.0, 0.06)
		glow_tween.tween_property(sign_glow, "modulate:a", 0.15, 0.04)
		glow_tween.tween_property(sign_glow, "modulate:a", 0.9, 0.09)


func _schedule_fallback_finish() -> void:
	var fallback_tween: Tween = create_tween()
	fallback_tween.tween_interval(5.0)
	fallback_tween.tween_callback(_on_splash_music_finished)


func _on_skip_grace_timeout() -> void:
	_can_skip = true


func _on_groan_timeout() -> void:
	if _is_transitioning:
		return
	if zombie_groan_player.stream != null:
		zombie_groan_player.play()


func _on_flicker_timeout() -> void:
	if _is_transitioning:
		return
	_play_sign_flicker_burst()
	flicker_timer.start(_rng.randf_range(1.1, 2.3))


func _on_splash_music_finished() -> void:
	_begin_transition(false)


func _begin_transition(is_skip: bool) -> void:
	if _is_transitioning:
		return
	_is_transitioning = true
	_can_skip = false

	groan_timer.stop()
	flicker_timer.stop()

	if _flicker_tween != null and _flicker_tween.is_valid():
		_flicker_tween.kill()

	var duration: float = skip_fade_out_duration if is_skip else end_fade_out_duration
	_transition_tween = create_tween()
	_transition_tween.set_parallel(true)
	_transition_tween.tween_property(fade_overlay, "modulate:a", 1.0, duration) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN)

	if is_skip:
		if splash_music.playing:
			_transition_tween.tween_property(splash_music, "volume_db", -40.0, duration)
		if zombie_groan_player.playing:
			_transition_tween.tween_property(zombie_groan_player, "volume_db", -40.0, duration)

	_transition_tween.chain().tween_callback(_load_next_scene)


func _load_next_scene() -> void:
	splash_music.stop()
	zombie_groan_player.stop()
	if get_tree() != null and not next_scene_path.is_empty():
		get_tree().change_scene_to_file(next_scene_path)
