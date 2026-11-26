@tool
class_name DefenseLevel
extends Node2D
## Independently runnable left-side tower defense area.
## Coordinates DefenseGrid (dynamic 3-entry path + raised buildable platforms), Path2D lanes,
## and Zombie spawning. Emits zombie_escaped locally and via GameEvents when a zombie exits.

## Emitted when a zombie reaches the bottom-center exit.
signal zombie_escaped()
## Emitted when the player places a turret on a buildable cell.
signal turret_placed(cell: Vector2i, turret: Turret)
## Emitted when the player picks up a placed turret into their single-item inventory.
signal turret_picked_up(cell: Vector2i, turret_data: TurretData)
## Emitted whenever the player's single carried item slot changes (item or null when empty).
signal carried_item_changed(item: TurretData)

## Scene instantiated when spawning zombies along the Path2D lanes.
@export var zombie_scene: PackedScene = preload("res://Entities/Zombie/zombie.tscn")
## Scene instantiated when placing defense turrets.
@export var turret_scene: PackedScene = preload("res://Entities/Towers/turret.tscn")
## Default TurretData resource granted to the player when start_with_turret is enabled.
@export var default_turret_data: TurretData = preload("res://Resources/default_turret.tres")
## When true, the player starts carrying a single default turret (useful for standalone testing).
@export var start_with_turret: bool = true
## Maximum distance in pixels from the player to pick up a placed turret with defense_interact.
@export_range(12.0, 96.0, 2.0) var turret_pickup_radius: float = 28.0
## Automatically spawn zombies periodically so the defense lane is active immediately.
@export var auto_spawn_enabled: bool = true
## Delay in seconds between spawned zombies.
@export_range(0.25, 15.0, 0.25) var spawn_interval: float = 2.5
## Scales player, zombies, turrets, and projectiles to match GridConfig.cell_size relative to GridConfig.art_tile_size.
@export var scale_entities_to_cell_size: bool = true

@export_group("Debug Visualization")
## Draws all three Path2D curves on top of the grid inside the Godot editor.
@export var debug_draw_paths_in_editor: bool = true:
	set(value):
		debug_draw_paths_in_editor = value
		_update_debug_overlay()
## Draws all three Path2D curves on top of the grid while the game is running.
@export var debug_draw_paths_at_runtime: bool = false:
	set(value):
		debug_draw_paths_at_runtime = value
		_update_debug_overlay()

const DEBUG_LANE_COLORS: Array[Color] = [
	Color(0.25, 0.85, 1.0, 0.9), # TopLeftPath (cyan)
	Color(0.35, 1.0, 0.45, 0.9), # TopPath (green)
	Color(1.0, 0.72, 0.25, 0.9), # TopRightPath (amber)
]
const DEBUG_LANE_OFFSETS: Array[Vector2] = [
	Vector2(-3.0, -2.0),
	Vector2(0.0, 0.0),
	Vector2(3.0, 2.0),
]

const PREVIEW_VALID_MODULATE: Color = Color(0.78, 1.0, 0.88, 0.5)
const PREVIEW_BLOCKED_MODULATE: Color = Color(1.0, 0.35, 0.35, 0.45)

@onready var defense_grid: DefenseGrid = $DefenseGrid
@onready var raised_platforms: Node2D = $WorldEntities/RaisedPlatforms
@onready var top_left_path: Path2D = $WorldEntities/Paths/TopLeftPath
@onready var top_path: Path2D = $WorldEntities/Paths/TopPath
@onready var top_right_path: Path2D = $WorldEntities/Paths/TopRightPath
@onready var platform_entities: Node2D = $PlatformEntities
@onready var defense_player: DefensePlayer = $PlatformEntities/DefensePlayer
@onready var projectiles_container: Node2D = $Projectiles
@onready var spawn_timer: Timer = $SpawnTimer

## Single-item inventory slot currently carried by the defense player (null when hands are empty).
var carried_item: TurretData = null

var _entry_paths: Array[Path2D] = []
var _placed_turrets: Dictionary = {}
var _next_spawn_index: int = 0
var _debug_overlay: Node2D = null
var _placement_preview: Turret = null
var _preview_data: TurretData = null


class _PathDebugOverlay extends Node2D:
	var level: DefenseLevel

	func _draw() -> void:
		if level != null:
			level.draw_debug_paths_on_canvas(self)


func _ready() -> void:
	_entry_paths = [top_left_path, top_path, top_right_path]
	if not defense_grid.grid_regenerated.is_connected(_sync_paths_from_grid):
		defense_grid.grid_regenerated.connect(_sync_paths_from_grid)

	_ensure_debug_overlay()
	_sync_paths_from_grid()

	if Engine.is_editor_hint():
		return

	defense_grid.attach_raised_platform_container(raised_platforms)
	_init_starting_item()
	_create_placement_preview()
	defense_player.place_turret_requested.connect(_on_player_place_turret_requested)
	defense_player.pickup_turret_requested.connect(_on_player_pickup_turret_requested)

	spawn_timer.wait_time = spawn_interval
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	if auto_spawn_enabled:
		spawn_zombie(0)
		spawn_timer.start()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_update_placement_preview()


