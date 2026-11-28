@tool
class_name Game
extends Node
## Main split-screen coordinator composing DefenseLevel (left) and PuzzleLevel (right)
## separated by a configurable tile-wide divider read directly from GridConfig.

@onready var left_viewport_container: SubViewportContainer = $SplitScreenRoot/LeftViewportContainer
@onready var right_viewport_container: SubViewportContainer = $SplitScreenRoot/RightViewportContainer
@onready var center_separator: Control = $SplitScreenRoot/CenterSeparator


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_apply_layout_from_config):
		cfg.changed.connect(_apply_layout_from_config)
	_apply_layout_from_config()


func _apply_layout_from_config() -> void:
	if not is_node_ready():
		return

	var cfg: GridConfig = GridConfig.get_shared()
	var sep_px: int = cfg.get_separator_width_px()
	if center_separator != null:
		center_separator.custom_minimum_size = Vector2(float(sep_px), 0.0)
		center_separator.visible = sep_px > 0

	# Keep SubViewports at full native resolution (stretch_shrink = 1) so UI/Labels can render
	# at HD sharpness while each level's Camera2D zooms by GridConfig.viewport_pixel_scale.
	if left_viewport_container != null:
		left_viewport_container.stretch_shrink = 1
	if right_viewport_container != null:
		right_viewport_container.stretch_shrink = 1
