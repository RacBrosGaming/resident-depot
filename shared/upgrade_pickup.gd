@tool
class_name UpgradePickup
extends Node2D
## Shared world-space upgrade pickup crate used on both sides:
## - DefenseLevel: staged inside UpgradeZone bays (or placed directly in editor).
## - PuzzleGrid: spawned on active branch tips and collected via Area2D overlap.

## Logical top-left anchor grid cell where this pickup is staged.
var grid_cell: Vector2i = Vector2i(-1, -1)
## All logical grid cells occupied by this pickup's footprint.
var occupied_cells: Array[Vector2i] = []
## Optional puzzle branch index when spawned on a PuzzleGrid dead-end tip (-1 on Defense side).
var branch_index: int = -1
## Upgrade item payload contained in this crate.
@export var upgrade_data: UpgradeItemData = null:
	set(value):
		if upgrade_data != null and upgrade_data.changed.is_connected(_on_upgrade_data_changed):
			upgrade_data.changed.disconnect(_on_upgrade_data_changed)
		upgrade_data = value
		if upgrade_data != null and Engine.is_editor_hint() and not upgrade_data.changed.is_connected(_on_upgrade_data_changed):
			upgrade_data.changed.connect(_on_upgrade_data_changed)
		if is_node_ready():
			_apply_visuals()

@onready var sprite: Sprite2D = $Sprite2D
@onready var pickup_area: Area2D = $PickupArea
@onready var tag_label: Label = $UILayer/TagLabel
@onready var focus_highlight: FocusHighlightComponent = $FocusHighlightComponent

var _default_texture: Texture2D = null
var _base_tag_text: String = ""
var _base_tag_stylebox: StyleBox = null
var _cached_tag_stylebox: StyleBoxFlat = null
var _base_tag_offset_top: float = 15.0
var _base_tag_offset_bottom: float = 33.0


func _ready() -> void:
	if sprite != null:
		_default_texture = sprite.texture
	if tag_label != null:
		_base_tag_text = tag_label.text
		_base_tag_stylebox = tag_label.get_theme_stylebox(&"normal")
		_base_tag_offset_top = tag_label.offset_top
		_base_tag_offset_bottom = tag_label.offset_bottom
	_apply_visuals()
	if not Engine.is_editor_hint():
		_play_spawn_pop()


## Configures this pickup with an UpgradeItemData payload, grid cell, and optional puzzle branch index.
func setup(cell: Vector2i, data: UpgradeItemData, p_branch_index: int = -1) -> void:
	grid_cell = cell
	branch_index = p_branch_index
	upgrade_data = data


func _on_upgrade_data_changed() -> void:
	if is_node_ready():
		_apply_visuals()


func _apply_visuals() -> void:
	var fp: Vector2i = upgrade_data.get_footprint_size() if upgrade_data != null else Vector2i.ONE
	if focus_highlight != null:
		focus_highlight.set_footprint(fp)
	if pickup_area != null:
		pickup_area.set_deferred(&"monitorable", upgrade_data != null and upgrade_data.can_pickup)
	_apply_tag_label(fp)
	if sprite == null:
		return

	if upgrade_data == null:
		sprite.texture = _default_texture
		sprite.modulate = Color.WHITE
		sprite.hframes = 8
		sprite.vframes = 1
		sprite.frame = 2
		return

	var tex: Texture2D = upgrade_data.resolve_ground_texture()
	if tex != null:
		sprite.texture = tex
		sprite.modulate = Color.WHITE
		sprite.hframes = 1
		sprite.vframes = 1
		sprite.frame = 0
		return

	sprite.texture = _default_texture
	sprite.modulate = upgrade_data.accent_color
	sprite.hframes = 8
	sprite.vframes = 1
	sprite.frame = 2


func _apply_tag_label(footprint: Vector2i = Vector2i.ONE) -> void:
	if tag_label == null:
		return
	var cfg: GridConfig = GridConfig.get_shared()
	var y_shift: float = float(footprint.y - 1) * float(cfg.cell_size) * 0.5 * float(cfg.viewport_pixel_scale)
	tag_label.offset_top = _base_tag_offset_top + y_shift
	tag_label.offset_bottom = _base_tag_offset_bottom + y_shift
	if upgrade_data == null:
		tag_label.visible = Engine.is_editor_hint()
		tag_label.text = _base_tag_text
		tag_label.remove_theme_color_override(&"font_color")
		if _base_tag_stylebox != null:
			tag_label.add_theme_stylebox_override(&"normal", _base_tag_stylebox)
		return

	tag_label.visible = not upgrade_data.short_tag.is_empty()
	tag_label.text = upgrade_data.short_tag
	tag_label.add_theme_color_override(&"font_color", upgrade_data.accent_color)
	if _base_tag_stylebox is StyleBoxFlat:
		if _cached_tag_stylebox == null:
			_cached_tag_stylebox = _base_tag_stylebox.duplicate() as StyleBoxFlat
		_cached_tag_stylebox.border_color = upgrade_data.accent_color
		_cached_tag_stylebox.border_color.a = 0.55
		tag_label.add_theme_stylebox_override(&"normal", _cached_tag_stylebox)


func _play_spawn_pop() -> void:
	if sprite == null:
		return
	sprite.scale = Vector2(0.5, 1.35)
	var tween: Tween = create_tween()
	tween.tween_property(sprite, ^"scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