## Returns the uniform entity scale multiplier directly from GridConfig.
func get_entity_scale_factor() -> float:
	if not scale_entities_to_cell_size:
		return 1.0
	return GridConfig.get_shared().get_entity_scale_factor()


## Spawns a zombie on the given entry lane (0 = top-left, 1 = top, 2 = top-right; -1 = cycle).
func spawn_zombie(entry_index: int = -1) -> Zombie:
	if zombie_scene == null or _entry_paths.is_empty():
		return null

	var lane_idx: int = entry_index
	if lane_idx < 0 or lane_idx >= _entry_paths.size():
		lane_idx = _next_spawn_index % _entry_paths.size()
		_next_spawn_index += 1

	var target_path: Path2D = _entry_paths[lane_idx]
	if target_path.curve == null or target_path.curve.get_baked_length() <= 0.0:
		return null

	var scale_factor: float = get_entity_scale_factor()
	var zombie: Zombie = zombie_scene.instantiate() as Zombie
	zombie.scale = Vector2(scale_factor, scale_factor)
	zombie.reached_exit.connect(_on_zombie_reached_exit)
	target_path.add_child(zombie)
	return zombie


## Draws color-coded debug polylines and waypoints for all three Path2D curves.
func draw_debug_paths_on_canvas(canvas: CanvasItem) -> void:
	var should_draw: bool = debug_draw_paths_in_editor if Engine.is_editor_hint() else debug_draw_paths_at_runtime
	if not should_draw:
		return

	for i: int in range(_entry_paths.size()):
		var path_node: Path2D = _entry_paths[i]
		if path_node == null or path_node.curve == null or path_node.curve.point_count < 2:
			continue

		var color: Color = DEBUG_LANE_COLORS[i % DEBUG_LANE_COLORS.size()]
		var offset: Vector2 = DEBUG_LANE_OFFSETS[i % DEBUG_LANE_OFFSETS.size()]
		var raw_points: PackedVector2Array = path_node.curve.get_baked_points()
		if raw_points.size() < 2:
			continue

		var shifted: PackedVector2Array = PackedVector2Array()
		shifted.resize(raw_points.size())
		for p_idx: int in range(raw_points.size()):
			shifted[p_idx] = raw_points[p_idx] + offset
		canvas.draw_polyline(shifted, color, 2.0, true)

		# Mark curve control waypoints.
		for pt_idx: int in range(path_node.curve.point_count):
			var pt: Vector2 = path_node.curve.get_point_position(pt_idx) + offset
			canvas.draw_circle(pt, 3.0, color)


func _ensure_debug_overlay() -> void:
	if _debug_overlay != null and is_instance_valid(_debug_overlay):
		return
	var overlay: _PathDebugOverlay = _PathDebugOverlay.new()
	overlay.name = "PathDebugOverlay"
	overlay.z_index = 10
	overlay.level = self
	add_child(overlay)
	_debug_overlay = overlay


func _update_debug_overlay() -> void:
	if _debug_overlay != null and is_instance_valid(_debug_overlay):
		_debug_overlay.queue_redraw()


func _sync_paths_from_grid() -> void:
	for i: int in range(_entry_paths.size()):
		if i < defense_grid.get_entry_count():
			_entry_paths[i].curve = defense_grid.build_curve_for_entry(i)
	if defense_player != null:
		var scale_factor: float = get_entity_scale_factor()
		defense_player.scale = Vector2(scale_factor, scale_factor)
		var spawn_cell: Vector2i = defense_grid.get_default_player_spawn_cell()
		if Engine.is_editor_hint():
			defense_player.global_position = defense_grid.cell_to_world(spawn_cell)
		else:
			defense_player.configure_grid(defense_grid)
			defense_player.set_grid_cell(spawn_cell)
	_update_debug_overlay()


func _on_spawn_timer_timeout() -> void:
	spawn_zombie(-1)


func _on_zombie_reached_exit(_zombie: Zombie) -> void:
	if Engine.is_editor_hint():
		return
	zombie_escaped.emit()
	GameEvents.zombie_escaped.emit()


## Returns true if the player is currently holding an item in their single-slot inventory.
func has_carried_item() -> bool:
	return carried_item != null


## Places an item into the player's single-slot inventory if empty. Returns true on success.
func try_give_item(item: TurretData) -> bool:
	if item == null or carried_item != null:
		return false
	carried_item = item
	carried_item_changed.emit(carried_item)
	return true


