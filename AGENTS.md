# AGENTS.md

Guidelines for AI coding agents working in this Godot 4 repository (`Uncreative Shift`).

## Project Overview

- **Project:** `Uncreative Shift` (built from scratch)
- **Engine:** Godot 4.8 (GL Compatibility renderer, `config_version=5`)
- **Resolution & Grid:** `1280×720` total resolution with a `1`-tile-wide `CenterSeparator` between the two `SubViewport`s (`616×720` each at `48px` cells), configured centrally in `Resources/grid_config.tres` (`GridConfig`). Flip `art_tile_size` between `16x16` and `32x32` (or adjust `cell_size`) in `Resources/grid_config.tres` to automatically rescale both grids, the separator, cameras, and all entities (`DefensePlayer`, `Zombie`, `Turret`, `TurretProjectile`, `PuzzlePlayer`, `UpgradeBox`).
- **Godot Binary:** `.\.binary\Godot.exe` (relative to project root)
- **Local Godot 4.x Docs:** `..\..\Examples\godot-docs-clean-md` (relative to project root)
- **Folder Structure (Co-locate `.tscn` and `.gd` together — do not split into separate `Scenes/` and `Scripts/` folders):**
  - `Autoloads/` — autoload singletons (e.g., cross-mode signal bus)
  - `Components/` — reusable, attachable component scenes + scripts (e.g., `health_component.tscn` + `health_component.gd`)
  - `Entities/` — game actors and interactive objects, grouped by entity (e.g., `Entities/Player/`, `Entities/Zombie/`, `Entities/Towers/`, `Entities/Puzzle/`)
  - `Levels/` — playable defense, puzzle, and main split-screen scenes
  - `UI/` — HUD, menus, upgrade prompts, and game-over screens
  - `Resources/` — custom `Resource` scripts and `.tres` data files (e.g., upgrade definitions, wave configs)
  - `Art/` — shared sprites and visual assets
- **Input Actions (`project.godot`):**
  - Defense: `defense_up`, `defense_down`, `defense_left`, `defense_right`, `defense_interact`, `defense_attack`
  - Puzzle: `puzzle_up`, `puzzle_down`, `puzzle_left`, `puzzle_right`

---

## Game Design & Architecture Context

This is a **split-screen hero tower defense + puzzle game**. The player "shifts" between solving puzzles and defending against incoming zombie waves—solving puzzles grants upgrades on the defense side, while escaped zombies sabotage the puzzle side.

