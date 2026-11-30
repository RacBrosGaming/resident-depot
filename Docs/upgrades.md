# Upgrades, Autoloads & Cross-Mode Delivery

Shared `Resource` architecture (`data/`), native Godot 4 visual/audio resources, and decoupled autoloads (`autoloads/`) connecting `PuzzleLevel`, `DefenseLevel`, `Game`, and `UI`.

## Autoloads (`autoloads/`)

Registered in `project.godot`:

1. **`GameEvents` (`autoloads/game_events.gd`) — Pure Cross-Mode Signal Bus & Door Sync:**
   - `signal zombie_escaped()` — `DefenseLevel` → `PuzzleLevel` spawns a `PuzzleZombie`.
   - `signal upgrades_delivered(items: Array[UpgradeItemData])` — `PuzzleLevel` → `DefenseLevel` applies consumables / stages pickups.
   - `signal puzzle_player_died()` — `PuzzleLevel` → `Game` emits `game_over`.
   - `signal game_over()` — ends the run; `PuzzleLevel` freezes entities and `Game` transitions via `SceneTransition` to `ui/game_over_screen.tscn`.
   - `signal door_state_changed(channel, is_open)` & `signal door_health_changed(channel, current, max, reason)` — synchronizes linked `Door`/`ExitDoor` state, damage flash/shake, `death`, and repairs across both halves.
   - `signal defense_waves_completed_changed(waves_completed)` + `defense_waves_completed` — gates `PuzzleLevel` tier odds.
   - `reset_run_state()` — clears door channels and `defense_waves_completed`.

2. **`RunStats` (`autoloads/run_stats.gd`) — Run Telemetry:**
   - Tracks `elapsed_seconds`, `total_zombies_killed`, `total_zombies_escaped`, `kills_by_source`, `total_items_delivered`, and `delivered_items_by_name`.
   - Listens automatically to `GameEvents.zombie_escaped` and `GameEvents.upgrades_delivered`; `DefenseLevel` calls `record_zombie_kill(source_name)` on `Zombie.died`, `Game` calls `add_elapsed_time(delta)`, and `GameOverScreen` reads `get_snapshot()`.

3. **`SceneTransition` (`autoloads/scene_transition.tscn` + `.gd`) — Global Fade Transitions:**
   - Persistent `CanvasLayer` (`layer = 10`, `process_mode = 3`) providing `fade_in(duration)` and `fade_to_scene(target_scene_path, fade_out_duration, delay, audio_players, before_change)` shared by `SplashScreen`, `Game`, and `GameOverScreen`.

## Shared Visual & Audio Resources

- **`data/sprites/*.tres` (`SpriteFrames`):** Native shared animation resources replacing legacy `SpriteVisualData` manual frame stepping:
  - `zombie_sprite_frames.tres` (shared by `DefenseZombie`, `PuzzleZombie`, and `StorefrontBackdrop` via `backdrop_side`/`backdrop_front`)
  - `defense_player_sprite_frames.tres`, `puzzle_player_sprite_frames.tres`
  - `beam_flame_frames.tres` (`ignite` → `loop`), `beam_water_frames.tres` (`ignite` → `loop`), `beam_air_frames.tres` (`loop`)
  - `bullet_sawblade_frames.tres`, `zap_arc_frames.tres`, `tower_bug_zapper_frames.tres`
- **`assets/audio/bgm_theme_interactive.tres` (`AudioStreamInteractive`):** Scene-assigned BGM resource transitioning seamlessly from `theme_intro.ogg` (clip 0) into self-looping `theme_loop.ogg` (clip 1).
- **`AudioStreamRandomizer`:** Authored directly in `.tscn`/`.tres` for one-shot towers, `DefensePlayer/HammerAudioPlayer`, `ZombieWaveManager` (`PLAYBACK_RANDOM_NO_REPEATS`), and `PuzzlePlayer/HurtAudioPlayer` (`PLAYBACK_SEQUENTIAL`).

## Typed Data Resource Hierarchy (`data/`)

### Attacks (`data/attacks/`)
| Script | Class | Purpose |
| --- | --- | --- |
| `data/attacks/attack_data.gd` | `AttackData` | Base combat payload: `damage`, native `sprite_frames`/`texture`/`tint`, DoT (`dot_*`), CC (`knockback_distance`, `slow_*`, `stun_duration`), `apply_level_scaling()`, `apply_hit_to_zombie(target)`. |
| `data/attacks/bullet_attack_data.gd` | `BulletAttackData` | Flying projectile stats (`speed`, `max_lifetime`, `pierce_count`) for `TowerProjectile`. |
| `data/attacks/beam_attack_data.gd` | `BeamAttackData` | Continuous stream geometry (`beam_length`, `beam_width`) for `TowerBeam`. |
| `data/attacks/zap_attack_data.gd` | `ZapAttackData` | Periodic burst geometry & charge/hold timing (`zap_length`, `zap_width`, `max_lifetime`, `zap_min_charge_time`, `zap_max_hold_delay`, `zap_sense_margin`) for `TowerZap`. |

