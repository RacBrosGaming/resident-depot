class_name DefenseDoor
extends Node2D
## Animated zombie entry door placed along the top wall of DefenseGrid.
## Opens when a zombie spawns on it and plays its open animation backwards to close
## once no zombies remain near the doorway.

## Name of the SpriteFrames animation used to open (forward) and close (backwards).
@export var open_animation: StringName = &"open"
## Brief grace window after open() so a freshly spawned zombie registers in physics before auto-closing.
@export_range(0.0, 2.0, 0.05) var open_grace_duration: float = 0.25
## Optional GameEvents channel name to sync open/close animations across multiple doors (e.g. Defense & Puzzle ExitDoors).
@export var sync_channel: StringName = &""

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var zombie_detector: Area2D = $ZombieDetector
@onready var audio_player: AudioStreamPlayer2D = get_node_or_null(^"AudioStreamPlayer2D") as AudioStreamPlayer2D

var _is_open: bool = false
var _local_hold: bool = false
var _open_grace_remaining: float = 0.0


func _ready() -> void:
	if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(open_animation):
		sprite.animation = open_animation
		sprite.stop()
		sprite.frame = 0

	if Engine.is_editor_hint():
		return

	if zombie_detector != null:
		zombie_detector.area_entered.connect(_on_zombie_detector_area_entered)
		zombie_detector.area_exited.connect(_on_zombie_detector_area_exited)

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


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if _open_grace_remaining > 0.0:
		_open_grace_remaining = maxf(0.0, _open_grace_remaining - delta)
		if _open_grace_remaining > 0.0:
			return

	if _local_hold and not _has_nearby_zombies():
		_set_local_hold(false)


## Opens the door by playing the open animation forward (and syncs any doors on the same sync_channel).
func open() -> void:
	_open_grace_remaining = open_grace_duration
	_set_local_hold(true)


## Closes the door by releasing its local hold and playing the open animation backwards once clear.
func close() -> void:
	_open_grace_remaining = 0.0
	_set_local_hold(false)


## Returns true if the door is currently open or opening.
func is_open() -> bool:
	return _is_open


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
		# Advance past the closed frame immediately so the door visually begins opening on the spawn frame.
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
	_play_door_sound()


func _play_close_sound() -> void:
	_play_door_sound()


func _play_door_sound() -> void:
	if Engine.is_editor_hint() or audio_player == null or audio_player.stream == null:
		return
	audio_player.play()


func _on_synced_door_state_changed(channel: StringName, should_open: bool) -> void:
	if channel != sync_channel:
		return
	if should_open:
		_apply_open_animation()
	else:
		_apply_close_animation()


func _is_zombie_area(area: Area2D) -> bool:
	if area == null:
		return false
	var parent_node: Node = area.get_parent()
	return parent_node is Zombie or parent_node is PuzzleZombie or parent_node is PuzzlePlayer


func _has_nearby_zombies() -> bool:
	if zombie_detector == null:
		return false
	for area: Area2D in zombie_detector.get_overlapping_areas():
		if _is_zombie_area(area):
			return true
	return false


func _on_zombie_detector_area_entered(area: Area2D) -> void:
	if not _is_zombie_area(area):
		return
	open()


func _on_zombie_detector_area_exited(_area: Area2D) -> void:
	if not _local_hold or _open_grace_remaining > 0.0:
		return
	if not _has_nearby_zombies():
		_set_local_hold(false)
