@tool
class_name Game
extends Node
## Main split-screen coordinator composing DefenseLevel (left) and PuzzleLevel (right)
## separated by a configurable tile-wide divider read directly from GridConfig.

@export var background_music_loop: AudioStream = preload("res://Music/theme_loop.ogg")
@export var intro_fade_duration: float = 0.6
@export var game_over_delay: float = 0.8
@export var game_over_fade_duration: float = 0.75
@export_file("*.tscn") var splash_scene_path: String = "res://UI/splash_screen.tscn"
@export_file("*.tscn") var game_over_scene_path: String = "res://UI/game_over_screen.tscn"

@onready var split_screen_container: AspectRatioContainer = $SplitScreenContainer
@onready var left_viewport_container: SubViewportContainer = $SplitScreenContainer/SplitScreenRoot/LeftViewportContainer
@onready var right_viewport_container: SubViewportContainer = $SplitScreenContainer/SplitScreenRoot/RightViewportContainer
@onready var center_separator: Control = $SplitScreenContainer/SplitScreenRoot/CenterSeparator
@onready var hud_container: AspectRatioContainer = $HUD/HUDContainer
@onready var pause_button: Button = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/PauseButton
@onready var pause_menu: PauseMenu = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/PauseMenu
@onready var background_music: AudioStreamPlayer = $BackgroundMusic
@onready var fade_overlay: ColorRect = $TransitionLayer/FadeOverlay

var _is_game_over: bool = false
var _is_restarting: bool = false
var _fade_tween: Tween = null


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_apply_layout_from_config):
		cfg.changed.connect(_apply_layout_from_config)
	if not Engine.is_editor_hint():
		var vp: Viewport = get_viewport()
		if vp != null and not vp.size_changed.is_connected(_apply_layout_from_config):
			vp.size_changed.connect(_apply_layout_from_config)
		if not GameEvents.puzzle_player_hit.is_connected(_on_puzzle_player_hit):
			GameEvents.puzzle_player_hit.connect(_on_puzzle_player_hit)
		if not GameEvents.puzzle_player_died.is_connected(_on_puzzle_player_died):
			GameEvents.puzzle_player_died.connect(_on_puzzle_player_died)
		if not GameEvents.game_over.is_connected(_on_game_over):
			GameEvents.game_over.connect(_on_game_over)
		if pause_button != null and not pause_button.pressed.is_connected(_on_pause_button_pressed):
			pause_button.pressed.connect(_on_pause_button_pressed)
		if pause_menu != null:
			if not pause_menu.resume_requested.is_connected(_on_resume_requested):
				pause_menu.resume_requested.connect(_on_resume_requested)
			if not pause_menu.restart_requested.is_connected(_on_restart_requested):
				pause_menu.restart_requested.connect(_on_restart_requested)
		set_paused(false)
		_start_background_music()
		_play_intro_fade_in()
	_apply_layout_from_config()


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		if _fade_tween != null and _fade_tween.is_valid():
			_fade_tween.kill()
		if background_music != null:
			background_music.stop()
			background_music.stream = null
		if get_tree() != null:
			get_tree().paused = false


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _is_game_over or _is_restarting:
		return
	if get_tree() != null and not get_tree().paused:
		GameEvents.add_run_elapsed_time(delta)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or _is_game_over:
		return
	if event.is_action_pressed(&"pause") and not event.is_echo():
		toggle_pause()
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()


## Toggles the paused state of the game (ignored once Game Over has triggered).
func toggle_pause() -> void:
	if _is_game_over or get_tree() == null:
		return
	set_paused(not get_tree().paused)


## Explicitly sets the game's paused state and opens or closes the PauseMenu overlay.
func set_paused(should_pause: bool) -> void:
	if get_tree() == null:
		return
	var target_paused: bool = should_pause and not _is_game_over
	get_tree().paused = target_paused
	if pause_menu != null:
		if target_paused:
			pause_menu.open_menu()
		else:
			pause_menu.close_menu()