- **Zombie Defense Side (Implemented Architecture):**
  - **Key Scenes, Components & Resources:**
    - `Levels/defense_level.tscn` + `defense_level.gd` (`@tool DefenseLevel`) — independently runnable left-side coordinator (also instanced inside `LeftViewport` of `Levels/game.tscn`). Syncs `TopLeftPath`, `TopPath`, and `TopRightPath` (`Path2D`) curves from `DefenseGrid` (including in the editor via `@tool`, with optional color-coded debug overlays), manages periodic zombie spawning, tracks the player's **single-item inventory** (`carried_item: UpgradeItemData`), `_placed_turrets`, `_staged_pickups`, and `_placed_traps`, listens to `GameEvents.upgrades_delivered` to spawn delivered boxes in the reserved staging zones, renders ghost placement previews (`TurretPlacementPreview`, `TrapPlacementPreview`) and turret upgrade-focus highlights, spawns projectiles on the `Projectiles` (`z_index = 2`) layer, and emits both `DefenseLevel.zombie_escaped` and `GameEvents.zombie_escaped` when a zombie reaches the bottom-center exit.
    - `Entities/Defense/defense_grid.tscn` + `defense_grid.gd` (`@tool DefenseGrid`) — procedurally generated grid backed by `AStar2D` and synced to `Resources/grid_config.tres` (`48×48` default cells, `12×15` on `616×720`, with a `2`-tile-tall top wall housing the three barricaded zombie entry windows and no side/bottom borders). Connects the three top windows at a dynamic `merge_row` in the upper third of the playable arena before winding down to the bottom-center exit with at least `min_clearance_cells = 1` empty buildable cell between parallel corridors and outer flanks. Reserves two `4×2` amber-bordered **upgrade staging zones** (`staging_zone_columns = 4`) on the far left and far right of the bottom 2 walkable rows (`is_staging_cell`, `is_turret_buildable_cell`, `get_delivery_staging_cells`) where delivered upgrades spawn and turrets cannot be placed. Non-path playable cells render as 2.5D raised tower platforms via per-row Y-sorted drawers (`attach_raised_platform_container`), and grid-query helpers (`world_to_cell`, `is_buildable_world_pos`, `find_jump_landing`, `sunken_cell_to_world`, `is_entry_cell`, `get_default_player_spawn_cell`) keep entities decoupled for a future `TileMapLayer` visual refactor. Defense entities (`DefensePlayer`, `Zombie`, `Turret`, `TurretProjectile`, `DeliveryPickup`, `DefenseTrap`) scale automatically with `grid_config.get_entity_scale_factor()`.
    - `Entities/Defense/defense_player.tscn` + `defense_player.gd` (`DefensePlayer extends CharacterBody2D`) — normalized top-down movement (`Input.get_vector` on `defense_left/right/up/down`) restricted to raised buildable platforms (`PlatformEntities`, `z_index = 1`, `y_sort_enabled = true`), composed with a `HealthComponent` (`max_health = 5`). Auto-jumps across sunken zombie path ledges via grid-query lookahead with a parabolic height arc, player/shadow scaling, and landing squash. Uses a single key (`defense_interact` → `interact_requested`) to both pick up and place/equip items (`defense_attack` is reserved for future melee combat). Displays a floating badge above the head for the currently carried item, and supports instant consumable buffs (`apply_consumable_upgrade`, `apply_speed_boost`) with floating tweened `+HP` / `+Max HP` / `+Speed` labels.
    - `Entities/Defense/delivery_pickup.tscn` + `delivery_pickup.gd` (`DeliveryPickup`) — staged upgrade box spawned in the `4×2` bottom staging bays. Uses `UpgradeItemData.ground_texture` if assigned (otherwise tints `Art/placeholder-upgrade-box-24x24.svg` with `accent_color`) and draws a color-coded short tag badge (`TUR`, `SPD`, `MLT`, `FIR`, `PSN`, `AOE`, `SPK`, `BAR`, `+HP`, `MAX`, `MOV`).
    - `Entities/Defense/defense_trap.tscn` + `defense_trap.gd` (`DefenseTrap extends Area2D`) — collision mask 2 path hazard supporting `UpgradeTrapData.PlacementType.PATH` (Spike Traps placed on sunken zombie path cells) and `UpgradeTrapData.PlacementType.ENTRANCE` (Barricades placed on the 3 top entry windows). Kills `kill_capacity` zombies before breaking (`trap_broken`), drawing remaining-kill pips and supporting ghost preview mode.
    - `Entities/Zombie/zombie.tscn` + `zombie.gd` (`Zombie extends PathFollow2D`) — follows its parent `Path2D` (`rotates = false`, `loop = false`, `cubic_interp = false`), belongs to the `"zombies"` group, has a `Hitbox` (`Area2D`, collision layer 2), `HealthComponent`, and `StatusEffectComponent` (for DoTs). Modulates its resting color toward active DoT tints (blending multiple active DoTs), flashes brightly on every damage event/DoT tick, dies at `0` health, and emits `reached_exit` + calls `queue_free()` at the bottom-center exit.
    - `Entities/Towers/turret.tscn` + `turret.gd` (`Turret`) — composed of separate `BaseSprite` and rotating `TopSprite` (`Muzzle` child, up-facing art offset via `top_facing_offset_degrees = 90.0`) plus `TurretAttackComponent`. Rotates toward the nearest zombie in range and waits until aligned within `aim_tolerance_degrees` before firing. Supports independent sprite sheet frame selection and looping animations for both `BaseSprite` and `TopSprite` (`*_hframes`, `*_vframes`, `*_frame`, `*_animate`, `*_animation_fps`), additive `UpgradeModifierData` upgrades (fire rate, bullet speed, multishot volleys, damage, splash AoE, stacked DoTs), `TurretData` visual/projectile swaps that preserve all accumulated modifiers, subtle sprite modulation + colored upgrade pips (preserved across pickup/relocation), upgrade focus ring/brackets (`set_upgrade_focus`), and ghost placement previews (`set_preview_mode`).
    - `Entities/Towers/turret_projectile.tscn` + `turret_projectile.gd` (`TurretProjectile extends Area2D`) — collision mask 2 projectile configured via `ProjectileData` supporting direct damage, travel speed, sprite sheet frame selection and looping animations (`hframes`, `vframes`, `frame`, `animate`, `animation_fps`), splash AoE (`splash_radius`, `splash_damage`), and multiple stacked DoTs (`dot_*` + `extra_dots`).
    - `Components/turret_attack_component.tscn` + `.gd` (`TurretAttackComponent`) — reusable nearest-zombie targeting and fire-cooldown component used by `Turret`.
    - `Components/status_effect_component.tscn` + `.gd` (`StatusEffectComponent`) — reusable multi-DoT ticker component tracking per-effect tint colors, emitting `dot_tick(damage, tint)` and `active_effects_changed()`, and exposing `get_blended_tint()`.
    - `Resources/projectile_data.gd` (`ProjectileData`, presets in `Resources/Bullets/`, default `bullet_default.tres`) and `Resources/turret_data.gd` (`TurretData extends UpgradeItemData`, presets in `Resources/Turrets/`, default `turret_default.tres`).
  - **Core Loop Notes:**
    - If a zombie reaches the bottom-center exit, it fires `GameEvents.zombie_escaped` (not yet connected to `PuzzleLevel.knock_back_one_step()`, which will eventually push the puzzle back one step per escaped zombie; reaching the start triggers **Game Over**).
    - Future planned work: defense player melee combat on `defense_attack`; zombie traversal on the puzzle side calling `PuzzleLevel.break_checkpoint_at_cell()`; migrating `DefenseGrid` visuals to `TileMapLayer` once final art is ready.
