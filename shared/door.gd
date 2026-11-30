class_name Door
extends Node2D
## Animated doorway base class for top zombie entry doors and the shared ExitDoor.
## Uses a scene-authored Area2D detector (configured via physics layer mask) and GraceTimer
## instead of per-frame _physics_process polling or cross-mode class checks.

## Name of the SpriteFrames animation used to open (forward) and close (backwards).
@export var open_animation: StringName = &"open"
## Optional GameEvents channel name to sync open/close animations across linked doors.
@export var sync_channel: StringName = &""

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var detector: Area2D = $Detector
@onready var grace_timer: Timer = $GraceTimer
@onready var audio_player: AudioStreamPlayer2D = get_node_or_null(^"AudioStreamPlayer2D") as AudioStreamPlayer2D

var _is_open: bool = false
var _local_hold: bool = false


func _ready() -> void:
	if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(open_animation):
		sprite.animation = open_animation
		sprite.stop()
		sprite.frame = 0

	if Engine.is_editor_hint():
		return

	if detector != null:
		if not detector.area_entered.is_connected(_on_detector_area_entered):
			detector.area_entered.connect(_on_detector_area_entered)
		if not detector.area_exited.is_connected(_on_detector_area_exited):
			detector.area_exited.connect(_on_detector_area_exited)
	if grace_timer != null and not grace_timer.timeout.is_connected(_on_grace_timer_timeout):
		grace_timer.timeout.connect(_on_grace_timer_timeout)

	if sync_channel != &"":
		if not GameEvents.door_state_changed.is_connected(_on_synced_door_state_changed):
			GameEvents.door_state_changed.connect(_on_synced_door_state_changed)
		if GameEvents.is_door_channel_open(sync_channel):
			_apply_open_animation()


func _exit_tree() -> void:
	if Engine.is_editor_hint() or sync_channel == &"":
		return
	if _local_hold:
		_local_hold = false
		GameEvents.set_door_channel_hold(sync_channel, get_instance_id(), false)


## Opens the door and starts GraceTimer so freshly spawned actors register in physics before auto-closing.
func open() -> void:
	if grace_timer != null:
		grace_timer.start()
	_set_local_hold(true)


## Releases the local open hold and closes the door once clear.
func close() -> void:
	if grace_timer != null:
		grace_timer.stop()
	_set_local_hold(false)


func _set_local_hold(held_open: bool) -> void:
	if _local_hold == held_open:
		return
	_local_hold = held_open
	if sync_channel != &"":
		GameEvents.set_door_channel_hold(sync_channel, get_instance_id(), held_open)
	elif held_open:
		_apply_open_animation()
	else:
		_apply_close_animation()


func _apply_open_animation() -> void:
	if _is_open:
		return

	_is_open = true
	_play_open_sound()
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(open_animation):
		return

	var cur_frame: int = sprite.frame
	var cur_progress: float = sprite.frame_progress
	var was_mid_close: bool = sprite.animation == open_animation and (cur_frame > 0 or cur_progress > 0.0)
	sprite.play(open_animation, 1.0, false)
	if was_mid_close:
		sprite.set_frame_and_progress(cur_frame, cur_progress)
	elif sprite.sprite_frames.get_frame_count(open_animation) > 1:
		sprite.set_frame_and_progress(1, 0.0)


func _apply_close_animation() -> void:
	if not _is_open:
		return

	_is_open = false
	_play_close_sound()
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(open_animation):
		return

	var frame_count: int = sprite.sprite_frames.get_frame_count(open_animation)
	var last_frame: int = maxi(0, frame_count - 1)
	var cur_frame: int = sprite.frame
	var cur_progress: float = sprite.frame_progress

	if sprite.animation == open_animation and cur_frame < last_frame:
		sprite.play(open_animation, -1.0, false)
		sprite.set_frame_and_progress(cur_frame, cur_progress)
	else:
		sprite.play_backwards(open_animation)


func _play_open_sound() -> void:
	_play_default_sound()


func _play_close_sound() -> void:
	_play_default_sound()


func _play_default_sound() -> void:
	if Engine.is_editor_hint() or audio_player == null or audio_player.stream == null or not audio_player.is_inside_tree():
		return
	audio_player.play()


func _on_synced_door_state_changed(channel: StringName, should_open: bool) -> void:
	if channel != sync_channel or not is_inside_tree():
		return
	if should_open:
		_apply_open_animation()
	else:
		_apply_close_animation()


func _has_overlapping_actors() -> bool:
	return detector != null and not detector.get_overlapping_areas().is_empty()


func _on_detector_area_entered(_area: Area2D) -> void:
	if not is_inside_tree():
		return
	open()


func _on_detector_area_exited(_area: Area2D) -> void:
	if not _local_hold or not is_inside_tree():
		return
	if grace_timer != null and not grace_timer.is_stopped():
		return
	if not _has_overlapping_actors():
		_set_local_hold(false)


func _on_grace_timer_timeout() -> void:
	if _local_hold and not _has_overlapping_actors():
		_set_local_hold(false)
