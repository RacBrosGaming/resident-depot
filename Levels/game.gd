@tool
class_name Game
extends Node
## Main split-screen coordinator composing DefenseLevel (left) and PuzzleLevel (right)
## separated by a configurable tile-wide divider read directly from GridConfig.

@export var background_music_loop: AudioStream = preload("res://Music/theme_loop.ogg")

@onready var split_screen_container: AspectRatioContainer = $SplitScreenContainer
@onready var left_viewport_container: SubViewportContainer = $SplitScreenContainer/SplitScreenRoot/LeftViewportContainer
@onready var right_viewport_container: SubViewportContainer = $SplitScreenContainer/SplitScreenRoot/RightViewportContainer
@onready var center_separator: Control = $SplitScreenContainer/SplitScreenRoot/CenterSeparator
@onready var background_music: AudioStreamPlayer = $BackgroundMusic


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
		_start_background_music()
	_apply_layout_from_config()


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


## Invoked when a PuzzleZombie collides with PuzzlePlayer (zombie is already killed on contact).
func _on_puzzle_player_hit() -> void:
	pass


## Invoked when PuzzlePlayer's health reaches zero.
## Emits GameEvents.game_over to end the run.
func _on_puzzle_player_died() -> void:
	GameEvents.game_over.emit()


func _apply_layout_from_config() -> void:
	if not is_node_ready():
		return

	var cfg: GridConfig = GridConfig.get_shared()
	if split_screen_container != null:
		var logical_full: Vector2i = cfg.get_logical_full_size()
		split_screen_container.ratio = float(logical_full.x) / float(maxi(1, logical_full.y))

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
