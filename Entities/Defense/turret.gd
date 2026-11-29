@tool
class_name Turret
extends Node2D
## Placeable defense turret composed of two separate Sprite2D nodes (BaseSprite + rotating TopSprite)
## and a TurretAttackComponent. Supports additive upgrades (faster bullets, more bullets, DoT effects)
## as well as turret swaps that replace visuals and projectile sprite while preserving stacked upgrades.

## Emitted when the turret fires a projectile so DefenseLevel spawns it in the projectile layer.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when an upgrade item is equipped onto this turret.
signal upgraded(upgrade: UpgradeItemData)

const IDLE_RESET_DELAY: float = 0.5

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

## Logical top-left anchor grid cell where this turret is currently placed.
var grid_cell: Vector2i = Vector2i(-1, -1)
## All logical grid cells occupied by this turret's footprint.
var occupied_cells: Array[Vector2i] = []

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
var _base_projectile_speed: float = 190.0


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
	_ensure_unique_runtime_data()
	if turret_data != null and turret_data.projectile_data != null:
		_base_projectile_speed = turret_data.projectile_data.speed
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
	queue_redraw()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_advance_sprite_animations(delta)
	attack_component.tick_cooldown(delta)

	var origin: Vector2 = top_sprite.global_position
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
				if is_aimed:
					turret_beam.advance_visuals(delta)
					if attack_component.is_ready_to_fire():
						turret_beam.apply_tick_damage()
						attack_component.consume_cooldown()
		else:
			if turret_beam != null:
				turret_beam.set_active(false)
			if is_aimed:
				attack_component.try_fire(_current_target, muzzle.global_position, aim_dir)
	else:
		if turret_beam != null:
			turret_beam.set_active(false)
		_idle_time += delta
		if _idle_time >= IDLE_RESET_DELAY and (turret_data == null or turret_data.rotate_top):
			top_sprite.rotation = rotate_toward(top_sprite.rotation, 0.0, _rotation_speed * delta)


## Applies a new or upgraded TurretData resource, updating visuals, fire rate, range, and projectile.
func apply_turret_data(data: TurretData) -> void:
	if turret_data != data:
		turret_data = data
		return
	if data == null:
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
		_sync_footprint_visuals(Vector2i.ONE)
		queue_redraw()
		return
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
			turret_beam.configure(data.projectile_data, maxi(0, data.bullets_per_shot - 1), _base_projectile_speed)
		else:
			turret_beam.set_active(false)

	var upgrade_tint: Color = _compute_upgrade_blend_color(data)
	var has_upgrades: bool = not data.applied_upgrade_colors.is_empty()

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
		var base_tint: Color = bv.tint if bv != null else Color.WHITE
		base_sprite.modulate = base_tint.lerp(upgrade_tint, 0.22) if has_upgrades else base_tint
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
		var top_tint: Color = tv.tint if tv != null else Color.WHITE
		top_sprite.modulate = top_tint.lerp(upgrade_tint, 0.35) if has_upgrades else top_tint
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
		_top_elapsed += delta
		top_sprite.frame = turret_data.top_visuals.get_frame_at_time(_top_elapsed)


