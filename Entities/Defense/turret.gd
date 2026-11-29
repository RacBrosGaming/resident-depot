@tool
class_name Turret
extends Node2D
## Placeable defense turret composed of two separate Sprite2D nodes (BaseSprite + rotating TopSprite)
## and a TurretAttackComponent. Supports leveling from Lv1 to Lv5 by merging identical turret copies,
## scaling base damage linearly by level and activating per-level TurretLevelData perks.

## Emitted when the turret fires a projectile so DefenseLevel spawns it in the projectile layer.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when an identical turret copy is merged onto this turret to level it up.
signal upgraded(upgrade: UpgradeItemData)

const IDLE_RESET_DELAY: float = 0.5
const MAX_LEVEL_PIP_COLOR: Color = Color(1.0, 0.84, 0.2, 1.0)
const ZAP_SCENE: PackedScene = preload("res://Entities/Defense/turret_zap.tscn")
const ZAP_EXIT_SAFETY_MARGIN: float = 5.0
const ZAP_CHARGE_TINT: Color = Color(0.65, 1.35, 1.5, 1.0)
const BEAM_FADE_OUT_SILENT_DB: float = -40.0

## Active data resource defining this turret's stats, visuals, and projectile.
@export var turret_data: TurretData = preload("res://Resources/Turrets/turret_default.tres"):
	set(value):
		_disconnect_editor_signals(turret_data)
		turret_data = value
		if Engine.is_editor_hint():
			_connect_editor_signals(turret_data)
		if is_node_ready():
			apply_turret_data(turret_data)

@onready var base_sprite: Sprite2D = $BaseSprite
@onready var top_sprite: Sprite2D = $TopSprite
@onready var muzzle: Marker2D = $TopSprite/Muzzle
@onready var turret_beam: TurretBeam = $TopSprite/Muzzle/TurretBeam
@onready var attack_component: TurretAttackComponent = $TurretAttackComponent
@onready var focus_highlight: FocusHighlightComponent = $FocusHighlightComponent
@onready var fire_audio_player: AudioStreamPlayer2D = $FireAudioPlayer

## Logical top-left anchor grid cell where this turret is currently placed.
var grid_cell: Vector2i = Vector2i(-1, -1)
## All logical grid cells occupied by this turret's footprint.
var occupied_cells: Array[Vector2i] = []
## Current turret level (1..TurretData.MAX_LEVEL).
var level: int = TurretData.MIN_LEVEL

var _base_turret_data: TurretData = null
var _platform_elevation: float = 0.0
var _rotation_speed: float = 0.0
var _current_target: Node2D = null
var _is_preview: bool = false
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _top_sprite_pos: Vector2 = Vector2.ZERO
var _pop_tween: Tween = null
var _base_elapsed: float = 0.0
var _top_elapsed: float = 0.0
var _idle_time: float = 0.0
var _zap_hold_elapsed: float = 0.0
var _is_zap_charging: bool = false
var _prev_zap_distances: Dictionary = {}
var _is_beam_audio_active: bool = false
var _beam_fade_tween: Tween = null


func _ready() -> void:
	if base_sprite != null:
		_base_sprite_pos = base_sprite.position
	if top_sprite != null:
		_top_sprite_pos = top_sprite.position
	if Engine.is_editor_hint():
		_connect_editor_signals(turret_data)
		apply_turret_data(turret_data)
		set_physics_process(false)
		return
	attack_component.projectile_fired.connect(_on_projectile_fired)
	if fire_audio_player != null and not fire_audio_player.finished.is_connected(_on_fire_audio_finished):
		fire_audio_player.finished.connect(_on_fire_audio_finished)
	_initialize_runtime_data()
	apply_turret_data(turret_data)
	_apply_elevation()
	set_physics_process(not _is_preview)


