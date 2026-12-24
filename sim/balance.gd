extends RefCounted

const PATH := "res://data/balance.json"
# JSON отдаёт все числа как float.
const INT_KEYS: Array[String] = [
	"start_gold", "gate_hp", "xp_base", "xp_step", "hp_per_level", "hp", "damage",
	"max_held", "dps", "armor", "gate_damage", "gold", "xp", "cost", "width", "height",
	"roads", "gate", "walls", "water", "shortcut", "yard", "hero_starts", "repeats",
	"max_level", "lane", "targets", "bolts", "min", "item_slots",
]


static func load_balance(path: String = PATH) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("Не удалось прочитать баланс: %s" % path)
		return {}
	return _convert(data, false)


static func _convert(value: Variant, to_int: bool) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: String in value:
			result[key] = _convert(value[key], key in INT_KEYS)
		return result
	if value is Array:
		return (value as Array).map(func(item: Variant) -> Variant: return _convert(item, to_int))
	if to_int and value is float:
		return int(value)
	return value