- **Upgrade & Delivery System (Cross-Mode):**
  - **Typed Resource Hierarchy (`Resources/`):**
    - `Resources/upgrade_item_data.gd` (`UpgradeItemData`) — base resource holding shared fields (`item_name`, `short_tag`, `tier` 1–5, `accent_color`, `ground_texture`) and virtual `clone_item()`.
    - `Resources/turret_data.gd` (`TurretData extends UpgradeItemData`) — unified turret configuration and deliverable turret upgrade; placing onto an empty buildable cell (outside staging bays) builds a turret, while placing onto an existing turret swaps its visuals & projectile sprite/animation while keeping all additive modifiers.
    - `Resources/upgrade_modifier_data.gd` (`UpgradeModifierData`) — additive turret upgrades equipped onto a nearby placed turret (`projectile_speed_bonus`, `fire_cooldown_multiplier`, `extra_bullets`, `bonus_damage`, `splash_radius_bonus`, `splash_damage_bonus`, `dot_tag`/`dot_damage_per_tick`/`dot_tick_interval`/`dot_duration`).
    - `Resources/upgrade_trap_data.gd` (`UpgradeTrapData`) — path/entrance hazards (`placement_type`: `PATH` or `ENTRANCE`, `kill_capacity`).
    - `Resources/upgrade_player_data.gd` (`UpgradePlayerData`) — instant player consumables (`heal_amount`, `max_health_bonus`, `speed_boost_multiplier`, `speed_boost_duration`) applied immediately on pickup without occupying the carry slot.
    - `Resources/tier_odds_entry.gd` (`TierOddsEntry`) — Inspector-editable per-level spawn percentage weights (`tier_1_percent`..`tier_5_percent`) used by `PuzzleLevel.tier_spawn_odds`.
  - **Preset Resources (`Resources/Bullets/`, `Resources/Turrets/`, `Resources/Upgrades/`):**
    - `Resources/Bullets/`: `bullet_default.tres`, `bullet_sawblade.tres`
    - `Resources/Turrets/` (Tier 1): `turret_default.tres` (`TUR`)
    - `Resources/Upgrades/Modifiers/`: `upgrade_faster_bullets.tres` (Tier 2, `SPD`), `upgrade_aoe_splash.tres` (Tier 4, `AOE`), `upgrade_more_bullets.tres` (Tier 5, `MLT`)
    - `Resources/Upgrades/DoT/`: `upgrade_fire_dot.tres` (Tier 4, `FIR`), `upgrade_poison_dot.tres` (Tier 4, `PSN`)
    - `Resources/Upgrades/Traps/`: `upgrade_spike_trap.tres` (Tier 1, `SPK`), `upgrade_barricade.tres` (Tier 3, `BAR`)
    - `Resources/Upgrades/Player/`: `upgrade_health_recovery.tres` (Tier 1, `+HP`), `upgrade_speed_boost.tres` (Tier 2, `MOV`), `upgrade_health_increase.tres` (Tier 3, `MAX`)
  - **End-to-End Flow:** `PuzzleLevel` rolls tier-weighted upgrades onto each dead-end branch tip and displays their tag badges on `PuzzleGrid` → pushing the cart to a branch tip collects it as pending → reaching a checkpoint locks pending upgrades onto that checkpoint (shown as colored pips) → breaking the box resets only unlocked pending upgrades back to their original branch tips → reaching the top-center door emits `GameEvents.upgrades_delivered(items: Array[UpgradeItemData])` → `DefenseLevel` spawns those exact `DeliveryPickup` boxes in the `4×2` bottom staging zones → `DefensePlayer` picks up and places/equips them using `defense_interact` (consumables apply immediately with floating text).
