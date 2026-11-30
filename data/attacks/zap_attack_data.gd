@tool
class_name ZapAttackData
extends AttackData
## Periodic multi-target electric zap burst payload (Bug Zapper) spawned as TowerZap.

const MIN_ZAP_LENGTH: float = 8.0
const MAX_ZAP_LENGTH: float = 320.0
const MIN_ZAP_WIDTH: float = 4.0
const MAX_ZAP_WIDTH: float = 96.0

@export_group("Zap")
## Visual arc length in local pixels.
@export_range(8.0, 320.0, 4.0) var zap_length: float = 32.0
## Visual arc width in local pixels.
@export_range(4.0, 96.0, 2.0) var zap_width: float = 24.0
## Visual lifetime in seconds before each TowerZap frees itself.
@export_range(0.05, 2.0, 0.02) var max_lifetime: float = 0.18
## Minimum seconds the tower charges up before firing when targets enter range.
@export_range(0.0, 2.0, 0.05) var zap_min_charge_time: float = 0.25
## Maximum seconds the tower holds its burst while waiting for approaching zombies.
@export_range(0.0, 2.0, 0.05) var zap_max_hold_delay: float = 0.4
## Extra radius in pixels beyond detection_range scanned for approaching zombies during hold.
@export_range(0.0, 128.0, 4.0) var zap_sense_margin: float = 24.0


## Returns zap_length clamped to valid bounds.
func get_clamped_length() -> float:
	return clampf(zap_length, MIN_ZAP_LENGTH, MAX_ZAP_LENGTH)


## Returns zap_width clamped to valid bounds.
func get_clamped_width() -> float:
	return clampf(zap_width, MIN_ZAP_WIDTH, MAX_ZAP_WIDTH)


func apply_level_scaling(target_level: int, perks: TowerLevelData) -> void:
	super.apply_level_scaling(target_level, perks)
	if perks == null:
		return
	zap_width = clampf(zap_width + perks.beam_width_bonus, MIN_ZAP_WIDTH, MAX_ZAP_WIDTH)
