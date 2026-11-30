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


## Returns the scale multiplier converting 1080p UI coordinates into logical world pixels.
static func get_ui_scale() -> float:
	var logical_h: float = float(maxi(1, GridConfig.get_shared().get_half_viewport_size().y))
	var ref_h: float = maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080)))
	return logical_h / ref_h


## Returns the inverse scale multiplier converting logical world pixels into 1080p UI coordinates.
static func get_inverse_ui_scale() -> float:
	return 1.0 / maxf(0.0001, get_ui_scale())


func _sync_scale() -> void:
	var ui_scale: float = get_ui_scale()
	var target_scale: Vector2 = Vector2(ui_scale, ui_scale)
	if not scale.is_equal_approx(target_scale):
		scale = target_scale
