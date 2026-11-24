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
	if _shared == null:
		_shared = load(DEFAULT_PATH) as GridConfig
		if _shared == null:
			_shared = GridConfig.new()
	return _shared

@export_group("Art & Scale")
## Source pixel size of one tile/footprint drawn by the artist (16x16 or 32x32).
## Flip this single setting when switching between 16x16 and 32x32 art assets.
@export_enum("16x16:16", "32x32:32") var art_tile_size: int = 32:
	set(value):
		art_tile_size = maxi(8, value)
		emit_changed()
## On-screen logical size of one grid cell in pixels (48px = exact 3x of 16x16, fits 10x11 + walls + borders cleanly).
@export_range(16, 96, 4) var cell_size: int = 48:
	set(value):
		cell_size = maxi(16, value)
		emit_changed()

@export_group("Split-Screen Layout")
## Width of the center separator between Defense and Puzzle in grid tiles.
@export_range(0.0, 2.0, 0.25) var separator_width_tiles: float = 1.0:
	set(value):
		separator_width_tiles = maxf(0.0, value)
		emit_changed()

@export_group("Puzzle Side Layout")
## Playable interior width of the puzzle grid in cells.
@export_range(5, 20, 1) var puzzle_playable_columns: int = 10:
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


## Returns the pixel width of the split-screen center separator.
func get_separator_width_px() -> int:
	return roundi(float(cell_size) * separator_width_tiles)


## Returns the target viewport dimensions for each half-screen (Defense and Puzzle).
func get_half_viewport_size() -> Vector2i:
	var full_width: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 1280))
	var full_height: int = int(ProjectSettings.get_setting("display/window/size/viewport_height", 720))
	var sep_px: int = get_separator_width_px()
	var half_width: int = floori(float(maxi(cell_size * 6, full_width - sep_px)) * 0.5)
	return Vector2i(half_width, full_height)


## Returns the uniform entity scale multiplier mapping art_tile_size sprites onto active_cell_size.
func get_entity_scale_factor(active_cell_size: int = -1) -> float:
	var target_cell: int = active_cell_size if active_cell_size > 0 else cell_size
	return float(target_cell) / float(maxi(1, art_tile_size))