## Plays the BackgroundMusic intro stream at start and seamlessly transitions to
## background_music_loop as soon as the intro finishes.
func _start_background_music() -> void:
	if background_music == null:
		return
	var intro_stream: AudioStream = background_music.stream
	if intro_stream != null and background_music_loop != null:
		var interactive := AudioStreamInteractive.new()
		interactive.clip_count = 2
		interactive.initial_clip = 0
		interactive.set_clip_name(0, &"intro")
		interactive.set_clip_stream(0, intro_stream)
		interactive.set_clip_auto_advance(0, AudioStreamInteractive.AUTO_ADVANCE_ENABLED)
		interactive.set_clip_auto_advance_next_clip(0, 1)
		interactive.set_clip_name(1, &"loop")
		interactive.set_clip_stream(1, background_music_loop)
		interactive.add_transition(
			0,
			1,
			AudioStreamInteractive.TRANSITION_FROM_TIME_END,
			AudioStreamInteractive.TRANSITION_TO_TIME_START,
			AudioStreamInteractive.FADE_DISABLED,
			0.0
		)
		background_music.stream = interactive
	elif intro_stream == null and background_music_loop != null:
		background_music.stream = background_music_loop
	if background_music.stream != null:
		background_music.play()


## Fades the screen smoothly in from solid black when the game scene opens.
func _play_intro_fade_in() -> void:
	if fade_overlay == null:
		return
	if intro_fade_duration <= 0.0:
		fade_overlay.visible = false
		return
	fade_overlay.visible = true
	fade_overlay.modulate.a = 1.0
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(fade_overlay, "modulate:a", 0.0, intro_fade_duration) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_fade_tween.tween_callback(func() -> void:
		if fade_overlay != null:
			fade_overlay.visible = false
	)


## Invoked when a PuzzleZombie collides with PuzzlePlayer (zombie is already killed on contact).
func _on_puzzle_player_hit() -> void:
	pass


## Invoked when PuzzlePlayer's health reaches zero.
## Emits GameEvents.game_over to end the run.
func _on_puzzle_player_died() -> void:
	GameEvents.game_over.emit()


func _on_game_over() -> void:
	if _is_game_over:
		return
	_is_game_over = true
	set_paused(false)
	if pause_button != null:
		pause_button.visible = false
	_begin_game_over_transition()


func _begin_game_over_transition() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	if fade_overlay != null:
		fade_overlay.visible = true
		fade_overlay.modulate.a = 0.0

	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	var delay: float = maxf(0.0, game_over_delay)
	if fade_overlay != null:
		_fade_tween.tween_property(fade_overlay, "modulate:a", 1.0, game_over_fade_duration) \
			.set_delay(delay) \
			.set_trans(Tween.TRANS_SINE) \
			.set_ease(Tween.EASE_IN)
	if background_music != null and background_music.playing:
		_fade_tween.tween_property(background_music, "volume_db", -40.0, game_over_fade_duration) \
			.set_delay(delay)
	_fade_tween.chain().tween_callback(_load_game_over_scene)


func _load_game_over_scene() -> void:
	if background_music != null:
		background_music.stop()
	if get_tree() != null and not game_over_scene_path.is_empty():
		get_tree().change_scene_to_file(game_over_scene_path)


func _on_pause_button_pressed() -> void:
	toggle_pause()


func _on_resume_requested() -> void:
	set_paused(false)


func _on_restart_requested() -> void:
	if _is_restarting:
		return
	_is_restarting = true
	set_paused(false)
	_perform_restart.call_deferred()


func _perform_restart() -> void:
	if background_music != null:
		background_music.stop()
	GameEvents.reset_run_state()
	if get_tree() != null and not splash_scene_path.is_empty():
		get_tree().change_scene_to_file(splash_scene_path)


func _apply_layout_from_config() -> void:
	if not is_node_ready():
		return

	var cfg: GridConfig = GridConfig.get_shared()
	var logical_full: Vector2i = cfg.get_logical_full_size()
	var aspect_ratio: float = float(logical_full.x) / float(maxi(1, logical_full.y))
	if split_screen_container != null:
		split_screen_container.ratio = aspect_ratio
	if hud_container != null:
		hud_container.ratio = aspect_ratio

	var scale_factor: float = float(maxi(1, cfg.viewport_pixel_scale))
	if not Engine.is_editor_hint():
		var vp: Viewport = get_viewport()
		if vp != null:
			scale_factor = cfg.compute_full_window_scale(vp.get_visible_rect().size)

	var sep_px: int = int(round(float(cfg.separator_width_px) * scale_factor))
	if center_separator != null:
		center_separator.custom_minimum_size = Vector2(float(sep_px), 0.0)
		center_separator.visible = sep_px > 0

	# Keep SubViewports at full native resolution (stretch_shrink = 1) so UI/Labels render
	# at 1:1 physical pixels while each level's Camera2D scales to fit the viewport.
	if left_viewport_container != null:
		left_viewport_container.stretch_shrink = 1
	if right_viewport_container != null:
		right_viewport_container.stretch_shrink = 1
