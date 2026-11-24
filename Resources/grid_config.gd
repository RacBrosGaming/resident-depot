@tool
class_name GridConfig
extends Resource
## Shared grid and art-scale configuration for Uncreative Shift.
## Single source of truth referenced directly via GridConfig.get_shared().
## Change art_tile_size (16x16 or 32x32) or cell_size in Resources/grid_config.tres to update the whole game.

const DEFAULT_PATH: String = "res://Resources/grid_config.tres"

static var _shared: GridConfig = null


## Returns the single shared GridConfig resource loaded from Resources/grid_config.tres.
static func get_shared() -> GridConfig:
	if Engine.is_editor_hint():
		var editor_cfg: GridConfig = load(DEFAULT_PATH) as GridConfig
		return editor_cfg if editor_cfg != null else GridConfig.new()
	if _shared == null:
		_shared = load(DEFAULT_PATH) as GridConfig
		if _shared == null:
			_shared = GridConfig.new()
	return _shared

@export_group("Art & Scale")
## Source pixel size of one tile/footprint drawn by the artist (16x16, 24x24, or 32x32).
@export_enum("16x16:16", "24x24:24", "32x32:32") var art_tile_size: int = 24:
	set(value):
		art_tile_size = maxi(8, value)
		emit_changed()
## Logical size of one grid cell inside each SubViewport (24px = 15 rows exact in a 640x360 logical canvas).
@export_range(16, 96, 4) var cell_size: int = 24:
	set(value):
		cell_size = maxi(16, value)
		emit_changed()
## Integer scale factor from the logical pixel-art SubViewports (640x360) up to the main HUD viewport (1920x1080 = 3x).
@export_range(1, 6, 1) var viewport_pixel_scale: int = 3:
	set(value):
		viewport_pixel_scale = maxi(1, value)
		emit_changed()

@export_group("Split-Screen Layout")
## Logical pixel width of the center separator in SubViewport space (16px = 48px at 1080p, giving exact 312x360 = 13x15 tiles per side).
@export_range(0, 64, 2) var separator_width_px: int = 16:
	set(value):
		separator_width_px = maxi(0, value)
		emit_changed()

@export_group("Puzzle Side Layout")
## Playable interior width of the puzzle grid in cells (11 + 2 borders = 13 cols = 312px exact).
@export_range(5, 20, 1) var puzzle_playable_columns: int = 11:
	set(value):
		puzzle_playable_columns = maxi(5, value)
		emit_changed()
## Playable interior height of the puzzle grid in cells.
@export_range(5, 20, 1) var puzzle_playable_rows: int = 11:
	set(value):
		puzzle_playable_rows = maxi(5, value)
		emit_changed()
## Outer border thickness around the puzzle room in tiles.
@export_range(0, 3, 1) var puzzle_border_tiles: int = 1:
	set(value):
		puzzle_border_tiles = maxi(0, value)
		emit_changed()
## Height of the top wall housing the puzzle door in tiles.
@export_range(1, 4, 1) var puzzle_top_wall_rows: int = 2:
	set(value):
		puzzle_top_wall_rows = maxi(1, value)
		emit_changed()

@export_group("Defense Side Layout")
## Height of the top wall housing the 3 zombie entry windows in tiles (no side/bottom borders).
@export_range(1, 4, 1) var defense_top_wall_rows: int = 3:
	set(value):
		defense_top_wall_rows = maxi(1, value)
		emit_changed()


## Returns the pixel width of the split-screen center separator in main-viewport screen pixels.
func get_separator_width_px() -> int:
	return separator_width_px * viewport_pixel_scale


## Returns the logical SubViewport dimensions for each half-screen (Defense and Puzzle).
func get_half_viewport_size() -> Vector2i:
	var full_width: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
	var full_height: int = int(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
	var sep_px: int = get_separator_width_px()
	var scale_div: float = float(maxi(1, viewport_pixel_scale))
	var screen_half_width: int = floori(float(maxi(cell_size * viewport_pixel_scale * 6, full_width - sep_px)) * 0.5)
	var logical_width: int = maxi(cell_size * 6, floori(float(screen_half_width) / scale_div))
	var logical_height: int = maxi(cell_size * 6, floori(float(full_height) / scale_div))
	return Vector2i(logical_width, logical_height)


## Returns the uniform entity scale multiplier mapping art_tile_size sprites onto active_cell_size.
func get_entity_scale_factor(active_cell_size: int = -1) -> float:
	var target_cell: int = active_cell_size if active_cell_size > 0 else cell_size
	return float(target_cell) / float(maxi(1, art_tile_size))
