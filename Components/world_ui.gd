@tool
class_name WorldUI
extends Node2D
## Scales child Control nodes (authored at 1080p scale = 1) down into logical world
## space so they render at native HD resolution under PixelCamera while participating
## in normal Node2D transforms, Y-sorting, and z_index layering.


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_sync_scale):
		cfg.changed.connect(_sync_scale)
	_sync_scale()


func _get_reference_height() -> float:
	return maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080)))


func _sync_scale() -> void:
	var logical_h: float = float(maxi(1, GridConfig.get_shared().get_half_viewport_size().y))
	var ui_scale: float = logical_h / _get_reference_height()
	var target_scale: Vector2 = Vector2(ui_scale, ui_scale)
	if not scale.is_equal_approx(target_scale):
		scale = target_scale
