class_name TurretBeam
extends Area2D
## Continuous muzzle-attached beam/stream attack (e.g., flamethrower) driven by ProjectileData.
## Extends along local +X from the parent Muzzle, supports ignite + looping sprite animations
## with a Line2D fallback, scales length/width with upgrades, and ticks damage + DoTs on all
## overlapping zombies via ProjectileData.apply_hit_to_zombie().

const MAX_BEAM_LENGTH: float = 320.0
const MAX_BEAM_WIDTH: float = 96.0
const EXTRA_BULLET_WIDTH_BONUS: float = 6.0
const SPEED_TO_LENGTH_FACTOR: float = 0.15

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var fallback_line: Line2D = $FallbackLine

var projectile_data: ProjectileData = null

var _is_active: bool = false
var _anim_elapsed: float = 0.0
var _effective_length: float = 72.0
var _effective_width: float = 20.0


func _ready() -> void:
	if collision_shape != null and collision_shape.shape != null:
		collision_shape.shape = collision_shape.shape.duplicate()
	visible = false
	monitoring = false


## Configures the beam geometry and visuals from ProjectileData plus stacked turret upgrades.
func configure(data: ProjectileData, extra_bullets: int = 0, base_speed: float = 190.0) -> void:
	projectile_data = data
	if projectile_data == null:
		set_active(false)
		return

	var speed_bonus: float = maxf(0.0, projectile_data.speed - base_speed)
	_effective_length = clampf(projectile_data.beam_length + speed_bonus * SPEED_TO_LENGTH_FACTOR, 16.0, MAX_BEAM_LENGTH)
	_effective_width = clampf(projectile_data.beam_width + float(maxi(0, extra_bullets)) * EXTRA_BULLET_WIDTH_BONUS, 4.0, MAX_BEAM_WIDTH)

	_sync_hitbox()
	_sync_visuals()


## Turns the beam on or off. Enabling restarts the ignite animation from frame 0.
func set_active(active: bool) -> void:
	if _is_active == active:
		return
	_is_active = active
	visible = active
	monitoring = active
	if active:
		_anim_elapsed = 0.0
		_update_animation_frame()


## Returns true while the beam is actively firing.
func is_active() -> bool:
	return _is_active


## Advances the beam sprite animation (plays ignite frames 0..loop_start-1 once, then loops).
func advance_visuals(delta: float) -> void:
	if not _is_active:
		return
	_anim_elapsed += delta
	_update_animation_frame()


## Applies one damage/splash/DoT tick to every unique valid zombie currently inside the beam.
## Returns true if at least one zombie was hit.
func apply_tick_damage() -> bool:
	if not _is_active or projectile_data == null:
		return false

	var hit_zombies: Array[Zombie] = []
	for area: Area2D in get_overlapping_areas():
		if area == null or not is_instance_valid(area):
			continue
		var zombie: Zombie = area.get_parent() as Zombie
		if zombie == null or not is_instance_valid(zombie) or hit_zombies.has(zombie):
			continue
		hit_zombies.append(zombie)

	var tree: SceneTree = get_tree()
	for zombie: Zombie in hit_zombies:
		if is_instance_valid(zombie):
			projectile_data.apply_hit_to_zombie(zombie, zombie.get_target_position(), tree)

	return not hit_zombies.is_empty()


func _sync_hitbox() -> void:
	if collision_shape == null:
		return
	var rect: RectangleShape2D = collision_shape.shape as RectangleShape2D
	if rect == null:
		rect = RectangleShape2D.new()
		collision_shape.shape = rect
	rect.size = Vector2(_effective_length, _effective_width)
	collision_shape.position = Vector2(_effective_length * 0.5, 0.0)


func _sync_visuals() -> void:
	if projectile_data == null:
		return

	var vis: SpriteVisualData = projectile_data.visuals
	var has_texture: bool = (vis != null and vis.texture != null)

	if sprite != null:
		sprite.visible = has_texture
		if has_texture:
			vis.apply_to_sprite(sprite)
			sprite.centered = false
			var tex_size: Vector2 = vis.texture.get_size()
			var frame_w: float = maxf(1.0, tex_size.x / float(maxi(1, vis.hframes)))
			var frame_h: float = maxf(1.0, tex_size.y / float(maxi(1, vis.vframes)))
			sprite.offset = Vector2(0.0, -frame_h * 0.5) + vis.offset
			sprite.scale = Vector2(_effective_length / frame_w, _effective_width / frame_h)
			_update_animation_frame()

	if fallback_line != null:
		fallback_line.visible = not has_texture
		if not has_texture:
			fallback_line.points = PackedVector2Array([Vector2.ZERO, Vector2(_effective_length, 0.0)])
			fallback_line.width = _effective_width
			var line_color: Color = vis.tint if vis != null and vis.tint != Color.WHITE else Color(1.0, 0.45, 0.15, 0.85)
			fallback_line.default_color = line_color


func _update_animation_frame() -> void:
	if sprite == null or not sprite.visible or projectile_data == null or projectile_data.visuals == null:
		return
	var vis: SpriteVisualData = projectile_data.visuals
	var total_frames: int = maxi(1, vis.hframes * vis.vframes)
	if not vis.is_animated():
		sprite.frame = clampi(vis.frame, 0, total_frames - 1)
		return

	var loop_start: int = clampi(projectile_data.beam_loop_start_frame, 0, total_frames - 1)
	var raw_frame: int = int(floor(_anim_elapsed * maxf(0.1, vis.animation_fps)))
	if raw_frame < loop_start:
		sprite.frame = raw_frame
	else:
		var loop_len: int = maxi(1, total_frames - loop_start)
		sprite.frame = loop_start + ((raw_frame - loop_start) % loop_len)
