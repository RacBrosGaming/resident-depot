@tool
class_name PuzzleObstacleCatalog
extends Resource
## Data-driven catalog of store fixtures and barricade visuals for PuzzleGrid.
## Replaces hardcoded TEX_OBSTACLE_* preload tables in puzzle_grid.gd.

## 2x2 barricade texture placed across inactive branch entrances.
@export var barricade_texture: Texture2D
## All store fixture variants packed largest-area-first into non-path playable tiles.
@export var entries: Array[PuzzleObstacleEntry] = []
