class_name ZombieWaveManager
extends Node
## Manages endless formula-driven zombie waves and centralized, throttled zombie SFX
## (hurt & ambient groans) on the Defense side.
## Emits spawn_requested upward so DefenseLevel spawns zombies and registers them via register_zombie().

## Emitted whenever the next zombie in the active wave should be spawned.
signal spawn_requested(entry_index: int, max_health: int)
## Emitted when a new wave begins spawning.
signal wave_started(wave_number: int, zombie_count: int, zombie_max_health: int)
## Emitted when every zombie in the current wave has been killed or escaped.
signal wave_cleared(wave_number: int)
## Emitted while counting down to the next wave (initial delay or inter-wave breather).
signal inter_wave_countdown_updated(next_wave_number: int, seconds_remaining: float)
## Emitted whenever the count of alive or yet-to-spawn zombies in the current wave changes.
signal wave_progress_changed(wave_number: int, alive_count: int, remaining_to_spawn: int)

@export_group("Wave Scaling")
## Delay in seconds before Wave 1 starts when start_waves() is called.
@export_range(0.0, 15.0, 0.25) var initial_wave_delay: float = 1.5
## Breather delay in seconds after a wave is fully cleared before the next wave begins.
@export_range(0.5, 30.0, 0.5) var inter_wave_delay: float = 5.0
## Number of zombies spawned in Wave 1.
@export_range(1, 200, 1) var base_zombie_count: int = 8
## Multiplier applied to zombie count each wave (e.g. 1.30 -> 8, 10, 14, 18, 23, 30, 39, 50...).
@export_range(1.0, 3.0, 0.05) var wave_count_multiplier: float = 1.30
## Spawn interval in seconds for Wave 1.
@export_range(0.1, 10.0, 0.05) var base_spawn_interval: float = 2.1
## Multiplier applied to spawn interval each wave (< 1.0 speeds up spawning).
@export_range(0.5, 1.0, 0.01) var spawn_interval_decay: float = 0.84
## Fastest allowed spawn interval in seconds regardless of wave number.
@export_range(0.05, 5.0, 0.05) var min_spawn_interval: float = 0.25
## Base max health for zombies in Wave 1.
@export_range(1, 100, 1) var base_zombie_health: int = 4
## Compound multiplier applied to base_zombie_health each wave (e.g. 1.38 -> 4, 7, 10, 14, 19, 25, 34, 45...).
@export_range(1.0, 2.5, 0.02) var health_wave_multiplier: float = 1.38
## Additional flat HP gained per wave (floored) stacked on top of compound scaling.
@export_range(0.0, 10.0, 0.25) var health_per_wave_increase: float = 1.0

@export_group("Zombie Audio")
## Randomized SFX pool played when any tracked zombie takes damage.
@export var hurt_sfx: Array[AudioStream] = [
	preload("res://Music/SFX/zombie_hurt_1.wav"),
	preload("res://Music/SFX/zombie_hurt_2.wav"),
]
## Volume in dB for zombie hurt SFX.
@export_range(-40.0, 12.0, 0.5) var hurt_volume_db: float = -11.0
## Minimum time in seconds between hurt SFX triggers across all zombies (prevents bus overload).
@export_range(0.0, 1.0, 0.01) var hurt_cooldown: float = 0.16
## Random pitch jitter (+/-) applied to zombie hurt SFX.
@export_range(0.0, 0.5, 0.01) var hurt_pitch_variation: float = 0.12

## Randomized SFX pool played for wave-start cues and ambient horde groans.
@export var groan_sfx: Array[AudioStream] = [
	preload("res://Music/SFX/zombie_groan_1.wav"),
	preload("res://Music/SFX/zombie_groan_2.wav"),
	preload("res://Music/SFX/zombie_groan_3.wav"),
]
## Volume in dB for zombie groan SFX.
@export_range(-40.0, 12.0, 0.5) var groan_volume_db: float = -9.0
## Minimum ambient groan interval in seconds while zombies are alive.
@export_range(0.5, 30.0, 0.25) var groan_interval_min: float = 4.0
## Maximum ambient groan interval in seconds while zombies are alive.
@export_range(0.5, 60.0, 0.25) var groan_interval_max: float = 8.0
## Random pitch jitter (+/-) applied to zombie groan SFX.
@export_range(0.0, 0.5, 0.01) var groan_pitch_variation: float = 0.12
## Plays a randomized groan cue when each wave begins.
@export var play_groan_on_wave_start: bool = true

