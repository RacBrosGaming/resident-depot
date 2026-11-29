@tool
class_name ScaledHUD
extends CanvasLayer
## Reusable 1920x1080 virtual-resolution HUD CanvasLayer that keeps UI controls crisp and
## proportionally scaled across any window resolution, synced to GridConfig's aspect ratio.

@onready var hud_container: AspectRatioContainer = $HUDContainer
@onready var hud_viewport_container: SubViewportContainer = $HUDContainer/HUDViewportContainer
@onready var hud_viewport: SubViewport = $HUDContainer/HUDViewportContainer/HUDViewport


func _ready() -> void:
	var cfg: GridConfig = GridConfig.get_shared()
	if not cfg.changed.is_connected(_apply_aspect_ratio):
		cfg.changed.connect(_apply_aspect_ratio)
	_apply_aspect_ratio()


func _apply_aspect_ratio() -> void:
	if hud_container == null:
		return
	var cfg: GridConfig = GridConfig.get_shared()
	var logical_full: Vector2i = cfg.get_logical_full_size()
	hud_container.ratio = float(logical_full.x) / float(maxi(1, logical_full.y))