- **Puzzle Side (Implemented Architecture):**
  - **Key Scenes & Components:**
    - `Levels/puzzle_level.tscn` + `puzzle_level.gd` (`PuzzleLevel`) — independently runnable right-side coordinator (also instanced inside `RightViewport` of `Levels/game.tscn`). Tracks `completed_levels`, `upgrade_pool`, `tier_spawn_odds`, per-branch rolled upgrades (`_branch_upgrades`), `_pending_branches`, `_checkpoint_locked_branches`, `_broken_branches`, `_last_checkpoint_step`, and `_move_history`. Exposes `knock_back_one_step()` and `break_checkpoint_at_cell()` / `break_checkpoint_upgrades()` for future puzzle-side zombie sabotage.
    - `Entities/Puzzle/puzzle_grid.tscn` + `puzzle_grid.gd` (`@tool PuzzleGrid`) — dedicated grid scene backed by Godot's `AStar2D` (`astar`) and synced to `Resources/grid_config.tres`. Renders a `10×10` playable puzzle grid centered in the viewport, topped by a `2`-tile-tall wall housing the centered door and framed by a `1`-tile outer border all around (`12×14` total tiles). Draws color-coded upgrade tag badges on available branch tips and colored locked-upgrade pips on checkpoints via `set_upgrade_visual_state()`.
    - `Entities/Puzzle/puzzle_player.tscn` + `puzzle_player.gd` (`PuzzlePlayer`) — `32×64` sprite anchored to its bottom `32×32` footprint (`y_sort_enabled = true`), reads discrete `is_action_just_pressed` inputs (`puzzle_up`, `puzzle_down`, `puzzle_left`, `puzzle_right`), emits `move_requested(direction)` upward, and fades slightly (`set_occluding_box`) when standing directly south of the box so the box remains visible while pushing up.
    - `Entities/Puzzle/upgrade_box.tscn` + `upgrade_box.gd` (`UpgradeBox`) — pushable `32×32` crate composed with `GridMovementComponent` + `HealthComponent`, positioned 1 cell ahead of `PuzzlePlayer` along the path.
    - `Components/grid_movement_component.tscn` + `grid_movement_component.gd` (`GridMovementComponent`) — reusable smooth grid-step tweening component with `cell_size` and `grid_offset`.
    - `Components/health_component.tscn` + `health_component.gd` (`HealthComponent`) — reusable health/damage/healing component (`take_damage`, `heal`, `increase_max_health`, `reset_health`) emitting `damaged`, `health_changed`, and `depleted`.
  - **Path Generation & Movement Rules:**
    - Generates a non-self-intersecting main path from the bottom to the **top-center door** (which connects to the defense room and will also serve as the zombie entry point using `puzzle_grid.find_cell_path(...)` on `AStar2D`), plus spaced checkpoints and dead-end risk/reward branches holding visible upgrade tags.
    - Runs start with `0` upgrades; players must visit branch tips to pick up upgrades. Reaching a checkpoint locks in pending upgrades; if `UpgradeBox` breaks before a checkpoint, unlocked pending upgrades reset to their original branch spots while checkpoint-locked upgrades stay safe. Future zombies crossing a checkpoint will destroy the upgrades locked on it via `break_checkpoint_at_cell()`.
    - Any move onto a connected `AStar2D` path tile is valid, including backtracking along visited tiles. Only moving off the connected path (or pulling past the start tile) counts as a mistake and damages `UpgradeBox`.
    - Visual cues: connected tile edges extend full tile color flush to the border while non-connected mistake edges draw dark walls; directional arrows draw on top of tiles and highlight brightly around the active box/player tiles.
  - **Per-Level Difficulty Scaling (`PuzzleLevel` modifiers):**
    - Keeps the `10×10` retro playable grid by default (`cell_size_modifier = 0`, synced to `GridConfig.cell_size`), scaling `PuzzlePlayer` and `UpgradeBox` automatically via `GridConfig.get_entity_scale_factor()`.
    - Main-path step target starts at `14`, adds `+4` per level up to `34`; beyond `34`, minimum stays at `34` with an uncapped maximum.
    - Dead-end branch count starts at `1`, adds `+1` per level up to a maximum of `4`.
    - Upgrade tier spawn percentages progress per completed level via `tier_spawn_odds` (Level 1 starts at 100% Tier 1; Level 2 introduces 10% Tier 2, scaling up through Tier 5).
