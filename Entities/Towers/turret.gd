class_name Turret
extends Node2D
## Placeable defense turret composed of two separate Sprite2D nodes (BaseSprite + rotating TopSprite)
## and a TurretAttackComponent. Supports additive upgrades (faster bullets, more bullets, DoT effects)
## as well as turret swaps that replace visuals and projectile sprite while preserving stacked upgrades.

## Emitted when the turret fires a projectile so DefenseLevel spawns it in the projectile layer.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when an upgrade item is equipped onto this turret.
signal upgraded(upgrade: UpgradeItemData)

const DEFAULT_PROJECTILE_SCENE: PackedScene = preload("res://Entities/Towers/turret_projectile.tscn")

## Active data resource defining this turret's stats, visuals, and projectile.
@export var turret_data: TurretData = preload("res://Resources/Turrets/turret_default.tres")
## Maximum angular error (in degrees) between the turret barrel and the target before firing.
@export_range(1.0, 30.0, 1.0) var aim_tolerance_degrees: float = 5.0
## Rotation offset in degrees for the turret top art (90 = up-facing art, 0 = right-facing art).
@export_range(-180.0, 180.0, 90.0) var top_facing_offset_degrees: float = 90.0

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
var _is_upgrade_focused: bool = false
var _upgrade_focus_color: Color = Color.WHITE
var _base_sprite_pos: Vector2 = Vector2.ZERO
var _top_sprite_pos: Vector2 = Vector2.ZERO
var _pop_tween: Tween = null
var _base_total_frames: int = 1
var _base_animate: bool = false
var _base_anim_fps: float = 0.0
var _base_frame_timer: float = 0.0
var _base_current_frame: int = 0
var _top_total_frames: int = 1
var _top_animate: bool = false
var _top_anim_fps: float = 0.0
var _top_frame_timer: float = 0.0
var _top_current_frame: int = 0


func _ready() -> void:
	if base_sprite != null:
		_base_sprite_pos = base_sprite.position
	if top_sprite != null:
		_top_sprite_pos = top_sprite.position
	attack_component.fire_requested.connect(_on_fire_requested)
	_ensure_unique_runtime_data()
	apply_turret_data(turret_data)
	_apply_elevation()
	set_physics_process(not _is_preview)


## Enables or disables ghost preview mode (disables targeting/firing for placement previews).
func set_preview_mode(enabled: bool) -> void:
	_is_preview = enabled
	set_physics_process(not _is_preview)
	if _is_preview and top_sprite != null:
		top_sprite.rotation = 0.0
	queue_redraw()


func _physics_process(delta: float) -> void:
	_advance_sprite_animations(delta)
	attack_component.tick_cooldown(delta)

	var origin: Vector2 = top_sprite.global_position
	_current_target = attack_component.find_nearest_target(origin)

	if _current_target != null and is_instance_valid(_current_target):
		var target_pos: Vector2 = _current_target.global_position
		if _current_target.has_method(&"get_target_position"):
			target_pos = _current_target.call(&"get_target_position")
		var desired_angle: float = (target_pos - origin).angle() + deg_to_rad(top_facing_offset_degrees)
		top_sprite.rotation = rotate_toward(top_sprite.rotation, desired_angle, _rotation_speed * delta)

		if absf(angle_difference(top_sprite.rotation, desired_angle)) <= deg_to_rad(aim_tolerance_degrees):
			attack_component.try_fire(_current_target)


