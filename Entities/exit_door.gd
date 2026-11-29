class_name ExitDoor
extends DefenseDoor
## Shared storage doorway between DefenseGrid (bottom-center) and PuzzleGrid (top-center).
## While intact, blocks Defense zombies (killing them on contact and taking 1 damage) while still
## opening/closing for PuzzlePlayer deliveries. When health reaches 0, both synced doors switch
## to the `death` animation (`door-sploded.png`) and allow zombies to pass through until repaired.

## Emitted when the door's health reaches 0 and it switches to the destroyed state.
signal door_destroyed()
## Emitted when a destroyed door is revived/repaired back above 0 health.
signal door_repaired()

## Name of the SpriteFrames animation played when the door is destroyed.
@export var death_animation: StringName = &"death"

@export_group("Audio")
## Sound effect played when a zombie damages the intact door.
@export var damage_sound: AudioStream = preload("res://Music/SFX/zombie_door.wav")
## Sound effect played when the puzzle player opens the door.
@export var open_sound: AudioStream = preload("res://Music/SFX/metal_door.wav")
## Sound effect played when zombies break the door (0 HP).
@export var break_sound: AudioStream = preload("res://Music/SFX/door_break.wav")

const DAMAGE_FLASH_COLOR: Color = Color(1.5, 0.45, 0.45, 1.0)
const REPAIR_FLASH_COLOR: Color = Color(0.55, 1.4, 0.75, 1.0)
const PIP_Y_OFFSET: float = -20.0
const MAX_INDIVIDUAL_PIPS: int = 10

@onready var health_component: HealthComponent = $HealthComponent
@onready var impact_detector: Area2D = $ImpactDetector

var _is_destroyed: bool = false
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _flash_tween: Tween = null
var _shake_tween: Tween = null
var _triggered_zombie_ids: Dictionary = {}


func _ready() -> void:
	if sprite != null:
		_base_sprite_pos = sprite.position

	super()

	if Engine.is_editor_hint():
		return

	if impact_detector != null and not impact_detector.area_entered.is_connected(_on_impact_detector_area_entered):
		impact_detector.area_entered.connect(_on_impact_detector_area_entered)

	if sync_channel != &"":
		if not GameEvents.door_health_changed.is_connected(_on_synced_door_health_changed):
			GameEvents.door_health_changed.connect(_on_synced_door_health_changed)
		var synced: Dictionary = GameEvents.get_door_channel_health(sync_channel)
		if not synced.is_empty():
			_apply_health_state(int(synced["current"]), int(synced["max"]), &"sync")
		elif health_component != null:
			GameEvents.set_door_channel_health(
				sync_channel,
				health_component.current_health,
				health_component.max_health,
				&"sync"
			)


## Returns true when the door has been destroyed (0 HP) and zombies can pass through.
func is_destroyed() -> bool:
	return _is_destroyed


## Applies damage to the door and syncs the updated health state across linked ExitDoors.
func take_damage(amount: int = 1) -> void:
	if amount <= 0 or _is_destroyed or health_component == null:
		return
	health_component.take_damage(amount)
	if health_component.is_depleted():
		_play_sfx(break_sound)
	else:
		_play_sfx(damage_sound)
	_broadcast_or_apply_health(&"damage")


## Applies a +HP or Max Health upgrade to the door (reviving it if destroyed) and syncs both sides.
func apply_health_upgrade(upgrade: UpgradePlayerData) -> bool:
	if upgrade == null or health_component == null:
		return false
	if upgrade.max_health_bonus <= 0 and upgrade.heal_amount <= 0:
		return false

	var reason: StringName = &"heal"
	var feedback_text: String = ""
	if upgrade.max_health_bonus > 0:
		var heal_bonus: int = maxi(upgrade.max_health_bonus, upgrade.heal_amount)
		health_component.increase_max_health(upgrade.max_health_bonus, heal_bonus)
		reason = &"max_health"
		feedback_text = "+%d Max HP" % upgrade.max_health_bonus
	else:
		health_component.heal(upgrade.heal_amount, true)
		reason = &"heal"
		feedback_text = "+%d HP" % upgrade.heal_amount

	_broadcast_or_apply_health(reason)
	_spawn_floating_text(feedback_text, upgrade.accent_color)
	return true


func open() -> void:
	if _is_destroyed:
		return
	var was_open: bool = _is_open
	super()
	if not was_open and _is_open:
		_play_sfx(open_sound)


func close() -> void:
	if _is_destroyed:
		return
	super()


func _apply_open_animation() -> void:
	if _is_destroyed:
		return
	super()


func _apply_close_animation() -> void:
	if _is_destroyed:
		return
	super()


func _play_open_sound() -> void:
	pass


func _play_close_sound() -> void:
	pass


func _play_sfx(stream: AudioStream) -> void:
	if Engine.is_editor_hint() or audio_player == null or stream == null:
		return
	audio_player.stream = stream
	audio_player.play()


func _is_zombie_area(area: Area2D) -> bool:
	if _is_destroyed or area == null:
		return false
	var parent_node: Node = area.get_parent()
	return parent_node is PuzzlePlayer


func _on_impact_detector_area_entered(area: Area2D) -> void:
	if _is_destroyed or area == null:
		return

	var zombie: Zombie = area.get_parent() as Zombie
	if zombie == null or not is_instance_valid(zombie):
		return

	var z_id: int = zombie.get_instance_id()
	if _triggered_zombie_ids.has(z_id):
		return
	_triggered_zombie_ids[z_id] = true

	zombie.kill()
	take_damage(1)


func _broadcast_or_apply_health(reason: StringName) -> void:
	if health_component == null:
		return
	if sync_channel != &"":
		GameEvents.set_door_channel_health(
			sync_channel,
			health_component.current_health,
			health_component.max_health,
			reason
		)
	else:
		_apply_health_state(health_component.current_health, health_component.max_health, reason)


