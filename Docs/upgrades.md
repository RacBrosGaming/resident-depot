# Upgrades, Visuals & Cross-Mode Delivery

Shared `Resource` architecture (`Resources/`) and autoload signal bus (`Autoloads/game_events.gd`) connecting `PuzzleLevel` and `DefenseLevel`.

## Cross-Mode Signal Bus (`GameEvents`)

Registered as an autoload in `project.godot` (`Autoloads/game_events.gd`):

- `signal zombie_escaped()` — emitted by `DefenseLevel` when a zombie exits; `PuzzleLevel` spawns a `PuzzleZombie` at `ExitDoor`.
- `signal upgrades_delivered(items: Array[UpgradeItemData])` — emitted by `PuzzleLevel` at `ExitDoor`; `DefenseLevel` spawns `UpgradePickup` crates in the bottom `4×2` staging zones.
- `signal puzzle_player_hit()` — emitted by `PuzzleLevel` when a `PuzzleZombie` contacts `PuzzlePlayer` (zombie is killed on contact, player takes 1 damage and plays the next hurt SFX).
- `signal puzzle_player_died()` — emitted by `PuzzleLevel` when `PuzzlePlayer`'s `HealthComponent` reaches 0; `Game` (`Levels/game.gd`) listens and emits `GameEvents.game_over`.
- `signal game_over()` — emitted when the game ends; `PuzzleLevel` disables player movement and freezes active `PuzzleZombie`s, and `Game` fades out into `UI/game_over_screen.tscn`.
- `signal door_state_changed(channel: StringName, is_open: bool)` — managed via `set_door_channel_hold()` / `is_door_channel_open()` to keep linked doors synced.
- `signal door_health_changed(channel: StringName, current_health: int, max_health: int, reason: StringName)` — managed via `set_door_channel_health()` / `get_door_channel_health()` to keep linked `ExitDoor` health, damage flash/shake, `death` (`door-sploded.png`), and `+HP`/`MAX` repairs synced across Defense and Puzzle sides.
- `signal defense_waves_completed_changed(waves_completed: int)` — managed via `set_defense_waves_completed()` / `defense_waves_completed`; `DefenseLevel` sets `0` at start and updates on each wave clear so `PuzzleLevel.get_current_tier_odds()` gates upgrade tiers by defense waves completed (falling back to `completed_levels` when running `puzzle_level.tscn` standalone).
- Run stats tracking (`record_zombie_kill(source_name)`, `add_run_elapsed_time(delta)`, `get_run_stats_snapshot()`, plus internal listeners on `zombie_escaped` and `upgrades_delivered`) — records waves cleared, unpaused time survived, total zombies killed/escaped, kills by source (turret `item_name`, trap `item_name`, or `"Employee Hammer"`), and delivered item counts for `UI/game_over_screen.tscn`.
- `reset_run_state()` — clears per-run cached state (`defense_waves_completed`, door channel holders/health, and run stats) before returning to `UI/splash_screen.tscn` on Restart.

## Shared Visual Resource (`SpriteVisualData`)

- `Resources/sprite_visual_data.gd` (`SpriteVisualData extends Resource`) — reusable sprite sheet & looping animation sub-resource (`texture`, `tint`, `offset`, `hframes`, `vframes`, `frame`, `random_frame_pool`, `animate`, `animation_frame_count`, `animation_fps`) with helpers `clone()`, `apply_to_sprite()`, `apply_stretched_to_sprite()`, static `clear_sprite()`, `is_animated()`, and `get_frame_at_time(elapsed_time, loop_start_frame)`. When `random_frame_pool` is non-empty, `clone()` / `apply_to_sprite()` picks a random static frame at runtime.
- Used across `UpgradeItemData.ground_visuals`, `UpgradeTrapData.trap_visuals`, `TurretData.base_visuals`, `TurretData.top_visuals`, and `ProjectileData.visuals`.

## Typed Upgrade Resource Hierarchy (`Resources/`)

