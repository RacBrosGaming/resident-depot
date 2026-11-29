@tool
class_name TurretData
extends UpgradeItemData
## Data resource defining a placeable defense turret's identity, base Lv1 combat stats,
## per-level perk progression (Lv2-Lv5), visuals (base + top), and projectile configuration.
## Placing on empty cells builds a Lv1 turret; placing an identical copy onto an existing
## turret of the same type upgrades it by +1 level up to MAX_LEVEL (5).

const MIN_LEVEL: int = 1
const MAX_LEVEL: int = 5

@export_group("Combat")
## Seconds between shots at Lv1 (lower = faster fire rate).
@export_range(0.05, 10.0, 0.05) var fire_cooldown: float = 0.75
## Maximum targeting radius in pixels.
@export_range(48.0, 640.0, 8.0) var detection_range: float = 200.0
## Rotation speed of the turret top in radians per second.
@export_range(1.0, 40.0, 0.5) var rotation_speed: float = 14.0
## Maximum angular error (in degrees) between the turret barrel and the target before firing.
@export_range(1.0, 30.0, 1.0) var aim_tolerance_degrees: float = 5.0
## Number of projectiles fired per shot at Lv1 (1 = single shot, >1 = spread volley).
@export_range(1, 12, 1) var bullets_per_shot: int = 1
## Angular spread in degrees between adjacent projectiles in a multi-bullet volley.
@export_range(0.0, 45.0, 1.0) var spread_angle_degrees: float = 12.0
## Projectile definition fired by this turret.
@export var projectile_data: ProjectileData
## Optional custom projectile scene override (defaults to turret_projectile.tscn).
@export var projectile_scene: PackedScene

@export_group("Level Progression")
## Optional per-level perks unlocked cumulatively at Lv2 (index 0), Lv3 (index 1), Lv4 (index 2), and Lv5 (index 3).
## Base damage (and DoT tick damage) automatically scale linearly by level (LvN = N x base damage).
@export var level_upgrades: Array[TurretLevelData] = []

@export_group("Turret Visuals")
## Sprite sheet / animation visuals for the stationary turret base Sprite2D.
@export var base_visuals: SpriteVisualData:
	set(value):
		base_visuals = value
		emit_changed()
## Sprite sheet / animation visuals for the rotating turret top Sprite2D.
@export var top_visuals: SpriteVisualData:
	set(value):
		top_visuals = value
		emit_changed()
## Rotation offset in degrees for the turret top art (90 = up-facing art, 0 = right-facing art).
@export_range(-180.0, 180.0, 90.0) var top_facing_offset_degrees: float = 90.0
## Local offset of the projectile muzzle relative to TopSprite (e.g. (0, -12) for 24x24, (0, -24) for 48x48).
@export var muzzle_offset: Vector2 = Vector2(0.0, -12.0):
	set(value):
		muzzle_offset = value
		emit_changed()
## When false, TopSprite stays upright (0 deg) instead of rotating toward targets (e.g. stationary electric cage).
@export var rotate_top: bool = true:
	set(value):
		rotate_top = value
		emit_changed()

@export_group("Audio")
## Sound effect played when firing (one-shot per projectile/zap, or looped while a BEAM turret fires).
@export var fire_sfx: AudioStream
## Base playback volume in decibels for fire_sfx.
@export_range(-40.0, 12.0, 0.5) var fire_sfx_volume_db: float = 0.0
## Random pitch variation (+/-) applied to one-shot fire_sfx playback (0 = fixed pitch).
@export_range(0.0, 0.5, 0.01) var fire_sfx_pitch_variation: float = 0.08
## Duration in seconds to fade out looping beam audio when a BEAM turret stops firing.
@export_range(0.0, 2.0, 0.05) var beam_fade_out_duration: float = 0.25

## Runtime level of this turret instance (1..MAX_LEVEL).
var level: int = MIN_LEVEL
## Stable runtime identifier preserved across clones to match identical turret types for merging.
var turret_id: String = ""


func _init() -> void:
	item_name = "Basic Turret"
	short_tag = "TUR"
	accent_color = Color(0.55, 0.85, 1.0, 1.0)
	if top_visuals == null:
		top_visuals = SpriteVisualData.new()
		top_visuals.offset = Vector2(0.0, -2.0)


