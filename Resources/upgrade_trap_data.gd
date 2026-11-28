@tool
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
## Sprite sheet / animation visuals displayed when this trap or barricade is placed on the grid.
@export var trap_visuals: SpriteVisualData


func clone_item() -> UpgradeItemData:
	var copy: UpgradeTrapData = super.clone_item() as UpgradeTrapData
	if trap_visuals != null:
		copy.trap_visuals = trap_visuals.clone()
	return copy
