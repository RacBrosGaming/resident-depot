class_name GameOverScreen
extends Control
## Game Over screen reusing StorefrontBackdrop with a native canvas_items-scaled run stats overlay
## (waves completed, time survived, kills by source, and items delivered) and a Restart button
## that resets run state and fades back through SplashScreen via SceneTransition.

@export_file("*.tscn") var restart_scene_path: String = "res://ui/splash_screen.tscn"
@export var fade_in_duration: float = 0.7
@export var panel_fade_delay: float = 0.35
@export var panel_fade_duration: float = 0.55
@export var groan_delay: float = 1.6
@export var restart_fade_duration: float = 0.5

@onready var storefront_backdrop: StorefrontBackdrop = %StorefrontBackdrop
@onready var overlay_container: MarginContainer = %OverlayContainer
@onready var waves_value_label: Label = %WavesValueLabel
@onready var time_value_label: Label = %TimeValueLabel
@onready var killed_value_label: Label = %KilledValueLabel
@onready var escaped_value_label: Label = %EscapedValueLabel
@onready var combat_names_label: Label = %CombatNamesLabel
@onready var combat_counts_label: Label = %CombatCountsLabel
@onready var deliveries_header_label: Label = %DeliveriesHeaderLabel
@onready var deliveries_names_label: Label = %DeliveriesNamesLabel
@onready var deliveries_counts_label: Label = %DeliveriesCountsLabel
@onready var restart_button: Button = %RestartButton
@onready var splash_music: AudioStreamPlayer = %SplashMusic
@onready var zombie_groan_player: AudioStreamPlayer = %ZombieGroanPlayer
@onready var groan_timer: Timer = %GroanTimer

var _is_restarting: bool = false
var _intro_tween: Tween = null


func _ready() -> void:
	_populate_stats()

	restart_button.pressed.connect(_on_restart_button_pressed)
	groan_timer.timeout.connect(_on_groan_timeout)

	overlay_container.modulate.a = 0.0
	storefront_backdrop.show_immediately(12.0)

	if splash_music.stream != null:
		splash_music.play()
	groan_timer.start(groan_delay)

	SceneTransition.fade_in(fade_in_duration)

	_intro_tween = create_tween()
	_intro_tween.tween_property(overlay_container, ^"modulate:a", 1.0, panel_fade_duration) \
		.set_delay(panel_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_intro_tween.tween_callback(_on_intro_finished)


func _exit_tree() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	if storefront_backdrop != null:
		storefront_backdrop.stop_effects()
	if splash_music != null:
		splash_music.stop()
		splash_music.stream = null
	if zombie_groan_player != null:
		zombie_groan_player.stop()
		zombie_groan_player.stream = null


func _on_intro_finished() -> void:
	if not _is_restarting and restart_button != null:
		restart_button.grab_focus()


func _populate_stats() -> void:
	var stats: Dictionary = RunStats.get_snapshot()
	waves_value_label.text = str(int(stats.get("waves_completed", 0)))
	time_value_label.text = _format_duration(float(stats.get("elapsed_seconds", 0.0)))
	killed_value_label.text = str(int(stats.get("total_zombies_killed", 0)))
	escaped_value_label.text = str(int(stats.get("total_zombies_escaped", 0)))

	_populate_sorted_breakdown(
		stats.get("kills_by_source", {}) as Dictionary,
		combat_names_label,
		combat_counts_label,
		"No zombies eliminated",
		""
	)

	deliveries_header_label.text = "ITEMS DELIVERED (%d)" % int(stats.get("total_items_delivered", 0))
	_populate_sorted_breakdown(
		stats.get("delivered_items_by_name", {}) as Dictionary,
		deliveries_names_label,
		deliveries_counts_label,
		"No items delivered",
		"x"
	)


func _populate_sorted_breakdown(
	counts_dict: Dictionary,
	names_label: Label,
	counts_label: Label,
	empty_text: String,
	count_prefix: String
) -> void:
	if counts_dict.is_empty():
		names_label.text = empty_text
		counts_label.text = ""
		return

	var entries: Array[Dictionary] = []
	for raw_key: Variant in counts_dict.keys():
		entries.append({
			"name": str(raw_key),
			"count": int(counts_dict[raw_key]),
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var count_a: int = int(a["count"])
		var count_b: int = int(b["count"])
		if count_a != count_b:
			return count_a > count_b
		return str(a["name"]) < str(b["name"])
	)

	var name_lines: PackedStringArray = PackedStringArray()
	var count_lines: PackedStringArray = PackedStringArray()
	for entry: Dictionary in entries:
		name_lines.append(str(entry["name"]))
		count_lines.append("%s%d" % [count_prefix, int(entry["count"])])

	names_label.text = "\n".join(name_lines)
	counts_label.text = "\n".join(count_lines)


func _format_duration(seconds: float) -> String:
	var total_secs: int = maxi(0, floori(seconds))
	var mins: int = floori(float(total_secs) / 60.0)
	var secs: int = total_secs % 60
	return "%02d:%02d" % [mins, secs]


func _on_groan_timeout() -> void:
	if _is_restarting:
		return
	if zombie_groan_player.stream != null:
		zombie_groan_player.play()


func _on_restart_button_pressed() -> void:
	if _is_restarting:
		return
	_is_restarting = true
	restart_button.disabled = true
	groan_timer.stop()
	storefront_backdrop.stop_effects()

	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()

	SceneTransition.fade_to_scene(
		restart_scene_path,
		restart_fade_duration,
		0.0,
		[splash_music, zombie_groan_player],
		_reset_run_state
	)


func _reset_run_state() -> void:
	GameEvents.reset_run_state()
	RunStats.reset()