@onready var hurt_audio_player: AudioStreamPlayer = $HurtAudioPlayer
@onready var groan_audio_player: AudioStreamPlayer = $GroanAudioPlayer

## 1-based index of the current wave (0 before Wave 1 starts).
var current_wave: int = 0
## True while waves are actively running (spawning, fighting, or counting down).
var is_running: bool = false

var _is_wave_active: bool = false
var _remaining_to_spawn: int = 0
var _current_wave_health: int = 3
var _current_spawn_interval: float = 2.0
var _spawn_timer: float = 0.0
var _inter_wave_timer: float = 0.0
var _last_reported_countdown_sec: int = -1
var _active_zombies: Dictionary = {}
var _hurt_cooldown_remaining: float = 0.0
var _groan_cooldown_remaining: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_reset_groan_timer()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if _hurt_cooldown_remaining > 0.0:
		_hurt_cooldown_remaining = maxf(0.0, _hurt_cooldown_remaining - delta)

	_process_ambient_groans(delta)

	if not is_running:
		return

	if _is_wave_active:
		if _remaining_to_spawn > 0:
			_spawn_timer -= delta
			while _remaining_to_spawn > 0 and _spawn_timer <= 0.0:
				_spawn_timer += _current_spawn_interval
				_remaining_to_spawn -= 1
				spawn_requested.emit(-1, _current_wave_health)
				_emit_wave_progress()
		elif _active_zombies.is_empty():
			_complete_current_wave()
	else:
		_inter_wave_timer = maxf(0.0, _inter_wave_timer - delta)
		var next_wave: int = current_wave + 1
		var ceil_sec: int = int(ceil(_inter_wave_timer))
		if ceil_sec != _last_reported_countdown_sec:
			_last_reported_countdown_sec = ceil_sec
			inter_wave_countdown_updated.emit(next_wave, _inter_wave_timer)
		if _inter_wave_timer <= 0.0:
			_begin_next_wave()


## Starts wave progression from Wave 1 (after initial_wave_delay if > 0).
func start_waves() -> void:
	is_running = true
	current_wave = 0
	_is_wave_active = false
	_remaining_to_spawn = 0
	_last_reported_countdown_sec = -1
	if initial_wave_delay > 0.0:
		_inter_wave_timer = initial_wave_delay
		inter_wave_countdown_updated.emit(1, _inter_wave_timer)
	else:
		_begin_next_wave()


## Pauses wave progression without clearing already spawned zombies.
func stop_waves() -> void:
	is_running = false


