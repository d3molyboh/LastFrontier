extends RefCounted


static func xp_to_next(balance: Dictionary, level: int) -> int:
	var data: Dictionary = balance["progression"]
	return data["xp_base"] + data["xp_step"] * (level - 1)


static func apply_xp(balance: Dictionary, level: int, xp: int, gained: int) -> Dictionary:
	xp += gained
	while xp >= xp_to_next(balance, level):
		xp -= xp_to_next(balance, level)
		level += 1
	return {"level": level, "xp": xp}


# Уровень общий: прибавки получает каждый герой.
static func hero_max_hp(balance: Dictionary, level: int, type: String = "guardian") -> int:
	return _hero_data(balance, type)["hp"] + balance["progression"]["hp_per_level"] * (level - 1)


# HP в секунду вне боя.
static func hero_regen(balance: Dictionary, level: int, type: String = "guardian") -> float:
	return _hero_data(balance, type)["regen"] \
		+ balance["progression"]["regen_per_level"] * (level - 1)


# Страж — balance.hero, остальные — balance.heroes[type].
static func _hero_data(balance: Dictionary, type: String) -> Dictionary:
	return balance["hero"] if type == "guardian" else balance["heroes"][type]
