class_name ZombieWaveManager
extends Node
## Manages endless formula-driven zombie waves and centralized, throttled zombie SFX
## using scene-authored Timer nodes and AudioStreamRandomizer streams.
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
## Multiplier applied to zombie count each wave.
@export_range(1.0, 3.0, 0.05) var wave_count_multiplier: float = 1.30
## Spawn interval in seconds for Wave 1.
@export_range(0.1, 10.0, 0.05) var base_spawn_interval: float = 2.1
## Multiplier applied to spawn interval each wave (< 1.0 speeds up spawning).
@export_range(0.5, 1.0, 0.01) var spawn_interval_decay: float = 0.84
## Fastest allowed spawn interval in seconds regardless of wave number.
@export_range(0.05, 5.0, 0.05) var min_spawn_interval: float = 0.25
## Base max health for zombies in Wave 1.
@export_range(1, 100, 1) var base_zombie_health: int = 4
## Compound multiplier applied to base_zombie_health each wave.
@export_range(1.0, 2.5, 0.02) var health_wave_multiplier: float = 1.38
## Additional flat HP gained per wave (floored) stacked on top of compound scaling.
@export_range(0.0, 10.0, 0.25) var health_per_wave_increase: float = 1.0

@export_group("Zombie Audio")
## Minimum ambient groan interval in seconds while zombies are alive.
@export_range(0.5, 30.0, 0.25) var groan_interval_min: float = 4.0
## Maximum ambient groan interval in seconds while zombies are alive.
@export_range(0.5, 60.0, 0.25) var groan_interval_max: float = 8.0
## Plays a randomized groan cue when each wave begins.
@export var play_groan_on_wave_start: bool = true

@onready var hurt_audio_player: AudioStreamPlayer = $HurtAudioPlayer
@onready var groan_audio_player: AudioStreamPlayer = $GroanAudioPlayer
@onready var spawn_timer: Timer = $SpawnTimer
@onready var inter_wave_timer: Timer = $InterWaveTimer
@onready var hurt_cooldown_timer: Timer = $HurtCooldownTimer
@onready var groan_timer: Timer = $GroanTimer

## 1-based index of the current wave (0 before Wave 1 starts).
var current_wave: int = 0
## True while waves are actively running (spawning, fighting, or counting down).
var is_running: bool = false

var _is_wave_active: bool = false
var _remaining_to_spawn: int = 0
var _current_wave_health: int = 4
var _last_reported_countdown_sec: int = -1
var _active_zombies: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	set_process(false)
	if spawn_timer != null:
		spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	if inter_wave_timer != null:
		inter_wave_timer.timeout.connect(_on_inter_wave_timer_timeout)
	if groan_timer != null:
		groan_timer.timeout.connect(_on_groan_timer_timeout)


func _process(_delta: float) -> void:
	if not is_running or _is_wave_active or inter_wave_timer == null or inter_wave_timer.is_stopped():
		set_process(false)
		return
	var remaining: float = inter_wave_timer.time_left
	var ceil_sec: int = int(ceil(remaining))
	if ceil_sec != _last_reported_countdown_sec:
		_last_reported_countdown_sec = ceil_sec
		inter_wave_countdown_updated.emit(current_wave + 1, remaining)


## Starts wave progression from Wave 1 (after initial_wave_delay if > 0).
func start_waves() -> void:
	is_running = true
	current_wave = 0
	_is_wave_active = false
	_remaining_to_spawn = 0
	_last_reported_countdown_sec = -1
	if initial_wave_delay > 0.0 and inter_wave_timer != null:
		inter_wave_timer.start(initial_wave_delay)
		set_process(true)
		inter_wave_countdown_updated.emit(1, initial_wave_delay)
	else:
		_begin_next_wave()


