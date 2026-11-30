class_name TurretAttackComponent
extends Node
## Reusable turret combat component driven directly by a TurretData resource.
## Handles nearest-zombie and in-range targeting, fire cooldown, projectile volleys,
## continuous beam tick timing, and periodic multi-target ZAP charge/hold/burst logic.
## Emits signals upward so Turret remains focused on visuals and aiming (Signal UP, Call DOWN).

## Emitted for each spawned projectile or zap arc so the parent/level can instance it.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when a ZAP turret's charge-up telegraph state changes (ratio in 0..1 while charging).
signal zap_charge_changed(is_charging: bool, charge_ratio: float)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://Entities/Defense/turret_projectile.tscn")
const DEFAULT_ZAP_SCENE: PackedScene = preload("res://Entities/Defense/turret_zap.tscn")
const ZAP_EXIT_SAFETY_MARGIN: float = 5.0

## Live runtime TurretData reference owned by the parent turret.
var turret_data: TurretData = null

var _cooldown_remaining: float = 0.0
var _zap_hold_elapsed: float = 0.0
var _is_zap_charging: bool = false
var _prev_zap_distances: Dictionary = {}


## Returns a target node's preferred world-space aim position (using get_target_position if present).
static func get_target_position(target: Node2D) -> Vector2:
	if target == null:
		return Vector2.ZERO
	if target.has_method(&"get_target_position"):
		return target.call(&"get_target_position")
	return target.global_position


## Returns the active ProjectileData delivery mode (defaults to PROJECTILE).
func get_delivery_mode() -> ProjectileData.DeliveryMode:
	if turret_data != null and turret_data.projectile_data != null:
		return turret_data.projectile_data.delivery_mode
	return ProjectileData.DeliveryMode.PROJECTILE


## Returns true if the active turret fires a continuous muzzle-attached beam.
func is_beam_mode() -> bool:
	return get_delivery_mode() == ProjectileData.DeliveryMode.BEAM


## Returns true if the active turret fires periodic multi-target zap bursts.
func is_zap_mode() -> bool:
	return get_delivery_mode() == ProjectileData.DeliveryMode.ZAP


## Returns true while a ZAP turret is actively charging up before firing.
func is_zap_charging() -> bool:
	return _is_zap_charging


## Resets transient combat state (such as in-progress ZAP charge-up).
func reset_state() -> void:
	var was_charging: bool = _is_zap_charging
	_is_zap_charging = false
	_zap_hold_elapsed = 0.0
	_prev_zap_distances.clear()
	if was_charging:
		zap_charge_changed.emit(false, 0.0)


## Advances the fire cooldown timer by delta seconds.
func tick_cooldown(delta: float) -> void:
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)


## Returns true if the attack cooldown has elapsed and the turret is ready to fire or tick.
func is_ready_to_fire() -> bool:
	return turret_data != null and _cooldown_remaining <= 0.0


## Resets the fire cooldown to turret_data.fire_cooldown.
func consume_cooldown() -> void:
	if turret_data != null:
		_cooldown_remaining = turret_data.fire_cooldown


## Applies a single deduplicated damage/CC tick across one or more active TurretBeams if off cooldown.
## Returns true if a tick occurred.
func try_tick_beams(beams: Array[TurretBeam]) -> bool:
	if beams.is_empty() or turret_data == null or turret_data.projectile_data == null or not is_ready_to_fire():
		return false
	var hit_zombies: Array[Zombie] = []
	for beam: TurretBeam in beams:
		if beam == null or not is_instance_valid(beam):
			continue
		for zombie: Zombie in beam.collect_overlapping_zombies():
			if not hit_zombies.has(zombie):
				hit_zombies.append(zombie)
	var tree: SceneTree = get_tree()
	for zombie: Zombie in hit_zombies:
		if is_instance_valid(zombie):
			turret_data.projectile_data.apply_hit_to_zombie(zombie, zombie.get_target_position(), tree)
	consume_cooldown()
	return true


