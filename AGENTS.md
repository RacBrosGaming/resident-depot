# AGENTS.md

Guidelines for AI coding agents working in this Godot 4 repository (`Uncreative Shift`).

## Project Overview

- **Project:** `Uncreative Shift` — a split-screen hero tower defense (left) + store-aisle puzzle (right) game. Solving puzzles delivers upgrades to the defense side; escaped defense zombies invade the puzzle side.
- **Engine:** Godot 4.8 (GL Compatibility renderer, `config_version=5`)
- **Resolution & Grid (`data/config/grid_config.tres` / `GridConfig`):** `1920×1080` window using native `display/window/stretch/mode = "canvas_items"` + `stretch/aspect = "keep"` for sharp HD UI & font oversampling. `main/game.tscn` splits two `936×1080` `SubViewport`s around a `48px` `CenterSeparator`; each level uses `PixelCamera` (`zoom = 3×`, `snap_2d_transforms_to_pixel = true`) over a `312×360` logical pixel-art canvas (`13×15` cells at `24px` `cell_size` / `art_tile_size`).
- **Named 2D Physics Layers (`project.godot`):**
  - Layer 1 (`1`): `Walls` (`TopPlatformLayer` platform edges + `PuzzleGrid/WallColliderLayer`)
  - Layer 2 (`2`): `DefenseZombies` (`Zombie/Hitbox`)
  - Layer 3 (`4`): `PuzzlePlayer` (`PuzzlePlayer/Hitbox`)
  - Layer 4 (`8`): `PuzzleZombies` (`PuzzleZombie/Hitbox`)
  - Layer 5 (`16`): `Pickups` (`UpgradePickup/PickupArea`)
- **Godot Binary:** `.\.binary\Godot.exe` (relative to project root)
- **Local Godot 4.x Docs:** `..\..\Examples\godot-docs-clean-md` (relative to project root)
- **Input Actions (`project.godot`):**
  - Defense: `defense_up`, `defense_down`, `defense_left`, `defense_right`, `defense_interact`, `defense_attack`, `defense_break`
  - Puzzle: `puzzle_up`, `puzzle_down`, `puzzle_left`, `puzzle_right`
  - Global: `pause`

### Folder Structure

All folders use `snake_case` feature-based organization with `.tscn` and `.gd` strictly co-located (and resource `.gd` scripts co-located next to `.tres` presets in `data/`):

- `autoloads/` — global singletons (`GameEvents`, `RunStats`, `SceneTransition`)
- `main/` — split-screen coordinator (`game.tscn` + `game.gd`)
- `shared/` — cross-mode components & entities (`Door`, `ExitDoor`, `UpgradePickup`, `HealthComponent`, `HealthBarUI`, `StatusEffectComponent`, `FocusHighlightComponent`, `FloatingText`, `WorldUI`, `PixelCamera`)
- `defense/` — defense mode (`defense_level.*`, `defense_grid.*`, `defense_player.*`, `defense_placement_controller.gd`, `defense_zombie.*`, `defense_trap.*`, `zombie_wave_manager.*`, `upgrade_zone.*`, `placement_overlay.gd`)
- `defense/towers/` — tower combat (`tower.*`, `tower_attack_component.*`, `tower_audio_player.gd`, `tower_projectile.*`, `tower_beam.*`, `tower_zap.*`)
- `puzzle/` — puzzle mode (`puzzle_level.*`, `puzzle_grid.*`, `puzzle_path_layer.gd`, `puzzle_maze_generator.gd`, `puzzle_player.*`, `puzzle_zombie.*`)
- `ui/` — menus and backdrops (`splash_screen.*`, `game_over_screen.*`, `pause_menu.*`, `storefront_backdrop.*`)
- `data/` — custom `Resource` scripts & `.tres` presets (`data/config/`, `data/sprites/`, `data/attacks/`, `data/upgrades/`, `data/tilesets/`, `data/theme/`)
- `assets/` — art (`assets/art/`) and audio (`assets/audio/`, including `bgm_theme_interactive.tres`)
- `docs/` — modular architecture & contract docs (with `.gdignore`; read on demand)

