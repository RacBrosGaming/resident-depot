# Puzzle Side Architecture

Right-side store-aisle puzzle mode (`Levels/puzzle_level.tscn`, instanced in `RightViewport` of `Levels/game.tscn`, and independently runnable).

## Scene & Script Map

| Scene / Script | Class | Responsibility |
| --- | --- | --- |
| `Levels/puzzle_level.tscn` + `.gd` | `PuzzleLevel` | Right-side coordinator: tracks `completed_levels`, `upgrade_pool`, `tier_spawn_odds`, rolled branch upgrades (`_branch_upgrades`), collected `_pending_branches`, `_move_history`, and active `PuzzleZombie`s. |
| `Entities/Puzzle/puzzle_grid.tscn` + `.gd` | `@tool PuzzleGrid` | Procedural `AStar2D` grid synced to `GridConfig` (`11×11` playable interior + `2`-row top wall + `1`-tile outer border = `13×15` at `24px`). Renders via `FloorLayer`, `PathLayer`, `DimPathLayer`, `ObstacleDrawer` (`Node2D`), `ExitDoor`, and `BranchPickups` (`UpgradePickup` instances). |
| `Entities/Puzzle/puzzle_player.tscn` + `.gd` | `PuzzlePlayer` | `24×48` sprite anchored to bottom `24×24` cell (`Entities` container has `y_sort_enabled = true`). Reads discrete `puzzle_up/down/left/right` inputs, emits `move_requested(direction)`, fades slightly (`set_occluding_box`) when south of the box. |
| `Entities/Puzzle/upgrade_box.tscn` + `.gd` | `UpgradeBox` | Pushable crate composed with `GridMovementComponent` + `HealthComponent`, positioned 1 cell ahead of `PuzzlePlayer`. |
| `Entities/Puzzle/puzzle_zombie.tscn` + `.gd` | `PuzzleZombie` | Escaped defense zombie spawned at `ExitDoor` that navigates `PuzzleGrid.find_cell_path()` on `AStar2D` toward `PuzzlePlayer`. |
| `Components/grid_movement_component.tscn` + `.gd` | `GridMovementComponent` | Smooth grid-step tweening component synced to `GridConfig` and `grid_offset`. |
| `Components/health_component.tscn` + `.gd` | `HealthComponent` | Reusable health/damage/healing component (`damaged`, `health_changed`, `depleted`). |

## Path Generation, Dimming & Store Obstacles

- **Randomized Bottom Start:** Picks `start_col` randomly from any bottom interior playable column **excluding the far-left and far-right corners** (columns `2..10` on the `11×11` playable grid). Player starts on the bottom row; `UpgradeBox` starts 1 cell above.
- **Winding Switchback Main Path:** Sweeps horizontally back and forth across spaced rows (`min_clearance_cells = 1`) from bottom start up to the top-center `ExitDoor`, matching `DefenseGrid`'s serpentine aisle feel.
- **Always 4 Branches + Progressive Activation:**
  - `PuzzleGrid` always generates **4 dead-end branches** (main-path passes + sub-branch fallback off interior branch cells + retry safety net).
  - `PuzzleLevel` activates `starting_active_branches = 1` on Levels 1–2 and activates **+1 branch every `active_branch_levels_per_step = 2` levels** up to all 4 branches (Levels 1–2: 1, Levels 3–4: 2, Levels 5–6: 3, Levels 7+: 4).
  - Inactive branches are walkable dead-ends with no upgrade and render on `DimPathLayer` (using `DimPathLayer`'s built-in `Modulate`). Active branches render lit on `PathLayer` (including any parent corridor leading to a lit sub-branch) and dim automatically once their upgrade is collected.
  - Available branch tips instantiate the shared `UpgradePickup` scene (`Entities/upgrade_pickup.tscn`) under `BranchPickups` (with a placeholder preview on branch 0 in the editor).
- **Dynamic TileSet Peering Lookup:** `_resolve_path_source_id()` and `_build_cardinal_atlas_lookup()` read terrain peering bits from whatever 3×3 minimal autotile `TileSet` is assigned to `PathLayer` / `DimPathLayer` (e.g. `defense_tileset.tres` or `puzzle_grid_tileset.tres`), preferring `0` corner bits so adjacent non-connected corridors keep walls.
- **Store Obstacles (`Art/Obstacles/`):** `_generate_obstacles()` fills 100% of empty non-path playable cells by greedily packing multi-tile store fixtures largest-first into gaps (including 10-cell L-shaped `4×3` `obstacle_racks.png` in normal `_|` and horizontally flipped `|_` orientations, `3×3` paint shelf, `3×2` pallets, `2×3` fridge, `2×2` washer, `1×2` barrels, `2×1` toolbox), then filling leftover `1×1` cells with the 4 cardboard box variants from `obstacle_box.png`. Drawn via `ObstacleDrawer` (`Node2D` in `puzzle_grid.tscn` using its built-in `Modulate` and `Texture Filter = Nearest`).

## Movement, Hazards & Cross-Mode Flow

- Any move onto a connected `AStar2D` tile is valid (including backtracking). Moving off the path (or pulling past start) damages `UpgradeBox`.
- If `UpgradeBox` breaks (or is hit by a `PuzzleZombie` away from start), collected upgrades reset to their branch tips and the player/box reset to start (`_reset_to_start()`).
- Reaching `ExitDoor` opens the door, emits `GameEvents.upgrades_delivered(items)` (if any upgrades were collected), increments `completed_levels`, and generates the next puzzle.
- **Zombie Sabotage:** Listening to `GameEvents.zombie_escaped` spawns a `PuzzleZombie` at `ExitDoor`. Hitting the player/box breaks the box (resetting to start); catching the player **at the start tile** emits `GameEvents.game_over`.
