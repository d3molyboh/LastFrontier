# Заглушка: постройка, стрельба и связь ещё не реализованы.
# sim — battle_sim.gd (без preload, чтобы не было цикла).
extends RefCounted


class Tower extends RefCounted:
	var id: int
	var cell: Vector2i
	var level: int = 1
	var cooldown: float = 0.0


func can_build(_sim: RefCounted, _cell: Vector2i) -> Dictionary:
	return _stub()


func build(_sim: RefCounted, _cell: Vector2i) -> Dictionary:
	return _stub()


func can_upgrade(_sim: RefCounted, _tower_id: int) -> Dictionary:
	return _stub()


func upgrade(_sim: RefCounted, _tower_id: int) -> Dictionary:
	return _stub()


func link(_sim: RefCounted, _tower_id: int) -> Dictionary:
	return _stub()


func unlink(_sim: RefCounted) -> Dictionary:
	return _stub()


func update_link(_sim: RefCounted) -> void:
	pass


func on_hero_order(_sim: RefCounted, _cell: Vector2i) -> void:
	pass


func on_hero_died(_sim: RefCounted) -> void:
	pass


func queue_shots(_sim: RefCounted, _dt: float, _queue: Array[Dictionary]) -> void:
	pass


func _stub() -> Dictionary:
	return {"ok": false, "reason": "no_tower"}