func _on_synced_door_health_changed(
	channel: StringName,
	current_health: int,
	max_health: int,
	reason: StringName
) -> void:
	if channel != sync_channel:
		return
	_apply_health_state(current_health, max_health, reason)


func _apply_health_state(current_health: int, max_health: int, reason: StringName) -> void:
	if health_component != null:
		health_component.set_health_values(current_health, max_health)

	var was_destroyed: bool = _is_destroyed
	var now_destroyed: bool = current_health <= 0
	if now_destroyed and not was_destroyed:
		_enter_destroyed_state()
	elif not now_destroyed and was_destroyed:
		_exit_destroyed_state()

	if reason == &"damage":
		_play_damage_feedback()
	elif reason == &"heal" or reason == &"max_health":
		_play_repair_feedback()

	queue_redraw()


func _enter_destroyed_state() -> void:
	_is_destroyed = true
	_is_open = false
	_open_grace_remaining = 0.0
	if _local_hold:
		_local_hold = false
		if sync_channel != &"":
			GameEvents.set_door_channel_hold(sync_channel, get_instance_id(), false)

	if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(death_animation):
		sprite.play(death_animation)

	door_destroyed.emit()


func _exit_destroyed_state() -> void:
	_is_destroyed = false
	_is_open = false
	_triggered_zombie_ids.clear()

	if sprite != null and sprite.sprite_frames != null and sprite.sprite_frames.has_animation(open_animation):
		sprite.animation = open_animation
		sprite.stop()
		sprite.frame = 0

	door_repaired.emit()


func _play_damage_feedback() -> void:
	if sprite == null:
		return

	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	sprite.modulate = DAMAGE_FLASH_COLOR
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, "modulate", Color.WHITE, 0.18)

	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	sprite.position = _base_sprite_pos
	_shake_tween = create_tween()
	_shake_tween.tween_property(sprite, "position", _base_sprite_pos + Vector2(-3.0, 0.0), 0.03)
	_shake_tween.tween_property(sprite, "position", _base_sprite_pos + Vector2(3.0, 0.0), 0.04)
	_shake_tween.tween_property(sprite, "position", _base_sprite_pos + Vector2(-1.5, 0.0), 0.04)
	_shake_tween.tween_property(sprite, "position", _base_sprite_pos, 0.04)


func _play_repair_feedback() -> void:
	if sprite == null:
		return

	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	sprite.modulate = REPAIR_FLASH_COLOR
	_flash_tween = create_tween()
	_flash_tween.tween_property(sprite, "modulate", Color.WHITE, 0.25)


func _spawn_floating_text(text: String, color: Color) -> void:
	if text.is_empty() or not is_inside_tree():
		return

	var ui_node: WorldUI = WorldUI.new()
	ui_node.z_as_relative = false
	ui_node.z_index = 20

	var ui_ref_scale: float = float(maxi(1, GridConfig.get_shared().viewport_pixel_scale))
	var label: Label = Label.new()
	label.text = text
	label.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.grow_vertical = Control.GROW_DIRECTION_BOTH
	label.offset_left = -80.0
	label.offset_top = -34.0 * ui_ref_scale - 12.0
	label.offset_right = 80.0
	label.offset_bottom = -34.0 * ui_ref_scale + 12.0
	label.add_theme_font_size_override(&"font_size", 18)
	label.add_theme_color_override(&"font_color", color)
	ui_node.add_child(label)
	add_child(ui_node)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 20.0 * ui_ref_scale, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.4)
	tween.chain().tween_callback(ui_node.queue_free)


func _draw() -> void:
	if Engine.is_editor_hint() or _is_destroyed or health_component == null:
		return
	var max_hp: int = health_component.max_health
	var cur_hp: int = health_component.current_health
	if max_hp <= 0 or cur_hp >= max_hp:
		return

	var ratio: float = float(cur_hp) / float(max_hp)
	var fill_color: Color = Color(0.35, 0.9, 0.45, 0.95)
	if ratio <= 0.34:
		fill_color = Color(1.0, 0.32, 0.32, 0.95)
	elif ratio <= 0.67:
		fill_color = Color(1.0, 0.78, 0.25, 0.95)

	if max_hp <= MAX_INDIVIDUAL_PIPS:
		var spacing: float = 4.5
		var total_w: float = float(max_hp - 1) * spacing + 6.0
		var bg_rect: Rect2 = Rect2(-total_w * 0.5, PIP_Y_OFFSET - 2.5, total_w, 5.0)
		draw_rect(bg_rect, Color(0.06, 0.08, 0.12, 0.8), true)
		var start_x: float = -float(max_hp - 1) * spacing * 0.5
		for i: int in range(max_hp):
			var pip_col: Color = fill_color if i < cur_hp else Color(0.22, 0.24, 0.3, 0.85)
			draw_circle(Vector2(start_x + float(i) * spacing, PIP_Y_OFFSET), 1.5, pip_col)
	else:
		var bar_w: float = 40.0
		var bar_h: float = 4.0
		var bg_rect: Rect2 = Rect2(-bar_w * 0.5 - 1.0, PIP_Y_OFFSET - bar_h * 0.5 - 1.0, bar_w + 2.0, bar_h + 2.0)
		draw_rect(bg_rect, Color(0.06, 0.08, 0.12, 0.85), true)
		var fill_w: float = bar_w * clampf(ratio, 0.0, 1.0)
		if fill_w > 0.0:
			draw_rect(Rect2(-bar_w * 0.5, PIP_Y_OFFSET - bar_h * 0.5, fill_w, bar_h), fill_color, true)
