# Состояние героя и врага.
extends RefCounted


class Hero extends RefCounted:
	# Индекс в sim.heroes; 0 — страж.
	var id: int = 0
	var type: String = "guardian"
	# Параметры, как sim.stats, свои у каждого.
	var stats: Dictionary = {}
	var pos: Vector2
	var hp: float
	var max_hp: float
	var alive: bool = true
	var path: Array[Vector2] = []
	var moving: bool = false
	var held_ids: Array[int] = []
	var attack_cd: float = 0.0
	# Перезарядка выстрела: предмет стража или лук стрелка.
	var shot_cd: float = 0.0
	# HP в секунду вне боя.
	var regen: float = 0.0
	# Идёт ли восстановление (для показа).
	var regen_active: bool = false
	# Шагов с последнего полученного удара или начала боя.
	var quiet_ticks: int = 0


class Enemy extends RefCounted:
	var id: int
	var type: String
	var hp: float
	var max_hp: float
	var lane: int = 0
	# Пройдено по своей линии; вне дороги — у ближайшей точки линии.
	var dist: float = 0.0
	var pos: Vector2
	# id героя, который держит; -1 — свободен.
	var held_by: int = -1
	var held: bool:
		get:
			return held_by >= 0
	var was_held: bool = false
	var attack_cd: float = 0.0
	# "road", "hunt", "attack_tower", "taunt", "return".
	var mode: String = "road"
	var path: Array[Vector2] = []
	var target_tower_id: int = -1
	var return_dist: float = 0.0
	var taunt_left: float = 0.0
	var slow_left: float = 0.0
	var slow_factor: float = 1.0
	# Оглушение заставой: сколько ещё стоять и id застав, что уже оглушали.
	var stun_left: float = 0.0
	var stunned_by: Array[int] = []
	var phase: int = 1
	# До следующего удара тарана по воротам.
	var gate_cd: float = 0.0
