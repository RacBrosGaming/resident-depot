@tool
class_name PuzzleObstacleEntry
extends Resource
## Single store fixture definition used by PuzzleMazeGenerator to pack empty puzzle cells.

## Grid bounding box (width x height in cells).
@export var footprint: Vector2i = Vector2i.ONE
## Optional non-rectangular relative cell offsets (empty = full rectangular footprint).
@export var custom_cells: Array[Vector2i] = []
## Whether to horizontally flip this fixture when drawn.
@export var flip_h: bool = false
## Source texture containing this fixture.
@export var texture: Texture2D
## Pixel sub-region inside texture to draw.
@export var region: Rect2 = Rect2(0, 0, 24, 24)


## Returns the occupied cell count used to sort fixtures largest-first during packing.
func get_area() -> int:
	if not custom_cells.is_empty():
		return custom_cells.size()
	return maxi(1, footprint.x) * maxi(1, footprint.y)


## Returns all relative cell offsets occupied by this obstacle.
func get_relative_cells() -> Array[Vector2i]:
	if not custom_cells.is_empty():
		return custom_cells
	var cells: Array[Vector2i] = []
	for dy: int in range(maxi(1, footprint.y)):
		for dx: int in range(maxi(1, footprint.x)):
			cells.append(Vector2i(dx, dy))
	return cells
