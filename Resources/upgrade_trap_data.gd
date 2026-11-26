class_name UpgradeTrapData
extends UpgradeItemData
## Placeable hazard upgrade for the defense side:
## - PATH (Spike Trap): placed on sunken zombie path cells.
## - ENTRANCE (Barricade): placed at the 3 top zombie entry windows.

enum PlacementType {
	PATH,
	ENTRANCE,
}

@export_group("Trap / Barricade")
## Where on the defense grid this hazard can be placed.
@export var placement_type: PlacementType = PlacementType.PATH
## Number of zombies this trap or barricade kills before breaking.
@export_range(1, 50, 1) var kill_capacity: int = 3
