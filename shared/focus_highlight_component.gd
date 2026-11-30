@tool
class_name FocusHighlightComponent
extends Node2D
## Reusable visual focus ring and corner brackets component.
## Attach as a child of any Node2D scene to highlight it when targeted for interaction or upgrades.

## Whether the focus ring and corner brackets are currently drawn.
@export var is_focused: bool = false:
	set(value):
		if is_focused == value:
			return
		is_focused = value
		queue_redraw()
## Primary color used for the focus ring, glow fill, and corner brackets.
@export var focus_color: Color = Color.WHITE:
	set(value):
		if focus_color == value:
			return
		focus_color = value
		queue_redraw()
## Opacity of the circular glow fill inside the focus ring.
@export_range(0.0, 1.0, 0.02) var fill_alpha: float = 0.16:
	set(value):
		fill_alpha = value
		queue_redraw()
## Radius of the circular focus ring in local pixels.
@export_range(4.0, 64.0, 1.0) var focus_radius: float = 16.0:
	set(value):
		focus_radius = value
		queue_redraw()
## Stroke width of the circular focus ring in local pixels.
@export_range(0.5, 6.0, 0.1) var ring_width: float = 1.0:
	set(value):
		ring_width = value
		queue_redraw()
## Half-size of the square bounding the four corner brackets in local pixels.
@export_range(4.0, 64.0, 1.0) var bracket_half_extent: float = 12.0:
	set(value):
		bracket_half_extent = value
		queue_redraw()
## Arm length of each corner bracket in local pixels.
@export_range(1.0, 24.0, 0.5) var bracket_length: float = 6.0:
	set(value):
		bracket_length = value
		queue_redraw()
## Stroke width of each corner bracket in local pixels.
@export_range(0.5, 6.0, 0.1) var bracket_width: float = 2.0:
	set(value):
		bracket_width = value
		queue_redraw()


## Resizes focus ring and corner brackets cleanly for a 1x1 or 2x2 grid footprint.
func set_footprint(footprint: Vector2i) -> void:
	var max_dim: float = float(maxi(1, maxi(footprint.x, footprint.y)))
	var half_px: float = 12.0 * max_dim
	bracket_half_extent = half_px
	focus_radius = half_px + 4.0
	bracket_length = 6.0 * (1.0 + 0.35 * (max_dim - 1.0))


## Sets focus state and optionally updates the focus color when enabling focus.
func set_focused(focused: bool, color: Color = Color.WHITE) -> void:
	if is_focused == focused and (not focused or focus_color == color):
		return
	is_focused = focused
	if focused:
		focus_color = color
	queue_redraw()


## Finds a FocusHighlightComponent child on the given node (or returns the node itself if it is one).
static func find_on(node: Node) -> FocusHighlightComponent:
	if node == null or not is_instance_valid(node):
		return null
	if node is FocusHighlightComponent:
		return node as FocusHighlightComponent
	for child: Node in node.get_children():
		if child is FocusHighlightComponent:
			return child as FocusHighlightComponent
	return null


## Convenience helper to toggle focus on any node that has a FocusHighlightComponent child.
static func set_on_node(node: Node, focused: bool, color: Color = Color.WHITE) -> bool:
	var comp: FocusHighlightComponent = find_on(node)
	if comp == null:
		return false
	comp.set_focused(focused, color)
	return true


func _draw() -> void:
	if not is_focused:
		return

	var glow_fill: Color = Color(focus_color.r, focus_color.g, focus_color.b, fill_alpha)
	draw_circle(Vector2.ZERO, focus_radius, glow_fill)
	draw_arc(Vector2.ZERO, focus_radius, 0.0, TAU, 36, focus_color, ring_width, true)

	var r: float = bracket_half_extent
	var b: float = bracket_length
	draw_line(Vector2(-r, -r), Vector2(-r + b, -r), focus_color, bracket_width)
	draw_line(Vector2(-r, -r), Vector2(-r, -r + b), focus_color, bracket_width)
	draw_line(Vector2(r, -r), Vector2(r - b, -r), focus_color, bracket_width)
	draw_line(Vector2(r, -r), Vector2(r, -r + b), focus_color, bracket_width)
	draw_line(Vector2(-r, r), Vector2(-r + b, r), focus_color, bracket_width)
	draw_line(Vector2(-r, r), Vector2(-r, r - b), focus_color, bracket_width)
	draw_line(Vector2(r, r), Vector2(r - b, r), focus_color, bracket_width)
	draw_line(Vector2(r, r), Vector2(r, r - b), focus_color, bracket_width)
