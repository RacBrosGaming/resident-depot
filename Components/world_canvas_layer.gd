@tool
class_name WorldCanvasLayer
extends CanvasLayer
## Anchors a standard CanvasLayer (containing plain Godot Control nodes at scale = 1)
## to its parent Node2D's screen position. Automatically scales proportionally from the
## project's viewport height across all resolutions (720p, 1080p, 1440p, 4K) and previews
## at exact runtime proportions in the 2D editor so child Controls can be dragged visually.


func _ready() -> void:
	process_priority = 100
	set_process(true)
	if Engine.is_editor_hint():
		_sync_editor_preview()
	else:
		follow_viewport_enabled = false
		_sync_runtime_transform()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_sync_editor_preview()
	else:
		_sync_runtime_transform()


func _get_reference_height() -> float:
	return maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 1080)))


func _sync_runtime_transform() -> void:
	var parent_2d: Node2D = get_parent() as Node2D
	if parent_2d == null:
		return
	visible = parent_2d.is_visible_in_tree()
	if not visible:
		return

	var screen_pos: Vector2 = parent_2d.get_global_transform_with_canvas().origin
	offset = Vector2(roundf(screen_pos.x), roundf(screen_pos.y))

	var vp: Viewport = get_viewport()
	if vp != null:
		var ui_scale: float = vp.get_visible_rect().size.y / _get_reference_height()
		scale = Vector2(ui_scale, ui_scale)


func _sync_editor_preview() -> void:
	var parent_2d: Node2D = get_parent() as Node2D
	if parent_2d == null:
		return

	if not follow_viewport_enabled:
		follow_viewport_enabled = true

	var logical_h: float = float(maxi(1, GridConfig.get_shared().get_half_viewport_size().y))
	var editor_layer_scale: float = logical_h / _get_reference_height()
	var target_scale: Vector2 = Vector2(editor_layer_scale, editor_layer_scale)
	if not scale.is_equal_approx(target_scale):
		scale = target_scale

	var target_offset: Vector2 = parent_2d.global_position
	if not offset.is_equal_approx(target_offset):
		offset = target_offset
