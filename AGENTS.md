# AGENTS.md

Guidelines for AI coding agents working in this Godot 4 repository (`Uncreative Shift`).

## Project Overview

- **Project:** `Uncreative Shift` — a split-screen hero tower defense (left) + store-aisle puzzle (right) game. Solving puzzles delivers upgrades to the defense side; escaped defense zombies invade the puzzle side.
- **Engine:** Godot 4.8 (GL Compatibility renderer, `config_version=5`)
- **Resolution & Grid (`Resources/grid_config.tres` / `GridConfig`):** `1920×1080` window scaled `3×` (`viewport_pixel_scale = 3`) over a `640×360` logical pixel-art canvas. A `16px` logical (`48px` screen) `CenterSeparator` splits the two `SubViewport`s to `312×360` (`13×15` cells at `24px` `cell_size` / `art_tile_size`). Both sides and all entities rescale automatically from `GridConfig.get_shared()`.
- **Godot Binary:** `.\.binary\Godot.exe` (relative to project root)
- **Local Godot 4.x Docs:** `..\..\Examples\godot-docs-clean-md` (relative to project root)
- **Input Actions (`project.godot`):**
  - Defense: `defense_up`, `defense_down`, `defense_left`, `defense_right`, `defense_interact`, `defense_attack`
  - Puzzle: `puzzle_up`, `puzzle_down`, `puzzle_left`, `puzzle_right`

### Folder Structure

Co-locate `.tscn` and `.gd` together — do not split into separate `Scenes/` and `Scripts/` folders:

- `Autoloads/` — global singletons (`GameEvents` signal bus)
- `Components/` — reusable attachable component scenes + scripts (`HealthComponent`, `GridMovementComponent`, `TurretAttackComponent`, `StatusEffectComponent`)
- `Entities/` — game actors and interactive objects (`Entities/Defense/`, `Entities/Puzzle/`, `Entities/Towers/`, `Entities/Zombie/`, `Entities/exit_door.tscn`)
- `Levels/` — independently runnable `defense_level.tscn`, `puzzle_level.tscn`, and split-screen `game.tscn`
- `Resources/` — custom `Resource` scripts (`GridConfig`, `SpriteVisualData`, `UpgradeItemData` hierarchy, `ProjectileData`, `TierOddsEntry`) and `.tres` presets (`Bullets/`, `Turrets/`, `Upgrades/`, `Tilesets/`)
- `Art/` — sprites, tilesets, and store obstacles (`Art/Obstacles/`)
- `Docs/` — modular architecture & contract docs (read on demand)

---

## Architecture Docs (`Docs/`)

Read the relevant doc before modifying a subsystem, and **keep the matching `Docs/*.md` file updated whenever architecture, scenes, signals, or resources change**:

- [Docs/defense.md](Docs/defense.md) — Defense side (`DefenseLevel`, `DefenseGrid`, `DefensePlayer`, `DefenseTrap`, `DeliveryPickup`, `DefenseDoor`, `Turret`, `TurretProjectile`, `Zombie`)
- [Docs/puzzle.md](Docs/puzzle.md) — Puzzle side (`PuzzleLevel`, `PuzzleGrid` 2-wide winding path / 4 branches / junk entrance barricades / store obstacles, `PuzzlePlayer`, `PuzzleZombie`)
- [Docs/upgrades.md](Docs/upgrades.md) — Cross-mode `GameEvents` bus, `SpriteVisualData`, `UpgradeItemData` hierarchy, presets, and end-to-end delivery flow

### Core Architectural Invariants

- **Independent Split-Screen Scenes:** `Levels/defense_level.tscn` and `Levels/puzzle_level.tscn` must remain independently runnable on their own without `Levels/game.tscn`.
- **Cross-Mode Decoupling:** All Defense ↔ Puzzle communication must go through `GameEvents` (`Autoloads/game_events.gd`).
- **Signal UP, Call DOWN:** Within a scene tree, child nodes/components emit signals upward and parents call methods downward.
- **Prefer Composition over Inheritance:** Compose reusable child components (`HealthComponent`, `GridMovementComponent`, etc.) rather than deep inheritance trees.
- **Prefer Built-In Inspector Properties:** Use native Godot node properties (`modulate`, `texture_filter`, `z_index`, `visible`, etc.) directly on scene nodes rather than adding duplicate `@export` variables in scripts that overwrite Inspector edits.
- **Prefer Built-In Scene Nodes Over Code-Constructed Nodes:** Author persistent child nodes of all types (`Area2D` + `CollisionShape2D`, `Timer`, `AudioStreamPlayer2D`, `Control`/UI, `GPUParticles2D`/`CPUParticles2D`, `Marker2D`, `RayCast2D`, etc.) directly in `.tscn` scenes rather than constructing them with `.new()` or reimplementing their behavior in GDScript, and instantiate `.tscn` `PackedScene`s rather than assembling nodes via `.new()` for dynamically spawned objects, so everything remains visible and editable in the Godot editor.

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
  - Files: `snake_case` (`health_component.gd`)
  - Nodes & `class_name`: `PascalCase` (`HealthComponent`)
  - Variables, functions, signals: `snake_case`; prefix private members with `_`
  - Constants & enum members: `UPPER_SNAKE_CASE`
- **Formatting:** Tabs for indentation (UTF-8), `##` doc comments for scripts and public methods, `StringName` literals (`&"action_name"`) for input actions and dynamic method checks.

---

## Placeholder Art & `.tscn` Editing

- **Placeholder Art:** Base placeholder SVGs on Godot's `icon.svg`, scaling the SVG's own `width`/`height`/`viewBox` to the target pixel size (keep `Sprite2D.scale = Vector2.ONE`), save as `Art/placeholder-<name>-<W>x<H>.svg`, and run headless `--import`.
- **Editing `.tscn` files directly:** Permitted with care — preserve existing `uid://` references, `ext_resource`/`sub_resource` IDs, and node paths; keep `load_steps` accurate; validate immediately after editing; ask the user to use the Godot editor when generating UIDs or complex scene instances is cleaner.

---

## Guardrails

- **Never manually create or edit** generated/managed paths or files: `.godot/`, `.binary/`, `*.uid`, `*.import`.
- **Git:** Never commit or push changes unless explicitly asked by the user.