## Enables or disables ghost preview mode (disables targeting/firing for placement previews).
func set_preview_mode(enabled: bool) -> void:
	_is_preview = enabled
	set_physics_process(not _is_preview and not Engine.is_editor_hint())
	if _is_preview:
		if top_sprite != null:
			top_sprite.rotation = 0.0
		if focus_highlight != null:
			focus_highlight.set_focused(false)
		if turret_beam != null:
			turret_beam.set_active(false)
		_stop_beam_audio_immediately()
		_reset_zap_charge()
	queue_redraw()


## Returns true if this turret has reached TurretData.MAX_LEVEL.
func is_max_level() -> bool:
	return level >= TurretData.MAX_LEVEL


## Returns true if incoming is an identical turret archetype and this turret can level up.
func can_merge_with(incoming: TurretData) -> bool:
	if _is_preview or incoming == null or turret_data == null:
		return false
	if is_max_level():
		return false
	return turret_data.is_same_turret_type(incoming)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_advance_sprite_animations(delta)
	attack_component.tick_cooldown(delta)

	var origin: Vector2 = top_sprite.global_position
	if _is_zap_turret():
		_process_zap_turret(delta, origin)
		return

	_current_target = attack_component.find_nearest_target(origin)

	if _current_target != null and is_instance_valid(_current_target) and turret_data != null:
		_idle_time = 0.0
		var target_pos: Vector2 = _current_target.global_position
		if _current_target.has_method(&"get_target_position"):
			target_pos = _current_target.call(&"get_target_position")

		var is_aimed: bool = true
		var aim_dir: Vector2 = Vector2.UP
		if turret_data.rotate_top:
			var facing_offset_rad: float = deg_to_rad(turret_data.top_facing_offset_degrees)
			var desired_angle: float = (target_pos - origin).angle() + facing_offset_rad
			top_sprite.rotation = rotate_toward(top_sprite.rotation, desired_angle, _rotation_speed * delta)
			is_aimed = absf(angle_difference(top_sprite.rotation, desired_angle)) <= deg_to_rad(turret_data.aim_tolerance_degrees)
			aim_dir = Vector2.RIGHT.rotated(top_sprite.rotation - facing_offset_rad)
		else:
			top_sprite.rotation = 0.0
			aim_dir = (target_pos - origin).normalized()
			if aim_dir.is_zero_approx():
				aim_dir = Vector2.UP

		if _is_beam_turret():
			if turret_beam != null:
				if turret_data.rotate_top:
					turret_beam.rotation = -deg_to_rad(turret_data.top_facing_offset_degrees)
				else:
					turret_beam.global_rotation = aim_dir.angle()
				turret_beam.set_active(is_aimed)
				_set_beam_audio_active(is_aimed)
				if is_aimed:
					turret_beam.advance_visuals(delta)
					if attack_component.is_ready_to_fire():
						turret_beam.apply_tick_damage()
						attack_component.consume_cooldown()
		else:
			if turret_beam != null:
				turret_beam.set_active(false)
			_set_beam_audio_active(false)
			if is_aimed:
				attack_component.try_fire(_current_target, muzzle.global_position, aim_dir)
	else:
		if turret_beam != null:
			turret_beam.set_active(false)
		_set_beam_audio_active(false)
		_idle_time += delta
		if _idle_time >= IDLE_RESET_DELAY and (turret_data == null or turret_data.rotate_top):
			var idle_angle: float = snappedf(top_sprite.rotation, PI * 0.5)
			top_sprite.rotation = rotate_toward(top_sprite.rotation, idle_angle, _rotation_speed * delta)


