# Defense Side Architecture

Left-side hero tower defense mode (`Levels/defense_level.tscn`, instanced in `LeftViewport` of `Levels/game.tscn`, and independently runnable).

## Scene & Script Map

| Scene / Script | Class | Responsibility |
| --- | --- | --- |
| `Levels/defense_level.tscn` + `.gd` | `@tool DefenseLevel` | Left-side coordinator: syncs `TopLeftPath`/`TopPath`/`TopRightPath` (`Path2D`) from `DefenseGrid`, spawns zombies, manages player single-item inventory (`carried_item`), `_placed_turrets`, `_staged_pickups`, `_placed_traps`, placement ghost previews, upgrade-focus highlights, and `Projectiles` layer (`z_index = 2`). |
| `Entities/Defense/defense_grid.tscn` + `.gd` | `@tool DefenseGrid` | Procedural `AStar2D` grid synced to `GridConfig` (`13×15` at `24px`, `defense_top_wall_rows = 3`, no side/bottom borders). Renders via `TileMapLayer` (`Resources/Tilesets/defense_tileset.tres`: `ZombiePathLayer` + `TopPlatformLayer`). |
| `Entities/Defense/defense_player.tscn` + `.gd` | `DefensePlayer` | `CharacterBody2D` top-down movement (`defense_up/down/left/right`) restricted to raised buildable platforms (`PlatformEntities`, `z_index = 1`, `y_sort_enabled = true`). Auto-jumps across sunken zombie path ledges, uses `defense_interact` (`interact_requested`) for pickup/place/equip, displays carried-item badge via HD `CarriedTagLabel` (`Label`), and applies instant consumables (`apply_consumable_upgrade`, `apply_speed_boost`) with HD floating feedback labels. |
| `Entities/upgrade_pickup.tscn` + `.gd` | `@tool UpgradePickup` | Shared upgrade crate used in DefenseLevel's bottom `4×2` staging bays (also manually placeable via `@export var upgrade_data: UpgradeItemData` and auto-registered at runtime) and on PuzzleGrid branch tips. Renders `UpgradeItemData.ground_visuals` (`SpriteVisualData`, fallback to tinted crate) + HD `TagLabel` (`Label` child node, `scale = 1/3`, `texture_filter = Linear`) displaying `short_tag` styled with `accent_color`, plus `FocusHighlightComponent` when targeted for pickup. |
| `Entities/Defense/defense_trap.tscn` + `.gd` | `DefenseTrap` | `Area2D` (mask 2) path/entrance hazard (`PlacementType.PATH` spike traps, `PlacementType.ENTRANCE` barricades). Renders via `Sprite2D` using `UpgradeTrapData.trap_visuals` (falling back to `ground_visuals` or tinted placeholder), kills `kill_capacity` zombies before emitting `trap_broken`, and draws remaining-kill pips. |
| `Entities/Defense/defense_door.tscn` + `.gd` & `Entities/exit_door.tscn` | `DefenseDoor` | Synced animated door communicating open/close state via `GameEvents.set_door_channel_hold` / `door_state_changed`. |
| `Entities/Defense/turret.tscn` + `.gd` | `Turret` | `BaseSprite` + rotating `TopSprite` (`Muzzle`, `top_facing_offset_degrees = 90.0`) + `TurretAttackComponent` + `FocusHighlightComponent`. Driven by `TurretData` (`base_visuals`, `top_visuals`, `projectile_data`). Supports additive `UpgradeModifierData` stacking, `TurretData` visual/projectile swaps preserving modifiers, upgrade pips, focus rings, and ghost previews. |
| `Entities/Towers/turret_projectile.tscn` + `.gd` | `TurretProjectile` | `Area2D` (mask 2) projectile configured via `ProjectileData` (`visuals: SpriteVisualData`, direct damage, speed, splash AoE, stacked DoTs). |
| `Entities/Zombie/zombie.tscn` + `.gd` | `Zombie` | `PathFollow2D` in `"zombies"` group with `Hitbox` (`Area2D`, layer 2), `HealthComponent`, and `StatusEffectComponent`. Modulates toward blended active DoT tints, flashes on damage/ticks, emits `reached_exit` at the bottom-center exit. |
| `Components/turret_attack_component.tscn` + `.gd` | `TurretAttackComponent` | Nearest-zombie targeting and fire-cooldown ticker. |
| `Components/status_effect_component.tscn` + `.gd` | `StatusEffectComponent` | Multi-DoT ticker emitting `dot_tick(damage, tint)` and `active_effects_changed()`. |
| `Components/focus_highlight_component.tscn` + `.gd` | `@tool FocusHighlightComponent` | Reusable `Node2D` focus ring, glow fill, and corner brackets component attachable to any `.tscn` (`set_focused()`, static `find_on()` / `set_on_node()`). |

## Grid & Layout Rules

- **Winding Path:** Connects the 3 top entry windows at `merge_row` (`top_wall_rows + 2`), then winds down in horizontal switchback lanes (`min_clearance_cells = 1`) to the bottom-center `exit_cell`.
- **Staging Zones:** Reserves two `4×2` staging zones (`staging_zone_columns = 4`) on the far left and far right of the bottom 2 walkable rows (`is_staging_cell`, `is_turret_buildable_cell`, `get_delivery_staging_cells`) where delivered upgrades spawn and turrets cannot be placed.
- **Cross-Mode Signals:**
  - Listens to `GameEvents.upgrades_delivered(items)` → spawns `UpgradePickup` crates in staging zones.
  - Emits `GameEvents.zombie_escaped()` when a zombie reaches `exit_cell`.

## Future Planned Work

- Defense player melee combat on `defense_attack`.