### Upgrades (`data/upgrades/`)
| Script | Class | Purpose |
| --- | --- | --- |
| `data/upgrades/upgrade_item_data.gd` | `UpgradeItemData` | Base deliverable: `item_name`, `short_tag`, `tier` (0–5), `can_pickup`, `accent_color`, `footprint_size`, native `ground_texture: Texture2D` + `ground_texture_variants: Array[Texture2D]`, `resolve_ground_texture()`, `clone_item()`. |
| `data/upgrades/tower_data.gd` | `TowerData` | Tower archetype & Lv1–Lv5 progression: combat stats, `attack_data: AttackData`, `level_upgrades: Array[TowerLevelData]`, native `base_texture`/`top_sprite_frames`/`top_texture`, `fire_sfx`, `build_for_level(level)`. |
| `data/upgrades/tower_level_data.gd` | `TowerLevelData` | Per-level perks (Lv2–Lv5) with `static accumulate()` helper. |
| `data/upgrades/upgrade_trap_data.gd` | `UpgradeTrapData` | Path/entrance hazards (`placement_type`, `kill_capacity`, `blocks_enemies`, `damage`, `trap_texture`, `trap_sprite_frames`). |
| `data/upgrades/upgrade_consumable_data.gd` | `UpgradeConsumableData` | Instant delivery consumables (`heal_amount`, `max_health_bonus` on `ExitDoor`; `speed_boost_multiplier`, `speed_boost_duration` on `DefensePlayer`). |

### Config (`data/config/`)
- `grid_config.gd` + `grid_config.tres` (`GridConfig`): shared resolution, cell size, viewport scale, and grid dimension constants.
- `tier_odds_entry.gd` + `tier_progression.gd` + `tier_progression.tres` (`TierProgression`): wave-gated Tier 0–5 odds table.
- `puzzle_obstacle_entry.gd` + `puzzle_obstacle_catalog.gd` + `puzzle_obstacle_catalog.tres` (`PuzzleObstacleCatalog`): data-driven store fixture and barricade catalog.

## Preset Resources

- `data/attacks/`: `bullet_nail.tres`, `bullet_sawblade.tres`, `beam_air.tres`, `beam_flame.tres`, `beam_water.tres`, `zap_bug_zapper.tres`
- `data/upgrades/towers/`: `tower_nailgun.tres` (T1 `TUR`), `tower_sawblade.tres` (T1 `SAW`), `tower_vacuum.tres` (T2 `VAC`), `tower_flamethrower.tres` (T3 `FLM`, 2×2), `tower_pressure_washer.tres` (T4 `WSH`, 2×2), `tower_bug_zapper.tres` (T5 `ZAP`, 2×2)
- `data/upgrades/traps/`: `upgrade_spike_trap.tres` (T1 `SPK`), `upgrade_barricade.tres` (T3 `BAR`)
- `data/upgrades/consumables/`: `upgrade_health_recovery.tres` (T1 `+HP`), `upgrade_speed_boost.tres` (T2 `MOV`), `upgrade_health_increase.tres` (T3 `MAX`)
- `data/upgrades/junk/`: `upgrade_broken_crate_small.tres` (T0 1×1), `upgrade_broken_crate_large.tres` (T0 2×2)

## End-to-End Delivery Flow

1. `PuzzleLevel` rolls wave-gated, tier-weighted upgrades from `tier_progression.tres` onto active branches (1 on Levels 1–4, +1 every 4 levels up to 4; at least 1 real Tier 1–5 upgrade guaranteed per puzzle) and spawns `UpgradePickup` instances on `PuzzleGrid` branch tips.
2. Overlapping an `UpgradePickup/PickupArea` collects pickable (`can_pickup = true`) items onto `PuzzlePlayer`'s cart (`0..4` visual stacks); Tier 0 junk crates (`can_pickup = false`) remain unpickable duds.
3. Reaching `ExitDoor/DeliveryDetector` emits `GameEvents.upgrades_delivered(items)` → `DefenseLevel` immediately triggers `UpgradeConsumableData` (`+HP`/`MAX` on `ExitDoor`, `MOV` on `DefensePlayer`) and stages `TowerData`/`UpgradeTrapData` `UpgradePickup` crates across `LeftUpgradeZone`/`RightUpgradeZone` → `DefensePlayer` picks up, places, merges, or dismantles towers via `DefensePlacementController`.
