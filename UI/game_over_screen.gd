class_name GameOverScreen
extends Control
## Game Over screen reusing StorefrontBackdrop with a themed run statistics overlay
## (waves completed, time survived, kills by source, and items delivered) and a Restart button
## that resets run state and returns through SplashScreen.

@export_file("*.tscn") var restart_scene_path: String = "res://UI/splash_screen.tscn"
@export var fade_in_duration: float = 0.7
@export var panel_fade_delay: float = 0.35
@export var panel_fade_duration: float = 0.55
@export var groan_delay: float = 1.6
@export var restart_fade_duration: float = 0.5

@onready var storefront_backdrop: StorefrontBackdrop = $StorefrontBackdrop
@onready var overlay_container: MarginContainer = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer
@onready var waves_value_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/TopBar/SummaryPanel/SummaryMargin/SummaryGrid/WavesBox/WavesValueLabel
@onready var time_value_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/TopBar/SummaryPanel/SummaryMargin/SummaryGrid/TimeBox/TimeValueLabel
@onready var killed_value_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/TopBar/SummaryPanel/SummaryMargin/SummaryGrid/KilledBox/KilledValueLabel
@onready var escaped_value_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/TopBar/SummaryPanel/SummaryMargin/SummaryGrid/EscapedBox/EscapedValueLabel
@onready var combat_names_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/MiddleRow/CombatPanel/CombatMargin/CombatVBox/CombatScroll/CombatColumns/CombatNamesLabel
@onready var combat_counts_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/MiddleRow/CombatPanel/CombatMargin/CombatVBox/CombatScroll/CombatColumns/CombatCountsLabel
@onready var deliveries_header_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/MiddleRow/DeliveriesPanel/DeliveriesMargin/DeliveriesVBox/DeliveriesHeaderLabel
@onready var deliveries_names_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/MiddleRow/DeliveriesPanel/DeliveriesMargin/DeliveriesVBox/DeliveriesScroll/DeliveriesColumns/DeliveriesNamesLabel
@onready var deliveries_counts_label: Label = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/MiddleRow/DeliveriesPanel/DeliveriesMargin/DeliveriesVBox/DeliveriesScroll/DeliveriesColumns/DeliveriesCountsLabel
@onready var restart_button: Button = $HUD/HUDContainer/HUDViewportContainer/HUDViewport/OverlayContainer/LayoutVBox/FooterRow/RestartButton
@onready var fade_overlay: ColorRect = $TransitionLayer/FadeOverlay
@onready var splash_music: AudioStreamPlayer = $SplashMusic
@onready var zombie_groan_player: AudioStreamPlayer = $ZombieGroanPlayer
@onready var groan_timer: Timer = $GroanTimer

var _is_restarting: bool = false
var _intro_tween: Tween = null
var _transition_tween: Tween = null


func _ready() -> void:
	_populate_stats()

	restart_button.pressed.connect(_on_restart_button_pressed)
	groan_timer.timeout.connect(_on_groan_timeout)

	fade_overlay.visible = true
	fade_overlay.modulate.a = 1.0
	overlay_container.modulate.a = 0.0

	storefront_backdrop.show_immediately(12.0)

	if splash_music.stream != null:
		splash_music.play()
	groan_timer.start(groan_delay)

	_intro_tween = create_tween()
	_intro_tween.set_parallel(true)
	_intro_tween.tween_property(fade_overlay, "modulate:a", 0.0, fade_in_duration) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_intro_tween.tween_property(overlay_container, "modulate:a", 1.0, panel_fade_duration) \
		.set_delay(panel_fade_delay) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_OUT)
	_intro_tween.tween_callback(func() -> void:
		if not _is_restarting and restart_button != null:
			restart_button.grab_focus()
	).set_delay(panel_fade_delay + panel_fade_duration)


func _exit_tree() -> void:
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	if _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
	if storefront_backdrop != null:
		storefront_backdrop.stop_effects()
	if splash_music != null:
		splash_music.stop()
		splash_music.stream = null
	if zombie_groan_player != null:
		zombie_groan_player.stop()
		zombie_groan_player.stream = null


func _populate_stats() -> void:
	var stats: Dictionary = GameEvents.get_run_stats_snapshot()
	var waves_completed: int = int(stats.get("waves_completed", 0))
	var elapsed_seconds: float = float(stats.get("elapsed_seconds", 0.0))
	var total_killed: int = int(stats.get("total_zombies_killed", 0))
	var total_escaped: int = int(stats.get("total_zombies_escaped", 0))
	var total_delivered: int = int(stats.get("total_items_delivered", 0))
	var kills_by_source: Dictionary = stats.get("kills_by_source", {})
	var delivered_by_name: Dictionary = stats.get("delivered_items_by_name", {})

	waves_value_label.text = str(waves_completed)
	time_value_label.text = _format_duration(elapsed_seconds)
	killed_value_label.text = str(total_killed)
	escaped_value_label.text = str(total_escaped)

	_populate_sorted_breakdown(
		kills_by_source,
		combat_names_label,
		combat_counts_label,
		"No zombies eliminated",
		""
	)

	deliveries_header_label.text = "ITEMS DELIVERED (%d)" % total_delivered
	_populate_sorted_breakdown(
		delivered_by_name,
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

	_transition_tween = create_tween()
	_transition_tween.set_parallel(true)
	_transition_tween.tween_property(fade_overlay, "modulate:a", 1.0, restart_fade_duration) \
		.set_trans(Tween.TRANS_SINE) \
		.set_ease(Tween.EASE_IN)
	if splash_music.playing:
		_transition_tween.tween_property(splash_music, "volume_db", -40.0, restart_fade_duration)
	if zombie_groan_player.playing:
		_transition_tween.tween_property(zombie_groan_player, "volume_db", -40.0, restart_fade_duration)

	_transition_tween.chain().tween_callback(_finish_restart)


func _finish_restart() -> void:
	splash_music.stop()
	zombie_groan_player.stop()
	GameEvents.reset_run_state()
	if get_tree() != null and not restart_scene_path.is_empty():
		get_tree().change_scene_to_file(restart_scene_path)
