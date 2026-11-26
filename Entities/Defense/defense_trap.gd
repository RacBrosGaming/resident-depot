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
## Placement type (PATH for spike traps, ENTRANCE for barricades).
var placement_type: UpgradeTrapData.PlacementType = UpgradeTrapData.PlacementType.PATH
## Maximum zombies killed before breaking.
var max_kills: int = 3
## Remaining zombies this trap can kill before breaking.
var remaining_kills: int = 3
## Accent color used for placeholder visuals and pip indicators.
var accent_color: Color = Color(0.8, 0.85, 0.9, 1.0)

var _is_preview: bool = false
var _triggered_zombie_ids: Dictionary = {}
var _hit_tween: Tween = null


func _ready() -> void:
	area_entered.connect(_on_area_entered)
	monitoring = not _is_preview
	monitorable = false
	queue_redraw()


## Configures this trap or barricade from an UpgradeTrapData resource.
func setup(cell: Vector2i, data: UpgradeTrapData) -> void:
	grid_cell = cell
	if data != null:
		placement_type = data.placement_type
		max_kills = maxi(1, data.kill_capacity)
		remaining_kills = max_kills
		accent_color = data.accent_color
	queue_redraw()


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

	zombie.take_damage(9999)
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
	if placement_type == UpgradeTrapData.PlacementType.ENTRANCE:
		_draw_barricade()
	else:
		_draw_spike_trap()

	if not _is_preview:
		_draw_remaining_pips()


func _draw_spike_trap() -> void:
	var plate: Rect2 = Rect2(-10.0, -10.0, 20.0, 20.0)
	draw_rect(plate, Color(0.14, 0.16, 0.2, 0.95), true)
	draw_rect(plate, accent_color, false, 1.2)

	var spike_centers: Array[Vector2] = [
		Vector2(-5.0, -4.0),
		Vector2(5.0, -4.0),
		Vector2(0.0, 1.0),
		Vector2(-5.0, 6.0),
		Vector2(5.0, 6.0),
	]
	for center: Vector2 in spike_centers:
		var pts: PackedVector2Array = PackedVector2Array([
			center + Vector2(-2.6, 2.2),
			center + Vector2(0.0, -3.4),
			center + Vector2(2.6, 2.2),
		])
		draw_colored_polygon(pts, accent_color)


func _draw_barricade() -> void:
	var beam_dark: Color = accent_color.darkened(0.35)
	# Two stout horizontal barricade beams across the entrance corridor.
	draw_rect(Rect2(-11.0, -8.0, 22.0, 5.0), accent_color, true)
	draw_rect(Rect2(-11.0, -8.0, 22.0, 5.0), beam_dark, false, 1.0)
	draw_rect(Rect2(-11.0, 2.0, 22.0, 5.0), accent_color, true)
	draw_rect(Rect2(-11.0, 2.0, 22.0, 5.0), beam_dark, false, 1.0)
	# Vertical end posts.
	draw_rect(Rect2(-10.0, -10.0, 3.0, 19.0), beam_dark, true)
	draw_rect(Rect2(7.0, -10.0, 3.0, 19.0), beam_dark, true)


func _draw_remaining_pips() -> void:
	var count: int = mini(max_kills, 8)
	var spacing: float = 3.8
	var start_x: float = -float(count - 1) * spacing * 0.5
	var y_pos: float = 12.0
	for i: int in range(count):
		var fill: Color = accent_color if i < remaining_kills else Color(0.15, 0.17, 0.22, 0.75)
		draw_circle(Vector2(start_x + float(i) * spacing, y_pos), 1.4, fill)
