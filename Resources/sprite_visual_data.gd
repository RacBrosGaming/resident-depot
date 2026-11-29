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
## Optional list of frame indices to pick from randomly at runtime (when non-empty and not animated).
@export var random_frame_pool: Array[int] = []:
	set(value):
		random_frame_pool = value
		emit_changed()
## When enabled, loops through frames starting at `frame` at animation_fps.
@export var animate: bool = false
## Number of frames to loop when animate is enabled (0 = all frames in the sprite sheet).
@export_range(0, 256, 1) var animation_frame_count: int = 0
## Playback speed in frames per second when animate is enabled.
@export_range(0.0, 60.0, 0.5) var animation_fps: float = 12.0


## Returns a runtime copy of this visual configuration, resolving random_frame_pool if present.
func clone() -> SpriteVisualData:
	var copy: SpriteVisualData = duplicate(false) as SpriteVisualData
	if not Engine.is_editor_hint() and not random_frame_pool.is_empty():
		var chosen: int = random_frame_pool[randi() % random_frame_pool.size()]
		copy.frame = clampi(chosen, 0, copy.get_total_frames() - 1)
		copy.random_frame_pool = []
	return copy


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
## When loop_start_frame > 0, frames 0..(loop_start_frame - 1) play once before looping the remainder.
func get_frame_at_time(elapsed_time: float, loop_start_frame: int = 0) -> int:
	var total: int = get_total_frames()
	var start_frame: int = clampi(frame, 0, total - 1)
	if not is_animated():
		return start_frame
	if loop_start_frame > 0:
		var loop_start: int = clampi(loop_start_frame, 0, total - 1)
		var raw_frame: int = int(floor(elapsed_time * maxf(0.1, animation_fps)))
		if raw_frame < loop_start:
			return raw_frame
		var loop_len: int = maxi(1, total - loop_start)
		return loop_start + ((raw_frame - loop_start) % loop_len)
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
	var chosen_frame: int = frame
	if not Engine.is_editor_hint() and not random_frame_pool.is_empty():
		chosen_frame = random_frame_pool[randi() % random_frame_pool.size()]
	sprite.frame = clampi(chosen_frame, 0, get_total_frames() - 1)
	return true


## Applies this visual anchored at local (0, 0) and stretched along +X to (length, width) pixels.
## Used by directional beam and zap visuals. Returns true if a texture was applied.
func apply_stretched_to_sprite(sprite: Sprite2D, length: float, width: float) -> bool:
	if not apply_to_sprite(sprite):
		return false
	sprite.centered = false
	var tex_size: Vector2 = texture.get_size()
	var frame_w: float = maxf(1.0, tex_size.x / float(maxi(1, hframes)))
	var frame_h: float = maxf(1.0, tex_size.y / float(maxi(1, vframes)))
	sprite.offset = Vector2(0.0, -frame_h * 0.5) + offset
	sprite.scale = Vector2(length / frame_w, width / frame_h)
	return true


## Resets a Sprite2D back to an empty, unframed default state.
static func clear_sprite(sprite: Sprite2D, tint_color: Color = Color.WHITE) -> void:
	if sprite == null:
		return
	sprite.texture = null
	sprite.modulate = tint_color
	sprite.offset = Vector2.ZERO
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.frame = 0