## Applies a new or upgraded TurretData resource, updating visuals, fire rate, range, and projectile.
func apply_turret_data(data: TurretData) -> void:
	if data == null:
		return
	turret_data = data
	_rotation_speed = data.rotation_speed

	if attack_component != null:
		attack_component.configure_from_data(data)

	var upgrade_tint: Color = _compute_upgrade_blend_color(data)
	var has_upgrades: bool = not data.applied_upgrade_colors.is_empty()

	if base_sprite != null:
		var base_changed: bool = (data.base_texture != null and base_sprite.texture != data.base_texture)
		if data.base_texture != null:
			base_sprite.texture = data.base_texture
		base_sprite.modulate = data.base_tint.lerp(upgrade_tint, 0.22) if has_upgrades else data.base_tint
		base_sprite.hframes = maxi(1, data.base_hframes)
		base_sprite.vframes = maxi(1, data.base_vframes)
		_base_total_frames = base_sprite.hframes * base_sprite.vframes
		_base_animate = data.base_animate
		_base_anim_fps = data.base_animation_fps
		if not _base_animate or base_changed:
			_base_current_frame = clampi(data.base_frame, 0, _base_total_frames - 1)
			_base_frame_timer = 0.0
		else:
			_base_current_frame = _base_current_frame % _base_total_frames
		base_sprite.frame = _base_current_frame

	if top_sprite != null:
		var top_changed: bool = (data.top_texture != null and top_sprite.texture != data.top_texture)
		if data.top_texture != null:
			top_sprite.texture = data.top_texture
		top_sprite.modulate = data.top_tint.lerp(upgrade_tint, 0.35) if has_upgrades else data.top_tint
		top_sprite.hframes = maxi(1, data.top_hframes)
		top_sprite.vframes = maxi(1, data.top_vframes)
		_top_total_frames = top_sprite.hframes * top_sprite.vframes
		_top_animate = data.top_animate
		_top_anim_fps = data.top_animation_fps
		if not _top_animate or top_changed:
			_top_current_frame = clampi(data.top_frame, 0, _top_total_frames - 1)
			_top_frame_timer = 0.0
		else:
			_top_current_frame = _top_current_frame % _top_total_frames
		top_sprite.frame = _top_current_frame


func _advance_sprite_animations(delta: float) -> void:
	if base_sprite != null and _base_animate and _base_total_frames > 1 and _base_anim_fps > 0.0:
		var base_dur: float = 1.0 / _base_anim_fps
		_base_frame_timer += delta
		if _base_frame_timer >= base_dur:
			var base_steps: int = int(_base_frame_timer / base_dur)
			_base_frame_timer -= float(base_steps) * base_dur
			_base_current_frame = (_base_current_frame + base_steps) % _base_total_frames
			base_sprite.frame = _base_current_frame

	if top_sprite != null and _top_animate and _top_total_frames > 1 and _top_anim_fps > 0.0:
		var top_dur: float = 1.0 / _top_anim_fps
		_top_frame_timer += delta
		if _top_frame_timer >= top_dur:
			var top_steps: int = int(_top_frame_timer / top_dur)
			_top_frame_timer -= float(top_steps) * top_dur
			_top_current_frame = (_top_current_frame + top_steps) % _top_total_frames
			top_sprite.frame = _top_current_frame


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
		if mod.dot_damage_per_tick > 0 and mod.dot_duration > 0.0:
			proj.extra_dots.append({
				"damage": mod.dot_damage_per_tick,
				"interval": mod.dot_tick_interval,
				"duration": mod.dot_duration,
				"tag": mod.dot_tag,
				"color": mod.accent_color,
			})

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
		turret_data.ground_texture = replacement.ground_texture
		turret_data.ground_hframes = replacement.ground_hframes
		turret_data.ground_vframes = replacement.ground_vframes
		turret_data.ground_frame = replacement.ground_frame
		turret_data.ground_animate = replacement.ground_animate
		turret_data.ground_animation_fps = replacement.ground_animation_fps
		if replacement.base_texture != null:
			turret_data.base_texture = replacement.base_texture
		if replacement.top_texture != null:
			turret_data.top_texture = replacement.top_texture
		turret_data.base_tint = replacement.base_tint
		turret_data.base_hframes = replacement.base_hframes
		turret_data.base_vframes = replacement.base_vframes
		turret_data.base_frame = replacement.base_frame
		turret_data.base_animate = replacement.base_animate
		turret_data.base_animation_fps = replacement.base_animation_fps
		turret_data.top_tint = replacement.top_tint
		turret_data.top_hframes = replacement.top_hframes
		turret_data.top_vframes = replacement.top_vframes
		turret_data.top_frame = replacement.top_frame
		turret_data.top_animate = replacement.top_animate
		turret_data.top_animation_fps = replacement.top_animation_fps
		if replacement.projectile_scene != null:
			turret_data.projectile_scene = replacement.projectile_scene

		if replacement.projectile_data != null:
			if turret_data.projectile_data == null:
				turret_data.projectile_data = replacement.projectile_data.duplicate(false) as ProjectileData
			else:
				if replacement.projectile_data.texture != null:
					turret_data.projectile_data.texture = replacement.projectile_data.texture
				turret_data.projectile_data.tint = replacement.projectile_data.tint
				turret_data.projectile_data.hframes = replacement.projectile_data.hframes
				turret_data.projectile_data.vframes = replacement.projectile_data.vframes
				turret_data.projectile_data.frame = replacement.projectile_data.frame
				turret_data.projectile_data.animate = replacement.projectile_data.animate
				turret_data.projectile_data.animation_fps = replacement.projectile_data.animation_fps

		apply_turret_data(turret_data)
		_play_upgrade_pop()
		queue_redraw()
		upgraded.emit(replacement)
		return true

	return false


