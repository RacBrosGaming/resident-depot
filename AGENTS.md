# AGENTS.md

Guidelines for AI coding agents working in this Godot 4 repository (`Uncreative Shift`).

## Project Overview

- **Project:** `Uncreative Shift` (built from scratch)
- **Engine:** Godot 4.8 (GL Compatibility renderer, `config_version=5`)
- **Resolution & Grid:** `1280×720` total resolution (`640×720` per split-screen `SubViewport`), `16×16` pixel visual tile grid with a `32×32` logical movement grid (2×2 art tiles per cell) on the puzzle side; player sprites are `32×64` anchored to their bottom `32×32` footprint with Y-sorting enabled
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

- **Zombie Defense Side:**
  - Zombies follow a `Path2D` toward the bottom of the screen.
  - If a zombie reaches the bottom of the screen, it floods over to the puzzle side and pushes the puzzle back by one step (one step per zombie).
  - If the puzzle is pushed all the way back to the start, it is **Game Over**.
- **Puzzle Side (Implemented Architecture):**
  - **Key Scenes & Components:**
    - `Levels/puzzle_level.tscn` + `puzzle_level.gd` (`PuzzleLevel`) — independently runnable right-side coordinator (also instanced inside `RightViewport` of `Levels/game.tscn`). Tracks `completed_levels`, `current_upgrade_tier`, `_last_checkpoint_step`, `_visited_branches`, and `_move_history` (with `knock_back_one_step()` ready for zombie escape knockback).
    - `Entities/Puzzle/puzzle_grid.tscn` + `puzzle_grid.gd` (`@tool PuzzleGrid`) — dedicated grid scene backed by Godot's `AStar2D` (`astar`). Always auto-fits and centers within half the project viewport (`640×720`) via `grid_offset`, leaving outer margins open for a future game border.
    - `Entities/Puzzle/puzzle_player.tscn` + `puzzle_player.gd` (`PuzzlePlayer`) — `32×64` sprite anchored to its bottom `32×32` footprint (`y_sort_enabled = true`), reads discrete `is_action_just_pressed` inputs (`puzzle_up`, `puzzle_down`, `puzzle_left`, `puzzle_right`), emits `move_requested(direction)` upward, and fades slightly (`set_occluding_box`) when standing directly south of the box so the box remains visible while pushing up.
    - `Entities/Puzzle/upgrade_box.tscn` + `upgrade_box.gd` (`UpgradeBox`) — pushable `32×32` crate composed with `GridMovementComponent` + `HealthComponent`, positioned 1 cell ahead of `PuzzlePlayer` along the path.
    - `Components/grid_movement_component.tscn` + `grid_movement_component.gd` (`GridMovementComponent`) — reusable smooth grid-step tweening component with `cell_size` and `grid_offset`.
    - `Components/health_component.tscn` + `health_component.gd` (`HealthComponent`) — reusable health/damage component emitting `damaged`, `health_changed`, and `depleted`.
  - **Path Generation & Movement Rules:**
    - Generates a non-self-intersecting main path from the bottom to the **top-center door** (which connects to the defense room and will also serve as the zombie entry point using `puzzle_grid.find_cell_path(...)` on `AStar2D`), plus spaced checkpoints and dead-end risk/reward branches (reaching a branch tip boosts `current_upgrade_tier`).
    - Any move onto a connected `AStar2D` path tile is valid, including backtracking along visited tiles. Only moving off the connected path (or pulling past the start tile) counts as a mistake and damages `UpgradeBox`; if destroyed, the player and box reset to the last checkpoint (or start) with a fresh upgrade.
    - Visual cues: connected tile edges extend full tile color flush to the border while non-connected mistake edges draw dark walls; directional arrows draw on top of tiles and highlight brightly around the active box/player tiles.
  - **Per-Level Difficulty Scaling (`PuzzleLevel` modifiers):**
    - Cell size starts at `64`, changes by `-16` every `2` levels down to a minimum of `32` (`16×16` pixel-art aligned), scaling `PuzzlePlayer` and `UpgradeBox` relative to their `32px` base footprint.
    - Main-path step target starts at `16`, adds `+8` per level up to `64`; beyond `64`, minimum stays at `64` with an uncapped maximum.
    - Dead-end branch count starts at `1`, adds `+1` per level up to a maximum of `6`.
- **Independent Split-Screen Scenes & Cameras:**
  - Both the defense scene and the puzzle scene must remain **independently runnable** scenes (able to launch and run on their own without requiring the main split-screen scene).
  - The main scene composes them side-by-side at `1280×720` total resolution using `SubViewportContainer` + `SubViewport` nodes, split evenly in half (`640×720` each).
  - Each side (defense and puzzle) has its own `Camera2D` sized to **exactly half the width of the main game viewport** (`640×720`), aligned to the `16×16` tile grid.
- **Cross-Mode Communication (Autoload Signal Bus):**
  - All communication between the puzzle side and the defense side must go through **signals** on an **autoload signal bus** (avoid direct node-path coupling between the two modes so both scenes remain independently runnable).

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