## Attempts to fire a projectile volley from muzzle_pos toward target if off cooldown. Returns true if fired.
func try_fire(target: Node2D, muzzle_pos: Vector2, fallback_dir: Vector2 = Vector2.RIGHT) -> bool:
	if turret_data == null or target == null or not is_instance_valid(target):
		return false
	if _cooldown_remaining > 0.0:
		return false

	consume_cooldown()

	var target_pos: Vector2 = get_target_position(target)
	var fire_dir: Vector2 = (target_pos - muzzle_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = fallback_dir.normalized() if not fallback_dir.is_zero_approx() else Vector2.RIGHT

	var proj_data: ProjectileData = turret_data.projectile_data
	var count: int = turret_data.bullets_per_shot
	var spread_rad: float = deg_to_rad(turret_data.spread_angle_degrees)

	if count <= 1:
		projectile_fired.emit(DEFAULT_PROJECTILE_SCENE, proj_data, muzzle_pos, fire_dir)
		return true

	var half_span: float = float(count - 1) * 0.5
	for i: int in range(count):
		var angle_offset: float = (float(i) - half_span) * spread_rad
		var volley_dir: Vector2 = fire_dir.rotated(angle_offset)
		projectile_fired.emit(DEFAULT_PROJECTILE_SCENE, proj_data, muzzle_pos, volley_dir)
	return true


## Updates the periodic ZAP charge/hold/exit-safety state machine and fires when ready.
func process_zap(delta: float, origin: Vector2, cage_radius: float) -> void:
	if turret_data == null or turret_data.projectile_data == null or not is_ready_to_fire():
		reset_state()
		return

	var zap_targets: Array[Node2D] = find_targets_in_range(origin)
	if zap_targets.is_empty():
		reset_state()
		return

	var proj_data: ProjectileData = turret_data.projectile_data
	var min_charge: float = maxf(0.0, proj_data.zap_min_charge_time)
	var max_hold: float = maxf(min_charge, proj_data.zap_max_hold_delay)
	var sense_margin: float = maxf(0.0, proj_data.zap_sense_margin)
	if max_hold <= 0.0:
		_fire_zap_burst(origin, cage_radius, zap_targets)
		consume_cooldown()
		reset_state()
		return

	var zap_range: float = turret_data.detection_range
	var sense_targets: Array[Node2D] = find_targets_in_range(origin, zap_range + sense_margin)
	var next_distances: Dictionary = {}
	var any_exiting: bool = false
	var has_approaching: bool = false

	for target: Node2D in sense_targets:
		if target == null or not is_instance_valid(target):
			continue
		var target_pos: Vector2 = get_target_position(target)
		var dist: float = origin.distance_to(target_pos)
		var id: int = target.get_instance_id()
		next_distances[id] = dist

		var had_prev: bool = _prev_zap_distances.has(id)
		var prev_dist: float = float(_prev_zap_distances[id]) if had_prev else dist
		if dist <= zap_range:
			if had_prev and dist >= zap_range - ZAP_EXIT_SAFETY_MARGIN and dist > prev_dist:
				any_exiting = true
		elif sense_margin > 0.0:
			if not had_prev or dist <= prev_dist + 0.5:
				has_approaching = true

	var reached_min_charge: bool = _zap_hold_elapsed >= min_charge
	if any_exiting or _zap_hold_elapsed >= max_hold or (reached_min_charge and not has_approaching):
		_fire_zap_burst(origin, cage_radius, zap_targets)
		consume_cooldown()
		reset_state()
		return

	_is_zap_charging = true
	_zap_hold_elapsed += delta
	_prev_zap_distances = next_distances
	var charge_ratio: float = clampf(_zap_hold_elapsed / maxf(0.05, max_hold), 0.25, 1.0)
	zap_charge_changed.emit(true, charge_ratio)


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
		var dist_sq: float = origin.distance_squared_to(get_target_position(candidate))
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
		if origin.distance_squared_to(get_target_position(candidate)) <= max_dist_sq:
			results.append(candidate)

	return results


func _fire_zap_burst(origin: Vector2, cage_radius: float, targets: Array[Node2D]) -> void:
	if turret_data == null or turret_data.projectile_data == null:
		return
	var proj_data: ProjectileData = turret_data.projectile_data
	var tree: SceneTree = get_tree()

	for target: Node2D in targets:
		if target == null or not is_instance_valid(target):
			continue
		var target_pos: Vector2 = get_target_position(target)
		var dir: Vector2 = (target_pos - origin).normalized()
		if dir.is_zero_approx():
			dir = Vector2.RIGHT
		var edge_pos: Vector2 = origin + dir * cage_radius
		var zombie: Zombie = target as Zombie
		if zombie != null and is_instance_valid(zombie):
			proj_data.apply_hit_to_zombie(zombie, target_pos, tree)
		projectile_fired.emit(DEFAULT_ZAP_SCENE, proj_data, edge_pos, dir)