| Resource Script | Class | Purpose |
| --- | --- | --- |
| `Resources/upgrade_item_data.gd` | `UpgradeItemData` | Base resource: `item_name`, `short_tag`, `tier` (0–5; 0 = unpickable junk), `can_pickup`, `accent_color`, `footprint_size` (`Vector2i`, default `1×1`, `2×2` for 48×48 large crates/turrets), `ground_visuals: SpriteVisualData`, virtual `clone_item()`. |
| `Resources/turret_data.gd` | `TurretData extends UpgradeItemData` | Unified turret config & Lv1–Lv5 progression: base Lv1 combat stats, `level_upgrades: Array[TurretLevelData]` (Lv2–Lv5), `projectile_data`, `base_visuals`, `top_visuals`, `muzzle_offset`, `rotate_top`, audio (`fire_sfx`, `fire_sfx_volume_db`, `fire_sfx_pitch_variation`, `beam_fade_out_duration`), stable `turret_id` / `is_same_turret_type()`, and `build_for_level(level)`. Placing on empty cells builds a Lv1 turret; placing an identical copy on an existing turret merges it (+1 level up to Lv5). |
| `Resources/turret_level_data.gd` | `TurretLevelData` | Per-level perk entry stored in `TurretData.level_upgrades` (Lv2–Lv5): `fire_cooldown_multiplier`, `damage_multiplier`, `extra_bullets` (also fans `BEAM` turrets into multi-beam streams), `projectile_speed_bonus`, `pierce_bonus`, `splash_radius_bonus`, `splash_damage_bonus`, `beam_length_bonus`, `beam_width_bonus`, `slow_strength_bonus`, `knockback_bonus`, `stun_duration_bonus` (stacked cumulatively on top of automatic linear `N×` base damage & DoT scaling). |
| `Resources/projectile_data.gd` | `ProjectileData` | Shared attack payload for `TurretProjectile` (`DeliveryMode.PROJECTILE`), `TurretBeam` (`DeliveryMode.BEAM`), and `TurretZap` (`DeliveryMode.ZAP`): damage (0+ for CC-only), speed, lifetime, `pierce_count`, beam/zap dimensions (`beam_length`, `beam_width`, `beam_loop_start_frame`, `@export_group("Zap")` `zap_min_charge_time`, `zap_max_hold_delay`, `zap_sense_margin`), centralized clamp helpers (`get_clamped_length()`, `get_clamped_width()`), `apply_level_scaling()`, `visuals: SpriteVisualData`, splash AoE, built-in DoT (`dot_*`), crowd control (`knockback_distance`, `slow_multiplier`, `slow_duration`, `stun_duration`), and shared `apply_hit_to_zombie()` / `apply_dots_to_zombie()` / `apply_crowd_control_to_zombie()` helpers. |
| `Resources/upgrade_trap_data.gd` | `UpgradeTrapData extends UpgradeItemData` | Placeable defense hazards (`placement_type`: `PATH` or `ENTRANCE`, `kill_capacity`, `blocks_enemies`, `damage`, `trap_visuals: SpriteVisualData`). |
| `Resources/upgrade_player_data.gd` | `UpgradePlayerData extends UpgradeItemData` | Instant consumables triggered automatically on delivery: `heal_amount` / `max_health_bonus` repair/upgrade `ExitDoor` (reviving it if destroyed and adding health with max-health increases); `speed_boost_multiplier` / `speed_boost_duration` boost `DefensePlayer`. |
| `Resources/tier_odds_entry.gd` | `TierOddsEntry` | Per-level tier spawn weights (`tier_0_percent`..`tier_5_percent`) for `PuzzleLevel.tier_spawn_odds`. |

## Preset Resources

- `Resources/Bullets/`: `bullet_default.tres`, `bullet_sawblade.tres`, `bullet_air.tres` (`DeliveryMode.BEAM`, Short Beam + Slow), `bullet_flame.tres` (`DeliveryMode.BEAM`, Fire DoT), `bullet_water.tres` (`DeliveryMode.BEAM`, Knockback + Slow), `bullet_zap.tres` (`DeliveryMode.ZAP`, 32px Burst + Micro-Stun)
- `Resources/Turrets/`: `turret_default.tres` (Starter / Tier 1, `TUR`, Lv2–Lv5 rapid 1→3 nail volley), `turret_sawblade.tres` (Tier 1, `SAW`, pierces 2/3/5/9/17 enemies at Lv1–Lv5), `turret_vacuum.tres` (Tier 2, `VAC`, 0-dmg pure slow beam fanning 1→2→3 streams with up to 50% slow at Lv5), `turret_flamethrower.tres` (Tier 3, 2×2, `FLM`, Lv2–Lv5 burn beam), `turret_pressure_washer.tres` (Tier 4, 2×2, `WSH`, Lv2–Lv5 knockback + slow beam), `turret_bug_zapper.tres` (Tier 5, 2×2, `ZAP`, non-rotating animated cage, Lv2–Lv5 burst + micro-stun)
- `Resources/Upgrades/Junk/`: `upgrade_broken_crate_small.tres` (Tier 0, `1×1`, `can_pickup = false`, hidden tag, random frame from `turrets_crate_small.png` frames `3..6`), `upgrade_broken_crate_large.tres` (Tier 0, `2×2`, `can_pickup = false`, hidden tag, random frame from `turrets_crate_large.png` frames `5..7`)
- `Resources/Upgrades/Traps/`: `upgrade_spike_trap.tres` (Tier 1, `SPK`), `upgrade_barricade.tres` (Tier 3, `BAR`)
- `Resources/Upgrades/Player/`: `upgrade_health_recovery.tres` (Tier 1, `+HP`), `upgrade_speed_boost.tres` (Tier 2, `MOV`), `upgrade_health_increase.tres` (Tier 3, `MAX`)

## End-to-End Delivery Flow

1. `PuzzleLevel` rolls wave-gated, tier-weighted upgrades onto active branches (1 on Levels 1–4, +1 every 4 levels up to 4; at least 1 branch is always guaranteed a Tier 1–5 pickable upgrade while remaining branches can roll Tier 0 broken junk crates with late-game dilution from `0%` on Wave 1 up to `25%` on Wave 7+; no duplicate turrets on the same puzzle, and rolling a turret drops its tier's weight to `1%` for remaining branches) and spawns shared `UpgradePickup` (`Entities/upgrade_pickup.tscn`) instances on `PuzzleGrid` branch tips.
2. Walking into a branch tip with a pickable (`can_pickup = true`) upgrade collects it into the cart; Tier 0 broken crates (`can_pickup = false`) stay on the branch tip as unpickable duds and are never delivered.
3. Breaking `UpgradeBox` resets collected upgrades back to their branch tips and resets player/box to start.
4. Reaching `ExitDoor` emits `GameEvents.upgrades_delivered(items)` → `DefenseLevel` immediately triggers any `UpgradePlayerData` consumables (`+HP`/`MAX` on `ExitDoor`, `MOV` on `DefensePlayer`) and spawns `TurretData`/`UpgradeTrapData` `UpgradePickup` crates in whichever bottom `4×2` staging zone has open space → `DefensePlayer` picks up and places/merges them with `defense_interact`.