## Applies a TurretData resource, updating visuals, fire rate, range, and projectile/beam config.
func apply_turret_data(data: TurretData) -> void:
	if turret_data != data:
		turret_data = data
		return
	if data == null:
		_reset_zap_charge()
		if base_sprite != null:
			base_sprite.texture = null
			base_sprite.offset = Vector2.ZERO
			base_sprite.hframes = 1
			base_sprite.vframes = 1
			base_sprite.frame = 0
		if top_sprite != null:
			top_sprite.texture = null
			top_sprite.offset = Vector2.ZERO
			top_sprite.hframes = 1
			top_sprite.vframes = 1
			top_sprite.frame = 0
		if muzzle != null:
			muzzle.position = Vector2(0.0, -12.0)
		if turret_beam != null:
			turret_beam.set_active(false)
		_stop_beam_audio_immediately()
		_sync_footprint_visuals(Vector2i.ONE)
		queue_redraw()
		return
	_reset_zap_charge()
	_rotation_speed = data.rotation_speed
	if muzzle != null:
		muzzle.position = data.muzzle_offset
	if not data.rotate_top and top_sprite != null:
		top_sprite.rotation = 0.0
	_sync_footprint_visuals(data.get_footprint_size())

	if attack_component != null and not Engine.is_editor_hint():
		attack_component.turret_data = data
	if turret_beam != null:
		if not Engine.is_editor_hint() and not _is_preview and _is_beam_turret():
			turret_beam.rotation = -deg_to_rad(data.top_facing_offset_degrees)
			turret_beam.configure(data.projectile_data)
		else:
			turret_beam.set_active(false)
			_stop_beam_audio_immediately()

	if base_sprite != null:
		var bv: SpriteVisualData = data.base_visuals
		var base_changed: bool = (bv != null and bv.texture != null and base_sprite.texture != bv.texture)
		if bv != null and bv.texture != null:
			bv.apply_to_sprite(base_sprite)
		else:
			base_sprite.texture = null
			base_sprite.offset = Vector2.ZERO
			base_sprite.hframes = 1
			base_sprite.vframes = 1
			base_sprite.frame = 0
		base_sprite.modulate = bv.tint if bv != null else Color.WHITE
		if bv == null or not bv.is_animated() or base_changed:
			_base_elapsed = 0.0
		if bv != null:
			base_sprite.frame = bv.get_frame_at_time(_base_elapsed)

	if top_sprite != null:
		var tv: SpriteVisualData = data.top_visuals
		var top_changed: bool = (tv != null and tv.texture != null and top_sprite.texture != tv.texture)
		if tv != null and tv.texture != null:
			tv.apply_to_sprite(top_sprite)
		else:
			top_sprite.texture = null
			top_sprite.offset = Vector2.ZERO
			top_sprite.hframes = 1
			top_sprite.vframes = 1
			top_sprite.frame = 0
		top_sprite.modulate = tv.tint if tv != null else Color.WHITE
		if tv == null or not tv.is_animated() or top_changed:
			_top_elapsed = 0.0
		if tv != null:
			top_sprite.frame = tv.get_frame_at_time(_top_elapsed)

	queue_redraw()


func _sync_footprint_visuals(footprint: Vector2i) -> void:
	if focus_highlight == null:
		return
	var max_dim: float = float(maxi(1, maxi(footprint.x, footprint.y)))
	var half_px: float = 12.0 * max_dim
	focus_highlight.bracket_half_extent = half_px
	focus_highlight.focus_radius = half_px + 4.0
	focus_highlight.bracket_length = 6.0 * (1.0 + 0.35 * (max_dim - 1.0))


func _connect_editor_signals(data: TurretData) -> void:
	if data == null:
		return
	if not data.changed.is_connected(_on_editor_turret_data_changed):
		data.changed.connect(_on_editor_turret_data_changed)
	if data.base_visuals != null and not data.base_visuals.changed.is_connected(_on_editor_turret_data_changed):
		data.base_visuals.changed.connect(_on_editor_turret_data_changed)
	if data.top_visuals != null and not data.top_visuals.changed.is_connected(_on_editor_turret_data_changed):
		data.top_visuals.changed.connect(_on_editor_turret_data_changed)


func _disconnect_editor_signals(data: TurretData) -> void:
	if data == null:
		return
	if data.changed.is_connected(_on_editor_turret_data_changed):
		data.changed.disconnect(_on_editor_turret_data_changed)
	if data.base_visuals != null and data.base_visuals.changed.is_connected(_on_editor_turret_data_changed):
		data.base_visuals.changed.disconnect(_on_editor_turret_data_changed)
	if data.top_visuals != null and data.top_visuals.changed.is_connected(_on_editor_turret_data_changed):
		data.top_visuals.changed.disconnect(_on_editor_turret_data_changed)


