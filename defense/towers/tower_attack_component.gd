class_name TowerAttackComponent
extends Node
## Reusable tower combat component driven by TowerData + typed AttackData subclasses
## (BulletAttackData, BeamAttackData, ZapAttackData) and a scene-authored RangeDetector Area2D.
## Uses a scene CooldownTimer and emits signals upward so Tower focuses on visuals and aiming.

## Emitted for each spawned projectile or zap arc so the parent/level can instance it.
signal projectile_fired(projectile_scene: PackedScene, attack_data: AttackData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when a ZAP tower's charge-up telegraph state changes (ratio in 0..1 while charging).
signal zap_charge_changed(is_charging: bool, charge_ratio: float)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://defense/towers/tower_projectile.tscn")
const DEFAULT_ZAP_SCENE: PackedScene = preload("res://defense/towers/tower_zap.tscn")
const ZAP_EXIT_SAFETY_MARGIN: float = 5.0

@onready var cooldown_timer: Timer = $CooldownTimer

## Live runtime TowerData reference owned by the parent tower.
var tower_data: TowerData = null
## Parent tower's layer-masked RangeDetector Area2D (mask 2 DefenseZombies).
var range_detector: Area2D = null

var _zap_hold_elapsed: float = 0.0
var _is_zap_charging: bool = false
var _prev_zap_distances: Dictionary = {}


## Returns a target node's preferred world-space aim position.
static func get_target_position(target: Node2D) -> Vector2:
	if target == null:
		return Vector2.ZERO
	if target is Zombie:
		return (target as Zombie).get_target_position()
	return target.global_position


## Binds this component to the active TowerData and RangeDetector Area2D.
func configure(data: TowerData, detector: Area2D) -> void:
	tower_data = data
	range_detector = detector


## Returns true if the active tower fires a continuous muzzle-attached beam.
func is_beam_mode() -> bool:
	return tower_data != null and tower_data.attack_data is BeamAttackData


## Returns true if the active tower fires periodic multi-target zap bursts.
func is_zap_mode() -> bool:
	return tower_data != null and tower_data.attack_data is ZapAttackData


## Returns true while a ZAP tower is actively charging up before firing.
func is_zap_charging() -> bool:
	return _is_zap_charging


## Resets transient combat state (such as in-progress ZAP charge-up and cooldown).
func reset_state() -> void:
	var was_charging: bool = _is_zap_charging
	_is_zap_charging = false
	_zap_hold_elapsed = 0.0
	_prev_zap_distances.clear()
	if was_charging:
		zap_charge_changed.emit(false, 0.0)


## Returns true if the attack cooldown has elapsed and the tower is ready to fire or tick.
func is_ready_to_fire() -> bool:
	return tower_data != null and (cooldown_timer == null or cooldown_timer.is_stopped())


## Starts the CooldownTimer for tower_data.fire_cooldown seconds.
func consume_cooldown() -> void:
	if tower_data != null and cooldown_timer != null:
		cooldown_timer.start(maxf(0.05, tower_data.fire_cooldown))


## Applies a single deduplicated damage/CC tick across one or more active TowerBeams if off cooldown.
func try_tick_beams(beams: Array[TowerBeam]) -> bool:
	if beams.is_empty() or tower_data == null or tower_data.attack_data == null or not is_ready_to_fire():
		return false
	var hit_zombies: Array[Zombie] = []
	var seen_ids: Dictionary = {}
	for beam: TowerBeam in beams:
		if beam == null or not is_instance_valid(beam):
			continue
		for zombie: Zombie in beam.collect_overlapping_zombies():
			var z_id: int = zombie.get_instance_id()
			if not seen_ids.has(z_id):
				seen_ids[z_id] = true
				hit_zombies.append(zombie)
	for zombie: Zombie in hit_zombies:
		if is_instance_valid(zombie):
			tower_data.attack_data.apply_hit_to_zombie(zombie)
	consume_cooldown()
	return true


## Attempts to fire a projectile volley from muzzle_pos toward target if off cooldown.
func try_fire(target: Node2D, muzzle_pos: Vector2, fallback_dir: Vector2 = Vector2.RIGHT) -> bool:
	if tower_data == null or target == null or not is_instance_valid(target) or not is_ready_to_fire():
		return false

	consume_cooldown()

	var target_pos: Vector2 = get_target_position(target)
	var fire_dir: Vector2 = (target_pos - muzzle_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = fallback_dir.normalized() if not fallback_dir.is_zero_approx() else Vector2.RIGHT

	var atk_data: AttackData = tower_data.attack_data
	var count: int = tower_data.bullets_per_shot
	var spread_rad: float = deg_to_rad(tower_data.spread_angle_degrees)

	if count <= 1:
		projectile_fired.emit(DEFAULT_PROJECTILE_SCENE, atk_data, muzzle_pos, fire_dir)
		return true

	var half_span: float = float(count - 1) * 0.5
	for i: int in range(count):
		var angle_offset: float = (float(i) - half_span) * spread_rad
		projectile_fired.emit(DEFAULT_PROJECTILE_SCENE, atk_data, muzzle_pos, fire_dir.rotated(angle_offset))
	return true


## Updates the periodic ZAP charge/hold/exit-safety state machine and fires when ready.
func process_zap(delta: float, origin: Vector2, cage_radius: float) -> void:
	if tower_data == null or not (tower_data.attack_data is ZapAttackData) or not is_ready_to_fire():
		reset_state()
		return

	var zap_data: ZapAttackData = tower_data.attack_data as ZapAttackData
	var zap_range: float = tower_data.detection_range
	var sense_margin: float = maxf(0.0, zap_data.zap_sense_margin)
	var all_detected: Array[Zombie] = _collect_detected_zombies()

	var zap_targets: Array[Zombie] = []
	for zombie: Zombie in all_detected:
		if origin.distance_to(zombie.get_target_position()) <= zap_range:
			zap_targets.append(zombie)

	if zap_targets.is_empty():
		reset_state()
		return

	var min_charge: float = maxf(0.0, zap_data.zap_min_charge_time)
	var max_hold: float = maxf(min_charge, zap_data.zap_max_hold_delay)
	if max_hold <= 0.0:
		_fire_zap_burst(origin, cage_radius, zap_targets, zap_data)
		consume_cooldown()
		reset_state()
		return

	var next_distances: Dictionary = {}
	var any_exiting: bool = false
	var has_approaching: bool = false

	for zombie: Zombie in all_detected:
		var dist: float = origin.distance_to(zombie.get_target_position())
		if dist > zap_range + sense_margin:
			continue
		var id: int = zombie.get_instance_id()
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
		_fire_zap_burst(origin, cage_radius, zap_targets, zap_data)
		consume_cooldown()
		reset_state()
		return

	_is_zap_charging = true
	_zap_hold_elapsed += delta
	_prev_zap_distances = next_distances
	var charge_ratio: float = clampf(_zap_hold_elapsed / maxf(0.05, max_hold), 0.25, 1.0)
	zap_charge_changed.emit(true, charge_ratio)


## Finds the nearest valid Zombie currently inside RangeDetector within tower_data.detection_range.
func find_nearest_target(origin: Vector2) -> Zombie:
	if tower_data == null or range_detector == null or not range_detector.monitoring:
		return null
	var best_target: Zombie = null
	var best_dist_sq: float = tower_data.detection_range * tower_data.detection_range

	for area: Area2D in range_detector.get_overlapping_areas():
		if area == null or not is_instance_valid(area):
			continue
		var zombie: Zombie = area.get_parent() as Zombie
		if zombie == null or not is_instance_valid(zombie):
			continue
		var dist_sq: float = origin.distance_squared_to(zombie.get_target_position())
		if dist_sq <= best_dist_sq:
			best_dist_sq = dist_sq
			best_target = zombie

	return best_target


func _collect_detected_zombies() -> Array[Zombie]:
	var results: Array[Zombie] = []
	if range_detector == null or not range_detector.monitoring:
		return results
	var seen_ids: Dictionary = {}
	for area: Area2D in range_detector.get_overlapping_areas():
		if area == null or not is_instance_valid(area):
			continue
		var zombie: Zombie = area.get_parent() as Zombie
		if zombie != null and is_instance_valid(zombie):
			var z_id: int = zombie.get_instance_id()
			if not seen_ids.has(z_id):
				seen_ids[z_id] = true
				results.append(zombie)
	return results


func _fire_zap_burst(origin: Vector2, cage_radius: float, targets: Array[Zombie], zap_data: ZapAttackData) -> void:
	for zombie: Zombie in targets:
		if zombie == null or not is_instance_valid(zombie):
			continue
		var target_pos: Vector2 = zombie.get_target_position()
		var dir: Vector2 = (target_pos - origin).normalized()
		if dir.is_zero_approx():
			dir = Vector2.RIGHT
		var edge_pos: Vector2 = origin + dir * cage_radius
		zap_data.apply_hit_to_zombie(zombie)
		projectile_fired.emit(DEFAULT_ZAP_SCENE, zap_data, edge_pos, dir)