- **Independent Split-Screen Scenes & Cameras:**
  - Both the defense scene and the puzzle scene must remain **independently runnable** scenes (able to launch and run on their own without requiring the main split-screen scene).
  - The main scene composes them side-by-side at `1280×720` total resolution using `SubViewportContainer` + `SubViewport` nodes, split evenly in half (`640×720` each).
  - Each side (defense and puzzle) has its own `Camera2D` sized to **exactly half the width of the main game viewport** (`640×720`), aligned to the `16×16` tile grid.
- **Cross-Mode Communication (Autoload Signal Bus):**
  - All communication between the puzzle side and the defense side must go through **signals** on the `GameEvents` autoload signal bus (`Autoloads/game_events.gd`, registered in `project.godot` under `[autoload]`) so both modes stay decoupled and independently runnable. Currently declares `signal zombie_escaped()` and `signal upgrades_delivered(items: Array[UpgradeItemData])`.

---

## Godot 4.x API Policy (Strict)

- **Always use Godot 4.x APIs and syntax. Never reference or write Godot 3.x APIs.**
- **Consult local docs first:** Before using unfamiliar Godot classes, methods, signals, or properties, search and read the local Godot 4.x Markdown documentation at:
  `..\..\Examples\godot-docs-clean-md` (relative to project root)
- Common 3.x → 4.x pitfalls to avoid:
  - Use `@export`, `@onready`, `@tool` (not `export`, `onready`, `tool`).
  - Use `my_signal.connect(_handler)` and `my_signal.emit(args)` (not `connect("my_signal", self, "_handler")` or `emit_signal(...)`).
  - Use `await` (not `yield`).
  - Use `CharacterBody2D` with `velocity` and `move_and_slide()` with no arguments (not `KinematicBody2D`).
  - Use `PackedScene.instantiate()` (not `.instance()`).
  - Use `create_tween()` (not `Tween` nodes).
  - Use `super()` (not `.method()`).
  - Use `Callable`, `StringName` (`&"name"`), and typed arrays (`Array[Node]`).

---

## Mandatory Validation & Headless Execution

Use the bundled Godot binary at `.\.binary\Godot.exe` from the project root.

### 1. Scene / Script Validation (Required After Every Edit)

**Anytime a `.gd` script or `.tscn` scene is created or modified**, run a headless validation on the affected scene or script (if a script is attached to a scene, validate that scene as well):

```powershell
".\.binary\Godot.exe" --headless --path "." "res://relative/path/to/scene.tscn" --quit-after 1 > godot_stdout.log 2> godot_stderr.log
```

For standalone scripts (checks for both parse errors and GDScript warnings):

```powershell
".\.binary\Godot.exe" --headless --path "." --check-only --script "res://relative/path/to/script.gd" > godot_stdout.log 2> godot_stderr.log
```

### 2. Full-Project Headless Run

Whenever you need to run the full project headlessly for a specified duration while logging all output to files:

```powershell
".\.binary\Godot.exe" --path "." --headless --quit-after 20 > godot_stdout.log 2> godot_stderr.log
```

Flags:
- `--headless` — no GUI window launched
- `--quit-after N` — auto-quit after `N` seconds of runtime
- `> godot_stdout.log` — redirects stdout to file
- `2> godot_stderr.log` — redirects stderr to file (where Godot logs all `ERROR:`, `SCRIPT ERROR:`, and `Parse Error` messages)

### 3. Generating `*.import` Files (Headless Import)

Whenever new assets (sprites, audio, etc.) require `*.import` files, run Godot in headless import mode to generate them—**never create or edit `*.import` files manually**. Redirect `APPDATA` and `LOCALAPPDATA` to a writable temp folder so Godot does not fall back to creating editor data folders (`export_templates`, `feature_profiles`, `script_templates`, `text_editor_themes`) in the project root:

