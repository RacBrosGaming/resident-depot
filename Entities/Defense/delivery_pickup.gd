class_name DeliveryPickup
extends Node2D
## World-space upgrade delivery box spawned in the bottom 2 staging rows of DefenseLevel
## when the puzzle player delivers upgrades from the right side.

## Logical grid cell where this delivery box is staged.
var grid_cell: Vector2i = Vector2i(-1, -1)
## Upgrade item payload contained in this box.
var upgrade_data: UpgradeItemData = null

@onready var sprite: Sprite2D = $Sprite2D

var _total_frames: int = 1
var _animate: bool = false
var _animation_fps: float = 0.0
var _frame_timer: float = 0.0
var _current_frame: int = 0


func _ready() -> void:
	_apply_visuals()
	_play_spawn_pop()


func _process(delta: float) -> void:
	if sprite == null or not _animate or _total_frames <= 1 or _animation_fps <= 0.0:
		return
	var frame_duration: float = 1.0 / _animation_fps
	_frame_timer += delta
	if _frame_timer >= frame_duration:
		var steps: int = int(_frame_timer / frame_duration)
		_frame_timer -= float(steps) * frame_duration
		_current_frame = (_current_frame + steps) % _total_frames
		sprite.frame = _current_frame


## Configures this delivery box with an UpgradeItemData payload and staging grid cell.
func setup(cell: Vector2i, data: UpgradeItemData) -> void:
	grid_cell = cell
	upgrade_data = data
	_apply_visuals()
	queue_redraw()


func _apply_visuals() -> void:
	if sprite == null or upgrade_data == null:
		set_process(false)
		return
	if upgrade_data.ground_texture != null:
		sprite.texture = upgrade_data.ground_texture
		sprite.modulate = Color.WHITE
		sprite.hframes = maxi(1, upgrade_data.ground_hframes)
		sprite.vframes = maxi(1, upgrade_data.ground_vframes)
		_total_frames = sprite.hframes * sprite.vframes
		_animate = upgrade_data.ground_animate
		_animation_fps = upgrade_data.ground_animation_fps
		_current_frame = clampi(upgrade_data.ground_frame, 0, _total_frames - 1)
		_frame_timer = 0.0
		sprite.frame = _current_frame
	else:
		sprite.modulate = upgrade_data.accent_color
		sprite.hframes = 1
		sprite.vframes = 1
		_total_frames = 1
		_animate = false
		_animation_fps = 0.0
		_current_frame = 0
		_frame_timer = 0.0
		sprite.frame = 0
	set_process(_animate and _total_frames > 1 and _animation_fps > 0.0)


func _play_spawn_pop() -> void:
	if sprite == null:
		return
	sprite.scale = Vector2(0.5, 1.35)
	var tween: Tween = create_tween()
	tween.tween_property(sprite, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	if upgrade_data == null:
		return
	var pill_rect: Rect2 = Rect2(-12.0, -21.0, 24.0, 11.0)
	draw_rect(pill_rect, Color(0.06, 0.08, 0.12, 0.92), true)
	draw_rect(pill_rect, upgrade_data.accent_color, false, 1.2)
	var font: Font = ThemeDB.fallback_font
	if font != null:
		draw_string(
			font,
			Vector2(-11.0, -12.5),
			upgrade_data.short_tag,
			HORIZONTAL_ALIGNMENT_CENTER,
			22.0,
			8,
			upgrade_data.accent_color
		)
