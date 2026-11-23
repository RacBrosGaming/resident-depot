class_name UpgradeBox
extends Node2D
## Pushable 32x32 box of upgrades on the puzzle grid.
## Uses GridMovementComponent for cell-to-cell movement and HealthComponent for wrong-move punishment.

## Emitted when the box takes damage from an invalid move.
signal box_damaged(remaining_health: int, max_health: int)
## Emitted when the box's health reaches zero and the upgrade is lost.
signal box_destroyed()
## Emitted when the box finishes stepping onto a new cell.
signal step_completed(new_cell: Vector2i)

@onready var grid_movement: GridMovementComponent = $GridMovementComponent
@onready var health_component: HealthComponent = $HealthComponent
@onready var sprite: Sprite2D = $Sprite2D

var _damage_tween: Tween = null


func _ready() -> void:
	grid_movement.move_finished.connect(_on_grid_move_finished)
	health_component.damaged.connect(_on_health_damaged)
	health_component.depleted.connect(_on_health_depleted)


## Returns the box's current logical grid cell.
func get_grid_position() -> Vector2i:
	return grid_movement.grid_position


## Returns true while the box is tweening between grid cells.
func is_moving() -> bool:
	return grid_movement.is_moving


## Immediately snaps the box to the given logical grid cell.
func set_grid_position(cell: Vector2i) -> void:
	grid_movement.snap_to_cell(cell)


## Smoothly moves the box to the target logical grid cell.
func move_to_cell(target_cell: Vector2i) -> bool:
	return grid_movement.move_to_cell(target_cell)


## Applies damage to the upgrade box and plays a brief visual flash.
func apply_damage(amount: int = 1) -> void:
	_play_damage_feedback()
	health_component.take_damage(amount)


## Restores full health and snaps the box to the specified cell.
func reset_box(cell: Vector2i) -> void:
	if _damage_tween != null and _damage_tween.is_valid():
		_damage_tween.kill()
	sprite.modulate = Color.WHITE
	health_component.reset_health()
	grid_movement.snap_to_cell(cell)


func _play_damage_feedback() -> void:
	if _damage_tween != null and _damage_tween.is_valid():
		_damage_tween.kill()
	sprite.modulate = Color(1.0, 0.35, 0.35, 1.0)
	_damage_tween = create_tween()
	_damage_tween.tween_property(sprite, ^"modulate", Color.WHITE, 0.2)


func _on_grid_move_finished(new_cell: Vector2i) -> void:
	step_completed.emit(new_cell)


func _on_health_damaged(_amount: int, remaining_health: int) -> void:
	box_damaged.emit(remaining_health, health_component.max_health)


func _on_health_depleted() -> void:
	box_destroyed.emit()
