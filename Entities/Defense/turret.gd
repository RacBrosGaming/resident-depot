@tool
class_name Turret
extends Node2D
## Placeable defense turret composed of BaseSprite, optionally rotating TopSprite (with Muzzle + TurretBeam),
## TurretAttackComponent (targeting, cooldown, projectile/beam/zap combat), FocusHighlightComponent, and
## TurretAudioPlayer. Supports Lv1-Lv5 merging by placing identical turret copies.

## Emitted when the turret fires a projectile or zap arc so DefenseLevel spawns it in the projectile layer.
signal projectile_fired(projectile_scene: PackedScene, projectile_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2)
## Emitted when the turret is broken/dismantled by the defense player so DefenseLevel cleans up cells and grants rewards.
signal turret_broken(turret: Turret)

const IDLE_RESET_DELAY: float = 0.5
const MAX_LEVEL_PIP_COLOR: Color = Color(1.0, 0.84, 0.2, 1.0)
const ZAP_CHARGE_TINT: Color = Color(0.65, 1.35, 1.5, 1.0)
const BREAK_REWARD_NONE_COLOR: Color = Color(0.75, 0.78, 0.82, 0.95)
const BREAK_REWARD_HEAL_COLOR: Color = Color(0.38, 0.95, 0.5, 1.0)
const BREAK_REWARD_MAX_COLOR: Color = Color(1.0, 0.86, 0.28, 1.0)
const BREAK_BORDER_TARGETED_COLOR: Color = Color(1.0, 0.24, 0.24, 1.0)
const BREAK_BORDER_IDLE_COLOR: Color = Color(1.0, 0.52, 0.28, 0.8)
const UPGRADE_BADGE_TEXT_COLOR: Color = Color(0.55, 0.95, 1.0, 1.0)
const UPGRADE_BORDER_TARGETED_COLOR: Color = Color(0.45, 0.92, 1.0, 1.0)
const UPGRADE_BORDER_IDLE_COLOR: Color = Color(0.35, 0.78, 0.92, 0.75)
const BEAM_SCENE: PackedScene = preload("res://Entities/Defense/turret_beam.tscn")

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
@onready var fire_audio_player: TurretAudioPlayer = $FireAudioPlayer
@onready var break_ui_layer: Node2D = $UILayer
@onready var break_reward_label: Label = $UILayer/BreakRewardLabel

## Logical top-left anchor grid cell where this turret is currently placed.
var grid_cell: Vector2i = Vector2i(-1, -1)
## All logical grid cells occupied by this turret's footprint.
var occupied_cells: Array[Vector2i] = []
## Current turret level (1..TurretData.MAX_LEVEL).
var level: int = TurretData.MIN_LEVEL

var _base_turret_data: TurretData = null
var _rotation_speed: float = 0.0
var _current_target: Node2D = null
var _is_preview: bool = false
var _is_broken: bool = false
var _pop_tween: Tween = null
var _base_elapsed: float = 0.0
var _top_elapsed: float = 0.0
var _idle_time: float = 0.0
var _beam_nodes: Array[TurretBeam] = []
var _base_break_stylebox: StyleBox = null


func _ready() -> void:
	if turret_beam != null:
		_beam_nodes = [turret_beam]
	if break_reward_label != null:
		_base_break_stylebox = break_reward_label.get_theme_stylebox(&"normal")
	if break_ui_layer != null:
		break_ui_layer.visible = false
	if Engine.is_editor_hint():
		_connect_editor_signals(turret_data)
		apply_turret_data(turret_data)
		set_physics_process(false)
		return
	attack_component.projectile_fired.connect(_on_projectile_fired)
	attack_component.zap_charge_changed.connect(_on_zap_charge_changed)
	_initialize_runtime_data()
	apply_turret_data(turret_data)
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
		if fire_audio_player != null:
			fire_audio_player.stop_immediately(turret_data)
		if attack_component != null:
			attack_component.reset_state()
	queue_redraw()


## Returns true if this turret has reached TurretData.MAX_LEVEL.
func is_max_level() -> bool:
	return level >= TurretData.MAX_LEVEL


## Returns true if this turret occupies a large multi-cell footprint (e.g. 2x2).
func is_large_turret() -> bool:
	if turret_data == null:
		return false
	var fp: Vector2i = turret_data.get_footprint_size()
	return fp.x * fp.y > 1


## Computes the door HP / Max HP reward granted for breaking this turret at its current level and size.
## Returns { "heal": int, "max_hp": int, "text": String }.
func get_break_reward_info() -> Dictionary:
	var mult: int = 2 if is_large_turret() else 1
	match level:
		2:
			var amt: int = 1 * mult
			return { "heal": amt, "max_hp": 0, "text": "+%d HP" % amt }
		3:
			var amt: int = 2 * mult
			return { "heal": amt, "max_hp": 0, "text": "+%d HP" % amt }
		4:
			var amt: int = 3 * mult
			return { "heal": amt, "max_hp": 0, "text": "+%d HP" % amt }
		5:
			var amt: int = 2 * mult
			return { "heal": amt, "max_hp": amt, "text": "+%d MAX" % amt }
		_:
			return { "heal": 0, "max_hp": 0, "text": "+0 HP" }


