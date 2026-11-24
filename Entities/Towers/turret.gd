class_name Turret
extends Node2D
## Placeable defense turret composed of two separate Sprite2D nodes (BaseSprite + rotating TopSprite)
## and a TurretAttackComponent. Configured via TurretData for upgradeable fire rate, visuals, and ammo.

## Emitted when the turret fires a projectile so DefenseLevel spawns it in the projectile layer.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://Entities/Towers/turret_projectile.tscn")

## Active data resource defining this turret's stats, visuals, and projectile.
@export var turret_data: TurretData = preload("res://Resources/default_turret.tres")

@onready var base_sprite: Sprite2D = $BaseSprite
@onready var top_sprite: Sprite2D = $TopSprite
@onready var muzzle: Marker2D = $TopSprite/Muzzle
@onready var attack_component: TurretAttackComponent = $TurretAttackComponent

## Logical grid cell where this turret is currently placed.
var grid_cell: Vector2i = Vector2i(-1, -1)

var _platform_elevation: float = 0.0
var _rotation_speed: float = 0.0
var _current_target: Node2D = null
var _is_preview: bool = false
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _top_sprite_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	if base_sprite != null:
		_base_sprite_pos = base_sprite.position
	if top_sprite != null:
		_top_sprite_pos = top_sprite.position
	attack_component.fire_requested.connect(_on_fire_requested)
	apply_turret_data(turret_data)
	_apply_elevation()
	set_physics_process(not _is_preview)


## Enables or disables ghost preview mode (disables targeting/firing for placement previews).
func set_preview_mode(enabled: bool) -> void:
	_is_preview = enabled
	set_physics_process(not _is_preview)
	if _is_preview and top_sprite != null:
		top_sprite.rotation = 0.0


func _physics_process(delta: float) -> void:
	var origin: Vector2 = top_sprite.global_position
	_current_target = attack_component.find_nearest_target(origin)

	if _current_target != null and is_instance_valid(_current_target):
		var target_pos: Vector2 = _current_target.global_position
		if _current_target.has_method(&"get_target_position"):
			target_pos = _current_target.call(&"get_target_position")
		var desired_angle: float = (target_pos - origin).angle()
		top_sprite.rotation = rotate_toward(top_sprite.rotation, desired_angle, _rotation_speed * delta)

	attack_component.tick_attack(delta, _current_target)


## Applies a new or upgraded TurretData resource, updating visuals, fire rate, range, and projectile.
func apply_turret_data(data: TurretData) -> void:
	if data == null:
		return
	turret_data = data
	_rotation_speed = data.rotation_speed

	if attack_component != null:
		attack_component.configure_from_data(data)

	if base_sprite != null:
		if data.base_texture != null:
			base_sprite.texture = data.base_texture
		base_sprite.modulate = data.base_tint

	if top_sprite != null:
		if data.top_texture != null:
			top_sprite.texture = data.top_texture
		top_sprite.modulate = data.top_tint


## Sets the visual vertical offset so the turret sits squarely on top of the raised buildable platform.
func set_platform_elevation(elevation: float) -> void:
	_platform_elevation = elevation
	_apply_elevation()


func _apply_elevation() -> void:
	var local_elev: float = _platform_elevation / maxf(0.01, scale.y)
	if base_sprite != null:
		base_sprite.position = _base_sprite_pos + Vector2(0.0, -local_elev)
	if top_sprite != null:
		top_sprite.position = _top_sprite_pos + Vector2(0.0, -local_elev)


func _on_fire_requested(target: Node2D, proj_data: ProjectileData) -> void:
	if target == null or not is_instance_valid(target):
		return
	var target_pos: Vector2 = target.global_position
	if target.has_method(&"get_target_position"):
		target_pos = target.call(&"get_target_position")

	var spawn_pos: Vector2 = muzzle.global_position
	var fire_dir: Vector2 = (target_pos - spawn_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = Vector2.RIGHT.rotated(top_sprite.rotation)

	var scene_to_spawn: PackedScene = DEFAULT_PROJECTILE_SCENE
	if turret_data != null and turret_data.projectile_scene != null:
		scene_to_spawn = turret_data.projectile_scene

	projectile_fired.emit(scene_to_spawn, proj_data, spawn_pos, fire_dir)
