@tool
class_name TowerData
extends UpgradeItemData
## Data resource defining a placeable defense tower's identity, base Lv1 combat stats,
## per-level perks (Lv2-Lv5), native Texture2D/SpriteFrames visuals, and typed AttackData.

const MIN_LEVEL: int = 1
const MAX_LEVEL: int = 5

@export_group("Combat")
## Seconds between shots/ticks at Lv1 (lower = faster fire rate).
@export_range(0.05, 10.0, 0.05) var fire_cooldown: float = 0.75
## Maximum targeting radius in pixels (drives Tower's scene-authored RangeDetector Area2D).
@export_range(48.0, 640.0, 8.0) var detection_range: float = 108.0:
	set(value):
		detection_range = value
		emit_changed()
## Rotation speed of the tower top in radians per second.
@export_range(1.0, 40.0, 0.5) var rotation_speed: float = 14.0
## Maximum angular error (in degrees) between the tower barrel and the target before firing.
@export_range(1.0, 30.0, 1.0) var aim_tolerance_degrees: float = 5.0
## Number of projectiles (or fanned beams) fired per attack at Lv1.
@export_range(1, 12, 1) var bullets_per_shot: int = 1
## Angular spread in degrees between adjacent projectiles/beams in a multi-shot volley.
@export_range(0.0, 45.0, 1.0) var spread_angle_degrees: float = 12.0
## Typed attack payload (BulletAttackData, BeamAttackData, or ZapAttackData).
@export var attack_data: AttackData

@export_group("Level Progression")
## Cumulative per-level perks unlocked at Lv2 (0), Lv3 (1), Lv4 (2), and Lv5 (3).
@export var level_upgrades: Array[TowerLevelData] = []

@export_group("Tower Visuals")
## Optional static texture/AtlasTexture for the stationary tower base Sprite2D.
@export var base_texture: Texture2D:
	set(value):
		base_texture = value
		emit_changed()
## Optional native SpriteFrames animation for animated tower tops (e.g. Bug Zapper cage).
@export var top_sprite_frames: SpriteFrames:
	set(value):
		top_sprite_frames = value
		emit_changed()
## Optional static texture/AtlasTexture for non-animated tower tops when top_sprite_frames is null.
@export var top_texture: Texture2D:
	set(value):
		top_texture = value
		emit_changed()
## Pixel offset applied to the tower top visual.
@export var top_offset: Vector2 = Vector2(0.0, -2.0):
	set(value):
		top_offset = value
		emit_changed()
## Rotation offset in degrees for the tower top art (90 = up-facing art, 0 = right-facing art).
@export_range(-180.0, 180.0, 90.0) var top_facing_offset_degrees: float = 90.0
## Local offset of the projectile muzzle relative to TopPivot.
@export var muzzle_offset: Vector2 = Vector2(0.0, -12.0):
	set(value):
		muzzle_offset = value
		emit_changed()
## When false, TopPivot stays upright (0 deg) instead of rotating toward targets (e.g. Bug Zapper).
@export var rotate_top: bool = true:
	set(value):
		rotate_top = value
		emit_changed()

@export_group("Audio")
## Sound effect played when firing (AudioStreamRandomizer for one-shots, or looping WAV for beams).
@export var fire_sfx: AudioStream
## Base playback volume in decibels for fire_sfx.
@export_range(-40.0, 12.0, 0.5) var fire_sfx_volume_db: float = 0.0
## Duration in seconds to fade out looping beam audio when a beam tower stops firing.
@export_range(0.0, 2.0, 0.05) var beam_fade_out_duration: float = 0.25

## Runtime level of this tower instance (1..MAX_LEVEL).
var level: int = MIN_LEVEL
## Stable runtime identifier preserved across clones to match identical tower types for merging.
var tower_id: String = ""


## Returns a stable identifier for this tower archetype, preserved across runtime clones.
func get_tower_id() -> String:
	if not tower_id.is_empty():
		return tower_id
	if not resource_path.is_empty():
		return resource_path
	return "%s|%s" % [item_name, short_tag]


## Returns true if other represents the same tower archetype (eligible for level merging).
func is_same_tower_type(other: TowerData) -> bool:
	if other == null:
		return false
	return get_tower_id() == other.get_tower_id()


## Creates a deep runtime copy including cloned AttackData and stable tower_id.
func clone_item() -> UpgradeItemData:
	var copy: TowerData = super.clone_item() as TowerData
	copy.tower_id = get_tower_id()
	copy.level = clampi(level, MIN_LEVEL, MAX_LEVEL)
	if attack_data != null:
		copy.attack_data = attack_data.clone_data()
		copy.attack_data.source_name = item_name
	return copy


## Builds a runtime TowerData scaled from this Lv1 base definition to target_level (1..MAX_LEVEL).
func build_for_level(target_level: int) -> TowerData:
	var clamped_level: int = clampi(target_level, MIN_LEVEL, MAX_LEVEL)
	var scaled: TowerData = clone_item() as TowerData
	scaled.level = clamped_level

	var perks: TowerLevelData = TowerLevelData.accumulate(level_upgrades, clamped_level)
	scaled.fire_cooldown = maxf(0.08, fire_cooldown * perks.fire_cooldown_multiplier)
	scaled.bullets_per_shot = mini(12, bullets_per_shot + perks.extra_bullets)
	if scaled.attack_data != null:
		scaled.attack_data.apply_level_scaling(clamped_level, perks)
	return scaled
