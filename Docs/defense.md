# Defense Side Architecture

Left-side hero tower defense mode (`Levels/defense_level.tscn`, instanced in `LeftViewport` of `Levels/game.tscn`, and independently runnable).

## Scene & Script Map

| Scene / Script | Class | Responsibility |
| --- | --- | --- |
| `Levels/defense_level.tscn` + `.gd` | `@tool DefenseLevel` | Left-side coordinator: syncs `TopLeftPath`/`TopPath`/`TopRightPath` (`Path2D`) from `DefenseGrid`, spawns zombies, splits delivered upgrades into `PlatformEntities/LeftUpgradeZone` (placeables: `TurretData`, `UpgradeTrapData`) and `PlatformEntities/RightUpgradeZone` (upgrades/consumables: `UpgradeModifierData`, `UpgradePlayerData`), manages player single-item inventory (`carried_item`), `_placed_turrets` (`PlatformEntities/Turrets`), `_placed_traps`, placement ghost previews, upgrade-focus highlights, and `Projectiles` layer (`z_index = 3`). |
| `Entities/Defense/upgrade_zone.tscn` + `.gd` | `@tool UpgradeZone` | Reusable grid-aligned delivery bay (`zone_size` in cells, `starting_upgrades`, `ZoneSprite`, `UILayer/ZoneLabel` via `WorldCanvasLayer`, `Pickups` container). Computes its own occupied cells from its scene position (synced to `DefenseGrid.set_staging_cells()`), fills closest to `exit_cell` first, evicts the oldest pickup (FIFO) when full without overflowing, and handles nearby-pickup queries and pre-placed crate registration. |
| `Entities/Defense/defense_grid.tscn` + `.gd` | `@tool DefenseGrid` | Procedural `AStar2D` grid synced to `GridConfig` (`13×15` at `24px`, `defense_top_wall_rows = 3`, no side/bottom borders). Renders via `TileMapLayer` (`Resources/Tilesets/defense_tileset.tres`: `ZombiePathLayer` + `TopPlatformLayer`). |
| `Entities/Defense/defense_player.tscn` + `.gd` | `DefensePlayer` | `CharacterBody2D` top-down movement (`defense_up/down/left/right`) restricted to raised buildable platforms (`PlatformEntities`, `z_index = 2`, `y_sort_enabled = true`). Auto-jumps across sunken zombie path ledges, uses `defense_interact` (`interact_requested`) for pickup/place/equip, displays carried-item badge via `UILayer/CarriedTagLabel` (`WorldCanvasLayer` + plain `Label`), and applies instant consumables (`apply_consumable_upgrade`, `apply_speed_boost`) with screen-space HD floating feedback labels. |
| `Entities/upgrade_pickup.tscn` + `.gd` | `@tool UpgradePickup` | Shared upgrade crate used in DefenseLevel's bottom `4×2` staging bays (also manually placeable via `@export var upgrade_data: UpgradeItemData` and auto-registered at runtime) and on PuzzleGrid branch tips. Renders `UpgradeItemData.ground_visuals` (`SpriteVisualData`, fallback to tinted crate) + `UILayer/TagLabel` (`WorldCanvasLayer` + plain `Label`) displaying `short_tag` styled with `accent_color`, plus `FocusHighlightComponent` when targeted for pickup. |
| `Entities/Defense/defense_trap.tscn` + `.gd` | `DefenseTrap` | `Area2D` (mask 2) path/entrance hazard (`PlacementType.PATH` spike traps, `PlacementType.ENTRANCE` barricades). Renders via `Sprite2D` using `UpgradeTrapData.trap_visuals` (falling back to `ground_visuals` or tinted placeholder), kills `kill_capacity` zombies before emitting `trap_broken`, and draws remaining-kill pips. |
| `Entities/Defense/defense_door.tscn` + `.gd` & `Entities/exit_door.tscn` | `DefenseDoor` | Synced animated door communicating open/close state via `GameEvents.set_door_channel_hold` / `door_state_changed`. |
| `Entities/Defense/turret.tscn` + `.gd` | `@tool Turret` | `BaseSprite` + rotating `TopSprite` (`Muzzle`) + `TurretAttackComponent` + `FocusHighlightComponent`. Single `@export var turret_data: TurretData` with live 2D editor preview; owns visuals (`base_visuals`, `top_visuals`), target rotation, elevation, additive `UpgradeModifierData` stacking, `TurretData` visual/projectile swaps preserving modifiers, upgrade pips, focus rings, and ghost previews; passes its live `TurretData` reference to `TurretAttackComponent` and forwards `projectile_fired`. |
| `Entities/Defense/turret_projectile.tscn` + `.gd` | `TurretProjectile` | `Area2D` (mask 2) projectile configured via `ProjectileData` (`visuals: SpriteVisualData`, direct damage, speed, splash AoE, stacked DoTs). |
| `Entities/Zombie/zombie.tscn` + `.gd` | `Zombie` | `PathFollow2D` in `"zombies"` group with `Hitbox` (`Area2D`, layer 2), `HealthComponent`, and `StatusEffectComponent`. Modulates toward blended active DoT tints, flashes on damage/ticks, emits `reached_exit` at the bottom-center exit. |
| `Components/turret_attack_component.tscn` + `.gd` | `TurretAttackComponent` | Zero-export combat component driven directly by `TurretData`: handles nearest-zombie targeting, fire cooldown, volley/spread calculation, projectile scene resolution, and emitting `projectile_fired`. |
| `Components/status_effect_component.tscn` + `.gd` | `StatusEffectComponent` | Multi-DoT ticker emitting `dot_tick(damage, tint)` and `active_effects_changed()`. |
| `Components/focus_highlight_component.tscn` + `.gd` | `@tool FocusHighlightComponent` | Reusable `Node2D` focus ring, glow fill, and corner brackets component attachable to any `.tscn` (`set_focused()`, static `find_on()` / `set_on_node()`). |
| `Components/world_canvas_layer.gd` | `@tool WorldCanvasLayer` | Zero-export `CanvasLayer` script that anchors any standard Godot `Control` tree (`scale = Vector2.ONE`) to its parent `Node2D`'s screen position, scaling proportionally from `display/window/size/viewport_height` across all resolutions with WYSIWYG 2D editor preview. |
| `Components/pixel_camera.tscn` + `.gd` | `@tool PixelCamera` | Zero-export auto-fitting `Camera2D` synced to `GridConfig` and `viewport.size_changed`, instanced in both `DefenseLevel` and `PuzzleLevel`. |

## Grid & Layout Rules

- **Winding Path:** Connects the 3 top entry windows at `merge_row` (`top_wall_rows + 2`), then winds down in horizontal switchback lanes (`min_clearance_cells = 1`) to the bottom-center `exit_cell`.
- **Staging Zones:** Two `UpgradeZone` instances (`LeftUpgradeZone` at `(0, 288)` for placeables, `RightUpgradeZone` at `(216, 288)` for upgrades/consumables; default `4×2` cells each) define the reserved staging cells dynamically via `DefenseGrid.set_staging_cells()`, blocking turret placement and evicting the oldest pickup (FIFO) when a bay is full.
- **Cross-Mode Signals:**
  - Listens to `GameEvents.upgrades_delivered(items)` → spawns `UpgradePickup` crates in staging zones.
  - Emits `GameEvents.zombie_escaped()` when a zombie reaches `exit_cell`.

## Future Planned Work

- Defense player melee combat on `defense_attack`.
