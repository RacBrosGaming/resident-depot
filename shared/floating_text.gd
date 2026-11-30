@tool
class_name FloatingText
extends WorldUI
## Reusable HD world-space floating popup label (e.g. "+2", "-1", "+1 Max", "+Speed").
## Instantiate from shared/floating_text.tscn and call show_popup() after adding to the tree.

@export_range(0.2, 3.0, 0.05) var float_duration: float = 0.85
@export_range(4.0, 64.0, 1.0) var rise_distance_world_px: float = 20.0
@export_range(0.1, 2.0, 0.05) var fade_duration: float = 0.45
@export_range(0.0, 2.0, 0.05) var fade_delay: float = 0.4

@onready var label: Label = $Label


## Configures and animates this floating popup, then frees itself when finished.
func show_popup(text: String, color: Color, font_size: int = 36) -> void:
	if label == null:
		queue_free()
		return
	label.text = text
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	label.modulate.a = 1.0

	var rise_ui_px: float = rise_distance_world_px * WorldUI.get_inverse_ui_scale()
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, ^"position:y", label.position.y - rise_ui_px, float_duration) \
		.set_trans(Tween.TRANS_QUAD) \
		.set_ease(Tween.EASE_OUT)
	tween.tween_property(label, ^"modulate:a", 0.0, fade_duration).set_delay(fade_delay)
	tween.chain().tween_callback(queue_free)
