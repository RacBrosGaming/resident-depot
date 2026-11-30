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
## Number of zombies this trap or barricade can trigger on before breaking.
@export_range(1, 50, 1) var kill_capacity: int = 3
## If true, blocks and immediately kills each colliding zombie (e.g. entrance barricades).
## If false, deals `damage` to each colliding zombie and lets survivors pass through (e.g. spike traps).
@export var blocks_enemies: bool = false
## Damage dealt per zombie when `blocks_enemies` is false.
@export_range(1, 9999, 1) var damage: int = 1
## Optional static texture shown when placed on the defense grid.
@export var trap_texture: Texture2D
## Optional SpriteFrames animation shown when placed on the defense grid.
@export var trap_sprite_frames: SpriteFrames
