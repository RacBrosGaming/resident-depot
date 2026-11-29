class_name SplashScreen
extends Control
## Atmospheric horror-themed splash screen composing StorefrontBackdrop with splash_theme.ogg
## and a subtle zombie groan SFX. Auto-advances into the main game scene when the theme finishes,
## or on skip input after skip_grace_period.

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

@onready var storefront_backdrop: StorefrontBackdrop = $StorefrontBackdrop
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var splash_music: AudioStreamPlayer = $SplashMusic
@onready var zombie_groan_player: AudioStreamPlayer = $ZombieGroanPlayer
@onready var skip_grace_timer: Timer = $SkipGraceTimer
@onready var groan_timer: Timer = $GroanTimer

var _can_skip: bool = false
var _is_transitioning: bool = false
var _transition_tween: Tween = null


func _ready() -> void:
	fade_overlay.visible = true
	fade_overlay.modulate.a = 0.0

	splash_music.finished.connect(_on_splash_music_finished)
	skip_grace_timer.timeout.connect(_on_skip_grace_timeout)
	groan_timer.timeout.connect(_on_groan_timeout)

	skip_grace_timer.start(skip_grace_period)
	groan_timer.start(groan_delay)

	if splash_music.stream != null:
		splash_music.play()
	else:
		_schedule_fallback_finish()

	storefront_backdrop.play_staggered_reveal(
		sign_fade_delay,
		sign_fade_duration,
		props_fade_delay,
		props_fade_duration,
		zombies_fade_delay,
		zombies_fade_duration,
		creep_duration
	)


func _exit_tree() -> void:
	if _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
	if storefront_backdrop != null:
		storefront_backdrop.stop_effects()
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


func _on_splash_music_finished() -> void:
	_begin_transition(false)


func _begin_transition(is_skip: bool) -> void:
	if _is_transitioning:
		return
	_is_transitioning = true
	_can_skip = false

	groan_timer.stop()
	storefront_backdrop.stop_effects()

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
