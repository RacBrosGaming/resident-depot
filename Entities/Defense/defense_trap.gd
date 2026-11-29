class_name DefenseTrap
extends Area2D
## Placeable path hazard for the defense side:
## - PATH_TRAP (Spike Trap): placed on sunken zombie path cells.
## - ENTRANCE_BARRICADE (Barricade): placed on the 3 top zombie entrance cells.
## Kills a fixed number of zombies (`remaining_kills`) before breaking.

## Emitted when the trap or barricade exhausts its kill capacity and breaks.
signal trap_broken(cell: Vector2i)

## Logical grid cell where this trap or barricade is placed.
var grid_cell: Vector2i = Vector2i(-1, -1)
## Display name of this trap or barricade for kill attribution.
var trap_name: String = "Trap"
## Placement type (PATH for spike traps, ENTRANCE for barricades).
var placement_type: UpgradeTrapData.PlacementType = UpgradeTrapData.PlacementType.PATH
## Maximum zombies this trap can trigger on before breaking.
var max_kills: int = 3
## Remaining zombies this trap can trigger on before breaking.
var remaining_kills: int = 3
## Whether colliding zombies are blocked (killed on contact) or only damaged.
var blocks_enemies: bool = false
## Damage dealt per zombie when blocks_enemies is false.
var damage: int = 1
## Accent color used for fallback tinting and remaining-kill pip indicators.
var accent_color: Color = Color(0.8, 0.85, 0.9, 1.0)
## Active sprite visuals (UpgradeTrapData.trap_visuals, falling back to ground_visuals).
var active_visuals: SpriteVisualData = null

@onready var sprite: Sprite2D = $Sprite2D

var _is_preview: bool = false
var _triggered_zombie_ids: Dictionary = {}
var _hit_tween: Tween = null
var _elapsed_time: float = 0.0
var _default_texture: Texture2D = null


func _ready() -> void:
	if sprite != null:
		_default_texture = sprite.texture
	area_entered.connect(_on_area_entered)
	monitoring = not _is_preview
	monitorable = false
	_apply_visuals()
	queue_redraw()


func _process(delta: float) -> void:
	if sprite == null or active_visuals == null or not active_visuals.is_animated():
		set_process(false)
		return
	_elapsed_time += delta
	sprite.frame = active_visuals.get_frame_at_time(_elapsed_time)


## Configures this trap or barricade from an UpgradeTrapData resource.
func setup(cell: Vector2i, data: UpgradeTrapData) -> void:
	grid_cell = cell
	if data != null:
		trap_name = data.item_name if not data.item_name.is_empty() else "Trap"
		placement_type = data.placement_type
		max_kills = maxi(1, data.kill_capacity)
		remaining_kills = max_kills
		blocks_enemies = data.blocks_enemies
		damage = maxi(1, data.damage)
		accent_color = data.accent_color
		if data.trap_visuals != null and data.trap_visuals.texture != null:
			active_visuals = data.trap_visuals
		elif data.ground_visuals != null and data.ground_visuals.texture != null:
			active_visuals = data.ground_visuals
		else:
			active_visuals = null
	else:
		active_visuals = null
	_apply_visuals()
	queue_redraw()


func _apply_visuals() -> void:
	if sprite == null:
		set_process(false)
		return
	_elapsed_time = 0.0
	if active_visuals != null and active_visuals.apply_to_sprite(sprite):
		set_process(active_visuals.is_animated())
		return
	set_process(false)
	if _default_texture != null:
		sprite.texture = _default_texture
	sprite.modulate = accent_color
	sprite.hframes = 1
	sprite.vframes = 1
	sprite.frame = 0


## Enables or disables ghost preview mode (disables zombie collision detection).
func set_preview_mode(enabled: bool) -> void:
	_is_preview = enabled
	monitoring = not _is_preview
	queue_redraw()


func _on_area_entered(area: Area2D) -> void:
	if _is_preview or remaining_kills <= 0:
		return

	var zombie: Zombie = area.get_parent() as Zombie
	if zombie == null or not is_instance_valid(zombie):
		return

	var z_id: int = zombie.get_instance_id()
	if _triggered_zombie_ids.has(z_id):
		return
	_triggered_zombie_ids[z_id] = true

	if blocks_enemies:
		zombie.kill(trap_name)
	else:
		zombie.take_damage(damage, trap_name)
	remaining_kills -= 1
	queue_redraw()

	if remaining_kills <= 0:
		set_deferred("monitoring", false)
		trap_broken.emit(grid_cell)
		queue_free()
	else:
		_play_hit_feedback()


func _play_hit_feedback() -> void:
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	modulate = Color(1.4, 0.75, 0.75, 1.0)
	_hit_tween = create_tween()
	_hit_tween.tween_property(self, "modulate", Color.WHITE, 0.14)


func _draw() -> void:
	if not _is_preview:
		_draw_remaining_pips()


func _draw_remaining_pips() -> void:
	var count: int = mini(max_kills, 8)
	var spacing: float = 3.8
	var start_x: float = -float(count - 1) * spacing * 0.5
	var y_pos: float = 12.0
	for i: int in range(count):
		var fill: Color = accent_color if i < remaining_kills else Color(0.15, 0.17, 0.22, 0.75)
		draw_circle(Vector2(start_x + float(i) * spacing, y_pos), 1.4, fill)