## Highlights or unhighlights this turret when it is the active target for equipping a carried upgrade.
func set_upgrade_focus(focused: bool, focus_color: Color = Color.WHITE) -> void:
	if _is_upgrade_focused == focused and _upgrade_focus_color == focus_color:
		return
	_is_upgrade_focused = focused
	_upgrade_focus_color = focus_color
	queue_redraw()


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
		var p_copy: ProjectileData = turret_data.projectile_data.duplicate(false) as ProjectileData
		p_copy.extra_dots = turret_data.projectile_data.extra_dots.duplicate(true)
		t_copy.projectile_data = p_copy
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

	if _is_upgrade_focused:
		var glow_fill: Color = Color(_upgrade_focus_color.r, _upgrade_focus_color.g, _upgrade_focus_color.b, 0.16)
		var focus_radius: float = 20.0
		draw_circle(Vector2.ZERO, focus_radius, glow_fill)
		draw_arc(Vector2.ZERO, focus_radius, 0.0, TAU, 36, _upgrade_focus_color, 1.8, true)
		# Crisp corner brackets around the focused turret.
		var r: float = 16.0
		var b: float = 5.0
		draw_line(Vector2(-r, -r), Vector2(-r + b, -r), _upgrade_focus_color, 2.0)
		draw_line(Vector2(-r, -r), Vector2(-r, -r + b), _upgrade_focus_color, 2.0)
		draw_line(Vector2(r, -r), Vector2(r - b, -r), _upgrade_focus_color, 2.0)
		draw_line(Vector2(r, -r), Vector2(r, -r + b), _upgrade_focus_color, 2.0)
		draw_line(Vector2(-r, r), Vector2(-r + b, r), _upgrade_focus_color, 2.0)
		draw_line(Vector2(-r, r), Vector2(-r, r - b), _upgrade_focus_color, 2.0)
		draw_line(Vector2(r, r), Vector2(r - b, r), _upgrade_focus_color, 2.0)
		draw_line(Vector2(r, r), Vector2(r, r - b), _upgrade_focus_color, 2.0)

	if turret_data == null or turret_data.applied_upgrade_colors.is_empty():
		return
	var colors: Array[Color] = turret_data.applied_upgrade_colors
	var pip_count: int = mini(colors.size(), 6)
	var spacing: float = 4.5
	var start_x: float = -float(pip_count - 1) * spacing * 0.5
	var pip_y: float = 16.0
	for i: int in range(pip_count):
		var col: Color = colors[colors.size() - pip_count + i]
		var center: Vector2 = Vector2(start_x + float(i) * spacing, pip_y)
		draw_circle(center, 2.2, Color(0.05, 0.06, 0.08, 0.9))
		draw_circle(center, 1.6, col)


func _on_fire_requested(target: Node2D, proj_data: ProjectileData) -> void:
	if target == null or not is_instance_valid(target):
		return
	var target_pos: Vector2 = target.global_position
	if target.has_method(&"get_target_position"):
		target_pos = target.call(&"get_target_position")

	var spawn_pos: Vector2 = muzzle.global_position
	var fire_dir: Vector2 = (target_pos - spawn_pos).normalized()
	if fire_dir.is_zero_approx():
		fire_dir = Vector2.RIGHT.rotated(top_sprite.rotation - deg_to_rad(top_facing_offset_degrees))

	var scene_to_spawn: PackedScene = DEFAULT_PROJECTILE_SCENE
	if turret_data != null and turret_data.projectile_scene != null:
		scene_to_spawn = turret_data.projectile_scene

	var count: int = turret_data.bullets_per_shot if turret_data != null else 1
	var spread_rad: float = deg_to_rad(turret_data.spread_angle_degrees) if turret_data != null else deg_to_rad(12.0)

	if count <= 1:
		projectile_fired.emit(scene_to_spawn, proj_data, spawn_pos, fire_dir)
		return

	var half_span: float = float(count - 1) * 0.5
	for i: int in range(count):
		var angle_offset: float = (float(i) - half_span) * spread_rad
		var volley_dir: Vector2 = fire_dir.rotated(angle_offset)
		projectile_fired.emit(scene_to_spawn, proj_data, spawn_pos, volley_dir)
