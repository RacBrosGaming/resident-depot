@tool
class_name UpgradeConsumableData
extends UpgradeItemData
## Instant consumable upgrade triggered automatically on delivery from PuzzleLevel:
## - heal_amount / max_health_bonus repair or expand the shared ExitDoor (reviving it if destroyed).
## - speed_boost_multiplier / speed_boost_duration boost DefensePlayer's movement speed.

@export_group("Exit Door Health")
## Amount of health restored to the shared ExitDoor.
@export_range(0, 50, 1) var heal_amount: int = 0
## Permanent max health increase granted to the shared ExitDoor.
@export_range(0, 50, 1) var max_health_bonus: int = 0

@export_group("Defense Player Movement")
## Movement speed multiplier applied to DefensePlayer (1.0 = no boost, e.g. 1.35 = +35% speed).
@export_range(1.0, 2.5, 0.05) var speed_boost_multiplier: float = 1.0
## Duration in seconds of the speed boost (0 = permanent boost).
@export_range(0.0, 60.0, 0.5) var speed_boost_duration: float = 0.0