## Returns a stable identifier for this turret archetype, preserved across runtime clones.
func get_turret_id() -> String:
	if not turret_id.is_empty():
		return turret_id
	if not resource_path.is_empty():
		return resource_path
	return "%s|%s" % [item_name, short_tag]


## Returns true if other represents the same turret archetype (eligible for level merging).
func is_same_turret_type(other: TurretData) -> bool:
	if other == null:
		return false
	return get_turret_id() == other.get_turret_id()


## Creates a deep runtime copy including nested ProjectileData, visuals, level_upgrades, and stable turret_id.
func clone_item() -> UpgradeItemData:
	var copy: TurretData = super.clone_item() as TurretData
	copy.turret_id = get_turret_id()
	copy.level = clampi(level, MIN_LEVEL, MAX_LEVEL)
	var cloned_levels: Array[TurretLevelData] = []
	for entry: TurretLevelData in level_upgrades:
		if entry != null:
			cloned_levels.append(entry.clone_level_data())
		else:
			cloned_levels.append(null)
	copy.level_upgrades = cloned_levels
	if base_visuals != null:
		copy.base_visuals = base_visuals.clone()
	if top_visuals != null:
		copy.top_visuals = top_visuals.clone()
	if projectile_data != null:
		copy.projectile_data = projectile_data.clone_data()
	return copy


## Builds a runtime TurretData scaled from this Lv1 base definition to target_level (1..MAX_LEVEL).
## Scales direct damage and DoT tick damage linearly by level, then applies cumulative level_upgrades perks.
func build_for_level(target_level: int) -> TurretData:
	var clamped_level: int = clampi(target_level, MIN_LEVEL, MAX_LEVEL)
	var scaled: TurretData = clone_item() as TurretData
	scaled.level = clamped_level

	var cooldown_mult: float = 1.0
	var damage_mult: float = 1.0
	var extra_bullets: int = 0
	var speed_bonus: float = 0.0
	var pierce_bonus: int = 0
	var splash_radius_bonus: float = 0.0
	var splash_damage_bonus: int = 0
	var beam_length_bonus: float = 0.0
	var beam_width_bonus: float = 0.0

	var perk_count: int = mini(clamped_level - 1, level_upgrades.size())
	for i: int in range(perk_count):
		var perk: TurretLevelData = level_upgrades[i]
		if perk == null:
			continue
		cooldown_mult *= perk.fire_cooldown_multiplier
		damage_mult *= perk.damage_multiplier
		extra_bullets += perk.extra_bullets
		speed_bonus += perk.projectile_speed_bonus
		pierce_bonus += perk.pierce_bonus
		splash_radius_bonus += perk.splash_radius_bonus
		splash_damage_bonus += perk.splash_damage_bonus
		beam_length_bonus += perk.beam_length_bonus
		beam_width_bonus += perk.beam_width_bonus

	scaled.fire_cooldown = maxf(0.08, fire_cooldown * cooldown_mult)
	scaled.bullets_per_shot = mini(12, bullets_per_shot + extra_bullets)

	if scaled.projectile_data != null:
		var proj: ProjectileData = scaled.projectile_data
		if proj.damage > 0:
			proj.damage = maxi(1, roundi(float(proj.damage * clamped_level) * damage_mult))
		if proj.dot_damage_per_tick > 0:
			proj.dot_damage_per_tick = maxi(1, roundi(float(proj.dot_damage_per_tick * clamped_level) * damage_mult))
		proj.speed = minf(1200.0, proj.speed + speed_bonus)
		proj.pierce_count = clampi(proj.pierce_count + pierce_bonus, 1, 64)
		proj.splash_radius = minf(256.0, proj.splash_radius + splash_radius_bonus)
		if splash_damage_bonus > 0:
			proj.splash_damage += splash_damage_bonus
		proj.beam_length = clampf(proj.beam_length + beam_length_bonus, 16.0, 320.0)
		proj.beam_width = clampf(proj.beam_width + beam_width_bonus, 4.0, 96.0)

	return scaled