## Clears the player's single-slot inventory.
func clear_carried_item() -> void:
	if carried_item == null:
		return
	carried_item = null
	carried_item_changed.emit(null)


func _init_starting_item() -> void:
	carried_item = null
	if start_with_turret and default_turret_data != null:
		carried_item = default_turret_data.duplicate(true) as TurretData
	carried_item_changed.emit(carried_item)


func _create_placement_preview() -> void:
	if turret_scene == null or platform_entities == null:
		return
	var scale_factor: float = get_entity_scale_factor()
	var preview: Turret = turret_scene.instantiate() as Turret
	preview.name = "TurretPlacementPreview"
	preview.scale = Vector2(scale_factor, scale_factor)
	preview.set_preview_mode(true)
	preview.set_platform_elevation(0.0)
	preview.visible = false
	platform_entities.add_child(preview)
	_placement_preview = preview


func _update_placement_preview() -> void:
	if _placement_preview == null or defense_player == null or defense_grid == null:
		return

	if carried_item == null or defense_player.is_jumping():
		_placement_preview.visible = false
		return

	var cell: Vector2i = defense_grid.world_to_cell(defense_player.global_position)
	if not defense_grid.is_buildable_cell(cell):
		_placement_preview.visible = false
		return

	if carried_item != _preview_data:
		_preview_data = carried_item
		_placement_preview.apply_turret_data(carried_item)

	var scale_factor: float = get_entity_scale_factor()
	_placement_preview.scale = Vector2(scale_factor, scale_factor)
	_placement_preview.set_platform_elevation(0.0)
	_placement_preview.global_position = defense_grid.cell_to_world(cell)
	_placement_preview.modulate = PREVIEW_BLOCKED_MODULATE if _placed_turrets.has(cell) else PREVIEW_VALID_MODULATE
	_placement_preview.visible = true


func _on_player_place_turret_requested(world_pos: Vector2) -> void:
	if turret_scene == null or carried_item == null:
		return

	var cell: Vector2i = defense_grid.world_to_cell(world_pos)
	if not defense_grid.is_buildable_cell(cell) or _placed_turrets.has(cell):
		return

	var scale_factor: float = get_entity_scale_factor()
	var data: TurretData = carried_item
	carried_item = null
	var turret: Turret = turret_scene.instantiate() as Turret
	turret.grid_cell = cell
	turret.scale = Vector2(scale_factor, scale_factor)
	turret.global_position = defense_grid.cell_to_world(cell)
	turret.set_platform_elevation(0.0)
	turret.turret_data = data
	turret.projectile_fired.connect(_on_turret_projectile_fired)
	platform_entities.add_child(turret)

	_placed_turrets[cell] = turret
	carried_item_changed.emit(null)
	turret_placed.emit(cell, turret)


func _on_player_pickup_turret_requested(world_pos: Vector2) -> void:
	if has_carried_item() or _placed_turrets.is_empty():
		return

	var target_cell: Vector2i = defense_grid.world_to_cell(world_pos)
	if not _placed_turrets.has(target_cell):
		# Fall back to the nearest placed turret within scaled turret_pickup_radius for responsive pickup.
		var eff_radius: float = turret_pickup_radius * get_entity_scale_factor()
		var best_dist_sq: float = eff_radius * eff_radius
		var found_cell: Vector2i = Vector2i(-1, -1)
		for cell_variant: Variant in _placed_turrets.keys():
			var cell: Vector2i = cell_variant
			var dist_sq: float = world_pos.distance_squared_to(defense_grid.cell_to_world(cell))
			if dist_sq <= best_dist_sq:
				best_dist_sq = dist_sq
				found_cell = cell
		if found_cell == Vector2i(-1, -1):
			return
		target_cell = found_cell

	var turret: Turret = _placed_turrets[target_cell] as Turret
	_placed_turrets.erase(target_cell)
	if turret != null and is_instance_valid(turret):
		var saved_data: TurretData = turret.turret_data
		turret.queue_free()
		if saved_data != null:
			carried_item = saved_data
			carried_item_changed.emit(carried_item)
		turret_picked_up.emit(target_cell, saved_data)


func _on_turret_projectile_fired(
	projectile_scene: PackedScene,
	projectile_data: ProjectileData,
	muzzle_pos: Vector2,
	direction: Vector2
) -> void:
	if projectile_scene == null or projectiles_container == null:
		return

	var scale_factor: float = get_entity_scale_factor()
	var projectile: TurretProjectile = projectile_scene.instantiate() as TurretProjectile
	projectile.scale = Vector2(scale_factor, scale_factor)
	projectiles_container.add_child(projectile)
	projectile.setup(projectile_data, direction, muzzle_pos)
