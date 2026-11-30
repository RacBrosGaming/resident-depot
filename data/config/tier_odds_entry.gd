class_name TierOddsEntry
extends Resource
## Spawn percentage weights for upgrade tiers 0 through 5 at a specific puzzle level.
## Used in PuzzleLevel.tier_spawn_odds (index 0 = Level 1, index 1 = Level 2, etc.).

## Spawn chance weight (%) for Tier 0 junk boxes.
@export_range(0.0, 100.0, 1.0) var tier_0_percent: float = 0.0
## Spawn chance weight (%) for Tier 1 upgrades.
@export_range(0.0, 100.0, 1.0) var tier_1_percent: float = 100.0
## Spawn chance weight (%) for Tier 2 upgrades.
@export_range(0.0, 100.0, 1.0) var tier_2_percent: float = 0.0
## Spawn chance weight (%) for Tier 3 upgrades.
@export_range(0.0, 100.0, 1.0) var tier_3_percent: float = 0.0
## Spawn chance weight (%) for Tier 4 upgrades.
@export_range(0.0, 100.0, 1.0) var tier_4_percent: float = 0.0
## Spawn chance weight (%) for Tier 5 upgrades.
@export_range(0.0, 100.0, 1.0) var tier_5_percent: float = 0.0


## Returns the 6 tier weights as an ordered Array[float] for tiers 0..5.
func get_weights() -> Array[float]:
	return [
		tier_0_percent,
		tier_1_percent,
		tier_2_percent,
		tier_3_percent,
		tier_4_percent,
		tier_5_percent,
	]


## Helper constructor for building default TierOddsEntry tables in code.
static func create(t0: float, t1: float, t2: float, t3: float, t4: float, t5: float) -> TierOddsEntry:
	var entry: TierOddsEntry = TierOddsEntry.new()
	entry.tier_0_percent = t0
	entry.tier_1_percent = t1
	entry.tier_2_percent = t2
	entry.tier_3_percent = t3
	entry.tier_4_percent = t4
	entry.tier_5_percent = t5
	return entry
