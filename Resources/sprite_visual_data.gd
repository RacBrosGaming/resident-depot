@tool
class_name SpriteVisualData
extends Resource
## Reusable sprite sheet & looping animation configuration resource.
## Export this as a property on any data resource (traps, ground pickups, turrets, projectiles, etc.)
## so sprite sheet fields are defined and edited in one place.

## Sprite texture or sprite sheet to display.
@export var texture: Texture2D:
	set(value):
		texture = value
		emit_changed()
## Color tint applied to the sprite.
@export var tint: Color = Color.WHITE:
	set(value):
		tint = value
		emit_changed()
## Pixel offset applied to the Sprite2D (or canvas draw position).
@export var offset: Vector2 = Vector2.ZERO:
	set(value):
		offset = value
		emit_changed()
## Number of horizontal frames in the sprite sheet.
@export_range(1, 64, 1) var hframes: int = 1:
	set(value):
		hframes = value
		emit_changed()
## Number of vertical frames in the sprite sheet.
@export_range(1, 64, 1) var vframes: int = 1:
	set(value):
		vframes = value
		emit_changed()
## Frame index to display (or starting frame when animate is enabled).
@export_range(0, 255, 1) var frame: int = 0:
	set(value):
		frame = value
		emit_changed()
## When enabled, loops through frames starting at `frame` at animation_fps.
@export var animate: bool = false
## Number of frames to loop when animate is enabled (0 = all frames in the sprite sheet).
@export_range(0, 256, 1) var animation_frame_count: int = 0
## Playback speed in frames per second when animate is enabled.
@export_range(0.0, 60.0, 0.5) var animation_fps: float = 12.0


## Returns a runtime copy of this visual configuration.
func clone() -> SpriteVisualData:
	return duplicate(false) as SpriteVisualData


## Returns the total number of frames in the sprite sheet.
func get_total_frames() -> int:
	return maxi(1, hframes) * maxi(1, vframes)


## Returns the number of frames included in the looping animation range.
func get_animation_frame_count() -> int:
	var total: int = get_total_frames()
	var start_frame: int = clampi(frame, 0, total - 1)
	if animation_frame_count <= 0:
		return total
	return mini(animation_frame_count, total - start_frame)


## Returns true if this visual has multiple frames and looping animation enabled.
func is_animated() -> bool:
	return texture != null and animate and get_animation_frame_count() > 1 and animation_fps > 0.0


## Returns the active frame index for the given elapsed time in seconds.
func get_frame_at_time(elapsed_time: float) -> int:
	var total: int = get_total_frames()
	var start_frame: int = clampi(frame, 0, total - 1)
	if not is_animated():
		return start_frame
	var count: int = get_animation_frame_count()
	var step: int = int(floor(elapsed_time * animation_fps)) % count
	if animation_frame_count > 0:
		return start_frame + step
	return (start_frame + step) % total


## Applies this visual configuration onto a Sprite2D node.
## Returns true if a custom texture was applied, or false if texture is null.
func apply_to_sprite(sprite: Sprite2D) -> bool:
	if sprite == null or texture == null:
		return false
	sprite.texture = texture
	sprite.modulate = tint
	sprite.offset = offset
	sprite.hframes = maxi(1, hframes)
	sprite.vframes = maxi(1, vframes)
	sprite.frame = clampi(frame, 0, get_total_frames() - 1)
	return true


## Draws the active frame centered at `center` on a CanvasItem, scaled by `scale_factor`.
## Returns true if a texture was drawn, or false if texture is null.
func draw_on_canvas(canvas: CanvasItem, center: Vector2, scale_factor: float, elapsed_time: float = 0.0) -> bool:
	if canvas == null or texture == null:
		return false
	var h: int = maxi(1, hframes)
	var v: int = maxi(1, vframes)
	var frame_idx: int = get_frame_at_time(elapsed_time)
	var tex_size: Vector2 = texture.get_size()
	var frame_size: Vector2 = Vector2(tex_size.x / float(h), tex_size.y / float(v))
	var col: int = frame_idx % h
	var row: int = floori(float(frame_idx) / float(h))
	var region: Rect2 = Rect2(Vector2(float(col) * frame_size.x, float(row) * frame_size.y), frame_size)
	var draw_size: Vector2 = frame_size * scale_factor
	var draw_center: Vector2 = center + offset * scale_factor
	canvas.draw_texture_rect_region(texture, Rect2(draw_center - draw_size * 0.5, draw_size), region, tint)
	return true
