class_name TurretAttackComponent
extends Node
## Reusable turret combat component driven directly by a TurretData resource.
## Handles nearest-zombie targeting, fire cooldown, volley spread calculation, and projectile emission.
## Emits projectile_fired upward when firing (Signal UP, Call DOWN).

## Emitted for each projectile in a fired volley so the parent/level can spawn it.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://Entities/Defense/turret_projectile.tscn")

## Live runtime TurretData reference owned by the parent turret.
var turret_data: TurretData = null

var _cooldown_remaining: float = 0.0


## Advances only the fire cooldown timer (useful for manual/input-triggered firing).
func tick_cooldown(delta: float) -> void:
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)


## Returns true if the attack cooldown has elapsed and the turret is ready to fire or tick.
func is_ready_to_fire() -> bool:
	return turret_data != null and _cooldown_remaining <= 0.0


## Resets the fire cooldown to turret_data.fire_cooldown (used by continuous beam ticks).
func consume_cooldown() -> void:
	if turret_data != null:
		_cooldown_remaining = turret_data.fire_cooldown


## Attempts to fire a volley from muzzle_pos toward target if off cooldown. Returns true if fired.
func try_fire(target: Node2D, muzzle_pos: Vector2, fallback_dir: Vector2 = Vector2.RIGHT) -> bool:
	if turret_data == null or target == null or not is_instance_valid(target):
		return false
	if _cooldown_remaining > 0.0:
		return false

	_cooldown_remaining = turret_data.fire_cooldown

	var target_pos: Vector2 = target.global_position
	if target.has_method(&"get_target_position"):
		target_pos = target.call(&"get_target_position")

	var fire_dir: Vector2 = (target_pos - muzzle_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = fallback_dir.normalized() if not fallback_dir.is_zero_approx() else Vector2.RIGHT

	var scene_to_spawn: PackedScene = turret_data.projectile_scene if turret_data.projectile_scene != null else DEFAULT_PROJECTILE_SCENE
	var proj_data: ProjectileData = turret_data.projectile_data
	var count: int = turret_data.bullets_per_shot
	var spread_rad: float = deg_to_rad(turret_data.spread_angle_degrees)

	if count <= 1:
		projectile_fired.emit(scene_to_spawn, proj_data, muzzle_pos, fire_dir)
		return true

	var half_span: float = float(count - 1) * 0.5
	for i: int in range(count):
		var angle_offset: float = (float(i) - half_span) * spread_rad
		var volley_dir: Vector2 = fire_dir.rotated(angle_offset)
		projectile_fired.emit(scene_to_spawn, proj_data, muzzle_pos, volley_dir)
	return true


## Advances the fire cooldown and fires a volley if a valid target is provided.
func tick_attack(delta: float, target: Node2D, muzzle_pos: Vector2, fallback_dir: Vector2 = Vector2.RIGHT) -> void:
	tick_cooldown(delta)
	try_fire(target, muzzle_pos, fallback_dir)


## Finds the nearest node in the "zombies" group within turret_data.detection_range of origin.
func find_nearest_target(origin: Vector2) -> Node2D:
	if turret_data == null:
		return null
	var zombies: Array[Node] = get_tree().get_nodes_in_group(&"zombies")
	var best_target: Node2D = null
	var best_dist_sq: float = turret_data.detection_range * turret_data.detection_range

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


## Finds all valid nodes in the "zombies" group within detection_range (or max_range_override if > 0) of origin.
func find_targets_in_range(origin: Vector2, max_range_override: float = -1.0) -> Array[Node2D]:
	var results: Array[Node2D] = []
	if turret_data == null:
		return results
	var zombies: Array[Node] = get_tree().get_nodes_in_group(&"zombies")
	var effective_range: float = max_range_override if max_range_override > 0.0 else turret_data.detection_range
	var max_dist_sq: float = effective_range * effective_range

	for node: Node in zombies:
		var candidate: Node2D = node as Node2D
		if candidate == null or not is_instance_valid(candidate):
			continue
		var candidate_pos: Vector2 = candidate.global_position
		if candidate.has_method(&"get_target_position"):
			candidate_pos = candidate.call(&"get_target_position")
		if origin.distance_squared_to(candidate_pos) <= max_dist_sq:
			results.append(candidate)

	return results
