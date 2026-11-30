extends Node
## Global autoload tracking current-run telemetry for GameOverScreen.
## Records waves cleared, unpaused survival time, zombie kills by source, escaped zombies,
## and delivered upgrade items without bloating GameEvents' signal bus.

## Total unpaused gameplay seconds elapsed in the current run.
var elapsed_seconds: float = 0.0
## Total defense zombies killed in the current run.
var total_zombies_killed: int = 0
## Total defense zombies that escaped to the puzzle side in the current run.
var total_zombies_escaped: int = 0
## Kill counts keyed by source name (tower item_name, trap item_name, "Storage Door", or "Employee Hammer").
var kills_by_source: Dictionary = {}
## Total upgrade items delivered from the puzzle side in the current run.
var total_items_delivered: int = 0
## Delivered item counts keyed by UpgradeItemData.item_name.
var delivered_items_by_name: Dictionary = {}


func _ready() -> void:
	if not GameEvents.zombie_escaped.is_connected(_on_zombie_escaped):
		GameEvents.zombie_escaped.connect(_on_zombie_escaped)
	if not GameEvents.upgrades_delivered.is_connected(_on_upgrades_delivered):
		GameEvents.upgrades_delivered.connect(_on_upgrades_delivered)


## Records a killed defense zombie attributed to source_name.
func record_zombie_kill(source_name: String = "") -> void:
	total_zombies_killed += 1
	var key: String = source_name.strip_edges()
	if key.is_empty():
		key = "Unknown"
	kills_by_source[key] = int(kills_by_source.get(key, 0)) + 1


## Accumulates unpaused gameplay time for the current run.
func add_elapsed_time(delta: float) -> void:
	if delta > 0.0:
		elapsed_seconds += delta


## Returns a snapshot dictionary of all tracked stats for the current/ended run.
func get_snapshot() -> Dictionary:
	return {
		"waves_completed": maxi(0, GameEvents.defense_waves_completed),
		"elapsed_seconds": elapsed_seconds,
		"total_zombies_killed": total_zombies_killed,
		"total_zombies_escaped": total_zombies_escaped,
		"kills_by_source": kills_by_source.duplicate(),
		"total_items_delivered": total_items_delivered,
		"delivered_items_by_name": delivered_items_by_name.duplicate(),
	}


## Clears all tracked run telemetry before starting a fresh run.
func reset() -> void:
	elapsed_seconds = 0.0
	total_zombies_killed = 0
	total_zombies_escaped = 0
	kills_by_source.clear()
	total_items_delivered = 0
	delivered_items_by_name.clear()


func _on_zombie_escaped() -> void:
	total_zombies_escaped += 1


func _on_upgrades_delivered(items: Array[UpgradeItemData]) -> void:
	for item: UpgradeItemData in items:
		if item == null:
			continue
		total_items_delivered += 1
		var key: String = item.item_name.strip_edges()
		if key.is_empty():
			key = "Upgrade"
		delivered_items_by_name[key] = int(delivered_items_by_name.get(key, 0)) + 1
