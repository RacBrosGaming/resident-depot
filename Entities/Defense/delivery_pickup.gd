class_name DeliveryPickup
extends Node2D
## World-space upgrade delivery box spawned in the bottom 2 staging rows of DefenseLevel
## when the puzzle player delivers upgrades from the right side.

## Logical grid cell where this delivery box is staged.
var grid_cell: Vector2i = Vector2i(-1, -1)
## Upgrade item payload contained in this box.
var upgrade_data: UpgradeItemData = null

@onready var sprite: Sprite2D = $Sprite2D

var _elapsed_time: float = 0.0
var _default_texture: Texture2D = null


func _ready() -> void:
	if sprite != null:
		_default_texture = sprite.texture
	_apply_visuals()
	_play_spawn_pop()


func _process(delta: float) -> void:
	if sprite == null or upgrade_data == null or upgrade_data.ground_visuals == null or not upgrade_data.ground_visuals.is_animated():
		set_process(false)
		return
	_elapsed_time += delta
	sprite.frame = upgrade_data.ground_visuals.get_frame_at_time(_elapsed_time)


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
	_elapsed_time = 0.0
	if upgrade_data.ground_visuals != null and upgrade_data.ground_visuals.apply_to_sprite(sprite):
		set_process(upgrade_data.ground_visuals.is_animated())
		return
	set_process(false)
	if _default_texture != null:
		sprite.texture = _default_texture
	sprite.modulate = upgrade_data.accent_color
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.frame = 0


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
