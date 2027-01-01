class_name HgRng
extends RefCounted

## Seeded RNG so a hole can be replayed from the same seed.

var seed_value: int = 1
var _rng := RandomNumberGenerator.new()


func _init(p_seed: int = 1) -> void:
	reseed(p_seed)


func reseed(p_seed: int) -> void:
	seed_value = p_seed
	_rng.seed = p_seed


func randi_range(from_inclusive: int, to_inclusive: int) -> int:
	return _rng.randi_range(from_inclusive, to_inclusive)


func randf() -> float:
	return _rng.randf()


func shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = items[i]
		items[i] = items[j]
		items[j] = tmp
