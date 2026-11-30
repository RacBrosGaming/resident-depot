class_name Game
extends Node
## Main split-screen coordinator composing DefenseLevel (left) and PuzzleLevel (right)
## with a native canvas_items-scaled HUD, scene-authored AudioStreamInteractive BGM,
## and SceneTransition fades for intro, game over, and restart.

@export var intro_fade_duration: float = 0.6
@export var game_over_delay: float = 0.8
@export var game_over_fade_duration: float = 0.75
@export var restart_fade_duration: float = 0.35
@export_file("*.tscn") var splash_scene_path: String = "res://ui/splash_screen.tscn"
@export_file("*.tscn") var game_over_scene_path: String = "res://ui/game_over_screen.tscn"

@onready var pause_button: Button = %PauseButton
@onready var pause_menu: PauseMenu = %PauseMenu
@onready var background_music: AudioStreamPlayer = %BackgroundMusic

var _is_game_over: bool = false
var _is_restarting: bool = false


func _ready() -> void:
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
	if background_music != null and background_music.stream != null:
		background_music.play()
	SceneTransition.fade_in(intro_fade_duration)


func _exit_tree() -> void:
	if background_music != null:
		background_music.stop()
		background_music.stream = null
	if get_tree() != null:
		get_tree().paused = false


func _process(delta: float) -> void:
	if _is_game_over or _is_restarting:
		return
	if get_tree() != null and not get_tree().paused:
		RunStats.add_elapsed_time(delta)


func _unhandled_input(event: InputEvent) -> void:
	if _is_game_over:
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


func _on_puzzle_player_died() -> void:
	GameEvents.game_over.emit()


func _on_game_over() -> void:
	if _is_game_over:
		return
	_is_game_over = true
	set_paused(false)
	if pause_button != null:
		pause_button.visible = false
	SceneTransition.fade_to_scene(
		game_over_scene_path,
		game_over_fade_duration,
		game_over_delay,
		[background_music]
	)


func _on_pause_button_pressed() -> void:
	toggle_pause()


func _on_resume_requested() -> void:
	set_paused(false)


func _on_restart_requested() -> void:
	if _is_restarting:
		return
	_is_restarting = true
	set_paused(false)
	SceneTransition.fade_to_scene(
		splash_scene_path,
		restart_fade_duration,
		0.0,
		[background_music],
		_reset_run_state
	)


func _reset_run_state() -> void:
	GameEvents.reset_run_state()
	RunStats.reset()
