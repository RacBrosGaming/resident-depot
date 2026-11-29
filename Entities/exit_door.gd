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
const REPAIR_FLASH_COLOR: Color = Color(0.1, 0.8, 0.2, 1.0)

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

	if upgrade.max_health_bonus > 0:
		var heal_bonus: int = maxi(upgrade.max_health_bonus, upgrade.heal_amount)
		return increase_max_health(upgrade.max_health_bonus, heal_bonus)
	return heal_door(upgrade.heal_amount)


## Heals the door by amount (reviving it if destroyed) and syncs both sides.
func heal_door(amount: int) -> bool:
	if amount <= 0 or health_component == null:
		return false
	health_component.heal(amount, true)
	_broadcast_or_apply_health(&"heal")
	return true


## Increases the door's max health by amount (also healing by heal_amount, defaulting to amount) and syncs both sides.
func increase_max_health(amount: int, heal_amount: int = -1) -> bool:
	if amount <= 0 or health_component == null:
		return false
	var effective_heal: int = amount if heal_amount < 0 else maxi(0, heal_amount)
	health_component.increase_max_health(amount, effective_heal)
	_broadcast_or_apply_health(&"max_health")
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

	zombie.kill("Storage Door")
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
		health_component.set_health_values(current_health, max_health, reason != &"sync")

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
