class_name HgCampaignBag
extends RefCounted

## Bag, lineup, star derivation, set bonuses, and club services.
## Clubs are the only source of golfer improvement. Items never set stars.

const CLUBS := ["driver", "wood", "long_iron", "short_iron", "wedge"]
const SKILLS := ["power", "accuracy", "shaping", "approach"]

var printed: Dictionary = {}
var clubs: Array = []
var lineup: Dictionary = {}
var next_uid: int = 1


func setup_stock(golfer: HgGolfer) -> void:
	printed = HgCampaignCatalog.printed_stars(golfer)
	clubs.clear()
	lineup.clear()
	next_uid = 1
	for club_id in CLUBS:
		var card := _stock_card(club_id)
		clubs.append(card)
		lineup[club_id] = card["uid"]


func _stock_card(club_id: String) -> Dictionary:
	var uid := "c%d" % next_uid
	next_uid += 1
	return {
		"uid": uid,
		"catalog_id": "stock_%s" % club_id,
		"name": "Stock %s" % HgPlayerCreator.CLUB_LABELS[club_id],
		"type": club_id,
		"alt_type": "",
		"brand": "",
		"rarity": "stock",
		"stars": _row_array(printed.get(club_id, {})),
		"effects": [],
		"drawback": {},
		"drawback_removed": false,
		"tunes": 0,
		"stock": true,
		"text": "Uses the golfer's printed row.",
	}


