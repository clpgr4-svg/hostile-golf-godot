class_name HgPlayerCreator
extends RefCounted

## Builds custom golfers from star counts.
## The mapping is the one used by every golfer on the active roster.

const SAVE_PATH := "user://custom_golfers.json"
static var pending_edit_id: String = ""
const CLUBS := ["driver", "wood", "long_iron", "short_iron", "wedge"]
const SKILLS := ["power", "accuracy", "shaping", "approach"]
const SKILL_LABELS := {
	"power": "Range",
	"accuracy": "Accuracy",
	"shaping": "Shot Shaping",
	"approach": "Approach",
}
const CLUB_LABELS := {
	"driver": "Driver",
	"wood": "Wood",
	"long_iron": "Long Iron",
	"short_iron": "Short Iron",
	"wedge": "Wedge",
}
const ABILITIES := {
	"big_hitter": {
		"name": "Big Hitter",
		"text": "You may hit your driver and wood any distance, but you must add 1 SCATTER die for each space targeted beyond your RANGE.",
	},
	"scrambler": {
		"name": "Scrambler",
		"text": "Roll any number of fewer TREE dice. For each die avoided, roll 3 additional SCATTER dice. A triggered TREE roll still uses at least 1 TREE die.",
	},
	"closer": {
		"name": "Closer",
		"text": "Add 3 to each 3-Putt roll.",
	},
	"strategist": {
		"name": "Strategist",
		"text": "You may tee off from any playable surface within 1 space of the tee, treating it as a tee surface.",
	},
	"unconventional_stance": {
		"name": "Unconventional Stance",
		"text": "You may increase a HOOK by up to 3 spaces, but you must add 1 SCATTER die for each additional space.",
	},
	"deadeye": {
		"name": "Deadeye",
		"text": "Once per shot after rolling 3 or more APPROACH dice, you may reroll any number of APPROACH dice.",
	},
}
const TIERS := [
	{"id": "pawn", "label": "P", "name": "Pawn", "min": 20, "max": 31},
	{"id": "bronze", "label": "II", "name": "Bronze", "min": 32, "max": 43},
	{"id": "silver", "label": "III", "name": "Silver", "min": 44, "max": 55},
	{"id": "gold", "label": "IV", "name": "Gold", "min": 56, "max": 67},
	{"id": "emerald", "label": "V", "name": "Emerald", "min": 68, "max": 80},
]

# Range by club and Range/power stars.
const RANGE := {
	"driver": {1: 24, 2: 28, 3: 32, 4: 36},
	"wood": {1: 18, 2: 22, 3: 26, 4: 30},
	"long_iron": {1: 15, 2: 18, 3: 21, 4: 24},
	"short_iron": {1: 12, 2: 14, 3: 16, 4: 18},
	"wedge": {1: 6, 2: 7, 3: 8, 4: 9},
}
# Scatter dice [smooth, rough, sand] by Accuracy stars. Driver is tee-only.
const SCATTER := {
	"driver": {1: [20, null, null], 2: [16, null, null], 3: [12, null, null], 4: [8, null, null]},
	"wood": {1: [10, 15, 20], 2: [8, 13, 18], 3: [6, 11, 16], 4: [4, 9, 14]},
	"long_iron": {1: [8, 12, 16], 2: [6, 10, 14], 3: [4, 8, 12], 4: [2, 6, 10]},
	"short_iron": {1: [6, 9, 12], 2: [4, 6, 8], 3: [2, 6, 8], 4: [2, 3, 4]},
	"wedge": {1: [4, 6, 8], 2: [2, 4, 6], 3: [0, 2, 4], 4: [0, 0, 2]},
}
const HOOK := {
	"driver": {1: [6, 6], 2: [6, 6], 3: [6, 7], 4: [6, 7]},
	"wood": {1: [5, 5], 2: [5, 5], 3: [5, 6], 4: [5, 6]},
	"long_iron": {1: [4, 4], 2: [4, 4], 3: [4, 5], 4: [4, 5]},
	"short_iron": {1: [3, 3], 2: [3, 3], 3: [3, 4], 4: [3, 4]},
	"wedge": {1: [2, 2], 2: [2, 2], 3: [2, 3], 4: [2, 3]},
}
const SLICE := {
	"driver": {1: [6, 6], 2: [6, 7], 3: [6, 7], 4: [5, 7]},
	"wood": {1: [5, 5], 2: [5, 6], 3: [5, 6], 4: [4, 6]},
	"long_iron": {1: [4, 4], 2: [4, 5], 3: [4, 5], 4: [3, 5]},
	"short_iron": {1: [3, 3], 2: [3, 4], 3: [3, 4], 4: [2, 4]},
	"wedge": {1: [2, 2], 2: [2, 3], 3: [2, 3], 4: [1, 3]},
}
# Active roster driver TREE dice are 4 at every shaping value.
const TREE := {
	"driver": {1: 4, 2: 4, 3: 4, 4: 4},
	"wood": {1: 7, 2: 6, 3: 5, 4: 4},
	"long_iron": {1: 6, 2: 5, 3: 4, 4: 3},
	"short_iron": {1: 5, 2: 4, 3: 3, 4: 2},
	"wedge": {1: 4, 2: 3, 3: 2, 4: 1},
}
const APPROACH := {
	"driver": {1: 8, 2: 7, 3: 6, 4: 5},
	"wood": {1: 7, 2: 6, 3: 5, 4: 4},
	"long_iron": {1: 6, 2: 5, 3: 4, 4: 3},
	"short_iron": {1: 5, 2: 4, 3: 3, 4: 2},
	"wedge": {1: 4, 2: 3, 3: 2, 4: 1},
}


