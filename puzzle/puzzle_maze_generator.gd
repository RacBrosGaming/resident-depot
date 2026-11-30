@tool
class_name PuzzleMazeGenerator
extends RefCounted
## Pure procedural maze and store-obstacle generator for PuzzleGrid.
## Generates a 2-wide winding main path on the 4x4 macro grid, up to N dead-end branches
## (with sub-branch fallback), and packs store obstacles from PuzzleObstacleCatalog
## largest-area-first into all remaining non-path playable cells.

const MAX_GENERATION_ATTEMPTS: int = 24
const CARDINAL_DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP,
	Vector2i.RIGHT,
	Vector2i.DOWN,
	Vector2i.LEFT,
]


## Data describing one 2-wide dead-end branch sprouting from the main path or a parent branch.
class BranchData extends RefCounted:
	var junction_macro: Vector2i = Vector2i.ZERO
	var parent_branch: int = -1
	var macro_cells: Array[Vector2i] = []
	var entrance_cells: Array[Vector2i] = []
	var tip_macro: Vector2i = Vector2i.ZERO
	var tip_cells: Array[Vector2i] = []
	var cells: Array[Vector2i] = []


## Data describing one packed store obstacle fixture in playable interior cells.
class PlacedObstacle extends RefCounted:
	var cell: Vector2i = Vector2i.ZERO
	var footprint: Vector2i = Vector2i.ONE
	var flip_h: bool = false
	var texture: Texture2D = null
	var region: Rect2 = Rect2(0, 0, 24, 24)


## Complete procedural puzzle layout produced by PuzzleMazeGenerator.generate().
class LayoutResult extends RefCounted:
	var main_path: Array[Vector2i] = []
	var main_macro_path: Array[Vector2i] = []
	var start_macro_cell: Vector2i = Vector2i.ZERO
	var branches: Array[BranchData] = []
	var placed_obstacles: Array[PlacedObstacle] = []


## Generates a complete 2-wide puzzle layout (main path, dead-end branches, and packed obstacles).
static func generate(
	playable: Rect2i,
	branch_count: int,
	rng: RandomNumberGenerator,
	obstacle_catalog: PuzzleObstacleCatalog,
	fill_obstacles: bool
) -> LayoutResult:
	var best: LayoutResult = null
	var best_occupied: Dictionary = {}

	for _attempt: int in range(MAX_GENERATION_ATTEMPTS):
		var occupied: Dictionary = {}
		var used_macro: Dictionary = {}
		var candidate: LayoutResult = LayoutResult.new()

		_generate_main_path(playable, rng, occupied, used_macro, candidate)
		candidate.branches = _generate_branches(playable, branch_count, rng, occupied, used_macro, candidate.main_macro_path)

		if best == null or candidate.branches.size() > best.branches.size():
			best = candidate
			best_occupied = occupied
		if candidate.branches.size() >= branch_count:
			break

	if best == null:
		best = LayoutResult.new()

	if fill_obstacles and obstacle_catalog != null:
		best.placed_obstacles = _generate_obstacles(playable, rng, best_occupied, obstacle_catalog)

	return best


static func _get_macro_grid_size(playable: Rect2i) -> Vector2i:
	var mc: int = maxi(2, floori(float(playable.size.x + 1) / 3.0))
	var mr: int = maxi(2, floori(float(playable.size.y + 1) / 3.0))
	return Vector2i(mc, mr)


static func _macro_to_cells(playable: Rect2i, macro_cell: Vector2i) -> Array[Vector2i]:
	var x0: int = playable.position.x + macro_cell.x * 3
	var y0: int = playable.position.y + macro_cell.y * 3
	return [
		Vector2i(x0, y0),
		Vector2i(x0 + 1, y0),
		Vector2i(x0, y0 + 1),
		Vector2i(x0 + 1, y0 + 1),
	]


