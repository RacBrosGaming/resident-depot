class_name TurretAudioPlayer
extends AudioStreamPlayer2D
## Dedicated turret firing SFX controller attached to Turret/FireAudioPlayer.
## Handles pitch-jittered one-shot firing sounds (PROJECTILE / ZAP) and
## continuous looping audio with tweened fade-out (BEAM).

const BEAM_FADE_OUT_SILENT_DB: float = -40.0
const ONE_SHOT_MIN_INTERVAL_MSEC: int = 45

var _is_beam_active: bool = false
var _active_beam_data: TurretData = null
var _beam_fade_tween: Tween = null
var _last_one_shot_msec: int = -1000


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if not finished.is_connected(_on_finished):
		finished.connect(_on_finished)


## Plays a single one-shot firing SFX with optional pitch jitter from data (throttled for multi-shot volleys/zaps).
func play_one_shot(data: TurretData) -> void:
	if Engine.is_editor_hint() or data == null or data.fire_sfx == null:
		return
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _last_one_shot_msec < ONE_SHOT_MIN_INTERVAL_MSEC:
		return
	_last_one_shot_msec = now_msec
	_kill_fade_tween()
	stream = data.fire_sfx
	volume_db = data.fire_sfx_volume_db
	var jitter: float = data.fire_sfx_pitch_variation
	if jitter > 0.0:
		pitch_scale = randf_range(maxf(0.1, 1.0 - jitter), 1.0 + jitter)
	else:
		pitch_scale = 1.0
	play()


## Starts or smoothly fades out looping beam audio based on active.
func set_beam_active(active: bool, data: TurretData) -> void:
	if _is_beam_active == active:
		return
	_is_beam_active = active
	_kill_fade_tween()

	if Engine.is_editor_hint():
		return

	if active:
		if data == null or data.fire_sfx == null:
			_is_beam_active = false
			_active_beam_data = null
			return
		_active_beam_data = data
		volume_db = data.fire_sfx_volume_db
		pitch_scale = 1.0
		if stream != data.fire_sfx:
			stream = data.fire_sfx
		if not playing:
			play()
	else:
		_active_beam_data = null
		if not playing:
			return
		var fade_duration: float = data.beam_fade_out_duration if data != null else 0.25
		var base_db: float = data.fire_sfx_volume_db if data != null else 0.0
		if fade_duration <= 0.0:
			stop()
			volume_db = base_db
			return
		_beam_fade_tween = create_tween()
		_beam_fade_tween.tween_property(self, ^"volume_db", BEAM_FADE_OUT_SILENT_DB, fade_duration)
		_beam_fade_tween.tween_callback(_finish_beam_fade_out.bind(base_db))


## Immediately stops playback and cancels any active fade-out tween.
func stop_immediately(data: TurretData = null) -> void:
	_is_beam_active = false
	_active_beam_data = null
	_kill_fade_tween()
	stop()
	if data != null:
		volume_db = data.fire_sfx_volume_db


func _kill_fade_tween() -> void:
	if _beam_fade_tween != null and _beam_fade_tween.is_valid():
		_beam_fade_tween.kill()
	_beam_fade_tween = null


func _finish_beam_fade_out(restore_volume_db: float) -> void:
	_beam_fade_tween = null
	if _is_beam_active:
		return
	stop()
	volume_db = restore_volume_db


func _on_finished() -> void:
	if _is_beam_active and _active_beam_data != null and _active_beam_data.fire_sfx != null:
		play()