## Shows or hides the Break Mode reward overlay badge on this turret.
func set_break_overlay_visible(visible_state: bool, is_targeted: bool = false) -> void:
	if break_ui_layer == null or break_reward_label == null:
		return
	if _is_preview or _is_broken or not visible_state:
		break_ui_layer.visible = false
		return

	var info: Dictionary = get_break_reward_info()
	var heal_amt: int = int(info["heal"])
	var max_amt: int = int(info["max_hp"])
	break_reward_label.text = String(info["text"])

	var text_color: Color = BREAK_REWARD_NONE_COLOR
	if max_amt > 0:
		text_color = BREAK_REWARD_MAX_COLOR
	elif heal_amt > 0:
		text_color = BREAK_REWARD_HEAL_COLOR
	break_reward_label.add_theme_color_override(&"font_color", text_color)

	if _base_break_stylebox is StyleBoxFlat:
		var styled: StyleBoxFlat = _base_break_stylebox.duplicate() as StyleBoxFlat
		styled.border_color = BREAK_BORDER_TARGETED_COLOR if is_targeted else BREAK_BORDER_IDLE_COLOR
		break_reward_label.add_theme_stylebox_override(&"normal", styled)

	break_ui_layer.visible = true


## Shows or hides the Upgrade Mode badge (e.g. "LV1->2") on this turret while carrying a matching copy.
func set_upgrade_overlay_visible(visible_state: bool, is_targeted: bool = false) -> void:
	if break_ui_layer == null or break_reward_label == null:
		return
	if _is_preview or _is_broken or not visible_state or is_max_level():
		break_ui_layer.visible = false
		return

	break_reward_label.text = "LV%d->%d" % [level, level + 1]
	break_reward_label.add_theme_color_override(&"font_color", UPGRADE_BADGE_TEXT_COLOR)

	if _base_break_stylebox is StyleBoxFlat:
		var styled: StyleBoxFlat = _base_break_stylebox.duplicate() as StyleBoxFlat
		styled.border_color = UPGRADE_BORDER_TARGETED_COLOR if is_targeted else UPGRADE_BORDER_IDLE_COLOR
		break_reward_label.add_theme_stylebox_override(&"normal", styled)

	break_ui_layer.visible = true


## Breaks/dismantles this turret, stopping active beams/SFX, emitting turret_broken, and freeing the node.
func break_turret() -> void:
	if _is_preview or _is_broken:
		return
	_is_broken = true
	set_physics_process(false)
	_set_beam_active(false)
	if fire_audio_player != null:
		fire_audio_player.stop_immediately(turret_data)
	if focus_highlight != null:
		focus_highlight.set_focused(false)
	if break_ui_layer != null:
		break_ui_layer.visible = false
	turret_broken.emit(self)
	queue_free()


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
	if attack_component.is_zap_mode():
		_set_beam_active(false)
		if turret_data != null and not turret_data.rotate_top:
			top_sprite.rotation = 0.0
		attack_component.process_zap(delta, origin, _get_cage_radius())
		return

	_current_target = attack_component.find_nearest_target(origin)

	if _current_target != null and is_instance_valid(_current_target) and turret_data != null:
		_idle_time = 0.0
		var target_pos: Vector2 = TurretAttackComponent.get_target_position(_current_target)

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

		if attack_component.is_beam_mode():
			if not _beam_nodes.is_empty():
				_orient_beams(aim_dir)
				_set_beam_active(is_aimed)
				if is_aimed:
					for beam: TurretBeam in _beam_nodes:
						if beam != null and is_instance_valid(beam):
							beam.advance_visuals(delta)
					attack_component.try_tick_beams(_beam_nodes)
		else:
			_set_beam_active(false)
			if is_aimed:
				attack_component.try_fire(_current_target, muzzle.global_position, aim_dir)
	else:
		_set_beam_active(false)
		_idle_time += delta
		if _idle_time >= IDLE_RESET_DELAY and (turret_data == null or turret_data.rotate_top):
			var idle_angle: float = snappedf(top_sprite.rotation, PI * 0.5)
			top_sprite.rotation = rotate_toward(top_sprite.rotation, idle_angle, _rotation_speed * delta)


## Applies a TurretData resource, updating visuals, fire rate, range, and projectile/beam config.
func apply_turret_data(data: TurretData) -> void:
	if turret_data != data:
		turret_data = data
		return
	if attack_component != null:
		attack_component.reset_state()
	if data == null:
		SpriteVisualData.clear_sprite(base_sprite)
		SpriteVisualData.clear_sprite(top_sprite)
		if muzzle != null:
			muzzle.position = Vector2(0.0, -12.0)
		if turret_beam != null:
			turret_beam.set_active(false)
		if fire_audio_player != null:
			fire_audio_player.stop_immediately()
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
		if not Engine.is_editor_hint() and not _is_preview and attack_component != null and attack_component.is_beam_mode():
			_sync_beam_nodes(data)
		else:
			_clear_extra_beams()
			turret_beam.set_active(false)
			if fire_audio_player != null:
				fire_audio_player.stop_immediately(data)

	_base_elapsed = _apply_sprite_visual(base_sprite, data.base_visuals, _base_elapsed)
	_top_elapsed = _apply_sprite_visual(top_sprite, data.top_visuals, _top_elapsed)
	queue_redraw()