## Equips an UpgradeItemData onto this placed turret.
## - UpgradeModifierData: additively stacks fire rate, bullet speed, multishot, damage, AoE, and DoTs.
## - TurretData: swaps the turret visuals and projectile sprite/scene while preserving all additive upgrades.
func apply_upgrade(upgrade: UpgradeItemData) -> bool:
	if upgrade == null:
		return false
	_ensure_unique_runtime_data()
	if turret_data == null:
		return false

	if upgrade is UpgradeModifierData:
		var mod: UpgradeModifierData = upgrade as UpgradeModifierData
		turret_data.fire_cooldown = maxf(0.08, turret_data.fire_cooldown * mod.fire_cooldown_multiplier)
		turret_data.bullets_per_shot = mini(12, turret_data.bullets_per_shot + mod.extra_bullets)

		if turret_data.projectile_data == null:
			turret_data.projectile_data = ProjectileData.new()
		var proj: ProjectileData = turret_data.projectile_data
		proj.speed = minf(1200.0, proj.speed + mod.projectile_speed_bonus)
		proj.damage += mod.bonus_damage
		proj.splash_radius = minf(256.0, proj.splash_radius + mod.splash_radius_bonus)
		proj.splash_damage += mod.splash_damage_bonus

		turret_data.applied_upgrade_colors.append(mod.accent_color)
		apply_turret_data(turret_data)
		_play_upgrade_pop()
		queue_redraw()
		upgraded.emit(mod)
		return true

	if upgrade is TurretData:
		var replacement: TurretData = upgrade as TurretData
		turret_data.item_name = replacement.item_name
		turret_data.short_tag = replacement.short_tag
		turret_data.tier = replacement.tier
		turret_data.accent_color = replacement.accent_color
		turret_data.footprint_size = replacement.get_footprint_size()
		turret_data.ground_visuals = replacement.ground_visuals.clone() if replacement.ground_visuals != null else null
		if replacement.base_visuals != null:
			turret_data.base_visuals = replacement.base_visuals.clone()
		if replacement.top_visuals != null:
			turret_data.top_visuals = replacement.top_visuals.clone()
		turret_data.top_facing_offset_degrees = replacement.top_facing_offset_degrees
		turret_data.muzzle_offset = replacement.muzzle_offset
		turret_data.rotate_top = replacement.rotate_top
		turret_data.rotation_speed = replacement.rotation_speed
		if replacement.projectile_scene != null:
			turret_data.projectile_scene = replacement.projectile_scene

		if replacement.projectile_data != null:
			_base_projectile_speed = replacement.projectile_data.speed
			if turret_data.projectile_data == null:
				turret_data.projectile_data = replacement.projectile_data.clone_data()
			else:
				var target_proj: ProjectileData = turret_data.projectile_data
				var src_proj: ProjectileData = replacement.projectile_data
				target_proj.delivery_mode = src_proj.delivery_mode
				target_proj.beam_length = src_proj.beam_length
				target_proj.beam_width = src_proj.beam_width
				target_proj.beam_loop_start_frame = src_proj.beam_loop_start_frame
				target_proj.dot_damage_per_tick = src_proj.dot_damage_per_tick
				target_proj.dot_tick_interval = src_proj.dot_tick_interval
				target_proj.dot_duration = src_proj.dot_duration
				if src_proj.visuals != null:
					target_proj.visuals = src_proj.visuals.clone()

		apply_turret_data(turret_data)
		_play_upgrade_pop()
		queue_redraw()
		upgraded.emit(replacement)
		return true

	return false


## Highlights or unhighlights this turret when it is the active target for equipping a carried upgrade.
func set_upgrade_focus(focused: bool, focus_color: Color = Color.WHITE) -> void:
	if _is_preview or focus_highlight == null:
		return
	focus_highlight.set_focused(focused, focus_color)


## Sets the visual vertical offset so the turret sits squarely on top of the raised buildable platform.
func set_platform_elevation(elevation: float) -> void:
	_platform_elevation = elevation
	_apply_elevation()


func _compute_upgrade_blend_color(data: TurretData) -> Color:
	if data == null or data.applied_upgrade_colors.is_empty():
		return Color.WHITE
	var r: float = 0.0
	var g: float = 0.0
	var b: float = 0.0
	for col: Color in data.applied_upgrade_colors:
		r += col.r
		g += col.g
		b += col.b
	var inv: float = 1.0 / float(data.applied_upgrade_colors.size())
	return Color(r * inv, g * inv, b * inv, 1.0)


func _ensure_unique_runtime_data() -> void:
	if _is_preview or turret_data == null:
		return
	var t_copy: TurretData = turret_data.duplicate(false) as TurretData
	t_copy.applied_upgrade_colors = turret_data.applied_upgrade_colors.duplicate()
	if turret_data.projectile_data != null:
		t_copy.projectile_data = turret_data.projectile_data.clone_data()
	turret_data = t_copy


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
	if _is_preview:
		return

	if turret_data == null or turret_data.applied_upgrade_colors.is_empty():
		return
	var colors: Array[Color] = turret_data.applied_upgrade_colors
	var pip_count: int = mini(colors.size(), 6)
	var spacing: float = 4.5
	var start_x: float = -float(pip_count - 1) * spacing * 0.5
	var fp_y: float = float(turret_data.get_footprint_size().y)
	var pip_y: float = 12.0 * fp_y + 4.0
	for i: int in range(pip_count):
		var col: Color = colors[colors.size() - pip_count + i]
		var center: Vector2 = Vector2(start_x + float(i) * spacing, pip_y)
		draw_circle(center, 2.2, Color(0.05, 0.06, 0.08, 0.9))
		draw_circle(center, 1.6, col)


func _is_beam_turret() -> bool:
	return turret_data != null and turret_data.projectile_data != null and turret_data.projectile_data.delivery_mode == ProjectileData.DeliveryMode.BEAM


func _on_projectile_fired(projectile_scene: PackedScene, proj_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2) -> void:
	projectile_fired.emit(projectile_scene, proj_data, muzzle_pos, direction)