## Registers a spawned Zombie so its damage, death, and exit drive audio and wave completion.
func register_zombie(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	var z_id: int = zombie.get_instance_id()
	if _active_zombies.has(z_id):
		return
	var was_empty: bool = _active_zombies.is_empty()
	_active_zombies[z_id] = zombie
	zombie.damaged.connect(_on_zombie_damaged)
	zombie.died.connect(_on_zombie_died)
	zombie.reached_exit.connect(_on_zombie_removed)
	zombie.tree_exiting.connect(_on_zombie_tree_exiting.bind(z_id))
	if was_empty:
		_schedule_next_groan()
	_emit_wave_progress()


## Computes the zombie count for the given 1-based wave number.
func get_zombie_count_for_wave(wave_number: int) -> int:
	var w: int = maxi(1, wave_number)
	return maxi(1, roundi(float(base_zombie_count) * pow(wave_count_multiplier, float(w - 1))))


## Computes the spawn interval (seconds) for the given 1-based wave number.
func get_spawn_interval_for_wave(wave_number: int) -> float:
	var w: int = maxi(1, wave_number)
	return maxf(min_spawn_interval, base_spawn_interval * pow(spawn_interval_decay, float(w - 1)))


## Computes the zombie max HP for the given 1-based wave number (compound + flat scaling).
func get_zombie_health_for_wave(wave_number: int) -> int:
	var w: int = maxi(1, wave_number)
	var compound_hp: int = roundi(float(base_zombie_health) * pow(health_wave_multiplier, float(w - 1)))
	var flat_bonus: int = floori(float(w - 1) * health_per_wave_increase)
	return maxi(1, compound_hp + flat_bonus)


## Plays a randomized zombie hurt clip if the global cooldown timer is idle.
func play_hurt_sfx() -> void:
	if hurt_audio_player == null or hurt_audio_player.stream == null:
		return
	if hurt_cooldown_timer != null and not hurt_cooldown_timer.is_stopped():
		return
	if hurt_cooldown_timer != null:
		hurt_cooldown_timer.start()
	hurt_audio_player.play()


## Plays a randomized zombie groan clip on the groan audio player.
func play_groan_sfx() -> void:
	if groan_audio_player == null or groan_audio_player.stream == null:
		return
	groan_audio_player.play()


func _begin_next_wave() -> void:
	current_wave += 1
	_is_wave_active = true
	set_process(false)

	var total_count: int = get_zombie_count_for_wave(current_wave)
	_current_wave_health = get_zombie_health_for_wave(current_wave)
	var interval: float = get_spawn_interval_for_wave(current_wave)
	_remaining_to_spawn = total_count
	_last_reported_countdown_sec = -1

	if play_groan_on_wave_start:
		play_groan_sfx()

	wave_started.emit(current_wave, total_count, _current_wave_health)
	_spawn_one_zombie()
	if _remaining_to_spawn > 0 and spawn_timer != null:
		spawn_timer.start(interval)


func _spawn_one_zombie() -> void:
	if _remaining_to_spawn <= 0:
		if spawn_timer != null:
			spawn_timer.stop()
		return
	_remaining_to_spawn -= 1
	spawn_requested.emit(-1, _current_wave_health)
	_emit_wave_progress()
	if _remaining_to_spawn <= 0 and spawn_timer != null:
		spawn_timer.stop()


func _on_spawn_timer_timeout() -> void:
	if not is_running or not _is_wave_active:
		if spawn_timer != null:
			spawn_timer.stop()
		return
	_spawn_one_zombie()


func _on_inter_wave_timer_timeout() -> void:
	if is_running and not _is_wave_active:
		_begin_next_wave()


func _check_wave_completion() -> void:
	if is_running and _is_wave_active and _remaining_to_spawn <= 0 and _active_zombies.is_empty():
		_is_wave_active = false
		if groan_timer != null:
			groan_timer.stop()
		wave_cleared.emit(current_wave)
		_last_reported_countdown_sec = -1
		if inter_wave_timer != null:
			inter_wave_timer.start(inter_wave_delay)
			set_process(true)
			inter_wave_countdown_updated.emit(current_wave + 1, inter_wave_delay)


func _schedule_next_groan() -> void:
	if groan_timer == null or _active_zombies.is_empty():
		return
	var alive: int = _active_zombies.size()
	var horde_rate: float = 1.0 + clampf(float(alive - 1) / 20.0, 0.0, 0.6)
	var low: float = minf(groan_interval_min, groan_interval_max) / horde_rate
	var high: float = maxf(groan_interval_min, groan_interval_max) / horde_rate
	groan_timer.start(_rng.randf_range(maxf(0.5, low), maxf(0.5, high)))


func _on_groan_timer_timeout() -> void:
	if _active_zombies.is_empty():
		return
	play_groan_sfx()
	_schedule_next_groan()


func _on_zombie_damaged(_zombie: Zombie, _amount: int, _remaining_health: int) -> void:
	play_hurt_sfx()


func _on_zombie_died(zombie: Zombie, _source_name: String) -> void:
	_on_zombie_removed(zombie)


func _on_zombie_removed(zombie: Zombie) -> void:
	if zombie == null:
		return
	var z_id: int = zombie.get_instance_id()
	if _active_zombies.erase(z_id):
		_emit_wave_progress()
		_check_wave_completion()


func _on_zombie_tree_exiting(zombie_id: int) -> void:
	if _active_zombies.erase(zombie_id):
		_emit_wave_progress()
		_check_wave_completion()


func _emit_wave_progress() -> void:
	wave_progress_changed.emit(current_wave, _active_zombies.size(), _remaining_to_spawn)
