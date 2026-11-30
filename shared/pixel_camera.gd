@tool
class_name PixelCamera
extends Camera2D
## Pixel-art Camera2D synced to GridConfig's viewport_pixel_scale (3x on 1920x1080 canvas_items).
## Centers the 312x360 half-screen cleanly when running DefenseLevel or PuzzleLevel standalone.


func _ready() -> void:
	anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_sync_zoom):
		cfg.changed.connect(_sync_zoom)
	var vp: Viewport = get_viewport()
	if vp != null and not vp.size_changed.is_connected(_sync_zoom):
		vp.size_changed.connect(_sync_zoom)
	_sync_zoom()
	_sync_zoom.call_deferred()


func _sync_zoom() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	var scale_val: float = float(maxi(1, cfg.viewport_pixel_scale))
	zoom = Vector2(scale_val, scale_val)
	if Engine.is_editor_hint():
		offset = Vector2.ZERO
		return

	var vp: Viewport = get_viewport()
	if vp == null:
		offset = Vector2.ZERO
		return
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		offset = Vector2.ZERO
		return
	var logical_half: Vector2 = Vector2(cfg.get_half_viewport_size())
	var visible_world: Vector2 = vp_size / scale_val
	offset = -(visible_world - logical_half) * 0.5