func _apply_sprite_visual(sprite: Sprite2D, visual: SpriteVisualData, prev_elapsed: float) -> float:
	if sprite == null:
		return 0.0
	var tex_changed: bool = (visual != null and visual.texture != null and sprite.texture != visual.texture)
	if visual != null and visual.texture != null:
		visual.apply_to_sprite(sprite)
	else:
		SpriteVisualData.clear_sprite(sprite, visual.tint if visual != null else Color.WHITE)
	var next_elapsed: float = 0.0 if (visual == null or not visual.is_animated() or tex_changed) else prev_elapsed
	if visual != null:
		sprite.frame = visual.get_frame_at_time(next_elapsed)
	return next_elapsed


func _set_beam_active(active: bool) -> void:
	for beam: TurretBeam in _beam_nodes:
		if beam != null and is_instance_valid(beam):
			beam.set_active(active)
	if fire_audio_player != null and not _is_preview:
		fire_audio_player.set_beam_active(active, turret_data)


func _sync_beam_nodes(data: TurretData) -> void:
	if turret_beam == null or muzzle == null or data == null:
		return
	if _beam_nodes.is_empty():
		_beam_nodes = [turret_beam]
	var desired_count: int = maxi(1, data.bullets_per_shot)
	while _beam_nodes.size() < desired_count:
		var extra: TurretBeam = BEAM_SCENE.instantiate() as TurretBeam
		if extra == null:
			break
		muzzle.add_child(extra)
		_beam_nodes.append(extra)
	while _beam_nodes.size() > desired_count:
		var removed: TurretBeam = _beam_nodes.pop_back()
		if removed != null and removed != turret_beam and is_instance_valid(removed):
			removed.queue_free()
	for beam: TurretBeam in _beam_nodes:
		if beam != null and is_instance_valid(beam):
			beam.configure(data.projectile_data)
	_orient_beams(Vector2.RIGHT)


func _clear_extra_beams() -> void:
	while _beam_nodes.size() > 1:
		var removed: TurretBeam = _beam_nodes.pop_back()
		if removed != null and removed != turret_beam and is_instance_valid(removed):
			removed.queue_free()


func _orient_beams(aim_dir: Vector2) -> void:
	if turret_data == null or _beam_nodes.is_empty():
		return
	var count: int = _beam_nodes.size()
	var spread_rad: float = deg_to_rad(turret_data.spread_angle_degrees)
	var half_span: float = float(count - 1) * 0.5
	var base_local: float = -deg_to_rad(turret_data.top_facing_offset_degrees)
	var base_global: float = aim_dir.angle()
	for i: int in range(count):
		var beam: TurretBeam = _beam_nodes[i]
		if beam == null or not is_instance_valid(beam):
			continue
		var angle_offset: float = (float(i) - half_span) * spread_rad
		if turret_data.rotate_top:
			beam.rotation = base_local + angle_offset
		else:
			beam.global_rotation = base_global + angle_offset


func _get_cage_radius() -> float:
	var fp: Vector2i = turret_data.get_footprint_size() if turret_data != null else Vector2i.ONE
	return 12.0 * float(maxi(1, maxi(fp.x, fp.y))) * absf(global_scale.x)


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
		var anim_speed_mult: float = 2.0 if (attack_component != null and attack_component.is_zap_charging()) else 1.0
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
	return true


func _initialize_runtime_data() -> void:
	if _is_preview or turret_data == null:
		return
	_base_turret_data = turret_data.clone_item() as TurretData
	_base_turret_data.level = TurretData.MIN_LEVEL
	level = clampi(turret_data.level, TurretData.MIN_LEVEL, TurretData.MAX_LEVEL)
	turret_data = _base_turret_data.build_for_level(level)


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


func _on_zap_charge_changed(is_charging: bool, charge_ratio: float) -> void:
	if top_sprite == null:
		return
	var base_tint: Color = turret_data.top_visuals.tint if turret_data != null and turret_data.top_visuals != null else Color.WHITE
	if is_charging:
		top_sprite.modulate = base_tint.lerp(ZAP_CHARGE_TINT, charge_ratio)
	else:
		top_sprite.modulate = base_tint


func _on_projectile_fired(projectile_scene: PackedScene, proj_data: ProjectileData, muzzle_pos: Vector2, direction: Vector2) -> void:
	if fire_audio_player != null and not _is_preview:
		fire_audio_player.play_one_shot(turret_data)
	projectile_fired.emit(projectile_scene, proj_data, muzzle_pos, direction)
