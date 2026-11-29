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
	if not Engine.is_editor_hint():
		var vp: Viewport = get_viewport()
		if vp != null and not vp.size_changed.is_connected(_apply_layout_from_config):
			vp.size_changed.connect(_apply_layout_from_config)
		if not GameEvents.puzzle_player_hit.is_connected(_on_puzzle_player_hit):
			GameEvents.puzzle_player_hit.connect(_on_puzzle_player_hit)
	_apply_layout_from_config()


## Invoked when a PuzzleZombie collides with PuzzlePlayer (zombie is already killed on contact).
## Hook for handling shared lives / game-over conditions from the top-level Game coordinator.
func _on_puzzle_player_hit() -> void:
	pass


func _apply_layout_from_config() -> void:
	if not is_node_ready():
		return

	var cfg: GridConfig = GridConfig.get_shared()
	var scale_factor: float = float(maxi(1, cfg.viewport_pixel_scale))
	if not Engine.is_editor_hint():
		var vp: Viewport = get_viewport()
		if vp != null:
			scale_factor = cfg.compute_full_window_scale(vp.get_visible_rect().size)

	var sep_px: int = int(round(float(cfg.separator_width_px) * scale_factor))
	if center_separator != null:
		center_separator.custom_minimum_size = Vector2(float(sep_px), 0.0)
		center_separator.visible = sep_px > 0

	# Keep SubViewports at full native resolution (stretch_shrink = 1) so UI/Labels render
	# at 1:1 physical pixels while each level's Camera2D scales to fit the viewport.
	if left_viewport_container != null:
		left_viewport_container.stretch_shrink = 1
	if right_viewport_container != null:
		right_viewport_container.stretch_shrink = 1
