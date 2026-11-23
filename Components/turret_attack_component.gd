class_name TurretAttackComponent
extends Node
## Reusable turret combat component that tracks fire cooldown and acquires the nearest zombie in range.
## Emits fire_requested upward when ready to shoot (Signal UP, Call DOWN).

## Emitted when the cooldown completes and a valid target is in range.
signal fire_requested(target: Node2D, projectile_data: ProjectileData)

## Seconds between shots.
@export_range(0.05, 10.0, 0.05) var fire_cooldown: float = 0.75
## Maximum targeting distance in pixels.
@export_range(48.0, 640.0, 8.0) var detection_range: float = 200.0
## Projectile definition to fire.
@export var projectile_data: ProjectileData

var _cooldown_remaining: float = 0.0


## Applies combat settings from a TurretData resource.
func configure_from_data(data: TurretData) -> void:
	if data == null:
		return
	fire_cooldown = data.fire_cooldown
	detection_range = data.detection_range
	projectile_data = data.projectile_data


## Applies combat settings from a player WeaponData resource.
func configure_from_weapon_data(data: WeaponData) -> void:
	if data == null:
		return
	fire_cooldown = data.fire_cooldown
	detection_range = data.detection_range
	projectile_data = data.projectile_data


## Advances only the fire cooldown timer (useful for manual/input-triggered firing).
func tick_cooldown(delta: float) -> void:
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)


## Attempts to fire immediately if off cooldown and target is valid. Returns true if fired.
func try_fire(target: Node2D) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if _cooldown_remaining > 0.0:
		return false

	_cooldown_remaining = fire_cooldown
	fire_requested.emit(target, projectile_data)
	return true


## Advances the fire cooldown and emits fire_requested if a valid target is provided.
func tick_attack(delta: float, target: Node2D) -> void:
	tick_cooldown(delta)
	try_fire(target)


## Finds the nearest node in the "zombies" group within detection_range of origin.
func find_nearest_target(origin: Vector2) -> Node2D:
	var zombies: Array[Node] = get_tree().get_nodes_in_group(&"zombies")
	var best_target: Node2D = null
	var best_dist_sq: float = detection_range * detection_range

	for node: Node in zombies:
		var candidate: Node2D = node as Node2D
		if candidate == null or not is_instance_valid(candidate):
			continue
		var candidate_pos: Vector2 = candidate.global_position
		if candidate.has_method(&"get_target_position"):
			candidate_pos = candidate.call(&"get_target_position")
		var dist_sq: float = origin.distance_squared_to(candidate_pos)
		if dist_sq <= best_dist_sq:
			best_dist_sq = dist_sq
			best_target = candidate

	return best_target
