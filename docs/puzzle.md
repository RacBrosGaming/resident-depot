# Puzzle Side Architecture

Right-side store-aisle puzzle mode (`puzzle/puzzle_level.tscn`, instanced in `RightViewport` of `main/game.tscn`, and independently runnable).

## Scene & Script Map

| Scene / Script | Class | Responsibility |
| --- | --- | --- |
| `puzzle/puzzle_level.tscn` + `.gd` | `PuzzleLevel` | Right-side coordinator with zero `_physics_process` polling: reacts to `PuzzlePlayer` (`pickup_touched`, `zombie_touched`, `died`), `PuzzleGrid.ExitDoor` (`player_reached_door`), and `GameEvents` (`zombie_escaped`, `game_over`). Uses `data/config/tier_progression.tres` (`TierProgression`) and `upgrade_pool` to roll wave-gated upgrades onto active branches. |
| `puzzle/puzzle_maze_generator.gd` | `PuzzleMazeGenerator` | Pure `RefCounted` procedural generator producing typed `LayoutResult` (`main_path`, `branches: Array[BranchData]`, `placed_obstacles: Array[PlacedObstacle]`) on the 2-wide `4×4` macro-grid and packing store fixtures largest-area-first from `PuzzleObstacleCatalog` (`data/config/puzzle_obstacle_catalog.tres`). |
| `puzzle/puzzle_grid.tscn` + `.gd` | `@tool PuzzleGrid` | Renders and configures the puzzle room via native `TileMapLayer` nodes: `BackgroundLayer` (`z_index = -2`), darkened `FloorLayer`, `PathLayer` (`PuzzlePathLayer`, native `set_cells_terrain_connect()` + `NavigationPolygon` Layer 0), invisible `WallColliderLayer` (Layer 1 `Walls` physics covering all non-walkable cells and barricaded inactive branches), `ObstacleDrawer`, `BarricadeDrawer`, `BranchPickups`, and `ExitDoor`. |
| `puzzle/puzzle_path_layer.gd` | `@tool PuzzlePathLayer` | `TileMapLayer` subclass overriding `_use_tile_data_runtime_update()` / `_tile_data_runtime_update()` to strip `NavigationPolygon` data from barricaded inactive branch cells while keeping their floor tiles rendered behind barricades. |
| `puzzle/puzzle_player.tscn` + `.gd` | `PuzzlePlayer` | Combined player + cart `CharacterBody2D` (`collision_mask = 1` `Walls`) using shared `data/sprites/puzzle_player_sprite_frames.tres`, pure `HealthComponent` (`max_health = 3`), `HurtAudioPlayer` (`AudioStreamRandomizer` `PLAYBACK_SEQUENTIAL` over `storage_dude_hurt_1..3.wav`), `WalkAudioPlayer` (`cart.wav`), and `Hitbox` (`Area2D`, Layer 3 `PuzzlePlayer`, mask `PuzzleZombies | Pickups`) emitting `pickup_touched`, `zombie_touched`, and `died` upward. |
| `puzzle/puzzle_zombie.tscn` + `.gd` | `PuzzleZombie` | Escaped defense zombie (`CharacterBody2D`, `collision_mask = 1` `Walls`) using shared `data/sprites/zombie_sprite_frames.tres`, `NavigationAgent2D` backed by `PuzzlePathLayer`, `RepathTimer` (`0.2s`), and `Hitbox` (`Area2D` on Layer 4 `PuzzleZombies`). |

## Path Generation, Junk Barricades & Store Obstacles

- **2-Wide Macro-Grid (`4×4` of `2×2` rooms on `11×11`):** Both the winding main path and up to **4 dead-end branches** are **2 cells wide (`48px`)**, separated by `1`-tile (`24px`) obstacle dividers.
- **Branch Activation & Barricades:** `PuzzleLevel` activates `starting_active_branches = 1` on Levels 1–4 and +1 every `4` completed levels up to all 4 branches. Inactive branches are blocked visually by `2×2` `barricade.png` carts on `BarricadeDrawer`, physically blocked via `WallColliderLayer`, and navigation-excluded via `PuzzlePathLayer.set_blocked_cells()`.
- **Native Autotiling & Physics:** `PathLayer` and `FloorLayer` use `set_cells_terrain_connect()` on `data/tilesets/store_tileset.tres` Terrain Set 0 (`Path`). `WallColliderLayer` paints Source 3 `(0,0)` on every non-walkable cell for native `TileMapLayer` physics collision.
- **Data-Driven Store Obstacles:** `data/config/puzzle_obstacle_catalog.tres` (`PuzzleObstacleCatalog` + `PuzzleObstacleEntry`) defines all store fixtures and barricade visuals, packed largest-area-first by `PuzzleMazeGenerator`.

## Movement, Hazards & Cross-Mode Flow

- `PuzzlePlayer` moves smoothly in 8 directions (`puzzle_up/down/left/right`) via `move_and_slide()` against `WallColliderLayer`.
- Overlapping an `UpgradePickup/PickupArea` (Layer 5 `Pickups`) emits `pickup_touched`, collects the upgrade onto the cart (`0..4` visual stacks), and removes the pickup.
- Overlapping `ExitDoor/DeliveryDetector` (mask 3 `PuzzlePlayer`) emits `player_reached_door`, opens the door, emits `GameEvents.upgrades_delivered(items)`, increments `completed_levels`, and defers `_start_new_run(true)`.
- **Zombie Sabotage:** Listening to `GameEvents.zombie_escaped` spawns a `PuzzleZombie` at `ExitDoor` pursuing `PuzzlePlayer` via `NavigationAgent2D`. Overlapping `PuzzleZombie/Hitbox` (Layer 4 `PuzzleZombies`) emits `zombie_touched`, frees the zombie, and calls `player.take_damage(1)`. At 0 HP, `PuzzlePlayer.died` triggers `GameEvents.puzzle_player_died` → `Game` emits `GameEvents.game_over`.
