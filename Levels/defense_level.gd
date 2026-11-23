@tool
class_name DefenseLevel
extends Node2D
## Independently runnable left-side tower defense area.
## Coordinates DefenseGrid (dynamic 3-entry path + raised buildable platforms), Path2D lanes,
## and Zombie spawning. Emits zombie_escaped locally and via GameEvents when a zombie exits.

## Emitted when a zombie reaches the bottom-center exit.
signal zombie_escaped()

## Scene instantiated when spawning zombies along the Path2D lanes.
@export var zombie_scene: PackedScene = preload("res://Entities/Zombie/zombie.tscn")
## Automatically spawn zombies periodically so the defense lane is active immediately.
@export var auto_spawn_enabled: bool = true
## Delay in seconds between spawned zombies.
@export_range(0.25, 15.0, 0.25) var spawn_interval: float = 2.5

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

@onready var defense_grid: DefenseGrid = $DefenseGrid
@onready var raised_platforms: Node2D = $WorldEntities/RaisedPlatforms
@onready var top_left_path: Path2D = $WorldEntities/Paths/TopLeftPath
@onready var top_path: Path2D = $WorldEntities/Paths/TopPath
@onready var top_right_path: Path2D = $WorldEntities/Paths/TopRightPath
@onready var defense_player: DefensePlayer = $PlatformEntities/DefensePlayer
@onready var spawn_timer: Timer = $SpawnTimer

var _entry_paths: Array[Path2D] = []
var _next_spawn_index: int = 0
var _debug_overlay: Node2D = null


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
	spawn_timer.wait_time = spawn_interval
	spawn_timer.timeout.connect(_on_spawn_timer_timeout)
	if auto_spawn_enabled:
		spawn_zombie(0)
		spawn_timer.start()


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

	var zombie: Zombie = zombie_scene.instantiate() as Zombie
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
		defense_player.configure_grid(defense_grid)
		defense_player.set_grid_cell(defense_grid.get_default_player_spawn_cell())
	_update_debug_overlay()


func _on_spawn_timer_timeout() -> void:
	spawn_zombie(-1)


func _on_zombie_reached_exit(_zombie: Zombie) -> void:
	if Engine.is_editor_hint():
		return
	zombie_escaped.emit()
	GameEvents.zombie_escaped.emit()
