@tool
class_name Game
extends Node
## Main split-screen coordinator composing DefenseLevel (left) and PuzzleLevel (right)
## separated by a configurable tile-wide divider read directly from GridConfig.

@onready var center_separator: Control = $SplitScreenRoot/CenterSeparator


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_apply_layout_from_config):
		cfg.changed.connect(_apply_layout_from_config)
	_apply_layout_from_config()


func _apply_layout_from_config() -> void:
	if not is_node_ready():
		return

	var sep_px: int = GridConfig.get_shared().get_separator_width_px()
	if center_separator != null:
		center_separator.custom_minimum_size = Vector2(float(sep_px), 0.0)
		center_separator.visible = sep_px > 0