static func _bridge_macro_cells(playable: Rect2i, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	if b.x == a.x + 1:
		var x: int = playable.position.x + a.x * 3 + 2
		var y0: int = playable.position.y + a.y * 3
		return [Vector2i(x, y0), Vector2i(x, y0 + 1)]
	if b.x == a.x - 1:
		var x: int = playable.position.x + b.x * 3 + 2
		var y0: int = playable.position.y + a.y * 3
		return [Vector2i(x, y0), Vector2i(x, y0 + 1)]
	if b.y == a.y + 1:
		var x0: int = playable.position.x + a.x * 3
		var y: int = playable.position.y + a.y * 3 + 2
		return [Vector2i(x0, y), Vector2i(x0 + 1, y)]
	if b.y == a.y - 1:
		var x0: int = playable.position.x + a.x * 3
		var y: int = playable.position.y + b.y * 3 + 2
		return [Vector2i(x0, y), Vector2i(x0 + 1, y)]
	return []


static func _append_unique_cells(dest: Array[Vector2i], cells: Array[Vector2i], occupied: Dictionary) -> void:
	for c: Vector2i in cells:
		if not occupied.has(c):
			occupied[c] = true
			dest.append(c)


static func _generate_main_path(
	playable: Rect2i,
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	out_result: LayoutResult
) -> void:
	var macro_size: Vector2i = _get_macro_grid_size(playable)
	var mc_count: int = macro_size.x
	var mr_count: int = macro_size.y
	var center_col: int = playable.position.x + floori(float(playable.size.x) * 0.5)
	var top_row: int = playable.position.y
	var door_cell: Vector2i = Vector2i(center_col, top_row - 1)

	var mid_left: int = floori(float(mc_count - 1) * 0.5)
	var mid_right: int = mini(mc_count - 1, mid_left + 1)

	var start_mc: int = rng.randi_range(0, mc_count - 1)
	var start_macro: Vector2i = Vector2i(start_mc, mr_count - 1)
	out_result.start_macro_cell = start_macro

	var macro_path: Array[Vector2i] = [start_macro]
	var current: Vector2i = start_macro

	var go_right: bool = start_mc <= mid_left if start_mc != mid_left else (rng.randi_range(0, 1) == 0)
	for row_idx: int in range(mr_count - 1, 0, -1):
		var target_mc: int = current.x
		if row_idx == mr_count - 1:
			if rng.randi_range(0, 1) == 0:
				target_mc = clampi(current.x + (1 if go_right else -1), 0, mc_count - 1)
				go_right = not go_right
		elif row_idx == mr_count - 2:
			var step_dist: int = rng.randi_range(1, 2)
			target_mc = clampi(current.x + (step_dist if go_right else -step_dist), 0, mc_count - 1)
			go_right = not go_right
		else:
			target_mc = mid_left if absi(current.x - mid_left) <= absi(current.x - mid_right) else mid_right

		while current.x != target_mc:
			current = Vector2i(current.x + signi(target_mc - current.x), current.y)
			macro_path.append(current)
		current = Vector2i(current.x, current.y - 1)
		macro_path.append(current)

	var first_top_target: int = mid_left if absi(current.x - mid_left) <= absi(current.x - mid_right) else mid_right
	var second_top_target: int = mid_right if first_top_target == mid_left else mid_left
	while current.x != first_top_target:
		current = Vector2i(current.x + signi(first_top_target - current.x), 0)
		macro_path.append(current)
	while current.x != second_top_target:
		current = Vector2i(current.x + signi(second_top_target - current.x), 0)
		macro_path.append(current)

	out_result.main_macro_path = macro_path
	for m: Vector2i in macro_path:
		used_macro[m] = true

	var path: Array[Vector2i] = []
	for i: int in range(macro_path.size()):
		if i > 0:
			_append_unique_cells(path, _bridge_macro_cells(playable, macro_path[i - 1], macro_path[i]), occupied)
		_append_unique_cells(path, _macro_to_cells(playable, macro_path[i]), occupied)

	_append_unique_cells(path, [Vector2i(center_col, top_row), door_cell], occupied)
	out_result.main_path = path


static func _generate_branches(
	playable: Rect2i,
	branch_count: int,
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	main_macro_path: Array[Vector2i]
) -> Array[BranchData]:
	var result: Array[BranchData] = []
	if branch_count <= 0 or main_macro_path.is_empty():
		return result

	var macro_size: Vector2i = _get_macro_grid_size(playable)
	_try_add_macro_branches_from_main(playable, branch_count, rng, occupied, used_macro, main_macro_path, result, macro_size)
	if result.size() < branch_count:
		_try_add_macro_sub_branches(playable, branch_count, rng, occupied, used_macro, result, macro_size)

	return result


static func _try_add_macro_branches_from_main(
	playable: Rect2i,
	branch_count: int,
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	main_macro_path: Array[Vector2i],
	result: Array[BranchData],
	macro_size: Vector2i
) -> void:
	var candidates: Array[Vector2i] = main_macro_path.duplicate()
	for i: int in range(candidates.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Vector2i = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp

	for junction: Vector2i in candidates:
		if result.size() >= branch_count:
			break
		var target_steps: int = rng.randi_range(1, 2)
		var grown_macros: Array[Vector2i] = _try_grow_macro_branch(junction, target_steps, rng, used_macro, macro_size)
		if grown_macros.is_empty():
			continue
		result.append(_build_branch_data(playable, junction, -1, grown_macros, occupied, used_macro))


static func _try_add_macro_sub_branches(
	playable: Rect2i,
	branch_count: int,
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	used_macro: Dictionary,
	result: Array[BranchData],
	macro_size: Vector2i
) -> void:
	for b_idx: int in range(result.size()):
		if result.size() >= branch_count:
			break
		var parent_macros: Array[Vector2i] = result[b_idx].macro_cells
		for m_idx: int in range(parent_macros.size() - 1):
			if result.size() >= branch_count:
				break
			var junction: Vector2i = parent_macros[m_idx]
			var grown_macros: Array[Vector2i] = _try_grow_macro_branch(junction, 1, rng, used_macro, macro_size)
			if grown_macros.is_empty():
				continue
			result.append(_build_branch_data(playable, junction, b_idx, grown_macros, occupied, used_macro))


static func _build_branch_data(
	playable: Rect2i,
	junction: Vector2i,
	parent_branch: int,
	grown_macros: Array[Vector2i],
	occupied: Dictionary,
	used_macro: Dictionary
) -> BranchData:
	var branch: BranchData = BranchData.new()
	branch.junction_macro = junction
	branch.parent_branch = parent_branch
	branch.macro_cells = grown_macros
	branch.entrance_cells = _bridge_macro_cells(playable, junction, grown_macros[0])

	var prev_m: Vector2i = junction
	for m: Vector2i in grown_macros:
		used_macro[m] = true
		_append_unique_cells(branch.cells, _bridge_macro_cells(playable, prev_m, m), occupied)
		_append_unique_cells(branch.cells, _macro_to_cells(playable, m), occupied)
		prev_m = m

	branch.tip_macro = grown_macros[grown_macros.size() - 1]
	branch.tip_cells = _macro_to_cells(playable, branch.tip_macro)
	return branch


static func _try_grow_macro_branch(
	junction: Vector2i,
	target_steps: int,
	rng: RandomNumberGenerator,
	used_macro: Dictionary,
	macro_size: Vector2i
) -> Array[Vector2i]:
	var temp_used: Dictionary = used_macro.duplicate()
	var grown: Array[Vector2i] = []
	var current: Vector2i = junction

	for _step: int in range(target_steps):
		var dirs: Array[Vector2i] = []
		for d: Vector2i in CARDINAL_DIRECTIONS:
			var next_m: Vector2i = current + d
			if next_m.x < 0 or next_m.x >= macro_size.x or next_m.y < 0 or next_m.y >= macro_size.y:
				continue
			if temp_used.has(next_m):
				continue
			dirs.append(d)
		if dirs.is_empty():
			break
		var chosen: Vector2i = dirs[rng.randi_range(0, dirs.size() - 1)]
		current += chosen
		grown.append(current)
		temp_used[current] = true

	return grown


static func _generate_obstacles(
	playable: Rect2i,
	rng: RandomNumberGenerator,
	occupied: Dictionary,
	catalog: PuzzleObstacleCatalog
) -> Array[PlacedObstacle]:
	var result: Array[PlacedObstacle] = []
	if catalog == null or catalog.entries.is_empty():
		return result

	var empty_cells: Dictionary = {}
	var all_playable_cells: Array[Vector2i] = []
	for row: int in range(playable.position.y, playable.end.y):
		for col: int in range(playable.position.x, playable.end.x):
			var cell: Vector2i = Vector2i(col, row)
			all_playable_cells.append(cell)
			if not occupied.has(cell):
				empty_cells[cell] = true

	# Group catalog entries by area descending so large store fixtures pack first.
	var area_groups: Dictionary = {}
	var areas: Array[int] = []
	for entry: PuzzleObstacleEntry in catalog.entries:
		if entry == null or entry.texture == null:
			continue
		var area: int = entry.get_area()
		if not area_groups.has(area):
			area_groups[area] = []
			areas.append(area)
		(area_groups[area] as Array).append(entry)
	areas.sort()
	areas.reverse()

	for area: int in areas:
		if empty_cells.is_empty():
			break
		var tier_entries: Array = area_groups[area]
		var scan_cells: Array[Vector2i] = all_playable_cells.duplicate()
		for i: int in range(scan_cells.size() - 1, 0, -1):
			var j: int = rng.randi_range(0, i)
			var tmp: Vector2i = scan_cells[i]
			scan_cells[i] = scan_cells[j]
			scan_cells[j] = tmp

		for origin: Vector2i in scan_cells:
			var order: Array[int] = []
			for k: int in range(tier_entries.size()):
				order.append(k)
			for i: int in range(order.size() - 1, 0, -1):
				var j: int = rng.randi_range(0, i)
				var tmp: int = order[i]
				order[i] = order[j]
				order[j] = tmp

			for idx: int in order:
				var entry: PuzzleObstacleEntry = tier_entries[idx] as PuzzleObstacleEntry
				var rel_cells: Array[Vector2i] = entry.get_relative_cells()
				if _can_place_obstacle(origin, rel_cells, empty_cells):
					for offset: Vector2i in rel_cells:
						empty_cells.erase(origin + offset)
					var placed: PlacedObstacle = PlacedObstacle.new()
					placed.cell = origin
					placed.footprint = entry.footprint
					placed.flip_h = entry.flip_h
					placed.texture = entry.texture
					placed.region = entry.region
					result.append(placed)
					break

	return result


static func _can_place_obstacle(origin: Vector2i, rel_cells: Array[Vector2i], empty_cells: Dictionary) -> bool:
	for offset: Vector2i in rel_cells:
		if not empty_cells.has(origin + offset):
			return false
	return true
