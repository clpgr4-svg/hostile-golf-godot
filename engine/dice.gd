class_name HgDice
extends RefCounted

## Scatter faces: two blanks and one each of N, S, E, W.
const SCATTER_FACES := ["blank", "blank", "N", "S", "E", "W"]
## Tree die: five blanks and one hit.
const TREE_FACES := ["blank", "blank", "blank", "blank", "blank", "hit"]
## Approach die: two zeros, three ones, one two.
const APPROACH_FACES := [0, 0, 1, 1, 1, 2]


static func roll_scatter(rng: HgRng, count: int) -> Array:
	var faces: Array = []
	for _i in range(count):
		faces.append(SCATTER_FACES[rng.randi_range(0, 5)])
	return faces


static func roll_tree(rng: HgRng, count: int) -> Array:
	var faces: Array = []
	for _i in range(count):
		faces.append(TREE_FACES[rng.randi_range(0, 5)])
	return faces


static func roll_approach(rng: HgRng, count: int) -> Array:
	var faces: Array = []
	for _i in range(count):
		faces.append(APPROACH_FACES[rng.randi_range(0, 5)])
	return faces


static func roll_d20(rng: HgRng) -> int:
	return rng.randi_range(1, 20)


static func ignored_face_for_weather(weather: String) -> String:
	match weather:
		"north":
			return "N"
		"south":
			return "S"
		"west":
			return "W"
		"east":
			return "E"
		_:
			return ""


static func scatter_offset(faces: Array, weather: String) -> Dictionary:
	var ignored := ignored_face_for_weather(weather)
	var kept: Array = []
	var removed: Array = []
	var north := 0
	var south := 0
	var east := 0
	var west := 0
	for face in faces:
		if face == "blank" or (ignored != "" and face == ignored):
			removed.append(face)
			continue
		kept.append(face)
		match face:
			"N":
				north += 1
			"S":
				south += 1
			"E":
				east += 1
			"W":
				west += 1
	# y grows south, so north is negative y.
	var dx := east - west
	var dy := south - north
	return {
		"dx": dx,
		"dy": dy,
		"kept": kept,
		"removed": removed,
		"north": north,
		"south": south,
		"east": east,
		"west": west,
	}


static func tree_hit(faces: Array) -> bool:
	for face in faces:
		if face == "hit":
			return true
	return false


static func approach_distance(faces: Array) -> int:
	var best := 0
	for face in faces:
		best = max(best, int(face))
	return best