---

## Architecture Docs (`docs/`)

Read the relevant doc before modifying a subsystem, and **keep the matching `docs/*.md` file updated whenever architecture, scenes, signals, or resources change**:

- [docs/defense.md](docs/defense.md) — Defense side (`DefenseLevel`, `DefenseGrid`, `DefensePlayer`, `DefensePlacementController`, `DefenseTrap`, `UpgradeZone`, `ZombieWaveManager`, `Tower`, `TowerAttackComponent`, `TowerProjectile`, `TowerBeam`, `TowerZap`, `Zombie`)
- [docs/puzzle.md](docs/puzzle.md) — Puzzle side (`PuzzleLevel`, `PuzzleGrid`, `PuzzleMazeGenerator`, `PuzzlePathLayer`, `PuzzlePlayer`, `PuzzleZombie` with `NavigationAgent2D`)
- [docs/upgrades.md](docs/upgrades.md) — Autoloads (`GameEvents`, `RunStats`, `SceneTransition`), native `SpriteFrames`/`Texture2D` visuals, `AttackData` & `UpgradeItemData` hierarchies, presets, and end-to-end delivery flow

### Core Architectural Invariants

- **Independent Split-Screen Scenes:** `defense/defense_level.tscn` and `puzzle/puzzle_level.tscn` must remain independently runnable on their own without `main/game.tscn`.
- **Cross-Mode Decoupling:** All Defense ↔ Puzzle communication must go through `GameEvents` (`autoloads/game_events.gd`).
- **Signal UP, Call DOWN:** Within a scene tree, child nodes/components emit signals upward and parents call methods downward.
- **Prefer Composition over Inheritance:** Compose reusable child components (`HealthComponent`, `HealthBarUI`, `StatusEffectComponent`, `FocusHighlightComponent`, `TowerAttackComponent`, etc.) rather than deep inheritance trees.
- **Prefer Built-In Inspector Properties:** Use native Godot node properties (`modulate`, `texture_filter`, `z_index`, `visible`, etc.) directly on scene nodes rather than adding duplicate `@export` variables in scripts that overwrite Inspector edits.
- **Prefer Built-In Scene Nodes & Native Resources Over Code Construction:** Author persistent child nodes (`Area2D` + `CollisionShape2D`, `Timer`, `AudioStreamPlayer2D`, `Control`/UI, `NavigationAgent2D`, `Marker2D`, etc.) and native resources (`SpriteFrames`, `AudioStreamInteractive`, `AudioStreamRandomizer`, `TileSet` physics/navigation/terrains) directly in `.tscn`/`.tres` files rather than constructing them with `.new()` or reimplementing them in GDScript.

---

## Godot 4.x API Policy (Strict)

- **Always use Godot 4.x APIs and syntax. Never reference or write Godot 3.x APIs.**
- **Consult local docs first:** Search `..\..\Examples\godot-docs-clean-md` before using unfamiliar Godot classes, methods, signals, or properties.
- Common 3.x → 4.x rules:
  - `@export`, `@onready`, `@tool` (not `export`, `onready`, `tool`)
  - `my_signal.connect(_handler)` and `my_signal.emit(args)` (not `connect("...", self, ...)` or `emit_signal`)
  - `await` (not `yield`), `create_tween()` (not `Tween` nodes), `super()` (not `.method()`)
  - `CharacterBody2D` with `velocity` + `move_and_slide()`, `PackedScene.instantiate()`
  - `Callable`, `StringName` (`&"name"`), typed arrays (`Array[Node]`)

---

## Mandatory Validation & Headless Execution

Use `.\.binary\Godot.exe` from the project root. Because `Godot.exe` is a Windows GUI subsystem binary, use `Start-Process -Wait` with temp `APPDATA`/`LOCALAPPDATA` so PowerShell waits for exit and Godot does not fail writing `user://logs/godot.log` or create editor folders in the project root.

### 1. Scene & Script Validation (Required After Every Edit)

Anytime a `.gd` script or `.tscn` scene is created or modified, validate it headlessly (and if a script is attached to a scene, validate that scene too):

