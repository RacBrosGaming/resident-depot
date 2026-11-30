@tool
class_name TrashBin
extends Node2D
## Off-platform trash bin on the defense side where DefensePlayer can discard a carried upgrade
## so the player never gets soft-locked when the platform is full of towers.

## Emitted when a carried UpgradeItemData is tossed into this bin.
signal item_discarded(item: UpgradeItemData)

const DELETE_TEXT_COLOR: Color = Color(1.0, 0.38, 0.38, 1.0)
const DELETE_BORDER_TARGETED_COLOR: Color = Color(1.0, 0.24, 0.24, 1.0)
const DELETE_BORDER_IDLE_COLOR: Color = Color(1.0, 0.52, 0.28, 0.8)

## Maximum distance in pixels from the player to toss a carried upgrade into the bin.
@export_range(12.0, 96.0, 2.0) var interact_radius: float = 36.0

## Horizontal half-span of the bin in pixels so the entire 48px width is reachable along the pallet edge.
@export_range(0.0, 48.0, 2.0) var interact_half_width: float = 18.0

@onready var sprite: Sprite2D = $Sprite2D
@onready var focus_highlight: FocusHighlightComponent = $FocusHighlightComponent
@onready var badge_ui_layer: Node2D = $UILayer
@onready var status_badge_label: Label = $UILayer/StatusBadgeLabel

var _cached_badge_stylebox: StyleBoxFlat = null
var _badge_visible: bool = false
var _badge_targeted: bool = false
var _pop_tween: Tween = null


func _ready() -> void:
	if status_badge_label != null:
		var base_sb: StyleBox = status_badge_label.get_theme_stylebox(&"normal")
		if base_sb is StyleBoxFlat:
			_cached_badge_stylebox = base_sb.duplicate() as StyleBoxFlat
			status_badge_label.add_theme_stylebox_override(&"normal", _cached_badge_stylebox)
	if badge_ui_layer != null:
		badge_ui_layer.visible = false


## Returns true if world_pos (typically DefensePlayer.global_position) is close enough to toss an item in.
func is_within_interact_range(world_pos: Vector2, entity_scale: float = 1.0) -> bool:
	var eff_scale: float = maxf(0.1, entity_scale)
	var eff_radius: float = interact_radius * eff_scale
	var half_w: float = interact_half_width * eff_scale
	var clamped_x: float = clampf(world_pos.x, global_position.x - half_w, global_position.x + half_w)
	var nearest_pt: Vector2 = Vector2(clamped_x, global_position.y)
	return world_pos.distance_squared_to(nearest_pt) <= eff_radius * eff_radius


## Shows or hides the "Delete" overlay badge on this trash bin (cached StyleBox, dirty-checked).
func set_delete_overlay_visible(visible_state: bool, is_targeted: bool = false) -> void:
	if badge_ui_layer == null or status_badge_label == null:
		return
	if not visible_state:
		if not _badge_visible:
			return
		_badge_visible = false
		_badge_targeted = false
		badge_ui_layer.visible = false
		return
	if _badge_visible and _badge_targeted == is_targeted:
		return

	_badge_visible = true
	_badge_targeted = is_targeted
	status_badge_label.text = "Delete"
	status_badge_label.add_theme_color_override(&"font_color", DELETE_TEXT_COLOR)
	if _cached_badge_stylebox != null:
		_cached_badge_stylebox.border_color = DELETE_BORDER_TARGETED_COLOR if is_targeted else DELETE_BORDER_IDLE_COLOR
	badge_ui_layer.visible = true


## Plays toss feedback and emits item_discarded when a carried item is thrown into the bin.
func discard_item(item: UpgradeItemData) -> void:
	if sprite != null:
		if _pop_tween != null and _pop_tween.is_valid():
			_pop_tween.kill()
		sprite.scale = Vector2(1.18, 0.84)
		_pop_tween = create_tween()
		_pop_tween.tween_property(sprite, ^"scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	item_discarded.emit(item)
