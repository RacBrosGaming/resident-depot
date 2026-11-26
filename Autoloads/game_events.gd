extends Node
## Global autoload signal bus for decoupled cross-mode communication (Defense <-> Puzzle).
## Both DefenseLevel and PuzzleLevel remain independently runnable without direct node-path coupling.

## Emitted when a zombie reaches the bottom-center exit on the defense side.
## PuzzleLevel listens to this signal and spawns a PuzzleZombie at the puzzle door.
signal zombie_escaped()

## Emitted when the puzzle player delivers upgrade boxes through the puzzle door.
## DefenseLevel listens to this signal and spawns those exact upgrade boxes in the bottom staging rows.
signal upgrades_delivered(items: Array[UpgradeItemData])

## Emitted when a PuzzleZombie catches the PuzzlePlayer at the start tile, ending the game.
signal game_over()