```powershell
$env:APPDATA = Join-Path $env:TEMP "godot_appdata"
$env:LOCALAPPDATA = Join-Path $env:TEMP "godot_localappdata"
New-Item -ItemType Directory -Force -Path $env:APPDATA, $env:LOCALAPPDATA | Out-Null

# Scene validation
Start-Process -FilePath ".\.binary\Godot.exe" -ArgumentList "--headless","--path",".","res://relative/path/to/scene.tscn","--quit-after","1" -Wait -NoNewWindow -RedirectStandardOutput "godot_stdout.log" -RedirectStandardError "godot_stderr.log"

# Standalone script validation (checks parse errors + GDScript warnings)
Start-Process -FilePath ".\.binary\Godot.exe" -ArgumentList "--headless","--path",".","--check-only","--script","res://relative/path/to/script.gd" -Wait -NoNewWindow -RedirectStandardOutput "godot_stdout.log" -RedirectStandardError "godot_stderr.log"
```

### 2. Headless Import (New Assets OR New `class_name` Scripts)

Run `--import` whenever adding new art/audio assets (to generate `*.import` files — **never create/edit `*.import` manually**) **or** whenever adding a new `class_name` script (so Godot refreshes `.godot/global_script_class_cache.cfg`):

```powershell
$env:APPDATA = Join-Path $env:TEMP "godot_appdata"
$env:LOCALAPPDATA = Join-Path $env:TEMP "godot_localappdata"
New-Item -ItemType Directory -Force -Path $env:APPDATA, $env:LOCALAPPDATA | Out-Null
Start-Process -FilePath ".\.binary\Godot.exe" -ArgumentList "--headless","--path",".","--import" -Wait -NoNewWindow -RedirectStandardOutput "godot_stdout.log" -RedirectStandardError "godot_stderr.log"
```

### 3. Validation Rules & Log Cleanup

- **Always inspect `godot_stderr.log`** (and `godot_stdout.log` when checking runtime output).
- **Zero errors and zero warnings:** Any `ERROR:`, `SCRIPT ERROR:`, `Parse Error`, or `WARNING:` (including GDScript warnings like `INTEGER_DIVISION`, `CONFUSABLE_LOCAL_DECLARATION`, `UNUSED_VARIABLE`) is a validation failure — fix the cause and re-run until stderr is clean.
- **Clean up logs:** Always delete temporary `godot_stdout.log` and `godot_stderr.log` after inspection.

---

## GDScript & Naming Conventions

- **Strict static typing everywhere:** Explicitly type all variables, parameters, and return types (including `-> void`). Use `:=` only when the inferred type is unambiguous.
- **Naming:**
  - Folders & files: `snake_case` (`health_component.gd`, `defense/towers/`)
  - Nodes & `class_name`: `PascalCase` (`HealthComponent`)
  - Variables, functions, signals: `snake_case`; prefix private members with `_`
  - Constants & enum members: `UPPER_SNAKE_CASE`
- **Formatting:** Tabs for indentation (UTF-8), `##` doc comments for scripts and public methods, `StringName` literals (`&"action_name"`) for input actions and dynamic method checks, `%UniqueName` for UI node references.

---

## Placeholder Art & `.tscn` Editing

- **Placeholder Art:** Base placeholder SVGs on Godot's `icon.svg`, scaling the SVG's own `width`/`height`/`viewBox` to the target pixel size (keep `Sprite2D.scale = Vector2.ONE`), save as `assets/art/placeholder-<name>-<W>x<H>.svg`, and run headless `--import`.
- **Editing `.tscn` files directly:** Permitted with care — preserve existing `uid://` references, `ext_resource`/`sub_resource` IDs, and node paths; validate immediately after editing; ask the user to use the Godot editor when generating UIDs or complex scene instances is cleaner.

---

## Guardrails

- **Never manually create or edit** generated/managed paths or files: `.godot/`, `.binary/`, `*.uid`, `*.import`.
- **Git:** Never commit or push changes unless explicitly asked by the user.
