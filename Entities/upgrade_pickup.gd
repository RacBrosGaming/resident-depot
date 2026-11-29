@tool
class_name UpgradePickup
extends Node2D
## Shared world-space upgrade pickup crate used on both sides:
## - DefenseLevel: delivered into the bottom 2 staging rows (or manually placed in the editor).
## - PuzzleGrid: spawned on lit dead-end branch tips until collected by PuzzlePlayer.

## Logical top-left anchor grid cell where this pickup is staged.
var grid_cell: Vector2i = Vector2i(-1, -1)
## All logical grid cells occupied by this pickup's footprint.
var occupied_cells: Array[Vector2i] = []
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
@onready var tag_label: Label = $UILayer/TagLabel
@onready var focus_highlight: FocusHighlightComponent = $FocusHighlightComponent

var _elapsed_time: float = 0.0
var _default_texture: Texture2D = null
var _base_tag_text: String = ""
var _base_tag_stylebox: StyleBox = null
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


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or sprite == null or upgrade_data == null or upgrade_data.ground_visuals == null or not upgrade_data.ground_visuals.is_animated():
		set_process(false)
		return
	_elapsed_time += delta
	sprite.frame = upgrade_data.ground_visuals.get_frame_at_time(_elapsed_time)


## Configures this pickup with an UpgradeItemData payload and grid cell.
func setup(cell: Vector2i, data: UpgradeItemData) -> void:
	grid_cell = cell
	upgrade_data = data


## Highlights or unhighlights this pickup when it is the active interact target.
func set_upgrade_focus(focused: bool, focus_color: Color = Color.WHITE) -> void:
	if focus_highlight == null:
		return
	var resolved_color: Color = focus_color
	if focused and focus_color == Color.WHITE and upgrade_data != null:
		resolved_color = upgrade_data.accent_color
	focus_highlight.set_focused(focused, resolved_color)


func _on_upgrade_data_changed() -> void:
	if is_node_ready():
		_apply_visuals()


func _apply_visuals() -> void:
	var fp: Vector2i = upgrade_data.get_footprint_size() if upgrade_data != null else Vector2i.ONE
	_sync_footprint_visuals(fp)
	_apply_tag_label(fp)
	if sprite == null:
		set_process(false)
		return
	_elapsed_time = 0.0
	if upgrade_data == null:
		set_process(false)
		if _default_texture != null:
			sprite.texture = _default_texture
		sprite.modulate = Color.WHITE
		sprite.hframes = 8
		sprite.vframes = 1
		sprite.frame = 2
		return
	if upgrade_data.ground_visuals != null and upgrade_data.ground_visuals.apply_to_sprite(sprite):
		set_process(not Engine.is_editor_hint() and upgrade_data.ground_visuals.is_animated())
		return
	set_process(false)
	if _default_texture != null:
		sprite.texture = _default_texture
	sprite.modulate = upgrade_data.accent_color
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.frame = 0


func _sync_footprint_visuals(footprint: Vector2i) -> void:
	if focus_highlight == null:
		return
	var max_dim: float = float(maxi(1, maxi(footprint.x, footprint.y)))
	var half_px: float = 12.0 * max_dim
	focus_highlight.bracket_half_extent = half_px
	focus_highlight.focus_radius = half_px + 4.0
	focus_highlight.bracket_length = 6.0 * (1.0 + 0.35 * (max_dim - 1.0))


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
		var tinted_style: StyleBoxFlat = _base_tag_stylebox.duplicate() as StyleBoxFlat
		tinted_style.border_color = upgrade_data.accent_color
		tinted_style.border_color.a = 0.55
		tag_label.add_theme_stylebox_override(&"normal", tinted_style)


func _play_spawn_pop() -> void:
	if sprite == null:
		return
	sprite.scale = Vector2(0.5, 1.35)
	var tween: Tween = create_tween()
	tween.tween_property(sprite, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
