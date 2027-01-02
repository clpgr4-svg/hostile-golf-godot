class_name HgNpcHazards
extends RefCounted

## Cart Girl and Maintenance Guy. Placement defaults are assumptions Phil can change.

const KINDS := ["cart_girl", "maintenance"]
const LABELS := {
	"cart_girl": "Cart Girl",
	"maintenance": "Maintenance Guy",
}
const MARKERS := {
	"cart_girl": "C",
	"maintenance": "M",
}


static func label(kind: String) -> String:
	return str(LABELS.get(kind, kind))


static func marker(kind: String) -> String:
	return str(MARKERS.get(kind, "?"))


static func valid_spawn(grid: HgGridMap, cell: Vector2i, occupied: Array) -> bool:
	if not grid.in_bounds(cell):
		return false
	if occupied.has(cell):
		return false
	if grid.has_npc(cell):
		return false
	var terrain := grid.terrain_at(cell)
	if terrain != "F" and terrain != "R" and terrain != "K":
		return false
	if grid.is_tee(cell) or grid.is_current_green(cell) or terrain == "G":
		return false
	if grid.npc_spawn_zone.size() > 0 and not grid.npc_spawn_zone.has(cell):
		return false
	return true


static func spawn_cells(grid: HgGridMap, occupied: Array) -> Array:
	var cells: Array = []
	for y in range(grid.height):
		for x in range(grid.width):
			var cell := Vector2i(x, y)
			if valid_spawn(grid, cell, occupied):
				cells.append(cell)
	return cells


static func draw_event(grid: HgGridMap, rng: HgRng, config: HgRulesConfig, occupied: Array) -> Dictionary:
	if not bool(config.get_value("npc_events_enabled", true)):
		return {"spawned": false, "npcs": []}
	var chance := float(config.get_value("npc_event_chance", 1.0 / 6.0))
	if rng.randf() >= chance:
		return {"spawned": false, "npcs": []}
	var cells := spawn_cells(grid, occupied)
	if cells.is_empty():
		return {"spawned": false, "npcs": []}
	var kind := str(KINDS[rng.randi_range(0, KINDS.size() - 1)])
	var cell: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
	grid.place_npc(kind, cell)
	return {
		"spawned": true,
		"npcs": grid.npcs.duplicate(true),
		"kind": kind,
		"cell": cell,
	}


static func occupied_cells(players: Array) -> Array:
	var cells: Array = []
	for player in players:
		cells.append(player.get("ball", Vector2i(-1, -1)))
	return cells
