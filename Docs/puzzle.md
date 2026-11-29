# Puzzle Side Architecture

Right-side store-aisle puzzle mode (`Levels/puzzle_level.tscn`, instanced in `RightViewport` of `Levels/game.tscn`, and independently runnable).

## Scene & Script Map

| Scene / Script | Class | Responsibility |
| --- | --- | --- |
| `Levels/puzzle_level.tscn` + `.gd` | `PuzzleLevel` | Right-side coordinator: tracks `completed_levels`, `upgrade_pool`, `tier_spawn_odds`, rolled branch upgrades (`_branch_upgrades`), collected `_pending_branches`, and active `PuzzleZombie`s. |
| `Entities/Puzzle/puzzle_grid.tscn` + `.gd` | `@tool PuzzleGrid` | Procedural 2-wide macro-grid + `AStar2D` graph synced to `GridConfig` (`11×11` playable interior = exact `4×4` grid of `2×2` rooms with `1`-tile obstacle dividers + `2`-row top wall + `1`-tile outer border = `13×15` at `24px`). Renders via `FloorLayer`, `PathLayer`, `ObstacleDrawer` (`Node2D`), `BarricadeDrawer` (`Node2D`, full brightness), `ExitDoor`, `BranchPickups` (`UpgradePickup` instances), and generates merged `WallColliders` (`StaticBody2D`, layer 1) around all non-walkable cells and junk barricades. |
| `Entities/Puzzle/puzzle_player.tscn` + `.gd` | `PuzzlePlayer` | Combined player + upgrade cart `CharacterBody2D` (`48×64` / `32×64` `storage_dude_walk_*_0..4` sprites anchored at `(0, -20)` on `y_sort_enabled` `Entities` container). Uses 8-way normalized held-key movement (`move_and_slide()` against `WallColliders`), `Hitbox` (`Area2D`, layer 2) for `ExitDoor` detection, `HealthComponent` (`max_health = 3`), `HurtAudioPlayer` (`AudioStreamPlayer2D` on `&"SFX"` bus playing `storage_dude_hurt_1..3.wav` sequentially on hit), `WalkAudioPlayer` (`AudioStreamPlayer2D` on `&"SFX"` bus looping `cart.wav` while walking), and switches `idle_*_{0..4}` / `walk_*_{0..4}` animations by carried upgrade count. |
| `Entities/Puzzle/puzzle_zombie.tscn` + `.gd` | `PuzzleZombie` | Escaped defense zombie spawned at `ExitDoor` that navigates `PuzzleGrid.find_cell_path()` on `AStar2D` toward `PuzzlePlayer`. |
| `Components/grid_movement_component.tscn` + `.gd` | `GridMovementComponent` | Smooth grid-step tweening component synced to `GridConfig` and `grid_offset` (used by `PuzzleZombie`). |

## Path Generation, Junk Barricades & Store Obstacles

- **2-Wide Macro-Grid (`4×4` of `2×2` rooms on `11×11`):** Both the winding main path and dead-end branches are **2 cells wide (`48px`)**, separated by `1`-tile (`24px`) obstacle dividers.
- **Randomized Bottom Start:** Picks a random bottom macro-column on the `4×4` macro-grid; `PuzzlePlayer` spawns at the center of that `2×2` starting alcove (`get_start_world_position()`).
- **Winding Switchback Main Path:** Winds upward through the `4×4` macro-grid and spans the two top-center macro-columns so the top-center `ExitDoor` connects directly into the top 2-wide aisle.
- **Always 4 Branches + Junk Entrance Barricades:**
  - `PuzzleGrid` generates up to **4 2-wide dead-end branches** (main-path macro junctions + sub-branch fallback + retry safety net).
  - `PuzzleLevel` activates `starting_active_branches = 1` on Levels 1–4 and activates **+1 branch every `active_branch_levels_per_step = 4` levels** up to all 4 branches (Levels 1–4: 1, Levels 5–8: 2, Levels 9–12: 3, Levels 13+: 4). Rolling a turret on a branch excludes that turret from remaining branches on the same puzzle and drops its tier's roll weight to `1%` for the remaining slots.
  - All aisles render normally on `PathLayer` (no dark/dim hallways). Inactive branches (and any sub-branch whose parent isn't needed for an active sub-branch) are physically blocked at their entrance with a `2×2` (`48×48`) `Art/barricade.png` cart drawn at full brightness on `BarricadeDrawer` (extending strictly into the blocked branch) and excluded from `AStar2D` / blocked by `WallColliders`.
  - Active branches stay open for the entire level (before and after collecting their `UpgradePickup`, which spawns centered in the branch's `2×2` tip block under `BranchPickups`).
- **8-Bit 3×3 Minimal Autotile Lookup:** `_resolve_path_source_id()` and `_build_autotile_lookup()` read all 8 terrain peering bits (4 cardinals + 4 corners) from whatever 3×3 minimal autotile `TileSet` is assigned to `PathLayer` so 2-wide corridors render smooth open interiors with crisp corners.
- **Physics Wall Colliders:** `_rebuild_wall_colliders()` merges contiguous horizontal runs of non-walkable cells into `RectangleShape2D` colliders under `WallColliders` (`StaticBody2D`, layer 1) so `PuzzlePlayer` slides smoothly along aisle walls without taking damage.
- **Store Obstacles (`Art/Obstacles/`):** `_generate_obstacles()` fills 100% of empty non-path playable cells by greedily packing multi-tile store fixtures largest-first into gaps, then filling leftover `1×1` cells with the 4 cardboard box variants from `obstacle_box.png`. Drawn via `ObstacleDrawer` (`Node2D` in `puzzle_grid.tscn` using its built-in `Modulate` and `Texture Filter = Nearest`).

## Movement, Hazards & Cross-Mode Flow

- `PuzzlePlayer` moves smoothly in 8 directions while `puzzle_up/down/left/right` keys are held, sliding along `WallColliders` with no wall-bump damage.
- Entering any cell of a lit branch's `2×2` tip collects its upgrade and updates the cart's stacked box visual (`0..4`).
- Reaching `ExitDoor` opens the door, emits `GameEvents.upgrades_delivered(items)` (if any upgrades were collected), increments `completed_levels`, and generates the next puzzle.
- **Zombie Sabotage:** Listening to `GameEvents.zombie_escaped` spawns a `PuzzleZombie` at `ExitDoor` that pathfinds toward `PuzzlePlayer`'s current cell. On contact, the zombie is killed, `GameEvents.puzzle_player_hit` is emitted, and `PuzzlePlayer.take_damage(1)` deducts 1 HP via `HealthComponent` (3 max HP), flashes red, and plays `storage_dude_hurt_1.wav` → `2` → `3` via `HurtAudioPlayer`. When health reaches 0, `PuzzlePlayer.died` triggers `GameEvents.puzzle_player_died`, which `Game` (`Levels/game.gd`) handles by emitting `GameEvents.game_over`.