func _on_editor_turret_data_changed() -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	_connect_editor_signals(turret_data)
	apply_turret_data(turret_data)


func _advance_sprite_animations(delta: float) -> void:
	if turret_data == null:
		return
	if base_sprite != null and turret_data.base_visuals != null and turret_data.base_visuals.is_animated():
		_base_elapsed += delta
		base_sprite.frame = turret_data.base_visuals.get_frame_at_time(_base_elapsed)

	if top_sprite != null and turret_data.top_visuals != null and turret_data.top_visuals.is_animated():
		var anim_speed_mult: float = 2.0 if _is_zap_charging else 1.0
		_top_elapsed += delta * anim_speed_mult
		top_sprite.frame = turret_data.top_visuals.get_frame_at_time(_top_elapsed)


## Merges an identical TurretData copy onto this turret, incrementing its level up to TurretData.MAX_LEVEL.
func apply_upgrade(upgrade: UpgradeItemData) -> bool:
	if not (upgrade is TurretData):
		return false
	var incoming: TurretData = upgrade as TurretData
	if not can_merge_with(incoming):
		return false
	if _base_turret_data == null:
		_initialize_runtime_data()
	if _base_turret_data == null:
		return false

	level = mini(TurretData.MAX_LEVEL, level + 1)
	turret_data = _base_turret_data.build_for_level(level)
	_play_upgrade_pop()
	queue_redraw()
	upgraded.emit(incoming)
	return true


## Highlights or unhighlights this turret when it is the active target for merging a carried copy.
func set_upgrade_focus(focused: bool, focus_color: Color = Color.WHITE) -> void:
	if _is_preview or focus_highlight == null:
		return
	focus_highlight.set_focused(focused, focus_color)


## Sets the visual vertical offset so the turret sits squarely on top of the raised buildable platform.
func set_platform_elevation(elevation: float) -> void:
	_platform_elevation = elevation
	_apply_elevation()


func _initialize_runtime_data() -> void:
	if _is_preview or turret_data == null:
		return
	_base_turret_data = turret_data.clone_item() as TurretData
	_base_turret_data.level = TurretData.MIN_LEVEL
	level = clampi(turret_data.level, TurretData.MIN_LEVEL, TurretData.MAX_LEVEL)
	turret_data = _base_turret_data.build_for_level(level)


func _apply_elevation() -> void:
	var local_elev: float = _platform_elevation / maxf(0.01, scale.y)
	if base_sprite != null:
		base_sprite.position = _base_sprite_pos + Vector2(0.0, -local_elev)
	if top_sprite != null:
		top_sprite.position = _top_sprite_pos + Vector2(0.0, -local_elev)