func add_catalog_club(catalog_id: String) -> Dictionary:
	var card := HgCampaignCatalog.club_card(catalog_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown club."}
	if clubs.size() >= int(HgCampaignCatalog.data().get("bag_size", 14)):
		return {"ok": false, "error": "The bag is full."}
	var instance := instance_from_card(card)
	clubs.append(instance)
	return {"ok": true, "club": instance}


func instance_from_card(card: Dictionary) -> Dictionary:
	var uid := "c%d" % next_uid
	next_uid += 1
	return {
		"uid": uid,
		"catalog_id": str(card.get("id", "")),
		"name": str(card.get("name", "")),
		"type": str(card.get("type", "")),
		"alt_type": str(card.get("alt_type", "")),
		"brand": str(card.get("brand", "")),
		"rarity": str(card.get("rarity", "tour")),
		"stars": card.get("stars", [1, 1, 1, 1]).duplicate(),
		"effects": card.get("effects", []).duplicate(true),
		"drawback": card.get("drawback", {}).duplicate(true),
		"drawback_removed": false,
		"tunes": 0,
		"stock": false,
		"text": str(card.get("text", "")),
	}


func club_by_uid(uid: String) -> Dictionary:
	for card in clubs:
		if str(card.get("uid", "")) == uid:
			return card
	return {}


func fits_slot(card: Dictionary, slot: String) -> bool:
	if card.is_empty():
		return false
	return str(card.get("type", "")) == slot or str(card.get("alt_type", "")) == slot


func set_lineup_slot(slot: String, uid: String) -> Dictionary:
	var card := club_by_uid(uid)
	if not fits_slot(card, slot):
		return {"ok": false, "error": "That club does not fit the %s slot." % slot}
	lineup[slot] = uid
	return {"ok": true}


func lineup_card(slot: String) -> Dictionary:
	return club_by_uid(str(lineup.get(slot, "")))


func stars_for_slot(slot: String) -> Dictionary:
	var card := lineup_card(slot)
	if card.is_empty() or bool(card.get("stock", false)):
		return printed.get(slot, {"power": 1, "accuracy": 1, "shaping": 1, "approach": 1}).duplicate()
	return HgCampaignCatalog.star_array_to_dict(card.get("stars", [1, 1, 1, 1]))


func lineup_stars() -> Dictionary:
	var stars := {}
	for slot in CLUBS:
		stars[slot] = stars_for_slot(slot)
	return stars


func effective_level() -> int:
	return HgPlayerCreator.star_total(lineup_stars())


func effective_tier() -> Dictionary:
	return HgCampaignCatalog.tier_for_level(effective_level())


func effective_golfer(base: HgGolfer) -> HgGolfer:
	var golfer := HgGolfer.new()
	golfer.id = base.id
	golfer.golfer_name = base.golfer_name
	golfer.ability = base.ability
	golfer.ability_name = base.ability_name
	golfer.ability_text = base.ability_text
	golfer.custom = base.custom
	golfer.stars = lineup_stars()
	golfer.clubs = HgPlayerCreator.derive_clubs(golfer.stars)
	golfer.level = effective_level()
	golfer.tier = str(effective_tier().get("id", "pawn"))
	return golfer


func brand_count(brand_id: String, scope: String) -> int:
	if brand_id == "":
		return 0
	var seen := {}
	var count := 0
	if scope == "lineup":
		for slot in CLUBS:
			var card := lineup_card(slot)
			var uid := str(card.get("uid", ""))
			if uid == "" or seen.has(uid):
				continue
			seen[uid] = true
			if str(card.get("brand", "")) == brand_id and not bool(card.get("stock", false)):
				count += 1
	else:
		for card in clubs:
			if str(card.get("brand", "")) == brand_id and not bool(card.get("stock", false)):
				count += 1
	return count


func active_bonuses() -> Array:
	var active: Array = []
	var brands: Dictionary = HgCampaignCatalog.data().get("brands", {})
	for brand_id in brands.keys():
		var info: Dictionary = brands[brand_id]
		for bonus in info.get("bonuses", []):
			var scope := str(bonus.get("scope", "lineup"))
			if brand_count(str(brand_id), scope) >= int(bonus.get("pieces", 99)):
				var row: Dictionary = bonus.duplicate(true)
				row["brand"] = brand_id
				active.append(row)
	return active


func has_bonus(bonus_id: String) -> bool:
	for bonus in active_bonuses():
		if str(bonus.get("id", "")) == bonus_id:
			return true
	return false


func type_count(club_type: String) -> int:
	var count := 0
	for card in clubs:
		if fits_slot(card, club_type):
			count += 1
	return count


func can_remove(uid: String) -> Dictionary:
	var card := club_by_uid(uid)
	if card.is_empty():
		return {"ok": false, "error": "Club not found."}
	if clubs.size() <= 5:
		return {"ok": false, "error": "The bag must keep at least one club of each type."}
	for slot in CLUBS:
		if fits_slot(card, slot) and type_count(slot) <= 1:
			return {"ok": false, "error": "Keep at least one %s." % slot}
	return {"ok": true}


func remove_club(uid: String) -> Dictionary:
	var check := can_remove(uid)
	if not check["ok"]:
		return check
	var kept: Array = []
	for card in clubs:
		if str(card.get("uid", "")) != uid:
			kept.append(card)
	clubs = kept
	for slot in CLUBS:
		if str(lineup.get(slot, "")) == uid:
			lineup[slot] = _first_fit(slot)
	return {"ok": true}


func _first_fit(slot: String) -> String:
	for card in clubs:
		if fits_slot(card, slot):
			return str(card.get("uid", ""))
	return ""


func sell_value(card: Dictionary) -> int:
	if str(card.get("rarity", "")) == "stock":
		return 25
	var price := HgCampaignCatalog.price_for(str(card.get("rarity", "tour")))
	return max(1, int(floor(float(price) * float(HgCampaignCatalog.data().get("sell_fraction", 0.333)))))


func tune(uid: String, skill: String) -> Dictionary:
	var card := club_by_uid(uid)
	if card.is_empty():
		return {"ok": false, "error": "Club not found."}
	if int(card.get("tunes", 0)) >= 2:
		return {"ok": false, "error": "That club has already been tuned twice."}
	if not SKILLS.has(skill):
		return {"ok": false, "error": "Choose a skill."}
	if bool(card.get("stock", false)):
		card["stock"] = false
		card["rarity"] = "tour"
		card["catalog_id"] = "tuned_%s" % str(card.get("type", ""))
		card["name"] = "Tuned %s" % HgPlayerCreator.CLUB_LABELS[str(card.get("type", "driver"))]
		card["stars"] = _row_array(printed.get(str(card.get("type", "")), {}))
		card["text"] = "Tuned from the printed row."
	var stars: Array = card.get("stars", [1, 1, 1, 1])
	var index := SKILLS.find(skill)
	var current := int(stars[index])
	if current >= 4:
		return {"ok": false, "error": "That skill is already 4 stars."}
	stars[index] = current + 1
	card["stars"] = stars
	card["tunes"] = int(card.get("tunes", 0)) + 1
	_replace(card)
	return {"ok": true, "stars": current + 1, "cost_key": str(current + 1)}


func remove_drawback(uid: String) -> Dictionary:
	var card := club_by_uid(uid)
	if card.is_empty():
		return {"ok": false, "error": "Club not found."}
	if bool(card.get("stock", false)):
		return {"ok": false, "error": "Stock clubs have no drawback."}
	if bool(card.get("drawback_removed", false)):
		return {"ok": false, "error": "That drawback is already removed."}
	if card.get("drawback", {}).is_empty():
		return {"ok": false, "error": "That club has no drawback."}
	card["drawback_removed"] = true
	_replace(card)
	return {"ok": true}


func replace_with_card(uid: String, catalog_id: String) -> Dictionary:
	var card := HgCampaignCatalog.club_card(catalog_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown club."}
	for i in range(clubs.size()):
		if str(clubs[i].get("uid", "")) == uid:
			var replacement := instance_from_card(card)
			replacement["uid"] = uid
			clubs[i] = replacement
			return {"ok": true, "club": replacement}
	return {"ok": false, "error": "Club not found."}


func validate_lineup(tier_min: String = "", tier_max: String = "") -> Dictionary:
	var used := {}
	for slot in CLUBS:
		var card := lineup_card(slot)
		if card.is_empty() or not fits_slot(card, slot):
			return {"ok": false, "error": "Choose one %s." % slot}
		var uid := str(card.get("uid", ""))
		if used.has(uid) and str(card.get("alt_type", "")) == "":
			return {"ok": false, "error": "A club can fill only one lineup slot."}
		used[uid] = true
	var tier_id := str(effective_tier().get("id", "pawn"))
	var rank := HgCampaignCatalog.tier_rank(tier_id)
	if tier_min != "" and rank < HgCampaignCatalog.tier_rank(tier_min):
		return {"ok": false, "error": "This event needs tier %s or higher." % tier_min}
	if tier_max != "" and rank > HgCampaignCatalog.tier_rank(tier_max):
		return {"ok": false, "error": "This event allows tier %s or lower." % tier_max}
	return {"ok": true, "level": effective_level(), "tier": tier_id}


func to_dict() -> Dictionary:
	return {
		"printed": printed.duplicate(true),
		"clubs": clubs.duplicate(true),
		"lineup": lineup.duplicate(true),
		"next_uid": next_uid,
	}


func from_dict(data: Dictionary) -> void:
	printed = data.get("printed", {}).duplicate(true)
	clubs = data.get("clubs", []).duplicate(true)
	lineup = data.get("lineup", {}).duplicate(true)
	next_uid = int(data.get("next_uid", clubs.size() + 1))


func _replace(card: Dictionary) -> void:
	for i in range(clubs.size()):
		if str(clubs[i].get("uid", "")) == str(card.get("uid", "")):
			clubs[i] = card
			return


func _row_array(stars: Dictionary) -> Array:
	return [
		int(stars.get("power", 1)),
		int(stars.get("accuracy", 1)),
		int(stars.get("shaping", 1)),
		int(stars.get("approach", 1)),
	]
