# Upgrades, Visuals & Cross-Mode Delivery

Shared `Resource` architecture (`Resources/`) and autoload signal bus (`Autoloads/game_events.gd`) connecting `PuzzleLevel` and `DefenseLevel`.

## Cross-Mode Signal Bus (`GameEvents`)

Registered as an autoload in `project.godot` (`Autoloads/game_events.gd`):

- `signal zombie_escaped()` — emitted by `DefenseLevel` when a zombie exits; `PuzzleLevel` spawns a `PuzzleZombie` at `ExitDoor`.
- `signal upgrades_delivered(items: Array[UpgradeItemData])` — emitted by `PuzzleLevel` at `ExitDoor`; `DefenseLevel` spawns `UpgradePickup` crates in the bottom `4×2` staging zones.
- `signal puzzle_player_hit()` — emitted by `PuzzleLevel` when a `PuzzleZombie` contacts `PuzzlePlayer` (zombie is killed on contact); `Game` (`Levels/game.gd`) listens to handle shared hit/game-over logic.
- `signal game_over()` — emitted when the game ends; `PuzzleLevel` disables player movement and freezes active `PuzzleZombie`s.
- `signal door_state_changed(channel: StringName, is_open: bool)` — managed via `set_door_channel_hold()` / `is_door_channel_open()` to keep linked doors synced.

## Shared Visual Resource (`SpriteVisualData`)

- `Resources/sprite_visual_data.gd` (`SpriteVisualData extends Resource`) — reusable sprite sheet & looping animation sub-resource (`texture`, `tint`, `offset`, `hframes`, `vframes`, `frame`, `animate`, `animation_fps`) with helpers `clone()`, `apply_to_sprite()`, `draw_on_canvas()`, `is_animated()`, and `get_frame_at_time()`.
- Used across `UpgradeItemData.ground_visuals`, `UpgradeTrapData.trap_visuals`, `TurretData.base_visuals`, `TurretData.top_visuals`, and `ProjectileData.visuals`.

## Typed Upgrade Resource Hierarchy (`Resources/`)

| Resource Script | Class | Purpose |
| --- | --- | --- |
| `Resources/upgrade_item_data.gd` | `UpgradeItemData` | Base resource: `item_name`, `short_tag`, `tier` (1–5), `accent_color`, `footprint_size` (`Vector2i`, default `1×1`, `2×2` for 48×48 large crates/turrets), `ground_visuals: SpriteVisualData`, virtual `clone_item()`. |
| `Resources/turret_data.gd` | `TurretData extends UpgradeItemData` | Unified turret config & upgrade: combat stats, `projectile_data`, `base_visuals`, `top_visuals`, `muzzle_offset`, `rotate_top`. Placing on empty cells builds a turret (`1×1` or `2×2`); placing on an existing turret swaps visuals/projectile (and upgrades `1×1 → 2×2` if surrounding cells are free) while preserving stacked additive modifiers. |
| `Resources/projectile_data.gd` | `ProjectileData` | Shared attack payload for both `TurretProjectile` (`DeliveryMode.PROJECTILE`) and `TurretBeam` (`DeliveryMode.BEAM`): damage, speed, lifetime, beam dimensions (`beam_length`, `beam_width`, `beam_loop_start_frame`), `visuals: SpriteVisualData`, splash AoE, built-in DoT (`dot_*`), and shared `apply_hit_to_zombie()` / `apply_dots_to_zombie()` helpers. |
| `Resources/upgrade_modifier_data.gd` | `UpgradeModifierData extends UpgradeItemData` | Additive turret upgrades (`projectile_speed_bonus`, `fire_cooldown_multiplier`, `extra_bullets`, `bonus_damage`, `splash_radius_bonus`, `splash_damage_bonus`). |
| `Resources/upgrade_trap_data.gd` | `UpgradeTrapData extends UpgradeItemData` | Placeable defense hazards (`placement_type`: `PATH` or `ENTRANCE`, `kill_capacity`, `trap_visuals: SpriteVisualData`). |
| `Resources/upgrade_player_data.gd` | `UpgradePlayerData extends UpgradeItemData` | Instant player consumables (`heal_amount`, `max_health_bonus`, `speed_boost_multiplier`, `speed_boost_duration`) applied immediately on pickup without occupying the carry slot. |
| `Resources/tier_odds_entry.gd` | `TierOddsEntry` | Per-level tier spawn weights (`tier_1_percent`..`tier_5_percent`) for `PuzzleLevel.tier_spawn_odds`. |

## Preset Resources

- `Resources/Bullets/`: `bullet_default.tres`, `bullet_sawblade.tres`, `bullet_air.tres`, `bullet_flame.tres` (`DeliveryMode.BEAM`, Fire DoT)
- `Resources/Turrets/`: `turret_default.tres` (Tier 1, `TUR`), `turret_sawblade.tres` (Tier 1, `SAW`), `turret_vauum.tres`, `turret_flamethrower.tres` (2×2, `FLM`)
- `Resources/Upgrades/Modifiers/`: `upgrade_faster_bullets.tres` (Tier 2, `SPD`), `upgrade_aoe_splash.tres` (Tier 4, `AOE`), `upgrade_more_bullets.tres` (Tier 5, `MLT`)
- `Resources/Upgrades/Traps/`: `upgrade_spike_trap.tres` (Tier 1, `SPK`), `upgrade_barricade.tres` (Tier 3, `BAR`)
- `Resources/Upgrades/Player/`: `upgrade_health_recovery.tres` (Tier 1, `+HP`), `upgrade_speed_boost.tres` (Tier 2, `MOV`), `upgrade_health_increase.tres` (Tier 3, `MAX`)

## End-to-End Delivery Flow

1. `PuzzleLevel` rolls tier-weighted upgrades onto active branches (1 on Levels 1–2, +1 every 2 levels up to 4) and spawns shared `UpgradePickup` (`Entities/upgrade_pickup.tscn`) instances on `PuzzleGrid` branch tips.
2. Pushing `UpgradeBox` to a lit branch tip collects that upgrade as pending and dims the branch.
3. Breaking `UpgradeBox` resets collected upgrades back to their branch tips and resets player/box to start.
4. Reaching `ExitDoor` emits `GameEvents.upgrades_delivered(items)` → `DefenseLevel` spawns `UpgradePickup` crates in the `4×2` bottom staging zones → `DefensePlayer` picks up and places/equips them with `defense_interact`.