## Registers a spawned Zombie so its damage, death, and exit drive audio and wave completion.
func register_zombie(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	var z_id: int = zombie.get_instance_id()
	if _active_zombies.has(z_id):
		return
	_active_zombies[z_id] = zombie
	zombie.damaged.connect(_on_zombie_damaged)
	zombie.died.connect(_on_zombie_removed)
	zombie.reached_exit.connect(_on_zombie_removed)
	zombie.tree_exiting.connect(_on_zombie_tree_exiting.bind(z_id))
	_emit_wave_progress()


## Returns the number of currently tracked living zombies.
func get_active_zombie_count() -> int:
	return _active_zombies.size()


## Returns the total zombies remaining in the current wave (alive + not yet spawned).
func get_remaining_wave_zombies() -> int:
	return _active_zombies.size() + _remaining_to_spawn


## Computes the zombie count for the given 1-based wave number.
func get_zombie_count_for_wave(wave_number: int) -> int:
	var w: int = maxi(1, wave_number)
	var scaled: float = float(base_zombie_count) * pow(wave_count_multiplier, float(w - 1))
	return maxi(1, roundi(scaled))


## Computes the spawn interval (seconds) for the given 1-based wave number.
func get_spawn_interval_for_wave(wave_number: int) -> float:
	var w: int = maxi(1, wave_number)
	var scaled: float = base_spawn_interval * pow(spawn_interval_decay, float(w - 1))
	return maxf(min_spawn_interval, scaled)


## Computes the zombie max HP for the given 1-based wave number (compound + flat scaling).
func get_zombie_health_for_wave(wave_number: int) -> int:
	var w: int = maxi(1, wave_number)
	var compound_hp: int = roundi(float(base_zombie_health) * pow(health_wave_multiplier, float(w - 1)))
	var flat_bonus: int = int(floor(float(w - 1) * health_per_wave_increase))
	return maxi(1, compound_hp + flat_bonus)


## Plays a randomized zombie hurt clip if the global cooldown allows it.
func play_hurt_sfx() -> void:
	if Engine.is_editor_hint() or hurt_audio_player == null or hurt_sfx.is_empty():
		return
	if _hurt_cooldown_remaining > 0.0:
		return
	var stream: AudioStream = _pick_random_stream(hurt_sfx)
	if stream == null:
		return
	_hurt_cooldown_remaining = hurt_cooldown
	hurt_audio_player.stream = stream
	hurt_audio_player.volume_db = hurt_volume_db
	hurt_audio_player.pitch_scale = _random_pitch(hurt_pitch_variation)
	hurt_audio_player.play()


## Plays a randomized zombie groan clip on the groan audio player.
func play_groan_sfx() -> void:
	if Engine.is_editor_hint() or groan_audio_player == null or groan_sfx.is_empty():
		return
	var stream: AudioStream = _pick_random_stream(groan_sfx)
	if stream == null:
		return
	groan_audio_player.stream = stream
	groan_audio_player.volume_db = groan_volume_db
	groan_audio_player.pitch_scale = _random_pitch(groan_pitch_variation)
	groan_audio_player.play()


func _begin_next_wave() -> void:
	current_wave += 1
	_is_wave_active = true
	var total_count: int = get_zombie_count_for_wave(current_wave)
	_current_wave_health = get_zombie_health_for_wave(current_wave)
	_current_spawn_interval = get_spawn_interval_for_wave(current_wave)
	_remaining_to_spawn = total_count
	_spawn_timer = 0.0
	_last_reported_countdown_sec = -1

	if play_groan_on_wave_start:
		play_groan_sfx()
		_reset_groan_timer()

	wave_started.emit(current_wave, total_count, _current_wave_health)
	_emit_wave_progress()


func _complete_current_wave() -> void:
	_is_wave_active = false
	wave_cleared.emit(current_wave)
	_inter_wave_timer = inter_wave_delay
	_last_reported_countdown_sec = -1
	inter_wave_countdown_updated.emit(current_wave + 1, _inter_wave_timer)


func _process_ambient_groans(delta: float) -> void:
	var alive: int = _active_zombies.size()
	if alive <= 0:
		return
	# Scale groan cadence slightly faster as horde size grows (up to 1.6x at 20+ zombies).
	var horde_rate: float = 1.0 + clampf(float(alive - 1) / 20.0, 0.0, 0.6)
	_groan_cooldown_remaining -= delta * horde_rate
	if _groan_cooldown_remaining <= 0.0:
		play_groan_sfx()
		_reset_groan_timer()


func _reset_groan_timer() -> void:
	var low: float = minf(groan_interval_min, groan_interval_max)
	var high: float = maxf(groan_interval_min, groan_interval_max)
	_groan_cooldown_remaining = _rng.randf_range(low, high)


func _pick_random_stream(pool: Array[AudioStream]) -> AudioStream:
	var valid: Array[AudioStream] = []
	for entry: AudioStream in pool:
		if entry != null:
			valid.append(entry)
	if valid.is_empty():
		return null
	return valid[_rng.randi_range(0, valid.size() - 1)]


func _random_pitch(jitter: float) -> float:
	if jitter <= 0.0:
		return 1.0
	return _rng.randf_range(maxf(0.1, 1.0 - jitter), 1.0 + jitter)


func _on_zombie_damaged(_zombie: Zombie, _amount: int, _remaining_health: int) -> void:
	play_hurt_sfx()


func _on_zombie_removed(zombie: Zombie) -> void:
	if zombie == null:
		return
	var z_id: int = zombie.get_instance_id()
	if _active_zombies.erase(z_id):
		_emit_wave_progress()


func _on_zombie_tree_exiting(zombie_id: int) -> void:
	if _active_zombies.erase(zombie_id):
		_emit_wave_progress()


func _emit_wave_progress() -> void:
	wave_progress_changed.emit(current_wave, _active_zombies.size(), _remaining_to_spawn)
