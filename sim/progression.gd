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


static func hero_max_hp(balance: Dictionary, level: int) -> int:
	return balance["hero"]["hp"] + balance["progression"]["hp_per_level"] * (level - 1)


# HP в секунду вне боя.
static func hero_regen(balance: Dictionary, level: int) -> float:
	return balance["hero"]["regen"] + balance["progression"]["regen_per_level"] * (level - 1)
