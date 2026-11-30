class_name TierProgression
extends Resource
## Ordered wave-gated upgrade tier odds table (index 0 = 0 waves cleared / Wave 1, etc.).
## Authored in data/config/tier_progression.tres instead of hardcoding weights in PuzzleLevel.

@export var entries: Array[TierOddsEntry] = []


## Returns the TierOddsEntry for the given progression index (clamped to valid range).
func get_entry(progression_index: int) -> TierOddsEntry:
	if entries.is_empty():
		return null
	var idx: int = clampi(progression_index, 0, entries.size() - 1)
	return entries[idx]
