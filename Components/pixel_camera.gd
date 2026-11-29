@tool
class_name PixelCamera
extends Camera2D
## Auto-fitting pixel-art Camera2D synced to GridConfig and the active viewport size.
## Snaps to exact integer zoom on standard 16:9 resolutions (2x at 720p, 3x at 1080p,
## 4x at 1440p, 6x at 4K) and smoothly fits and centers on arbitrary window sizes.


func _ready() -> void:
	anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_sync_zoom):
		cfg.changed.connect(_sync_zoom)
	if not Engine.is_editor_hint():
		var vp: Viewport = get_viewport()
		if vp != null and not vp.size_changed.is_connected(_sync_zoom):
			vp.size_changed.connect(_sync_zoom)
	_sync_zoom()


func _sync_zoom() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if Engine.is_editor_hint():
		var editor_zoom: float = float(maxi(1, cfg.viewport_pixel_scale))
		zoom = Vector2(editor_zoom, editor_zoom)
		offset = Vector2.ZERO
		return

	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var vp_size: Vector2 = vp.get_visible_rect().size
	var zoom_val: float = cfg.compute_fit_zoom(vp_size)
	zoom = Vector2(zoom_val, zoom_val)
	var logical_half: Vector2 = Vector2(cfg.get_half_viewport_size())
	var visible_world: Vector2 = vp_size / zoom_val
	offset = -(visible_world - logical_half) * 0.5