static func tier_by_id(tier_id: String) -> Dictionary:
	for tier in TIERS:
		if tier["id"] == tier_id:
			return tier
	return {}


static func blank_stars(fill: int = 1) -> Dictionary:
	var stars := {}
	for club in CLUBS:
		stars[club] = {}
		for skill in SKILLS:
			stars[club][skill] = fill
	return stars


static func star_total(stars: Dictionary) -> int:
	var total := 0
	for club in CLUBS:
		var club_stars: Dictionary = stars.get(club, {})
		for skill in SKILLS:
			total += int(club_stars.get(skill, 0))
	return total


static func budget(tier_id: String, stars: Dictionary) -> Dictionary:
	var tier := tier_by_id(tier_id)
	var total := star_total(stars)
	if tier.is_empty():
		return {"ok": false, "total": total, "min": 0, "max": 0, "remaining_to_max": 0, "needed_for_min": 0}
	var minimum := int(tier["min"])
	var maximum := int(tier["max"])
	return {
		"ok": total >= minimum and total <= maximum,
		"total": total,
		"min": minimum,
		"max": maximum,
		"remaining_to_max": maximum - total,
		"needed_for_min": max(0, minimum - total),
	}


static func derive_club(club_id: String, stars: Dictionary, config: HgRulesConfig = null) -> Dictionary:
	var power := int(stars.get("power", 0))
	var accuracy := int(stars.get("accuracy", 0))
	var shaping := int(stars.get("shaping", 0))
	var approach := int(stars.get("approach", 0))
	var base_range := int(RANGE[club_id][power])
	var scatter: Array = SCATTER[club_id][accuracy]
	var rules := config if config != null else HgRulesConfig.new()
	var rough_range = null
	var sand_range = null
	if club_id != "driver":
		rough_range = max(0, base_range - rules.range_penalty(club_id, "rough"))
		sand_range = max(0, base_range - rules.range_penalty(club_id, "sand"))
	return {
		"range": base_range,
		"range_rough": rough_range,
		"range_sand": sand_range,
		"scatter": {
			"smooth": scatter[0],
			"rough": scatter[1],
			"sand": scatter[2],
		},
		"hook": HOOK[club_id][shaping].duplicate(),
		"slice": SLICE[club_id][shaping].duplicate(),
		"tree": int(TREE[club_id][shaping]),
		"approach": int(APPROACH[club_id][approach]),
		"stars": {
			"power": power,
			"accuracy": accuracy,
			"shaping": shaping,
			"approach": approach,
		},
	}


