# Общие вспомогательные функции приёмочных тестов.
extends RefCounted


static func hit(target: String, id: int, amount: float, physical: bool = false) -> Dictionary:
	return {"target": target, "id": id, "amount": amount, "physical": physical}


static func permutations(items: Array) -> Array:
	if items.size() <= 1:
		return [items.duplicate()]
	var result: Array = []
	for i in range(items.size()):
		var rest: Array = items.duplicate()
		rest.remove_at(i)
		for tail: Array in permutations(rest):
			result.append([items[i]] + tail)
	return result


# Всё состояние боя: переменные скриптов рекурсивно, включая скрытые таймеры.
# Баланс и карта не входят: во время боя они не меняются.
static func snapshot(value: Variant) -> Variant:
	if value is Array:
		return (value as Array).map(func(item: Variant) -> Variant: return snapshot(item))
	if value is Dictionary:
		var copy: Dictionary = {}
		for key: Variant in value:
			copy[key] = snapshot(value[key])
		return copy
	if value is Object:
		var fields: Dictionary = {}
		for property: Dictionary in (value as Object).get_property_list():
			var name: String = property["name"]
			if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not name in ["balance", "map"]:
				fields[name] = snapshot((value as Object).get(name))
		return fields
	return value
