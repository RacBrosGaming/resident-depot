extends Node
## Global autoload signal bus for decoupled cross-mode communication (Defense <-> Puzzle).
## Both DefenseLevel and PuzzleLevel remain independently runnable without direct node-path coupling.

## Emitted when a zombie reaches the bottom-center exit on the defense side.
## PuzzleLevel will listen to this signal to push the puzzle back by one step.
signal zombie_escaped()