func _play_upgrade_pop() -> void:
	if _pop_tween != null and _pop_tween.is_valid():
		_pop_tween.kill()
	if base_sprite != null:
		base_sprite.scale = Vector2(1.22, 1.22)
	if top_sprite != null:
		top_sprite.scale = Vector2(1.22, 1.22)
	_pop_tween = create_tween().set_parallel(true)
	if base_sprite != null:
		_pop_tween.tween_property(base_sprite, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if top_sprite != null:
		_pop_tween.tween_property(top_sprite, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	if _is_preview or turret_data == null or level <= TurretData.MIN_LEVEL:
		return

	var pip_count: int = clampi(level, TurretData.MIN_LEVEL, TurretData.MAX_LEVEL)
	var pip_color: Color = MAX_LEVEL_PIP_COLOR if is_max_level() else turret_data.accent_color
	var spacing: float = 4.5
	var start_x: float = -float(pip_count - 1) * spacing * 0.5
	var fp_y: float = float(turret_data.get_footprint_size().y)
	var pip_y: float = 12.0 * fp_y + 4.0
	for i: int in range(pip_count):
		var center: Vector2 = Vector2(start_x + float(i) * spacing, pip_y)
		draw_circle(center, 2.2, Color(0.05, 0.06, 0.08, 0.9))
		draw_circle(center, 1.6, pip_color)


func _is_beam_turret() -> bool:
	return turret_data != null and turret_data.projectile_data != null and turret_data.projectile_data.delivery_mode == ProjectileData.DeliveryMode.BEAM


func _is_zap_turret() -> bool:
	return turret_data != null and turret_data.projectile_data != null and turret_data.projectile_data.delivery_mode == ProjectileData.DeliveryMode.ZAP


func _process_zap_turret(delta: float, origin: Vector2) -> void:
	if turret_beam != null:
		turret_beam.set_active(false)
	_set_beam_audio_active(false)
	if turret_data != null and not turret_data.rotate_top:
		top_sprite.rotation = 0.0
	if turret_data == null or turret_data.projectile_data == null or not attack_component.is_ready_to_fire():
		_reset_zap_charge()
		return

	var zap_targets: Array[Node2D] = attack_component.find_targets_in_range(origin)
	if zap_targets.is_empty():
		_reset_zap_charge()
		return

	var proj_data: ProjectileData = turret_data.projectile_data
	var min_charge: float = maxf(0.0, proj_data.zap_min_charge_time)
	var max_hold: float = maxf(min_charge, proj_data.zap_max_hold_delay)
	var sense_margin: float = maxf(0.0, proj_data.zap_sense_margin)
	if max_hold <= 0.0:
		_fire_zap_burst(origin, zap_targets)
		attack_component.consume_cooldown()
		_reset_zap_charge()
		return

	var zap_range: float = turret_data.detection_range
	var sense_targets: Array[Node2D] = attack_component.find_targets_in_range(origin, zap_range + sense_margin)
	var next_distances: Dictionary = {}
	var any_exiting: bool = false
	var has_approaching: bool = false

	for target: Node2D in sense_targets:
		if target == null or not is_instance_valid(target):
			continue
		var target_pos: Vector2 = target.global_position
		if target.has_method(&"get_target_position"):
			target_pos = target.call(&"get_target_position")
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
		_fire_zap_burst(origin, zap_targets)
		attack_component.consume_cooldown()
		_reset_zap_charge()
		return

	_is_zap_charging = true
	_zap_hold_elapsed += delta
	_prev_zap_distances = next_distances
	_update_zap_charge_visual(max_hold)


func _reset_zap_charge() -> void:
	var was_charging: bool = _is_zap_charging
	_is_zap_charging = false
	_zap_hold_elapsed = 0.0
	_prev_zap_distances.clear()
	if was_charging and top_sprite != null:
		var base_tint: Color = turret_data.top_visuals.tint if turret_data != null and turret_data.top_visuals != null else Color.WHITE
		top_sprite.modulate = base_tint


func _update_zap_charge_visual(max_hold: float) -> void:
	if top_sprite == null:
		return
	var base_tint: Color = turret_data.top_visuals.tint if turret_data != null and turret_data.top_visuals != null else Color.WHITE
	var charge_ratio: float = clampf(_zap_hold_elapsed / maxf(0.05, max_hold), 0.25, 1.0)
	top_sprite.modulate = base_tint.lerp(ZAP_CHARGE_TINT, charge_ratio)


func _fire_zap_burst(origin: Vector2, targets: Array[Node2D]) -> void:
	if turret_data == null or turret_data.projectile_data == null:
		return
	var proj_data: ProjectileData = turret_data.projectile_data
	var scene_to_spawn: PackedScene = turret_data.projectile_scene if turret_data.projectile_scene != null else ZAP_SCENE
	var fp: Vector2i = turret_data.get_footprint_size()
	var cage_radius: float = 12.0 * float(maxi(1, maxi(fp.x, fp.y))) * absf(global_scale.x)
	var tree: SceneTree = get_tree()

	for target: Node2D in targets:
		if target == null or not is_instance_valid(target):
			continue
		var target_pos: Vector2 = target.global_position
		if target.has_method(&"get_target_position"):
			target_pos = target.call(&"get_target_position")
		var dir: Vector2 = (target_pos - origin).normalized()
		if dir.is_zero_approx():
			dir = Vector2.RIGHT
		var edge_pos: Vector2 = origin + dir * cage_radius
		var zombie: Zombie = target as Zombie
		if zombie != null and is_instance_valid(zombie):
			proj_data.apply_hit_to_zombie(zombie, target_pos, tree)
		_play_one_shot_fire_sfx()
		projectile_fired.emit(scene_to_spawn, proj_data, edge_pos, dir)


func _on_projectile_fired(projectile_scene: PackedScene, proj_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2) -> void:
	_play_one_shot_fire_sfx()
	projectile_fired.emit(projectile_scene, proj_data, muzzle_pos, direction)


func _play_one_shot_fire_sfx() -> void:
	if Engine.is_editor_hint() or _is_preview or fire_audio_player == null or turret_data == null or turret_data.fire_sfx == null:
		return
	if _beam_fade_tween != null and _beam_fade_tween.is_valid():
		_beam_fade_tween.kill()
	fire_audio_player.stream = turret_data.fire_sfx
	fire_audio_player.volume_db = turret_data.fire_sfx_volume_db
	var jitter: float = turret_data.fire_sfx_pitch_variation
	if jitter > 0.0:
		fire_audio_player.pitch_scale = randf_range(maxf(0.1, 1.0 - jitter), 1.0 + jitter)
	else:
		fire_audio_player.pitch_scale = 1.0
	fire_audio_player.play()


func _set_beam_audio_active(active: bool) -> void:
	if _is_beam_audio_active == active:
		return
	_is_beam_audio_active = active
	if _beam_fade_tween != null and _beam_fade_tween.is_valid():
		_beam_fade_tween.kill()
		_beam_fade_tween = null

	if fire_audio_player == null or Engine.is_editor_hint():
		return

	if active:
		if _is_preview or turret_data == null or turret_data.fire_sfx == null:
			_is_beam_audio_active = false
			return
		fire_audio_player.volume_db = turret_data.fire_sfx_volume_db
		fire_audio_player.pitch_scale = 1.0
		if fire_audio_player.stream != turret_data.fire_sfx:
			fire_audio_player.stream = turret_data.fire_sfx
		if not fire_audio_player.playing:
			fire_audio_player.play()
	else:
		if not fire_audio_player.playing:
			return
		var fade_duration: float = turret_data.beam_fade_out_duration if turret_data != null else 0.25
		var base_db: float = turret_data.fire_sfx_volume_db if turret_data != null else 0.0
		if fade_duration <= 0.0:
			fire_audio_player.stop()
			fire_audio_player.volume_db = base_db
			return
		_beam_fade_tween = create_tween()
		_beam_fade_tween.tween_property(fire_audio_player, ^"volume_db", BEAM_FADE_OUT_SILENT_DB, fade_duration)
		_beam_fade_tween.tween_callback(_finish_beam_audio_fade_out.bind(base_db))


func _finish_beam_audio_fade_out(restore_volume_db: float) -> void:
	_beam_fade_tween = null
	if _is_beam_audio_active or fire_audio_player == null:
		return
	fire_audio_player.stop()
	fire_audio_player.volume_db = restore_volume_db


func _stop_beam_audio_immediately() -> void:
	_is_beam_audio_active = false
	if _beam_fade_tween != null and _beam_fade_tween.is_valid():
		_beam_fade_tween.kill()
		_beam_fade_tween = null
	if fire_audio_player != null:
		fire_audio_player.stop()
		if turret_data != null:
			fire_audio_player.volume_db = turret_data.fire_sfx_volume_db


func _on_fire_audio_finished() -> void:
	if _is_beam_audio_active and _is_beam_turret() and not _is_preview and fire_audio_player != null and turret_data != null and turret_data.fire_sfx != null:
		fire_audio_player.play()
