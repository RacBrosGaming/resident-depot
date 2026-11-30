extends CanvasLayer
## Global scene transition autoload owning a single FadeOverlay for smooth fade-in / fade-out
## transitions between SplashScreen, Game, and GameOverScreen.

const AUDIO_SILENT_DB: float = -40.0

@onready var fade_overlay: ColorRect = $FadeOverlay

var _is_transitioning: bool = false
var _fade_tween: Tween = null


func _ready() -> void:
	visible = false
	if fade_overlay != null:
		fade_overlay.modulate.a = 0.0


## Returns true while a scene transition fade-out is in progress.
func is_transitioning() -> bool:
	return _is_transitioning


## Fades smoothly in from solid black (useful when entering a new scene).
func fade_in(duration: float = 0.6) -> void:
	_kill_tween()
	if fade_overlay == null or duration <= 0.0:
		visible = false
		return
	visible = true
	fade_overlay.modulate.a = 1.0
	_fade_tween = create_tween()
	_fade_tween.tween_property(fade_overlay, ^"modulate:a", 0.0, duration) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_fade_tween.tween_callback(_on_fade_in_finished)


## Fades to solid black (optionally fading out audio players after an initial delay),
## switches to target_scene_path, and optionally calls before_change before loading.
func fade_to_scene(
	target_scene_path: String,
	fade_out_duration: float = 0.5,
	delay: float = 0.0,
	audio_players: Array[AudioStreamPlayer] = [],
	before_change: Callable = Callable()
) -> void:
	if _is_transitioning or target_scene_path.is_empty():
		return
	_is_transitioning = true
	_kill_tween()

	visible = true
	if fade_overlay != null:
		fade_overlay.modulate.a = 0.0

	var clamped_delay: float = maxf(0.0, delay)
	var clamped_duration: float = maxf(0.01, fade_out_duration)
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	if fade_overlay != null:
		_fade_tween.tween_property(fade_overlay, ^"modulate:a", 1.0, clamped_duration) \
			.set_delay(clamped_delay) \
			.set_trans(Tween.TRANS_SINE) \
			.set_ease(Tween.EASE_IN)
	for player: AudioStreamPlayer in audio_players:
		if player != null and is_instance_valid(player) and player.playing:
			_fade_tween.tween_property(player, ^"volume_db", AUDIO_SILENT_DB, clamped_duration) \
				.set_delay(clamped_delay)

	_fade_tween.chain().tween_callback(
		_complete_scene_change.bind(target_scene_path, audio_players, before_change)
	)


func _complete_scene_change(
	target_scene_path: String,
	audio_players: Array[AudioStreamPlayer],
	before_change: Callable
) -> void:
	for player: AudioStreamPlayer in audio_players:
		if player != null and is_instance_valid(player):
			player.stop()
	if before_change.is_valid():
		before_change.call()
	_is_transitioning = false
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
		tree.change_scene_to_file(target_scene_path)


func _on_fade_in_finished() -> void:
	if not _is_transitioning:
		visible = false


func _kill_tween() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
