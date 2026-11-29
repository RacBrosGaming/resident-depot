class_name PlacementOverlay
extends Node2D
## Draws translucent tile highlights on valid placement cells (platforms, sunken paths, or entrances)
## while the defense player is carrying a placeable turret or trap.
## Groups platform highlights into Y-sorted per-row drawers anchored just below each tile's top edge
## (0.5px below PlatformLedgeLayer's y_sort_origin) so highlights draw above south-ledge tiles while
## staying cleanly underneath the player, turrets, and crates.

## Fill color drawn inside each valid placement cell.
@export var fill_color: Color = Color(0.35, 0.92, 0.65, 0.22)
## Outline color drawn around each valid placement cell.
@export var border_color: Color = Color(0.55, 1.0, 0.78, 0.55)
## Stroke width in pixels for cell borders.
@export_range(0.5, 4.0, 0.25) var border_width: float = 1.0
## Inset in pixels from each cell edge so adjacent tiles stay visually distinct.
@export_range(0.0, 6.0, 0.5) var cell_inset: float = 1.5

const ROW_YSORT_OFFSET_Y: float = 0.5

var _row_drawers: Array[_RowDrawer] = []


class _RowDrawer extends Node2D:
	var local_rects: Array[Rect2] = []
	var fill_col: Color = Color.TRANSPARENT
	var border_col: Color = Color.TRANSPARENT
	var stroke_w: float = 1.0
	var inset: float = 1.5

	func _draw() -> void:
		if local_rects.is_empty():
			return
		for raw_rect: Rect2 in local_rects:
			var rect: Rect2 = raw_rect.grow(-inset)
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			draw_rect(rect, fill_col, true)
			if stroke_w > 0.0:
				draw_rect(rect, border_col, false, stroke_w)


func _ready() -> void:
	y_sort_enabled = true


## Sets the world-space cell rectangles to highlight (optional tint overrides fill/border RGB).
func set_highlighted_cells(rects: Array[Rect2], tint: Color = Color.TRANSPARENT) -> void:
	var active_fill: Color = Color(tint.r, tint.g, tint.b, fill_color.a) if tint.a > 0.0 else fill_color
	var active_border: Color = Color(tint.r, tint.g, tint.b, border_color.a) if tint.a > 0.0 else border_color

	var rows: Dictionary = {}
	for rect: Rect2 in rects:
		var row_key: int = roundi(rect.position.y)
		if not rows.has(row_key):
			rows[row_key] = []
		(rows[row_key] as Array).append(rect)

	var row_keys: Array = rows.keys()
	row_keys.sort()

	var used_count: int = row_keys.size()
	while _row_drawers.size() < used_count:
		var drawer: _RowDrawer = _RowDrawer.new()
		add_child(drawer)
		_row_drawers.append(drawer)

	for i: int in range(used_count):
		var row_top_y: float = float(row_keys[i])
		var anchor_y: float = row_top_y + ROW_YSORT_OFFSET_Y
		var drawer: _RowDrawer = _row_drawers[i]
		drawer.position = Vector2(0.0, anchor_y)
		drawer.fill_col = active_fill
		drawer.border_col = active_border
		drawer.stroke_w = border_width
		drawer.inset = cell_inset

		var local_list: Array[Rect2] = []
		for rect_var: Variant in rows[row_keys[i]]:
			var rect: Rect2 = rect_var as Rect2
			local_list.append(Rect2(rect.position - Vector2(0.0, anchor_y), rect.size))
		drawer.local_rects = local_list
		drawer.visible = true
		drawer.queue_redraw()

	for i: int in range(used_count, _row_drawers.size()):
		var unused: _RowDrawer = _row_drawers[i]
		unused.local_rects.clear()
		unused.visible = false
		unused.queue_redraw()

	visible = used_count > 0


## Clears all active placement cell highlights.
func clear_highlights() -> void:
	for drawer: _RowDrawer in _row_drawers:
		drawer.local_rects.clear()
		drawer.visible = false
		drawer.queue_redraw()
	visible = false
