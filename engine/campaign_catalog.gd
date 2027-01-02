class_name HgCampaignCatalog
extends RefCounted

## Loads the tour campaign catalog and printed golfer stars.

const PATH := "res://data/campaign/catalog.json"
const CLUBS := ["driver", "wood", "long_iron", "short_iron", "wedge"]
const SKILLS := ["power", "accuracy", "shaping", "approach"]
const SKILL_KEYS := ["power", "accuracy", "shaping", "approach"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = _read(PATH)
	return _data


static func reload() -> void:
	_data = _read(PATH)


static func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Missing campaign catalog: %s" % path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


static func club_card(club_id: String) -> Dictionary:
	for card in data().get("clubs", []):
		if str(card.get("id", "")) == club_id:
			return card
	return {}


static func item(kind: String, item_id: String) -> Dictionary:
	for card in data().get(kind, []):
		if str(card.get("id", "")) == item_id:
			return card
	return {}


static func brand(brand_id: String) -> Dictionary:
	var brands: Dictionary = data().get("brands", {})
	var info: Dictionary = brands.get(brand_id, {}).duplicate(true)
	var colors := HgBrands.info(brand_id)
	for key in ["main", "dark", "light", "accent"]:
		if colors.has(key):
			info[key] = colors[key]
	if not info.has("name") and colors.has("name"):
		info["name"] = colors["name"]
	return info


static func price_for(rarity: String) -> int:
	var prices: Dictionary = data().get("prices", {})
	return int(prices.get(rarity, 150))


static func printed_stars(golfer: HgGolfer) -> Dictionary:
	var stars := {}
	if not golfer.stars.is_empty():
		return HgPlayerCreator.copy_stars(golfer.stars)
	for club_id in CLUBS:
		stars[club_id] = {}
		var club_stars: Dictionary = golfer.club(club_id).get("stars", {})
		for skill in SKILLS:
			stars[club_id][skill] = int(club_stars.get(skill, 1))
	return stars


static func star_array_to_dict(values: Array) -> Dictionary:
	return {
		"power": int(values[0]) if values.size() > 0 else 1,
		"accuracy": int(values[1]) if values.size() > 1 else 1,
		"shaping": int(values[2]) if values.size() > 2 else 1,
		"approach": int(values[3]) if values.size() > 3 else 1,
	}


static func star_total_row(stars: Dictionary) -> int:
	var total := 0
	for skill in SKILLS:
		total += int(stars.get(skill, 0))
	return total


static func tier_for_level(level: int) -> Dictionary:
	for tier in HgPlayerCreator.TIERS:
		if level >= int(tier["min"]) and level <= int(tier["max"]):
			return tier
	if level < 20:
		return HgPlayerCreator.TIERS[0]
	return HgPlayerCreator.TIERS[HgPlayerCreator.TIERS.size() - 1]


static func tier_rank(tier_id: String) -> int:
	var ids := ["pawn", "bronze", "silver", "gold", "emerald"]
	var index := ids.find(tier_id)
	return index if index >= 0 else 0


static func is_pawn(golfer: HgGolfer) -> bool:
	var total := HgPlayerCreator.star_total(printed_stars(golfer))
	return total >= 20 and total <= 31


static func starting_golfers() -> Array:
	var out: Array = []
	for golfer in HgPlayerCreator.load_all_golfers():
		if is_pawn(golfer):
			out.append(golfer)
	return out


static func tour_holes() -> Array:
	var holes: Array = []
	for hole in HgMapBuilder.list_play_holes():
		holes.append({
			"path": str(hole.get("path", "")),
			"name": str(hole.get("name", "")),
			"par": int(hole.get("par", 4)),
			"official": bool(hole.get("official", false)),
			"id": str(hole.get("id", "")),
		})
	return holes


static func official_hole_note() -> String:
	var official := 0
	for hole in tour_holes():
		if hole.get("official", false):
			official += 1
	if official <= 1:
		return "Only Origin A hole 1 is digitized. The tour reuses that hole until more official holes are added. Custom holes and courses are included when present."
	return ""
