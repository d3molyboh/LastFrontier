extends RefCounted


static func evaluate(gate_hp: int, _hero_alive: bool, spawns_left: int, enemies_left: int) -> String:
	if gate_hp <= 0:
		return "defeat"
	if spawns_left == 0 and enemies_left == 0:
		return "victory"
	return ""


static func awarded_xp(result: String, hero_alive: bool, mission_xp: int) -> int:
	return mission_xp if result == "victory" and hero_alive else 0


static func zero_reason(result: String, hero_alive: bool) -> String:
	if result == "defeat":
		return "defeat"
	if result == "victory" and not hero_alive:
		return "hero_dead"
	return ""
