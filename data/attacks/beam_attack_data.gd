@tool
class_name BeamAttackData
extends AttackData
## Continuous muzzle-attached beam/stream attack payload (Vacuum, Flamethrower, Pressure Washer).

const MIN_BEAM_LENGTH: float = 16.0
const MAX_BEAM_LENGTH: float = 320.0
const MIN_BEAM_WIDTH: float = 4.0
const MAX_BEAM_WIDTH: float = 96.0

@export_group("Beam")
## Base length of the beam in local pixels.
@export_range(16.0, 480.0, 4.0) var beam_length: float = 72.0
## Base width (hitbox & visual height) of the beam in local pixels.
@export_range(4.0, 96.0, 2.0) var beam_width: float = 20.0


## Returns beam_length clamped to valid bounds.
func get_clamped_length() -> float:
	return clampf(beam_length, MIN_BEAM_LENGTH, MAX_BEAM_LENGTH)


## Returns beam_width clamped to valid bounds.
func get_clamped_width() -> float:
	return clampf(beam_width, MIN_BEAM_WIDTH, MAX_BEAM_WIDTH)


func apply_level_scaling(target_level: int, perks: TowerLevelData) -> void:
	super.apply_level_scaling(target_level, perks)
	if perks == null:
		return
	beam_length = clampf(beam_length + perks.beam_length_bonus, MIN_BEAM_LENGTH, MAX_BEAM_LENGTH)
	beam_width = clampf(beam_width + perks.beam_width_bonus, MIN_BEAM_WIDTH, MAX_BEAM_WIDTH)
