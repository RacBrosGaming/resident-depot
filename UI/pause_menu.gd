class_name PauseMenu
extends Control
## Pause overlay displaying Resume/Restart actions, session Music & SFX volume sliders,
## and a controls reference. Emits signals upward so Game coordinates tree pausing and reload.

signal resume_requested()
signal restart_requested()

const MUSIC_BUS_NAME: StringName = &"Background"
const SFX_BUS_NAME: StringName = &"SFX"

@onready var resume_button: Button = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/ButtonsRow/ResumeButton
@onready var restart_button: Button = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/ButtonsRow/RestartButton
@onready var music_slider: HSlider = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/AudioSection/MusicRow/MusicSlider
@onready var music_value_label: Label = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/AudioSection/MusicRow/MusicValueLabel
@onready var sfx_slider: HSlider = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/AudioSection/SfxRow/SfxSlider
@onready var sfx_value_label: Label = $CenterContainer/MenuPanel/MarginContainer/VBoxContainer/AudioSection/SfxRow/SfxValueLabel


func _ready() -> void:
	visible = false
	resume_button.pressed.connect(_on_resume_button_pressed)
	restart_button.pressed.connect(_on_restart_button_pressed)
	music_slider.value_changed.connect(_on_music_slider_value_changed)
	sfx_slider.value_changed.connect(_on_sfx_slider_value_changed)
	_sync_audio_sliders()


## Shows the pause overlay, refreshes audio sliders from AudioServer, and focuses Resume.
func open_menu() -> void:
	_sync_audio_sliders()
	visible = true
	resume_button.grab_focus()


## Hides the pause overlay and releases any UI focus owned by the menu.
func close_menu() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		var focus_owner: Control = vp.gui_get_focus_owner()
		if focus_owner != null and is_ancestor_of(focus_owner):
			focus_owner.release_focus()
	visible = false


func _sync_audio_sliders() -> void:
	_sync_slider_from_bus(MUSIC_BUS_NAME, music_slider, music_value_label)
	_sync_slider_from_bus(SFX_BUS_NAME, sfx_slider, sfx_value_label)


func _sync_slider_from_bus(bus_name: StringName, slider: HSlider, value_label: Label) -> void:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	var linear_volume: float = 1.0
	if bus_idx >= 0:
		if AudioServer.is_bus_mute(bus_idx):
			linear_volume = 0.0
		else:
			linear_volume = clampf(db_to_linear(AudioServer.get_bus_volume_db(bus_idx)), 0.0, 1.0)
	slider.set_value_no_signal(linear_volume)
	_update_volume_label(value_label, linear_volume)


func _apply_bus_volume(bus_name: StringName, linear_volume: float, value_label: Label) -> void:
	var clamped: float = clampf(linear_volume, 0.0, 1.0)
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx >= 0:
		var is_muted: bool = clamped <= 0.001
		AudioServer.set_bus_mute(bus_idx, is_muted)
		if not is_muted:
			AudioServer.set_bus_volume_db(bus_idx, linear_to_db(clamped))
	_update_volume_label(value_label, clamped)


func _update_volume_label(value_label: Label, linear_volume: float) -> void:
	var percent: int = int(round(linear_volume * 100.0))
	value_label.text = "MUTE" if percent <= 0 else "%d%%" % percent


func _on_resume_button_pressed() -> void:
	resume_requested.emit()


func _on_restart_button_pressed() -> void:
	restart_requested.emit()


func _on_music_slider_value_changed(value: float) -> void:
	_apply_bus_volume(MUSIC_BUS_NAME, value, music_value_label)


func _on_sfx_slider_value_changed(value: float) -> void:
	_apply_bus_volume(SFX_BUS_NAME, value, sfx_value_label)
