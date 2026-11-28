@tool
class_name UpgradePlayerData
extends UpgradeItemData
## Instant consumable upgrade applied directly to DefensePlayer upon pickup
## (health recovery, permanent max health increase, and/or movement speed boost).

@export_group("Health")
## Amount of health restored to DefensePlayer.
@export_range(0, 50, 1) var heal_amount: int = 0
## Permanent max health increase granted to DefensePlayer.
@export_range(0, 50, 1) var max_health_bonus: int = 0

@export_group("Movement")
## Movement speed multiplier applied to DefensePlayer (1.0 = no boost, e.g. 1.35 = +35% speed).
@export_range(1.0, 2.5, 0.05) var speed_boost_multiplier: float = 1.0
## Duration in seconds of the speed boost (0 = permanent boost).
@export_range(0.0, 60.0, 0.5) var speed_boost_duration: float = 0.0
