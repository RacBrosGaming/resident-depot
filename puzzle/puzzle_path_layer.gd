@tool
class_name PuzzlePathLayer
extends TileMapLayer
## TileMapLayer subclass for PuzzleGrid's walkable corridors.
## Strips NavigationPolygon data at runtime from barricaded inactive branch cells so
## NavigationAgent2D never routes PuzzleZombies into closed branches while keeping
## those corridor tiles visually rendered behind the barricades.

var _blocked_cells: Dictionary = {}


## Replaces the set of blocked cells and refreshes TileMapLayer runtime tile data.
func set_blocked_cells(cells: Array[Vector2i]) -> void:
	_blocked_cells.clear()
	for cell: Vector2i in cells:
		_blocked_cells[cell] = true
	notify_runtime_tile_data_update()


func _use_tile_data_runtime_update(coords: Vector2i) -> bool:
	return _blocked_cells.has(coords)


func _tile_data_runtime_update(_coords: Vector2i, tile_data: TileData) -> void:
	tile_data.set_navigation_polygon(0, null)
