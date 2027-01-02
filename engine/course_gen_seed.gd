class_name HgCourseSeed
extends RefCounted

## Versioned HG1 seeds. Child seeds keep hole rerolls independent.

const VERSION := 1
const PREFIX := "HG1"
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const THEME_CODES := {
	"P": "parkland",
	"W": "wetlands",
	"D": "dunes",
	"Q": "quarry",
	"M": "monsters",
}
const THEME_LETTERS := {
	"parkland": "P",
	"wetlands": "W",
	"dunes": "D",
	"quarry": "Q",
	"monsters": "M",
}


static func format_seed(scope: String, tier: int, theme: String, master: int) -> String:
	var scope_code := _scope_code(scope)
	var tier_code := clampi(tier, 1, 5)
	var theme_code := str(THEME_LETTERS.get(theme, "P"))
	return "%s-%s-T%d%s-%s" % [PREFIX, scope_code, tier_code, theme_code, encode_master(master)]


static func parse(seed_text: String) -> Dictionary:
	var text := seed_text.strip_edges().to_upper()
	var parts := text.split("-")
	if parts.size() != 4 or str(parts[0]) != PREFIX:
		return {"ok": false, "error": "Seed must look like HG1-9-T3P-7K9Q2XM4."}
	var scope := _scope_from_code(str(parts[1]))
	if scope == "":
		return {"ok": false, "error": "Seed scope must be H, 9, 18, or a custom hole count."}
	var preset := str(parts[2])
	if preset.length() < 3 or not preset.begins_with("T"):
		return {"ok": false, "error": "Seed preset must look like T3P."}
	var tier := int(preset.substr(1, 1))
	var theme_letter := preset.substr(2, 1)
	if tier < 1 or tier > 5 or not THEME_CODES.has(theme_letter):
		return {"ok": false, "error": "Seed preset tier or theme is unknown."}
	var master := decode_master(str(parts[3]))
	if master < 0:
		return {"ok": false, "error": "Seed payload is not valid base32."}
	return {
		"ok": true,
		"version": VERSION,
		"scope": scope,
		"tier": tier,
		"theme": str(THEME_CODES[theme_letter]),
		"master": master,
		"text": format_seed(scope, tier, str(THEME_CODES[theme_letter]), master),
	}


static func random_master(rng: HgRng = null) -> int:
	var source := rng if rng != null else HgRng.new(int(Time.get_unix_time_from_system()) ^ Time.get_ticks_usec())
	var high := source.randi_range(0, 255)
	var low := source.randi_range(0, 2147483647)
	return ((high << 32) | low) & 0xFFFFFFFFFF


static func encode_master(master: int) -> String:
	var value := master & 0xFFFFFFFFFF
	var chars := ""
	for _i in range(8):
		var index := int(value & 31)
		chars = ALPHABET.substr(index, 1) + chars
		value = value >> 5
	return chars


static func decode_master(text: String) -> int:
	var value := 0
	if text.length() != 8:
		return -1
	for i in range(text.length()):
		var index := ALPHABET.find(text.substr(i, 1))
		if index < 0:
			return -1
		value = (value << 5) | index
	return value


static func child_seed(master: int, hole_index: int, attempt: int = 0) -> int:
	var mixed := master ^ (hole_index * 0x9E3779B9) ^ attempt
	return splitmix64(mixed) & 0x7FFFFFFF


static func splitmix64(value: int) -> int:
	# Godot ints are signed 64-bit, so this uses a 32-bit mix with the same splitmix role.
	var z := value & 0x7FFFFFFF
	z = (z ^ (z >> 16)) * 0x45D9F3B
	z = (z ^ (z >> 16)) * 0x45D9F3B
	z = z ^ (z >> 16)
	return z & 0x7FFFFFFF


static func _scope_code(scope: String) -> String:
	if scope == "hole" or scope == "H":
		return "H"
	if scope == "9":
		return "9"
	if scope == "18":
		return "18"
	if scope.is_valid_int():
		return scope
	return "H"


static func _scope_from_code(code: String) -> String:
	if code == "H":
		return "hole"
	if code == "9" or code == "18":
		return code
	if code.is_valid_int() and int(code) >= 1 and int(code) <= 36:
		return code
	return ""