```powershell
$env:APPDATA = Join-Path $env:TEMP "godot_appdata"
$env:LOCALAPPDATA = Join-Path $env:TEMP "godot_localappdata"
New-Item -ItemType Directory -Force -Path $env:APPDATA, $env:LOCALAPPDATA | Out-Null
& ".\.binary\Godot.exe" --headless --path "." --import > godot_stdout.log 2> godot_stderr.log
```

### 4. Validation Rules & Log Cleanup

- **Always inspect `godot_stderr.log`** (and `godot_stdout.log` when checking runtime output).
- **Zero errors and zero warnings:** Any `ERROR:`, `SCRIPT ERROR:`, `Parse Error`, or `WARNING:` (including GDScript warnings such as `INTEGER_DIVISION`, `CONFUSABLE_LOCAL_DECLARATION`, `UNUSED_VARIABLE`, etc.) in `godot_stderr.log` is a validation failure — fix the cause (do not silence warnings lazily) and re-run validation until stderr is completely clean.
- **Clean up logs:** Always delete temporary `godot_stdout.log` and `godot_stderr.log` files after inspection so the working tree stays clean.

---

## GDScript & Architecture Conventions

- **Strict static typing everywhere:** Explicitly type all variables, function parameters, and return types (including `-> void`). Use `:=` only when the inferred type is unambiguous.
- **Prefer Composition over Inheritance (Component Pattern):**
  - Build scenes by composing reusable, modular child components rather than deep inheritance hierarchies.
  - Design capabilities and behaviors as self-contained component scenes/nodes that can be freely added, removed, or swapped (e.g., a `HealthComponent` for entities that take damage, or attachable attack components such as a fireball or acid component for a defense tower).
  - Components should stay decoupled and communicate with their parent via signals (Signal UP, Call DOWN).
- **Architecture — Signal Bus & Signal UP, Call DOWN:**
  - **Cross-mode communication (Defense ↔ Puzzle):** Always emit and listen to signals via an **autoload signal bus** so both modes stay decoupled and independently runnable.
  - **Within a scene tree:** Follow **Signal UP, Call DOWN** — child nodes emit signals upward to report events, and parent nodes call methods downward on their children.
- **Naming:**
  - Files: `snake_case` (e.g., `health_component.gd`, `fireball_component.tscn`)
  - Nodes & `class_name` declarations: `PascalCase` (e.g., `HealthComponent`, `FireballComponent`)
  - Variables, functions, signals: `snake_case`; prefix private members/helpers with `_`
  - Constants & enum members: `UPPER_SNAKE_CASE`
- **Formatting & Idioms:**
  - Use **tabs** for indentation (UTF-8, per `.editorconfig`).
  - Use `##` doc comments for scripts and public methods.
  - Use `StringName` literals (`&"action_name"`) for input actions and dynamic method checks.

---

## Placeholder Art

- Use Godot's built-in `icon.svg` as the base for placeholder sprites, **scaling the SVG's own dimensions (`width` / `height` and `viewBox`)** to the exact target pixel size rather than scaling the `Sprite2D` node (`scale` should stay `Vector2(1, 1)` so real art can be dropped in later without node adjustments).
- Save sized placeholder SVGs in `Art/` using the pattern `Art/placeholder-<name>-<W>x<H>.svg` (e.g., `Art/placeholder-character-32x64.svg`, `Art/placeholder-turret-base-32x32.svg`, `Art/placeholder-some-object-16x16.svg`).
- Run Godot headless `--import` after creating new placeholder SVGs so their `*.import` files are generated properly.

---

## Editing `.tscn` Scene Files

Editing `.tscn` files directly is permitted when needed, with care:

- Preserve existing `uid://` references, `ext_resource` / `sub_resource` IDs, and node paths.
- Keep `load_steps` accurate if resources are added or removed.
- Always run headless validation on every modified `.tscn` file immediately after editing.
- **Ask the user to use the editor when needed:** If you need help adding a scene as an instance of another scene or generating a UID, ask the user to open the Godot editor and do it for you.

---

## Guardrails

- **Never manually create or edit** generated/managed paths or files:
  - `.godot/`
  - `.binary/`
  - `*.uid` files (e.g., `*.gd.uid`)
  - `*.import` files (generate via Godot headless `--import` instead)
- **Git:** Never commit or push changes unless explicitly asked by the user.
