class_name HgPutting
extends RefCounted

## Shared putt chart. Distance is 3, 2, or 1. A result of 0 means holed.


static func resolve(distance: int, roll: int, closer: bool, config: HgRulesConfig) -> Dictionary:
	var adjusted := roll
	if distance == 3 and closer:
		adjusted += int(config.get_value("closer_three_putt_bonus", 3))
	var next_distance := distance
	var holed := false
	if distance == 3:
		if adjusted <= 5:
			next_distance = 2
		elif adjusted <= 10:
			next_distance = 1
		else:
			holed = true
			next_distance = 0
	elif distance == 2:
		if adjusted <= 5:
			next_distance = 3
		elif adjusted <= 10:
			next_distance = 1
		else:
			holed = true
			next_distance = 0
	elif distance == 1:
		if adjusted <= 5:
			next_distance = 1
		else:
			holed = true
			next_distance = 0
	else:
		return {"ok": false, "error": "Putt distance must be 1, 2, or 3."}
	return {
		"ok": true,
		"roll": roll,
		"adjusted": adjusted,
		"from": distance,
		"to": next_distance,
		"holed": holed,
	}


static func skip_two_putt() -> Dictionary:
	return {
		"ok": true,
		"roll": 0,
		"adjusted": 0,
		"from": 2,
		"to": 1,
		"holed": false,
		"skipped": true,
	}