static func derive_clubs(stars: Dictionary, config: HgRulesConfig = null) -> Dictionary:
	var clubs := {}
	for club_id in CLUBS:
		clubs[club_id] = derive_club(club_id, stars.get(club_id, {}), config)
	return clubs


static func validate(draft: Dictionary) -> Dictionary:
	var errors: Array = []
	var golfer_name := str(draft.get("name", "")).strip_edges()
	var tier_id := str(draft.get("tier", ""))
	var ability := str(draft.get("ability", ""))
	var stars: Dictionary = draft.get("stars", {})
	if golfer_name == "":
		errors.append("Enter a name.")
	if tier_by_id(tier_id).is_empty():
		errors.append("Choose a tier.")
	if not ABILITIES.has(ability):
		errors.append("Choose an ability.")
	for club_id in CLUBS:
		var club_stars: Dictionary = stars.get(club_id, {})
		for skill in SKILLS:
			var value := int(club_stars.get(skill, 0))
			if value < 1 or value > 4:
				errors.append("%s %s must be 1-4 stars." % [CLUB_LABELS[club_id], SKILL_LABELS[skill]])
	var stars_budget := budget(tier_id, stars)
	if not tier_by_id(tier_id).is_empty() and not stars_budget["ok"]:
		errors.append("Star total %d is outside %d-%d." % [stars_budget["total"], stars_budget["min"], stars_budget["max"]])
	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"budget": stars_budget,
	}


static func build_golfer(draft: Dictionary, existing_id: String = "") -> Dictionary:
	var check := validate(draft)
	if not check["ok"]:
		return {"ok": false, "errors": check["errors"], "budget": check["budget"]}
	var ability := str(draft["ability"])
	var stars: Dictionary = draft["stars"]
	var total := star_total(stars)
	var golfer_id := existing_id
	if golfer_id == "":
		golfer_id = "custom_%d_%d" % [Time.get_unix_time_from_system(), Time.get_ticks_usec()]
	var ability_info: Dictionary = ABILITIES[ability]
	var saved_stars := copy_stars(stars)
	return {
		"ok": true,
		"golfer": {
			"id": golfer_id,
			"name": str(draft["name"]).strip_edges(),
			"tier": str(draft["tier"]),
			"level": total,
			"star_total": total,
			"ability": ability,
			"ability_name": ability_info["name"],
			"ability_text": ability_info["text"],
			"clubs": derive_clubs(saved_stars),
			"custom": true,
			"stars": saved_stars,
		},
		"budget": check["budget"],
	}


static func copy_stars(stars: Dictionary) -> Dictionary:
	var copied := {}
	for club in CLUBS:
		copied[club] = {}
		var club_stars: Dictionary = stars.get(club, {})
		for skill in SKILLS:
			copied[club][skill] = int(club_stars.get(skill, 1))
	return copied


static func load_custom(path: String = SAVE_PATH) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var golfers: Array = []
	for item in parsed.get("golfers", []):
		if typeof(item) == TYPE_DICTIONARY:
			item["custom"] = true
			golfers.append(item)
	return golfers


static func save_custom(golfers: Array, path: String = SAVE_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"golfers": golfers}, "\t"))
	return true


static func upsert_custom(golfer: Dictionary, path: String = SAVE_PATH) -> bool:
	var golfers := load_custom(path)
	var replaced := false
	for i in range(golfers.size()):
		if str(golfers[i].get("id", "")) == str(golfer.get("id", "")):
			golfers[i] = golfer
			replaced = true
			break
	if not replaced:
		golfers.append(golfer)
	return save_custom(golfers, path)


static func delete_custom(golfer_id: String, path: String = SAVE_PATH) -> bool:
	var golfers := load_custom(path)
	var kept: Array = []
	for item in golfers:
		if str(item.get("id", "")) != golfer_id:
			kept.append(item)
	return save_custom(kept, path)


static func load_all_golfers() -> Array:
	var roster := HgGolfer.load_roster()
	for item in load_custom():
		roster.append(HgGolfer.from_dict(item))
	return roster
