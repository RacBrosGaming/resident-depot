class_name PlacementOverlay
extends Node2D
## Draws translucent tile highlights on valid placement cells (platforms, sunken paths, or entrances)
## while the defense player is carrying a placeable turret or trap.

## Fill color drawn inside each valid placement cell.
@export var fill_color: Color = Color(0.35, 0.92, 0.65, 0.22)
## Outline color drawn around each valid placement cell.
@export var border_color: Color = Color(0.55, 1.0, 0.78, 0.55)
## Stroke width in pixels for cell borders.
@export_range(0.5, 4.0, 0.25) var border_width: float = 1.0
## Inset in pixels from each cell edge so adjacent tiles stay visually distinct.
@export_range(0.0, 6.0, 0.5) var cell_inset: float = 1.5

var _cell_rects: Array[Rect2] = []
var _active_fill: Color = Color.TRANSPARENT
var _active_border: Color = Color.TRANSPARENT


## Sets the world-space cell rectangles to highlight (optional tint overrides fill/border RGB).
func set_highlighted_cells(rects: Array[Rect2], tint: Color = Color.TRANSPARENT) -> void:
	_cell_rects = rects
	if tint.a > 0.0:
		_active_fill = Color(tint.r, tint.g, tint.b, fill_color.a)
		_active_border = Color(tint.r, tint.g, tint.b, border_color.a)
	else:
		_active_fill = fill_color
		_active_border = border_color
	visible = not _cell_rects.is_empty()
	queue_redraw()


## Clears all active placement cell highlights.
func clear_highlights() -> void:
	if _cell_rects.is_empty() and not visible:
		return
	_cell_rects.clear()
	visible = false
	queue_redraw()


func _draw() -> void:
	if _cell_rects.is_empty():
		return
	for raw_rect: Rect2 in _cell_rects:
		var rect: Rect2 = raw_rect.grow(-cell_inset)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		draw_rect(rect, _active_fill, true)
		if border_width > 0.0:
			draw_rect(rect, _active_border, false, border_width)
