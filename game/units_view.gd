# Эффекты и векторные значки интерфейса делают файл длиннее обычного предела.
# gdlint: disable=max-file-lines
# Герои, враги, башни, эффекты, полосы здоровья и знаки атаки.
extends Node2D

const UiTheme = preload("res://game/ui_theme.gd")
const Sprites = preload("res://game/sprites.gd")

const OUTLINE := Color("141218")
const SKIN := Color("d9a57a")
const STEEL := Color("b7bfcc")
const WOOD := Color("7a5433")
const IRON := Color("4b4e5a")
const FIRE := Color("ff9a2e")
const FRAME_COLOR := Color(0.06, 0.05, 0.05, 0.85)
const TRACER_TIME: float = 0.18
const ATTACK_TIME: float = 0.32
const RECOIL_TIME: float = 0.2
const LOB_TIME: float = 0.35
const BLAST_TIME: float = 0.6
const DEBRIS_TIME: float = 1.1
const CORPSE_TIME: float = 0.9
const RING_TIME: float = 0.45
const SPARK_TIME: float = 0.7
# Выпад кольев заставы.
const STAB_TIME: float = 0.2
# Створка открыта, пока отпущенный враг не отошёл дальше (клетки).
const OPEN_REACH: float = 0.75
# Половина ширины створок заставы (клетки) и высота столбов (пиксели).
const BARRIER_HALF: float = 0.45
const BARRIER_HEIGHT: float = 34.0
# Путь (в клетках) на один цикл шага: ноги не скользят.
const STRIDE: Dictionary = {
	"guardian": 1.0, "archer": 0.9, "engineer": 0.85,
	"infantry": 0.7, "runner": 0.85, "knight": 0.75, "sapper": 0.7, "ram": 0.9, "ram2": 0.9,
}
# Высота фигуры в клетках, если в atlas.json её нет.
const HEIGHTS: Dictionary = {
	"guardian": 1.15, "archer": 1.05, "engineer": 1.0,
	"infantry": 0.95, "runner": 0.8, "knight": 1.15, "sapper": 0.95, "ram": 1.3,
}
# Высота клетки-единицы на экране при zoom 1.
const UNIT_PX: float = 56.0
const BAR_WIDTH: Dictionary = {
	"guardian": 40.0, "archer": 34.0, "engineer": 34.0, "knight": 40.0, "ram": 80.0,
}
# Насколько раздвигаются стоящие в одной клетке герои (в клетках).
const HERO_SPREAD: float = 0.68
# Удержанный враг отступает от героя: назад по дороге и вбок (в клетках).
const HELD_BACK: float = 0.55
const HELD_SIDE: Array[float] = [-0.26, 0.52]
const OFFSET_SPEED: float = 2.5
const NAME_SIZE: int = 20
# Цвет кольца, флажка и пути каждого героя.
const HERO_COLORS: Dictionary = {
	"guardian": Color("ffd45a"), "archer": Color("8fe06a"), "engineer": Color("ff9a4a"),
}

# Оттенок значка; действует на _poly, _disc, _limb и _oval.
static var _tint := Color.WHITE

var main: Node
# Герои в словарях — под ключами -1 - id (страж — -1).
var _prev: Dictionary = {}  # id → позиция до последнего шага
var _last_pos: Dictionary = {}
var _cooldowns: Dictionary = {}
var _walked: Dictionary = {}  # id → пройденный путь, клетки
var _stride: Dictionary = {}  # id → путь за последний шаг
var _dirs: Dictionary = {}  # id → направление 0…7
var _offsets: Dictionary = {}  # id → показанное смещение удержанного
var _targets: Dictionary = {}  # id → нужное смещение
var _shown_at: Dictionary = {}  # id → где нарисован последний раз
var _attack: Dictionary = {}
var _flash: Dictionary = {}
var _tower_flash: Dictionary = {}
var _recoil: Dictionary = {}
var _aim: Dictionary = {}  # id башни → точка цели в клетках
var _turret: Dictionary = {}  # id башни → направление 0…15
var _tracers: Array[Dictionary] = []
var _lobs: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _corpses: Array[Dictionary] = []
var _rings: Array[Dictionary] = []  # залп
var _stabs: Array[Dictionary] = []
var _sparks: Dictionary = {}  # id башни → остаток вспышки ремонта
var _clock: float = 0.0
var _sprites: Sprites
# Светящиеся части эффектов: отдельный слой со сложением цветов.
var _glow: Node2D
var _panel := StyleBoxFlat.new()


func setup(p_main: Node) -> void:
	main = p_main
	_sprites = main.field_view.sprites
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_glow = Node2D.new()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_panel.bg_color = Color(0.1, 0.08, 0.07, 0.94)
	_panel.border_color = Color("e0b050")
	_panel.set_border_width_all(2)
	_panel.set_corner_radius_all(10)
	main.sim_event.connect(_on_event)
	main.battle_restarted.connect(reset)


func reset() -> void:
	for store: Dictionary in [_prev, _last_pos, _cooldowns, _walked, _stride, _dirs, _offsets,
			_targets, _shown_at, _attack, _flash, _tower_flash, _recoil, _aim, _turret, _sparks]:
		store.clear()
	for effects: Array[Dictionary] in [_tracers, _lobs, _debris, _corpses, _rings, _stabs]:
		effects.clear()
	queue_redraw()


# Вызывается перед каждым шагом: позиции для интерполяции.
func snapshot() -> void:
	var sim: RefCounted = main.sim
	_prev.clear()
	for hero: RefCounted in sim.heroes:
		_prev[-1 - hero.id] = hero.pos
	for enemy: RefCounted in sim.enemies:
		_prev[enemy.id] = enemy.pos
		_last_pos[enemy.id] = enemy.pos
		_cooldowns[enemy.id] = [enemy.attack_cd, enemy.gate_cd]


# После шага: пройденный путь; замах врага виден по перезарядке удара.
func after_step() -> void:
	for hero: RefCounted in main.sim.heroes:
		_walk(-1 - hero.id, hero.pos)
	for enemy: RefCounted in main.sim.enemies:
		_walk(enemy.id, enemy.pos)
		_last_pos[enemy.id] = enemy.pos
		if not _cooldowns.has(enemy.id):
			continue
		var before: Array = _cooldowns[enemy.id]
		var hits: bool = enemy.held or enemy.mode == "attack_tower" or enemy.mode == "taunt"
		if (hits and enemy.attack_cd > before[0] + 0.01) or enemy.gate_cd > before[1] + 0.01:
			_attack[enemy.id] = ATTACK_TIME


func _walk(id: int, pos: Vector2) -> void:
	var length: float = (pos - (_prev.get(id, pos) as Vector2)).length()
	_stride[id] = length
	_walked[id] = _walked.get(id, 0.0) + length


# Время эффектов стоит, пока стоит бой.
func advance(delta: float) -> void:
	_clock += delta
	for timers: Dictionary in [_attack, _flash, _tower_flash, _recoil, _sparks]:
		for key: Variant in timers.keys():
			timers[key] -= delta
			if timers[key] <= 0.0:
				timers.erase(key)
	for effects: Array[Dictionary] in [_tracers, _lobs, _debris, _corpses, _rings, _stabs]:
		for effect: Dictionary in effects:
			effect["left"] -= delta
	var alive: Callable = func(effect: Dictionary) -> bool: return effect["left"] > 0.0
	_tracers = _tracers.filter(alive)
	_lobs = _lobs.filter(alive)
	_debris = _debris.filter(alive)
	_corpses = _corpses.filter(alive)
	_rings = _rings.filter(alive)
	_stabs = _stabs.filter(alive)
	for id: int in _targets:
		var current: Vector2 = _offsets.get(id, Vector2.ZERO)
		_offsets[id] = current.move_toward(_targets[id], delta * OFFSET_SPEED)


func _process(_delta: float) -> void:
	queue_redraw()
	_glow.queue_redraw()


func _on_event(event: Dictionary) -> void:
	match event["type"]:
		"shot":
			_on_shot(event)
		"hero_shot":
			var id: int = event["hero_id"]
			_tracers.append({"points": [event["from"], event["to"]],
				"kind": "hero" if id == 0 else "arrow", "left": TRACER_TIME, "lift": 30.0})
			if id != 0:
				_attack[-1 - id] = ATTACK_TIME
				_look(-1 - id, event["to"] - event["from"])
		"hero_attack":
			var id: int = event["hero_id"]
			var from: Vector2 = main.sim.heroes[id].pos
			_attack[-1 - id] = ATTACK_TIME
			_look(-1 - id, (_last_pos.get(event["target_id"], from) as Vector2) - from)
		"ability":
			if event["name"] == "volley":
				_rings.append({"pos": event["pos"], "radius": event["radius"], "left": RING_TIME})
				_attack[-1 - event["hero_id"]] = ATTACK_TIME
				_look(-1 - event["hero_id"],
					(event["pos"] as Vector2) - main.sim.heroes[event["hero_id"]].pos)
		"tower_repaired":
			_sparks[event["tower_id"]] = SPARK_TIME
		"enemy_hit":
			_flash[event["id"]] = 0.1
		"enemy_killed":
			var id: int = event["id"]
			var type: String = event["enemy_type"]
			_corpses.append({"pos": _shown_at.get(id, event["pos"]), "kind": type,
				"dir": _dirs.get(id, 0), "left": CORPSE_TIME})
			if type == "ram":
				_debris.append({"pos": event["pos"], "color": WOOD, "left": DEBRIS_TIME})
			for store: Dictionary in [_targets, _offsets, _walked, _stride]:
				store.erase(id)
		"breach":
			_targets.erase(event["id"])
		"hero_hit":
			_flash[-1 - event["hero_id"]] = 0.1
		"tower_hit":
			_tower_flash[event["tower_id"]] = 0.12
		"tower_destroyed":
			var cell: Vector2i = event["cell"]
			_debris.append({"pos": Vector2(cell), "color": WOOD, "left": DEBRIS_TIME})
			_aim.erase(event["tower_id"])
			_turret.erase(event["tower_id"])
		"ram_phase":
			var pos: Vector2 = _last_pos.get(event["id"], Vector2.ZERO)
			_debris.append({"pos": pos, "color": Color("8a3b30"), "left": DEBRIS_TIME})


func _on_shot(event: Dictionary) -> void:
	var id: int = event["tower_id"]
	var from: Vector2 = event["from"]
	var to: Vector2 = event["to"]
	# Застава не стреляет болтом: короткий выпад кольев и вспышка у цели.
	if event["tower_type"] == "barrier":
		for target: int in event["target_ids"]:
			var enemy: RefCounted = main.sim.find_enemy(target)
			_stabs.append({"from": from, "to": enemy.pos if enemy != null else to, "left": STAB_TIME})
		return
	_aim[id] = to
	_recoil[id] = RECOIL_TIME
	var lift: float = _muzzle(main.sim.find_tower(id))
	if event["tower_type"] == "catapult":
		_lobs.append({"from": from, "to": to, "radius": event["radius"], "lift": lift,
			"branch": event["branch"], "left": LOB_TIME + BLAST_TIME})
		return
	var kind: String = "heavy" if event["tower_type"] == "ballista" else "bolt"
	var ids: Array = event["target_ids"]
	var targets: int = 1
	if event["branch"] == "split":
		targets = 2
		for i in range(mini(targets, ids.size())):
			var at: Vector2 = to if i == 0 else _last_pos.get(ids[i], to)
			_tracers.append({"points": [from, at], "kind": kind, "left": TRACER_TIME, "lift": lift})
	if event["pierce"] and ids.size() > targets:
		var second: Vector2 = _last_pos.get(ids[targets], to)
		var points: Array = [from, to, second] \
			if from.distance_to(second) > from.distance_to(to) else [from, second, to]
		_tracers.append({"points": points, "kind": "pierce", "left": TRACER_TIME, "lift": lift})
	elif targets == 1:
		_tracers.append({"points": [from, to], "kind": kind, "left": TRACER_TIME, "lift": lift})


# Лист башни: уровень I–IV или ветка V уровня.
func _tower_key(tower: RefCounted, part: String) -> String:
	var level: String = tower.branch if tower.level >= 5 else str(tower.level)
	return "towers/%s_%s_%s" % [tower.type, level, part]


func _muzzle(tower: RefCounted) -> float:
	if tower == null:
		return 40.0
	return _sprites.entry(_tower_key(tower, "weapon")).get("muzzle_lift", 30.0)


# Повернуть фигуру по вектору в клетках поля.
func _look(id: int, vector: Vector2) -> void:
	_dirs[id] = Sprites.turn(_dirs.get(id, -1), vector, 8)


func _shown(id: int, pos: Vector2) -> Vector2:
	return (_prev.get(id, pos) as Vector2).lerp(pos, main.alpha())


# Куда смотрит враг: по фактическому движению, стоящий — на свою цель.
func _enemy_heading(enemy: RefCounted) -> Vector2:
	var sim: RefCounted = main.sim
	var from: Vector2 = _prev.get(enemy.id, enemy.pos)
	if from.distance_to(enemy.pos) > 0.001:
		return enemy.pos - from
	if enemy.mode == "attack_tower":
		var tower: RefCounted = sim.find_tower(enemy.target_tower_id)
		if tower != null:
			return Vector2(tower.cell) - enemy.pos
	if enemy.mode == "taunt":
		return sim.hero.pos - enemy.pos
	var ahead: Vector2 = sim.map.pos_at(enemy.dist + 0.3, enemy.lane) - enemy.pos
	if ahead.length() < 0.05:
		ahead = enemy.pos - sim.map.pos_at(maxf(0.0, enemy.dist - 0.3), enemy.lane)
	return ahead


func _draw() -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	var items: Array[Dictionary] = main.field_view.depth_props()
	for tower: RefCounted in sim.towers:
		items.append({"depth": float(tower.cell.x + tower.cell.y), "draw": _draw_tower.bind(tower)})
	var bars: Array[Dictionary] = []
	var anchors: Array[Vector2] = []
	for hero: RefCounted in sim.heroes:
		var id: int = -1 - hero.id
		var at: Vector2 = hero_anchor(hero)
		anchors.append(at)
		if hero.alive:
			if hero.moving and not hero.path.is_empty():
				_look(id, hero.path[0] - hero.pos)
			elif not _dirs.has(id):
				_look(id, Vector2(1, 0))
			items.append({"depth": at.x + at.y + 0.01,
				"draw": _draw_unit.bind(hero.type, id, at, hero.moving)})
			bars.append({"pos": at, "kind": hero.type, "share": hero.hp / hero.max_hp,
				"hero": true, "held": false, "mode": ""})
		else:
			items.append({"depth": at.x + at.y - 0.3, "draw": _draw_fallen.bind(hero.type, id, at)})
	_targets.clear()
	for enemy: RefCounted in sim.enemies:
		var pos: Vector2 = _shown(enemy.id, enemy.pos)
		var heading: Vector2
		# Удержанные смещаются к своей стороне, чтобы не слипаться с героем.
		if enemy.held:
			var holder: Vector2 = anchors[enemy.held_by]
			var back: Vector2 = sim.map.pos_at(maxf(0.0, enemy.dist - 0.5), enemy.lane)
			var away: Vector2 = back - enemy.pos
			if enemy.mode != "road":
				away = enemy.pos - holder
			var slot: int = maxi(0, sim.heroes[enemy.held_by].held_ids.find(enemy.id))
			away = away.normalized()
			_targets[enemy.id] = away * HELD_BACK \
				+ Vector2(-away.y, away.x) * HELD_SIDE[slot % HELD_SIDE.size()]
			heading = holder - (pos + _targets[enemy.id])
		else:
			_targets[enemy.id] = Vector2.ZERO
			heading = _enemy_heading(enemy)
		pos += _offsets.get(enemy.id, Vector2.ZERO)
		_shown_at[enemy.id] = pos
		_look(enemy.id, heading)
		var kind: String = "ram2" if enemy.type == "ram" and enemy.phase == 2 else enemy.type
		var moving: bool = not enemy.held and _stride.get(enemy.id, 0.0) > 0.0005
		items.append({"depth": pos.x + pos.y,
			"draw": _draw_unit.bind(kind, enemy.id, pos, moving)})
		bars.append({"pos": pos, "kind": enemy.type, "share": enemy.hp / enemy.max_hp,
			"hero": false, "held": enemy.held, "mode": enemy.mode,
			"slowed": enemy.slow_left > 0.001})
	for corpse: Dictionary in _corpses:
		var at: Vector2 = corpse["pos"]
		items.append({"depth": at.x + at.y - 0.05, "draw": _draw_corpse.bind(corpse)})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["depth"] < b["depth"])
	_draw_zones()
	_draw_ground_marks(bars)
	_draw_selection(anchors)
	for item: Dictionary in items:
		(item["draw"] as Callable).call(self)
		draw_set_transform(Vector2.ZERO)
	# Значки уровня — поверх фигур: соседняя башня их не закрывает.
	var levels_matter: bool = sim.mission["max_level"] > 2
	for tower: RefCounted in sim.towers:
		if levels_matter or tower.level >= 2:
			_draw_level_pips(tower)
	_draw_tracers()
	_draw_lobs()
	_draw_rings()
	_draw_stabs()
	_draw_debris()
	_draw_smoke()
	for bar: Dictionary in bars:
		_draw_bar(bar)
	_draw_stars()
	for tower: RefCounted in sim.towers:
		if tower.hp < tower.max_hp:
			_draw_tower_bar(tower)
	_draw_link_icon()
	_draw_name(anchors)
	main.field_view.draw_lane_names(self)
	_draw_warnings()


# Где стоит фигура героя (в клетках): стоящих вместе раздвигает по экрану.
func hero_anchor(hero: RefCounted) -> Vector2:
	var pos: Vector2 = _shown(-1 - hero.id, hero.pos)
	if not hero.alive or hero.moving:
		return pos
	var group: Array = main.sim.heroes.filter(func(other: RefCounted) -> bool:
		return other.alive and not other.moving and other.pos.distance_to(hero.pos) < 0.35)
	if group.size() < 2:
		return pos
	var place: float = group.find(hero) - (group.size() - 1) * 0.5
	return pos + Vector2(1, -1).normalized() * HERO_SPREAD * place


# Какой кадр показывать: удар, шаг по пройденному пути или покой.
func _frame_of(key: String, kind: String, id: int, moving: bool) -> int:
	if _attack.has(id) and _sprites.frames(key, "attack") > 0:
		# Событие приходит в момент удара: короткий замах, выпад и возврат.
		var t: float = 1.0 - _attack[id] / ATTACK_TIME
		var index: int = 1 if t < 0.15 else 2 if t < 0.6 else 3
		return _sprites.column(key, "attack", index)
	var count: int = _sprites.frames(key, "walk")
	if count > 0 and (moving or not _sprites.entry(key).get("anims", {}).has("idle")):
		var walked: float = _walked.get(id, 0.0) - _stride.get(id, 0.0) * (1.0 - main.alpha())
		return _sprites.column(key, "walk", floori(walked / STRIDE.get(kind, 0.8) * count))
	return _sprites.column(key, "idle")


func _draw_unit(_canvas: CanvasItem, kind: String, id: int, pos: Vector2, moving: bool) -> void:
	var iso: RefCounted = main.iso
	var key: String = "units/" + kind
	var feet: Vector2 = iso.to_screen(pos)
	var tint := Color.WHITE
	if id > 0:
		var enemy: RefCounted = main.sim.find_enemy(id)
		if enemy != null and enemy.slow_left > 0.001:
			tint = Color(0.68, 0.86, 1.25)
	if _flash.has(id):
		tint *= Color(1.6, 1.45, 1.3)
	var row: int = _dirs.get(id, 0)
	var col: int = _frame_of(key, kind, id, moving)
	# Нет анимации удара (таран): выпад всей фигуры.
	if _attack.has(id) and _sprites.frames(key, "attack") == 0:
		var forward: Vector2 = Vector2.from_angle(row * TAU / 8.0)
		var push: float = sin(_attack[id] / ATTACK_TIME * PI) * 0.22
		feet = iso.to_screen(pos + forward * push)
	_sprites.draw(self, key, feet, iso.zoom, row, col, tint)


func _draw_fallen(_canvas: CanvasItem, kind: String, id: int, pos: Vector2) -> void:
	var key: String = "units/" + kind
	_sprites.draw(self, key, main.iso.to_screen(pos), main.iso.zoom, _dirs.get(id, 0),
		_sprites.column(key, "dead"), Color(0.85, 0.85, 0.9))


# Гибель врага: фигура заваливается и тает, поднимается облачко.
func _draw_corpse(_canvas: CanvasItem, corpse: Dictionary) -> void:
	var iso: RefCounted = main.iso
	var t: float = 1.0 - corpse["left"] / CORPSE_TIME
	var feet: Vector2 = iso.to_screen(corpse["pos"])
	var kind: String = corpse["kind"]
	var row: int = corpse["dir"]
	var key: String = "units/" + ("ram2" if kind == "ram" else kind)
	# Падает назад по экрану: от той стороны, куда смотрел.
	var side: float = 1.0 if row in [2, 3, 4, 5] else -1.0
	var fall: float = 0.0 if kind == "ram" else side * 1.35 * minf(1.0, t * 2.2)
	var alpha: float = clampf((1.0 - t) * 1.8, 0.0, 1.0)
	draw_set_transform(feet, fall)
	_sprites.draw(self, key, Vector2.ZERO, iso.zoom, row, _sprites.column(key, "idle"),
		Color(0.8, 0.75, 0.75, alpha))
	draw_set_transform(Vector2.ZERO)
	for i in range(6):
		var spread: Vector2 = Vector2.from_angle(i * 1.05) * Vector2(1.0, 0.45)
		var at: Vector2 = feet + (spread * (8.0 + 22.0 * t) + Vector2(0.0, -6.0 - 10.0 * t)) * iso.zoom
		_sprites.blob(self, at, Vector2.ONE * (7.0 + 9.0 * t) * iso.zoom,
			Color(0.82, 0.76, 0.66, 0.7 * (1.0 - t)))


func _draw_tower(_canvas: CanvasItem, tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var cell := Vector2(tower.cell)
	var base: Vector2 = iso.to_screen(cell)
	if _on_road(tower):
		_draw_barrier(tower)
		return
	if not _aim.has(tower.id):
		# До первого выстрела башня смотрит на дорогу.
		var near: Dictionary = main.sim.map.nearest_on_lane(cell, 0)
		_aim[tower.id] = main.sim.map.pos_at(near["dist"], 0)
	var aim: Vector2 = _aim[tower.id] - cell
	_turret[tower.id] = Sprites.turn(_turret.get(tower.id, -1), aim, 16)
	var tint: Color = Color(1.6, 0.85, 0.75) if _tower_flash.has(tower.id) else Color.WHITE
	var weapon: String = _tower_key(tower, "weapon")
	var firing: bool = _recoil.get(tower.id, 0.0) > RECOIL_TIME * 0.25
	_sprites.draw(self, _tower_key(tower, "base"), base, iso.zoom, 0, 0, tint)
	_sprites.draw(self, weapon, base, iso.zoom, _turret[tower.id],
		_sprites.column(weapon, "attack" if firing else "aim"), tint)


func _on_road(tower: RefCounted) -> bool:
	return main.sim.tower_system.on_road(main.sim, tower.type)


# Направление дороги у клетки заставы: по входящему отрезку первой линии через неё.
func _road_dir(cell: Vector2i) -> Vector2:
	var map: RefCounted = main.sim.map
	for lane in range(map.lane_count()):
		var at: float = map.cell_dist(cell, lane)
		if at >= 0.0:
			return (map.pos_at(at, lane) - map.pos_at(at - 0.3, lane)).normalized()
	return Vector2.RIGHT


# Рядом проходит враг, которого эта застава уже отпустила.
func _barrier_open(tower: RefCounted) -> bool:
	return main.sim.enemies.any(func(enemy: RefCounted) -> bool:
		return tower.id in enemy.stunned_by and enemy.stun_left <= 0.0 and not enemy.held \
			and enemy.pos.distance_to(Vector2(tower.cell)) <= OPEN_REACH)


# Один спрайт towers/barrier_<уровень>_<x|y>; без него — фигура кодом.
func _draw_barrier(tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var cell := Vector2(tower.cell)
	var base: Vector2 = iso.to_screen(cell)
	var dir: Vector2 = _road_dir(tower.cell)
	var along_x: bool = absf(dir.x) >= absf(dir.y)
	var key: String = "towers/barrier_%d_%s" % [tower.level, "x" if along_x else "y"]
	var open: bool = _barrier_open(tower)
	var tint: Color = Color(1.6, 0.85, 0.75) if _tower_flash.has(tower.id) else Color.WHITE
	if _sprites.draw(self, key, base, iso.zoom, 0,
			_sprites.column(key, "open" if open else "closed"), tint):
		return
	var across: Vector2 = Vector2(0, 1) if along_x else Vector2(1, 0)
	draw_set_transform(base, 0.0, Vector2.ONE * iso.zoom)
	_tint = tint
	_barrier(self, tower.level, (iso.to_screen(cell + across * BARRIER_HALF) - base) / iso.zoom,
		(iso.to_screen(cell + dir * BARRIER_HALF) - base) / iso.zoom, open)
	_tint = Color.WHITE


# Над оглушённым врагом кружатся три звёздочки.
func _draw_stars() -> void:
	var iso: RefCounted = main.iso
	for enemy: RefCounted in main.sim.enemies:
		if enemy.stun_left <= 0.0:
			continue
		var height: float = HEIGHTS.get(enemy.type, 1.0) * UNIT_PX + 28.0
		var head: Vector2 = iso.to_screen(enemy_anchor(enemy), height)
		for i in range(3):
			var angle: float = _clock * 5.0 + i * TAU / 3.0
			var at: Vector2 = head + Vector2(cos(angle) * 14.0, sin(angle) * 6.0) * iso.zoom
			var points := PackedVector2Array()
			for k in range(10):
				var r: float = (5.5 if k % 2 == 0 else 2.4) * iso.zoom
				points.append(at + Vector2.from_angle(k * TAU / 10.0 - PI * 0.5) * r)
			draw_colored_polygon(points, Color("ffe36a"))
			points.append(points[0])
			draw_polyline(points, OUTLINE, 1.2, true)


# Удар заставы: колья выскакивают к цели и тут же уходят назад.
func _draw_stabs() -> void:
	var iso: RefCounted = main.iso
	for stab: Dictionary in _stabs:
		var share: float = stab["left"] / STAB_TIME
		var from: Vector2 = iso.to_screen(stab["from"], 18.0)
		var to: Vector2 = iso.to_screen(stab["to"], 24.0)
		var dir: Vector2 = from.direction_to(to)
		var side: Vector2 = dir.orthogonal() * 8.0 * iso.zoom
		var tip: Vector2 = from.lerp(to, sin(share * PI) * 0.75)
		for i: int in [-1, 0, 1]:
			var start: Vector2 = from + side * i
			var end: Vector2 = tip + side * i * 0.5
			draw_line(start, end, OUTLINE, 5.0 * iso.zoom, true)
			draw_line(start, end, Color("c99a64"), 2.5 * iso.zoom, true)
			draw_line(end - dir * 6.0 * iso.zoom, end, Color("dfe4ea"), 2.5 * iso.zoom, true)
		_sprites.blob(self, to, Vector2.ONE * 14.0 * iso.zoom, Color(1.0, 0.93, 0.65, share))


# Уровень: табличка с ромбиками у подножия.
func _draw_level_pips(tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var at: Vector2 = iso.to_screen(Vector2(tower.cell)) + Vector2(0.0, 15.0) * iso.zoom
	var step: float = 7.5 * iso.zoom
	var width: float = step * tower.level + 6.0 * iso.zoom
	var rect := Rect2(at - Vector2(width * 0.5, 5.5 * iso.zoom), Vector2(width, 11.0 * iso.zoom))
	draw_rect(rect, FRAME_COLOR)
	draw_rect(rect, Color(UiTheme.GOLD, 0.55), false, 1.0)
	var color: Color = Color("ffd978") if tower.level >= 5 else Color("e8dcc0")
	for i in range(tower.level):
		var c := Vector2(rect.position.x + 3.0 * iso.zoom + step * (i + 0.5), at.y)
		var r: float = 3.4 * iso.zoom
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0),
			c + Vector2(0, r), c + Vector2(-r, 0)]), color)


# Полуоси эллипса, в который проецируется круг на земле радиусом radius клеток.
func _ground(radius: float) -> Vector2:
	return Vector2(65.0, 32.5) * radius * main.iso.zoom


func _draw_zones() -> void:
	for zone: Dictionary in main.sim.zones:
		var at: Vector2 = main.iso.to_screen(zone["pos"])
		var size: Vector2 = _ground(zone["radius"])
		_sprites.blob(self, at, size * 1.25, Color(0.1, 0.05, 0.02, 0.85))
		_sprites.blob(self, at, size * 0.8, Color(0.06, 0.03, 0.01, 0.7))


# Следы на земле под фигурами: иней замедления.
func _draw_ground_marks(bars: Array[Dictionary]) -> void:
	for bar: Dictionary in bars:
		if bar.get("slowed", false):
			var at: Vector2 = main.iso.to_screen(bar["pos"])
			_sprites.blob(self, at, _ground(0.55), Color(0.72, 0.9, 1.0, 0.75))


static func hero_color(type: String) -> Color:
	return HERO_COLORS.get(type, HERO_COLORS["guardian"])


# Флажок на клетке назначения.
static func draw_flag(c: CanvasItem, at: Vector2, color: Color) -> void:
	c.draw_set_transform(at, 0.0, Vector2(1.0, 0.5))
	c.draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 32, OUTLINE, 6.0, true)
	c.draw_arc(Vector2.ZERO, 15.0, 0.0, TAU, 32, color, 3.0, true)
	c.draw_set_transform(Vector2.ZERO)
	var top: Vector2 = at + Vector2(0.0, -38.0)
	c.draw_line(at, top, OUTLINE, 6.0, true)
	c.draw_line(at, top, Color("e9e2cc"), 2.5, true)
	var cloth := PackedVector2Array([top, top + Vector2(24.0, 7.0), top + Vector2(0.0, 16.0)])
	c.draw_colored_polygon(cloth, color)
	cloth.append(cloth[0])
	c.draw_polyline(cloth, OUTLINE, 2.0, true)


# Пути идущих героев с флажками и кольцо под активным.
func _draw_selection(anchors: Array[Vector2]) -> void:
	var sim: RefCounted = main.sim
	if sim.phase == "finished":
		return
	var iso: RefCounted = main.iso
	var selected: int = main.ui_state["selected_hero_id"]
	for hero: RefCounted in sim.heroes:
		if not hero.alive or not hero.moving or hero.path.is_empty():
			continue
		var color: Color = hero_color(hero.type)
		var alpha: float = 0.95 if hero.id == selected else 0.6
		var from: Vector2 = iso.to_screen(anchors[hero.id])
		for point: Vector2 in hero.path:
			var to: Vector2 = iso.to_screen(point)
			draw_dashed_line(from, to, Color(OUTLINE, alpha * 0.8), 6.0, 10.0)
			draw_dashed_line(from, to, Color(color, alpha), 3.0, 10.0)
			from = to
		draw_flag(self, from, color)
	var active: RefCounted = sim.heroes[selected]
	if not active.alive:
		return
	var light: Color = hero_color(active.type)
	var pulse: float = 0.06 * sin(_clock * 8.0) if main.ui_state["armed"] else 0.0
	var ring: PackedVector2Array = iso.ring(anchors[selected], 0.42 + pulse, 32)
	_sprites.blob(self, iso.to_screen(anchors[selected]), _ground(0.6), Color(light, 0.35))
	draw_polyline(ring, Color(0.08, 0.05, 0.02, 0.6), 6.0, true)
	draw_polyline(ring, light, 3.0, true)


# Имя активного героя под фигурой.
func _draw_name(anchors: Array[Vector2]) -> void:
	var hero: RefCounted = main.sim.heroes[main.ui_state["selected_hero_id"]]
	if not hero.alive or main.sim.phase == "finished":
		return
	var text: String = main.balance["heroes"][hero.type]["name"]
	var font: Font = UiTheme.FONT_BOLD
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
	var at: Vector2 = main.iso.to_screen(anchors[hero.id]) \
		+ Vector2(-width * 0.5, 24.0 * main.iso.zoom + 8.0)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, 8, OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, hero_color(hero.type))


# Где нарисован враг (в клетках): с учётом смещения удержанных.
func enemy_anchor(enemy: RefCounted) -> Vector2:
	return _shown_at.get(enemy.id, enemy.pos)


func _draw_tracers() -> void:
	var iso: RefCounted = main.iso
	for tracer: Dictionary in _tracers:
		var points: Array = tracer["points"]
		var line := PackedVector2Array([iso.to_screen(points[0], tracer["lift"])])
		for i in range(1, points.size()):
			line.append(iso.to_screen(points[i], 26.0))
		# Болт летит вдоль линии: первые две трети жизни следа.
		var t: float = clampf((1.0 - tracer["left"] / TRACER_TIME) * 1.5, 0.0, 1.0)
		var total: float = 0.0
		for i in range(1, line.size()):
			total += line[i - 1].distance_to(line[i])
		var head: Vector2 = line[0]
		var dir := Vector2.RIGHT
		var rest: float = total * t
		for i in range(1, line.size()):
			var part: float = line[i - 1].distance_to(line[i])
			dir = line[i - 1].direction_to(line[i])
			head = line[i - 1].move_toward(line[i], rest)
			rest -= part
			if rest <= 0.0:
				break
		var heavy: bool = tracer["kind"] == "heavy" or tracer["kind"] == "pierce"
		var size: float = (1.6 if heavy else 1.0) * iso.zoom
		var tail: Vector2 = head - dir * minf(44.0 * size, head.distance_to(line[0]))
		var pale := Color(0.95, 0.93, 0.85, 0.0)
		draw_polyline_colors(PackedVector2Array([tail, head]),
			PackedColorArray([pale, Color(pale, 0.7)]), 2.5 * size, true)
		var back: Vector2 = head - dir * 14.0 * size
		draw_line(back, head, Color("3a2718"), 3.0 * size, true)
		draw_line(back, head, Color("c99a64"), 1.5 * size, true)
		var side: Vector2 = dir.orthogonal() * 3.0 * size
		draw_colored_polygon(PackedVector2Array([head + dir * 6.0 * size, head + side,
			head - side]), Color("dfe4ea"))
		for sign_value: float in [-1.0, 1.0]:
			draw_line(back, back - dir * 4.0 * size + side * sign_value, Color("e9e2cc"),
				1.5 * size, true)


# Где снаряд катапульты: по дуге от орудия к цели.
func _lob_point(lob: Dictionary, t: float) -> Vector2:
	var ground: Vector2 = (lob["from"] as Vector2).lerp(lob["to"], t)
	return main.iso.to_screen(ground, float(lob["lift"]) * (1.0 - t) + sin(t * PI) * 80.0)


func _draw_lobs() -> void:
	var iso: RefCounted = main.iso
	for lob: Dictionary in _lobs:
		if lob["left"] <= BLAST_TIME:
			continue
		var t: float = 1.0 - (lob["left"] - BLAST_TIME) / LOB_TIME
		var at: Vector2 = _lob_point(lob, t)
		var size: float = (8.0 if lob["branch"] == "blast" else 6.0) * iso.zoom
		var ground: Vector2 = (lob["from"] as Vector2).lerp(lob["to"], t)
		_sprites.blob(self, iso.to_screen(ground), Vector2(9.0, 4.5) * iso.zoom,
			Color(0, 0, 0, 0.45))
		var dark: bool = lob["branch"] == "tar"
		draw_circle(at, size, Color("1b1618") if dark else Color("6a2a14"), true, -1.0, true)
		draw_circle(at - Vector2(1, 1) * size * 0.2, size * 0.6,
			Color("4a3a32") if dark else Color("ffb245"), true, -1.0, true)


# Дым взрывов и дымовой завесы.
func _draw_smoke() -> void:
	var iso: RefCounted = main.iso
	for lob: Dictionary in _lobs:
		if lob["left"] > BLAST_TIME:
			continue
		var t: float = 1.0 - lob["left"] / BLAST_TIME
		var size: Vector2 = _ground(lob["radius"])
		var at: Vector2 = iso.to_screen(lob["to"])
		for i in range(8):
			var spread: Vector2 = Vector2.from_angle(i * TAU / 8.0 + 0.4) * size
			var spot: Vector2 = at + spread * (0.25 + 0.45 * t) \
				+ Vector2(0.0, -10.0 - 22.0 * t) * iso.zoom
			_sprites.blob(self, spot, Vector2.ONE * (10.0 + 12.0 * t + i % 3 * 3.0) * iso.zoom,
				Color(0.33, 0.29, 0.27, 0.75 * (1.0 - t)))
	for zone: Dictionary in main.sim.zones:
		var base: Vector2 = iso.to_screen(zone["pos"])
		for i in range(5):
			var phase: float = fmod(_clock * 0.55 + i * 0.2, 1.0)
			var spot: Vector2 = base + Vector2(sin(i * 2.4) * 30.0, -12.0 - phase * 48.0) * iso.zoom
			_sprites.blob(self, spot, Vector2.ONE * (8.0 + 12.0 * phase) * iso.zoom,
				Color(0.14, 0.12, 0.12, 0.55 * (1.0 - phase)))
	var guard: RefCounted = main.sim.hero
	if guard.alive and _ability_on("smoke"):
		var center: Vector2 = iso.to_screen(hero_anchor(guard), 26.0)
		for i in range(12):
			var angle: float = TAU * i / 12.0 + _clock * (0.9 if i % 2 else -0.7)
			var spot: Vector2 = center + Vector2(cos(angle) * 27.0,
				sin(angle) * 15.0 + (i % 3 - 1) * 14.0) * iso.zoom
			_sprites.blob(self, spot, Vector2.ONE * 19.0 * iso.zoom,
				Color(0.75, 0.76, 0.8, 0.6))


# Залп: тень области и падающие стрелы.
func _draw_rings() -> void:
	var iso: RefCounted = main.iso
	for effect: Dictionary in _rings:
		var share: float = effect["left"] / RING_TIME
		var center: Vector2 = effect["pos"]
		var radius: float = effect["radius"]
		draw_polyline(iso.ring(center, radius, 40), Color(1.0, 0.9, 0.65, 0.6 * share), 2.0, true)
		for i in range(14):
			var offset: Vector2 = Vector2.from_angle(i * 2.4) * radius * (0.15 + 0.06 * i)
			var drop: float = clampf(share * 1.8 - (i % 5) * 0.16, 0.0, 1.0)
			var tip: Vector2 = iso.to_screen(center + offset, 130.0 * drop)
			var tail: Vector2 = tip + Vector2(-7.0, -24.0) * iso.zoom
			draw_line(tail, tip, Color("3a2718"), 2.5 * iso.zoom, true)
			draw_line(tail, tip, Color("c99a64"), 1.0 * iso.zoom, true)
			draw_line(tail, tail + Vector2(3.0, -3.0) * iso.zoom, Color("e9e2cc"), 1.5, true)
			draw_line(tip - Vector2(1.5, 5.0) * iso.zoom, tip, Color("dfe4ea"), 2.5, true)


# Обломки башни или обшивки тарана и пыль.
func _draw_debris() -> void:
	var iso: RefCounted = main.iso
	for effect: Dictionary in _debris:
		var t: float = 1.0 - effect["left"] / DEBRIS_TIME
		var base: Vector2 = iso.to_screen(effect["pos"])
		var fade: float = clampf((1.0 - t) * 2.0, 0.0, 1.0)
		for i in range(9):
			var spot: Vector2 = base + Vector2(sin(i * 2.4) * 30.0 * (0.4 + t),
				-12.0 - (i % 4) * 7.0 - 30.0 * t) * iso.zoom
			_sprites.blob(self, spot, Vector2.ONE * (11.0 + 14.0 * t) * iso.zoom,
				Color(0.4, 0.36, 0.32, 0.6 * (1.0 - t)))
		for i in range(14):
			var angle: float = TAU * i / 14.0
			var hop: float = sin(minf(1.0, t * 1.6) * PI) * (18.0 + 8.0 * (i % 4))
			var fall: float = -34.0 * maxf(0.0, 1.0 - t * 2.5) - hop
			var at: Vector2 = base + Vector2(cos(angle) * 48.0 * minf(1.0, t * 1.6),
				sin(angle) * 22.0 * minf(1.0, t * 1.6) + fall) * iso.zoom
			var color: Color = effect["color"] if i % 3 else Color("8a93a3")
			var half: Vector2 = Vector2.from_angle(angle + minf(1.0, t * 1.6) * 7.0) * iso.zoom
			var long: float = 7.0 if i % 3 else 3.5
			draw_line(at - half * long, at + half * long, Color(color.darkened(0.25), fade),
				5.0 * iso.zoom)
			draw_line(at - half * long, at + half * long - Vector2(0, 1), Color(color, fade),
				2.5 * iso.zoom)


# Всё, что светится: огонь, вспышки, искры, щит, нить связи.
func _draw_glow() -> void:
	if main == null or main.sim == null:
		return
	_glow_link()
	_glow_zones()
	_glow_lobs()
	_glow_repairs()
	_glow_heroes()
	var iso: RefCounted = main.iso
	for tracer: Dictionary in _tracers:
		if tracer["kind"] != "pierce" and tracer["kind"] != "hero":
			continue
		var share: float = tracer["left"] / TRACER_TIME
		var points: Array = tracer["points"]
		var from: Vector2 = iso.to_screen(points[0], tracer["lift"])
		for i in range(1, points.size()):
			var to: Vector2 = iso.to_screen(points[i], 26.0)
			_glow.draw_polyline_colors(PackedVector2Array([from, to]), PackedColorArray([
				Color(0.3, 0.6, 1.0, 0.0), Color(0.45, 0.75, 1.0, 0.7 * share)]),
				4.0 * iso.zoom, true)
			_sprites.blob(_glow, to, Vector2.ONE * 9.0 * iso.zoom, Color(0.4, 0.7, 1.0, share))
			from = to


func _glow_heroes() -> void:
	var iso: RefCounted = main.iso
	var guard: RefCounted = main.sim.hero
	if guard.alive and _ability_on("shield"):
		var center: Vector2 = iso.to_screen(hero_anchor(guard), 30.0)
		var pulse: float = 1.0 + 0.04 * sin(_clock * 7.0)
		var size: Vector2 = Vector2(38.0, 44.0) * iso.zoom * pulse
		_glow.draw_texture_rect(_sprites.halo, Rect2(center - size, size * 2.0), false,
			Color(0.3, 0.6, 1.0, 0.85))
	# Снежинки над замедленными.
	for enemy: RefCounted in main.sim.enemies:
		if enemy.slow_left <= 0.001 or not _shown_at.has(enemy.id):
			continue
		var base: Vector2 = iso.to_screen(_shown_at[enemy.id])
		for i in range(5):
			var phase: float = fmod(_clock * 0.9 + i * 0.2, 1.0)
			var spot: Vector2 = base + Vector2(sin(i * 2.4) * 17.0, -42.0 + phase * 38.0) * iso.zoom
			_sprites.blob(_glow, spot, Vector2.ONE * 3.5 * iso.zoom,
				Color(0.75, 0.9, 1.0, 1.0 - phase))


func _glow_link() -> void:
	var tower: RefCounted = _linked_tower()
	var guard: RefCounted = main.sim.hero
	if tower == null or not guard.alive:
		return
	var iso: RefCounted = main.iso
	var from: Vector2 = iso.to_screen(hero_anchor(guard), 30.0)
	var to: Vector2 = iso.to_screen(Vector2(tower.cell), _muzzle(tower) * 0.7)
	var sag: Vector2 = (from + to) * 0.5 + Vector2(0.0, 22.0 * iso.zoom)
	var curve := PackedVector2Array()
	for i in range(21):
		var t: float = i / 20.0
		curve.append(from.lerp(sag, t).lerp(sag.lerp(to, t), t))
	if not main.sim.link_active:
		for i in range(0, 20, 2):
			_glow.draw_line(curve[i], curve[i + 1], Color(0.3, 0.45, 0.65, 0.6), 1.5, true)
		return
	_glow.draw_polyline(curve, Color(0.12, 0.3, 0.7, 0.3), 4.0 * iso.zoom, true)
	_glow.draw_polyline(curve, Color(0.25, 0.5, 0.85, 0.7), 1.2 * iso.zoom, true)
	for i in range(4):
		var t: float = fmod(_clock * 0.7 + i * 0.25, 1.0)
		var at: Vector2 = from.lerp(sag, t).lerp(sag.lerp(to, t), t)
		_sprites.blob(_glow, at, Vector2.ONE * 4.0 * iso.zoom, Color(0.4, 0.7, 1.0, 0.8))


func _glow_zones() -> void:
	var iso: RefCounted = main.iso
	for zone: Dictionary in main.sim.zones:
		var center: Vector2 = zone["pos"]
		var radius: float = zone["radius"]
		_sprites.blob(_glow, iso.to_screen(center), _ground(radius), Color(0.55, 0.2, 0.02, 0.6))
		for i in range(11):
			var offset: Vector2 = Vector2.from_angle(i * 2.4) * radius * (0.1 + 0.075 * i)
			var base: Vector2 = iso.to_screen(center + offset)
			for k in range(3):
				var phase: float = fmod(_clock * 1.7 + i * 0.37 + k / 3.0, 1.0)
				var at: Vector2 = base + Vector2(sin(phase * 5.0 + i) * 3.0,
					-phase * 20.0) * iso.zoom
				var size: float = (8.0 - 5.0 * phase) * iso.zoom
				_sprites.blob(_glow, at, Vector2(size, size * 1.4),
					Color(1.0, 0.65 - 0.45 * phase, 0.1, 1.0 - phase))


func _glow_lobs() -> void:
	var iso: RefCounted = main.iso
	for lob: Dictionary in _lobs:
		if lob["left"] > BLAST_TIME:
			var t: float = 1.0 - (lob["left"] - BLAST_TIME) / LOB_TIME
			var tar: bool = lob["branch"] == "tar"
			var color := Color(0.6, 0.25, 0.05) if tar else Color(1.0, 0.5, 0.1)
			for i in range(5, -1, -1):
				var at: Vector2 = _lob_point(lob, maxf(0.0, t - i * 0.045))
				_sprites.blob(_glow, at, Vector2.ONE * (17.0 - i * 2.2) * iso.zoom,
					Color(color, 0.75 - i * 0.11))
		elif lob["left"] > BLAST_TIME * 0.5:
			var share: float = (lob["left"] - BLAST_TIME * 0.5) / (BLAST_TIME * 0.5)
			var size: Vector2 = _ground(lob["radius"]) * (1.2 - share * 0.4)
			var at: Vector2 = iso.to_screen(lob["to"])
			_sprites.blob(_glow, at, size, Color(1.0, 0.5, 0.1, share))
			_sprites.blob(_glow, at + Vector2(0.0, -10.0) * iso.zoom, size * 0.5,
				Color(1.0, 0.9, 0.55, share))


# Искры у башни, которую чинят.
func _glow_repairs() -> void:
	var iso: RefCounted = main.iso
	for tower: RefCounted in main.sim.towers:
		if not tower.repairing and not _sparks.has(tower.id):
			continue
		var at: Vector2 = iso.to_screen(Vector2(tower.cell), 34.0)
		var burst: bool = _sparks.has(tower.id)
		for i in range(11 if burst else 6):
			var phase: float = fmod(_clock * 1.6 + i * 0.137, 1.0)
			var spot: Vector2 = at + Vector2(sin(i * 2.4) * 24.0, 16.0 - phase * 42.0) * iso.zoom
			var size: float = (5.0 if burst else 4.0) * (1.0 - phase * 0.7) * iso.zoom
			_sprites.blob(_glow, spot, Vector2.ONE * size, Color(1.0, 0.85, 0.4, 1.0))
			_glow.draw_line(spot, spot + Vector2(0.0, 6.0) * iso.zoom,
				Color(1.0, 0.7, 0.25, 0.7 * (1.0 - phase)), 1.2, true)


func _ability_on(name: String) -> bool:
	var state: Dictionary = main.sim.abilities.get(name, {})
	return state.get("left", 0.0) > 0.0


func _draw_health(at: Vector2, width: float, thick: float, share: float, color: Color) -> void:
	var rect := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, thick))
	draw_rect(rect.grow(1.0), FRAME_COLOR)
	var fill := Vector2(width * clampf(share, 0.0, 1.0), thick)
	draw_rect(Rect2(rect.position, fill), color)
	draw_rect(Rect2(rect.position, Vector2(fill.x, thick * 0.4)), color.lightened(0.3))


# Высота значков над ногами, пиксели игры при zoom 1.
func _head(kind: String) -> float:
	var height: float = _sprites.entry("units/" + kind).get("height", HEIGHTS[kind])
	return height * UNIT_PX + 12.0


func _draw_bar(bar: Dictionary) -> void:
	var iso: RefCounted = main.iso
	var kind: String = bar["kind"]
	var at: Vector2 = iso.to_screen(bar["pos"], _head(kind))
	var width: float = BAR_WIDTH.get(kind, 30.0) * iso.zoom
	var thick: float = (7.0 if kind == "ram" else 4.5) * iso.zoom
	var color: Color = Color("5fb4ff") if bar["hero"] else Color("d9503f")
	_draw_health(at, width, thick, bar["share"], color)
	if kind == "ram":
		# Отметка половины: там ломается обшивка.
		draw_line(at + Vector2(0, -1), at + Vector2(0, thick + 1), Color.WHITE, 2.0)
	var c: Vector2 = at + Vector2(0, -10)
	if bar["held"]:
		# Скрещённые мечи: враг удержан.
		draw_circle(c, 7.0, FRAME_COLOR)
		for dx: float in [-4.0, 4.0]:
			draw_line(c + Vector2(dx, -4), c + Vector2(-dx, 4), Color("ffd66b"), 1.5, true)
	elif bar["mode"] == "hunt" or bar["mode"] == "attack_tower":
		# Кирка: враг идёт на башню.
		draw_circle(c, 9.0, Color("c97a2a"))
		draw_line(c + Vector2(-3, 5), c + Vector2(2, -2), OUTLINE, 2.5, true)
		draw_arc(c + Vector2(-1, 1), 6.0, -PI * 0.75, PI * 0.25, 12, OUTLINE, 2.5, true)
	elif bar["mode"] == "taunt":
		# Восклицательный знак: враг отвечает на «Вызов».
		draw_circle(c, 9.0, Color("d9503f"))
		draw_line(c + Vector2(0, -5), c + Vector2(0, 1), Color.WHITE, 3.0)
		draw_circle(c + Vector2(0, 5), 1.7, Color.WHITE)


# Высота верха башни над землёй.
func _tower_top(tower: RefCounted) -> float:
	if _on_road(tower):
		return BARRIER_HEIGHT + 18.0
	return _muzzle(tower) + 32.0


func _draw_tower_bar(tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var share: float = clampf(tower.hp / tower.max_hp, 0.0, 1.0)
	var color: Color = UiTheme.GOOD if share > 0.5 else UiTheme.GOLD if share > 0.25 \
		else UiTheme.DANGER
	_draw_health(iso.to_screen(Vector2(tower.cell), _tower_top(tower)), 46.0 * iso.zoom,
		5.0 * iso.zoom, share, color)


func _linked_tower() -> RefCounted:
	return main.sim.find_tower(main.sim.link_target_id)


# Звено над связанной башней.
func _draw_link_icon() -> void:
	var tower: RefCounted = _linked_tower()
	if tower == null:
		return
	var height: float = _tower_top(tower) + (18.0 if tower.hp < tower.max_hp else 2.0)
	var at: Vector2 = main.iso.to_screen(Vector2(tower.cell), height)
	var color: Color = Color("9fe4ff") if main.sim.link_active else Color("8d93a3")
	draw_circle(at, 12.0, FRAME_COLOR)
	draw_arc(at + Vector2(-3, 2), 4.5, 0.0, TAU, 16, color, 2.2, true)
	draw_arc(at + Vector2(3, -2), 4.5, 0.0, TAU, 16, color, 2.2, true)


# Где на экране стоит знак атаки линии: снаружи входа, на экране и не под панелями.
func warning_rect(lane: int, types: int) -> Rect2:
	var iso: RefCounted = main.iso
	var size := Vector2(maxf(148.0, 16.0 + types * 38.0), 82.0)
	var start: Vector2 = main.sim.map.pos_at(0.0, lane)
	var center: Vector2 = iso.to_screen(start) + Vector2(128.0, 32.0) * iso.zoom
	var view: Vector2 = get_viewport_rect().size
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var low := Vector2(margins["left"], margins["top"])
	var high := Vector2(view.x - margins["right"], view.y - margins["bottom"])
	var rect := Rect2((center - size * 0.5).clamp(low, high - size), size)
	for panel: Control in [main.hud.wave_panel, main.hud.controls, main.hud.top_panel,
			main.hero_bar.column]:
		if not panel.is_visible_in_tree():
			continue
		var busy: Rect2 = panel.get_global_rect().grow(6.0)
		if not rect.intersects(busy):
			continue
		# Отодвигается вбок или по высоте — куда ближе.
		var side: float = busy.position.x - size.x if busy.get_center().x > view.x * 0.5 \
			else busy.end.x
		var level: float = busy.position.y - size.y if busy.get_center().y > view.y * 0.5 \
			else busy.end.y
		if absf(side - rect.position.x) <= absf(level - rect.position.y):
			rect.position.x = side
		else:
			rect.position.y = level
	# Отодвинутый знак не ложится на свою стрелку у входа.
	var entrance: Vector2 = iso.to_screen(start)
	if rect.grow(20.0).has_point(entrance):
		rect.position.x = maxf(low.x, entrance.x - size.x - 34.0)
	return rect


func _draw_warnings() -> void:
	var sim: RefCounted = main.sim
	if sim.map.lane_count() < 2 or sim.phase == "finished":
		return
	var iso: RefCounted = main.iso
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.007)
	var font: Font = ThemeDB.fallback_font
	for warning: Dictionary in sim.lane_warnings():
		var lane: int = warning["lane"]
		var types: Array = warning["types"]
		var rect: Rect2 = warning_rect(lane, types.size())
		draw_set_transform(Vector2.ZERO)
		_sprites.blob(self, rect.get_center(), rect.size * (0.8 + pulse * 0.1),
			Color(1.0, 0.65, 0.2, 0.35 + 0.3 * pulse))
		draw_style_box(_panel, rect)
		var step: float = rect.size.x / types.size()
		for i in range(types.size()):
			var icon: Texture2D = _sprites.icon(types[i])
			if icon != null:
				var box: float = minf(46.0, step - 2.0)
				draw_texture_rect(icon, Rect2(rect.position + Vector2(step * (i + 0.5), 27.0)
					- Vector2.ONE * box * 0.5, Vector2.ONE * box), false)
		draw_set_transform(Vector2.ZERO)
		var start: Vector2 = sim.map.pos_at(0.0, lane)
		var inward: Vector2 = (iso.to_screen(sim.map.pos_at(1.0, lane))
			- iso.to_screen(start)).normalized()
		_arrow(rect.position + Vector2(26.0, 65.0), inward, 15.0)
		var text: String = "1-я волна" if sim.phase == "ready" else "%d с" % ceili(warning["in"])
		draw_string(font, rect.position + Vector2(44.0, 73.0), text, HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x - 50.0, 22 if sim.phase != "ready" else 20, Color("ffe08a"))
		# Крупная стрелка на самом входе, по ходу дороги.
		_arrow(iso.to_screen(start) + inward * pulse * 10.0, inward, 24.0 * iso.zoom)


func _arrow(at: Vector2, dir: Vector2, size: float) -> void:
	var side: Vector2 = dir.orthogonal() * size * 0.75
	var points := PackedVector2Array([at + dir * size, at - dir * size * 0.6 + side,
		at - dir * size * 0.2, at - dir * size * 0.6 - side])
	draw_colored_polygon(points, Color("ffd04a"))
	points.append(points[0])
	draw_polyline(points, OUTLINE, 2.0, true)


# --- Векторные фигуры: значки интерфейса (hud, hero_bar, field_menu) ---


static func _poly(c: CanvasItem, points: Array, fill: Color) -> void:
	var packed := PackedVector2Array(points)
	c.draw_colored_polygon(packed, fill * _tint)
	packed.append(packed[0])
	c.draw_polyline(packed, OUTLINE, 1.5, true)


static func _oval(c: CanvasItem, center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(20):
		points.append(center + Vector2.from_angle(TAU * i / 20.0) * radius)
	c.draw_colored_polygon(points, color)


static func _disc(c: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	c.draw_circle(center, radius + 1.5, OUTLINE)
	c.draw_circle(center, radius, color * _tint)


static func _limb(c: CanvasItem, from: Vector2, to: Vector2, width: float, color: Color) -> void:
	c.draw_line(from, to, OUTLINE, width + 3.0, true)
	c.draw_line(from, to, color * _tint, width, true)


# Фигура смотрит вправо, начало координат — у ног. step −1…1, strike 0…1.
# phase — только для тарана.
static func draw_figure(c: CanvasItem, kind: String, step: float = 0.0, strike: float = 0.0,
		phase: int = 1) -> void:
	match kind:
		"hero":
			_figure_hero(c, step, strike)
		"archer":
			_figure_archer(c, step, strike)
		"engineer":
			_figure_engineer(c, step, strike)
		"infantry":
			_figure_infantry(c, step, strike)
		"runner":
			_figure_runner(c, step, strike)
		"knight":
			_figure_knight(c, step, strike)
		"sapper":
			_figure_sapper(c, step, strike)
		"ram":
			_figure_ram(c, step, strike, phase)


static func _figure_hero(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-5, -18), Vector2(-6 - step * 6, -1), 6.0, Color("39415a"))
	_limb(c, Vector2(5, -18), Vector2(6 + step * 6, -1), 6.0, Color("4a5470"))
	_poly(c, [Vector2(-6, -44), Vector2(-22 - absf(step) * 3, -8), Vector2(-8, -12),
		Vector2(2, -40)], UiTheme.HERO_BLUE)
	_poly(c, [Vector2(-10, -42), Vector2(10, -42), Vector2(9, -16), Vector2(-9, -16)], STEEL)
	c.draw_line(Vector2(-9, -24), Vector2(9, -24), Color("e8c14d"), 3.0)
	_disc(c, Vector2(0, -50), 9.0, STEEL)
	c.draw_line(Vector2(0, -51), Vector2(9, -51), OUTLINE, 3.0)
	_poly(c, [Vector2(-9, -56), Vector2(-3, -68), Vector2(7, -59), Vector2(0, -58)],
		UiTheme.HERO_BLUE)
	var tip: Vector2 = Vector2(-10, -66).lerp(Vector2(34, -34), strike)
	_limb(c, Vector2(-8, -36), tip, 4.0, Color("e8edf5"))
	_poly(c, [Vector2(3, -40), Vector2(21, -40), Vector2(20, -22), Vector2(12, -10),
		Vector2(4, -22)], UiTheme.HERO_BLUE)
	c.draw_line(Vector2(12, -37), Vector2(12, -15), Color("e8c14d"), 3.0)
	c.draw_line(Vector2(6, -30), Vector2(18, -30), Color("e8c14d"), 3.0)


# Стрелок: капюшон, плащ и длинный лук.
static func _figure_archer(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-4, -17), Vector2(-5 - step * 6, -1), 5.0, Color("3a3226"))
	_limb(c, Vector2(4, -17), Vector2(5 + step * 6, -1), 5.0, Color("4a4032"))
	_limb(c, Vector2(-12, -24), Vector2(-7, -42), 6.0, Color("6d4a2e"))
	_poly(c, [Vector2(-8, -40), Vector2(7, -40), Vector2(9, -15), Vector2(-9, -15)],
		Color("4f7a46"))
	_disc(c, Vector2(0, -46), 7.0, SKIN)
	_poly(c, [Vector2(-10, -42), Vector2(-9, -54), Vector2(0, -61), Vector2(9, -53),
		Vector2(3, -51), Vector2(-4, -48)], Color("3f6638"))
	var bow := Vector2(13 + strike * 3, -31)
	var arc := PackedVector2Array([bow + Vector2(-4, -21), bow + Vector2(5, -11),
		bow + Vector2(7, 0), bow + Vector2(5, 11), bow + Vector2(-4, 21)])
	c.draw_polyline(arc, OUTLINE, 6.0, true)
	c.draw_polyline(arc, Color("c08a55") * _tint, 3.0, true)
	var nock := bow + Vector2(-4 - (1.0 - strike) * 7.0, 0)
	c.draw_polyline(PackedVector2Array([arc[0], nock, arc[4]]), Color("e9e2cc"), 1.2, true)
	_limb(c, Vector2(2, -32), nock, 3.0, SKIN)
	c.draw_line(nock, nock + Vector2(24, 0), Color("e8edf5"), 2.0, true)


# Инженер: кожаный фартук, шапка и молот.
static func _figure_engineer(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-5, -15), Vector2(-6 - step * 6, -1), 6.0, Color("37394a"))
	_limb(c, Vector2(5, -15), Vector2(6 + step * 6, -1), 6.0, Color("44475a"))
	_poly(c, [Vector2(-10, -38), Vector2(9, -38), Vector2(10, -13), Vector2(-10, -13)],
		Color("a8662c"))
	_poly(c, [Vector2(-6, -30), Vector2(7, -30), Vector2(9, -8), Vector2(-7, -8)],
		Color("6a4a30"))
	c.draw_line(Vector2(-10, -23), Vector2(10, -23), Color("e8c14d"), 3.0)
	_disc(c, Vector2(0, -45), 7.5, SKIN)
	_poly(c, [Vector2(-9, -48), Vector2(-5, -56), Vector2(6, -56), Vector2(11, -48)],
		Color("d8b13a"))
	_poly(c, [Vector2(-3, -41), Vector2(7, -41), Vector2(3, -33)], Color("8a5a32"))
	var head: Vector2 = Vector2(-13, -54).lerp(Vector2(27, -22), strike)
	_limb(c, Vector2(6, -27), head, 3.5, WOOD.lightened(0.15))
	var across: Vector2 = (head - Vector2(6, -27)).orthogonal().normalized()
	_limb(c, head - across * 8.0, head + across * 8.0, 9.0, STEEL)


static func _figure_infantry(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-4, -14), Vector2(-5 - step * 5, -1), 4.0, Color("4a3a30"))
	_limb(c, Vector2(4, -14), Vector2(5 + step * 5, -1), 4.0, Color("5a4638"))
	_limb(c, Vector2(-8 + strike * 8, -8), Vector2(8 + strike * 14, -54 + strike * 16), 2.5, WOOD)
	_poly(c, [Vector2(8 + strike * 14, -54 + strike * 16),
		Vector2(7 + strike * 14, -62 + strike * 16),
		Vector2(14 + strike * 14, -59 + strike * 16)], STEEL)
	_poly(c, [Vector2(-7, -32), Vector2(7, -32), Vector2(8, -12), Vector2(-8, -12)],
		Color("a8473a"))
	_disc(c, Vector2(0, -38), 6.5, SKIN)
	_poly(c, [Vector2(-8, -39), Vector2(0, -50), Vector2(8, -39)], STEEL)
	_disc(c, Vector2(8, -22), 9.0, Color("8a6a42"))
	c.draw_circle(Vector2(8, -22), 3.0, STEEL)


static func _figure_runner(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-5, -15), Vector2(-12 - step * 9, -1), 4.0, Color("2f3527"))
	_limb(c, Vector2(1, -15), Vector2(6 + step * 9, -1), 4.0, Color("3c4431"))
	_poly(c, [Vector2(-10, -16), Vector2(2, -13), Vector2(17, -28), Vector2(5, -34)],
		Color("7d8a45"))
	_disc(c, Vector2(15, -33), 5.0, SKIN)
	_poly(c, [Vector2(1, -34), Vector2(12, -44), Vector2(22, -36), Vector2(14, -37),
		Vector2(10, -28)], Color("5b6533"))
	_limb(c, Vector2(5, -24), Vector2(19 + strike * 9, -18), 3.0, SKIN)
	c.draw_line(Vector2(19 + strike * 9, -18), Vector2(28 + strike * 9, -21), Color("e8edf5"), 2.5)


static func _figure_knight(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-7, -18), Vector2(-9 - step * 4, -1), 8.0, Color("33343d"))
	_limb(c, Vector2(7, -18), Vector2(9 + step * 4, -1), 8.0, Color("41424d"))
	_limb(c, Vector2(-12, -34), Vector2(-16, -62).lerp(Vector2(30, -44), strike), 5.0,
		Color("8d929e"))
	_poly(c, [Vector2(-17, -44), Vector2(15, -44), Vector2(12, -14), Vector2(-14, -14)],
		Color("5b5f6d"))
	c.draw_circle(Vector2(-14, -42), 7.0, Color("777c8a"))
	_poly(c, [Vector2(-9, -62), Vector2(9, -62), Vector2(10, -43), Vector2(-10, -43)],
		Color("70757f"))
	c.draw_line(Vector2(-3, -53), Vector2(10, -53), OUTLINE, 3.5)
	c.draw_line(Vector2(4, -53), Vector2(4, -45), OUTLINE, 2.5)
	_poly(c, [Vector2(4, -46), Vector2(24, -46), Vector2(24, -6), Vector2(4, -6)],
		Color("7d2f2b"))
	c.draw_line(Vector2(14, -43), Vector2(14, -9), STEEL, 3.0)
	c.draw_line(Vector2(7, -32), Vector2(21, -32), STEEL, 3.0)


# Сапёр: капюшон, бочонок с фитилём за спиной и кирка.
static func _figure_sapper(c: CanvasItem, step: float, strike: float) -> void:
	_limb(c, Vector2(-4, -14), Vector2(-6 - step * 6, -1), 5.0, Color("3b2f28"))
	_limb(c, Vector2(4, -14), Vector2(6 + step * 6, -1), 5.0, Color("4a3c32"))
	_poly(c, [Vector2(-9, -34), Vector2(7, -34), Vector2(9, -12), Vector2(-9, -12)],
		Color("8a6a2c"))
	_poly(c, [Vector2(-22, -38), Vector2(-8, -38), Vector2(-7, -18), Vector2(-21, -18)],
		Color("5a3a24"))
	c.draw_line(Vector2(-22, -33), Vector2(-8, -33), IRON, 2.5)
	c.draw_line(Vector2(-22, -23), Vector2(-8, -23), IRON, 2.5)
	c.draw_polyline(PackedVector2Array([Vector2(-15, -38), Vector2(-17, -45), Vector2(-12, -49)]),
		OUTLINE, 2.0)
	c.draw_circle(Vector2(-12, -49), 4.0, FIRE)
	_disc(c, Vector2(1, -40), 6.0, SKIN)
	_poly(c, [Vector2(-8, -38), Vector2(-3, -52), Vector2(9, -46), Vector2(8, -40),
		Vector2(-1, -44)], Color("c9762c"))
	var head: Vector2 = Vector2(14, -52).lerp(Vector2(28, -14), strike)
	_limb(c, Vector2(2, -22), head, 3.5, WOOD.lightened(0.15))
	var across: Vector2 = (head - Vector2(2, -22)).orthogonal().normalized()
	var along: Vector2 = (head - Vector2(2, -22)).normalized()
	c.draw_polyline(PackedVector2Array([head + across * 13.0 - along * 6.0, head,
		head - across * 13.0 - along * 6.0]), OUTLINE, 6.5, true)
	c.draw_polyline(PackedVector2Array([head + across * 12.0 - along * 5.5, head,
		head - across * 12.0 - along * 5.5]), Color("e8edf5") * _tint, 3.5, true)


# Таран: крытая щитами рама на колёсах; в фазе 2 обшивка разбита.
static func _figure_ram(c: CanvasItem, step: float, strike: float, phase: int) -> void:
	var push: float = strike * 14.0
	# Бревно с железным наконечником.
	_limb(c, Vector2(-34 + push, -20), Vector2(36 + push, -20), 11.0, WOOD)
	_poly(c, [Vector2(36 + push, -29), Vector2(52 + push, -20), Vector2(36 + push, -11)], IRON)
	for x: float in [-30.0, 30.0]:
		_limb(c, Vector2(x, -10), Vector2(x * 0.8, -46), 5.0, WOOD.darkened(0.2))
	_limb(c, Vector2(-40, -11), Vector2(40, -11), 5.0, WOOD.darkened(0.3))
	if phase == 1:
		_poly(c, [Vector2(-42, -36), Vector2(-28, -62), Vector2(28, -62), Vector2(42, -36)],
			Color("6d4a2e"))
		c.draw_line(Vector2(-28, -62), Vector2(28, -62), STEEL, 3.0)
		for x: float in [-28.0, -9.0, 10.0, 29.0]:
			_disc(c, Vector2(x, -35), 10.0, Color("8a3b30"))
			c.draw_circle(Vector2(x, -35), 3.5, STEEL * _tint)
	else:
		_limb(c, Vector2(-26, -46), Vector2(26, -46), 4.0, WOOD)
		_limb(c, Vector2(-26, -46), Vector2(-8, -62), 4.0, WOOD)
		_limb(c, Vector2(26, -46), Vector2(8, -62), 4.0, WOOD)
		_limb(c, Vector2(-8, -62), Vector2(8, -62), 4.0, WOOD)
		for x: float in [-10.0, 12.0]:
			c.draw_line(Vector2(x, -62), Vector2(x * 0.6, -24), Color("d8cfae"), 2.0)
		# Остатки обшивки.
		_poly(c, [Vector2(-42, -36), Vector2(-30, -48), Vector2(-27, -36), Vector2(-33, -28)],
			Color("8a3b30"))
		_poly(c, [Vector2(30, -34), Vector2(41, -38), Vector2(36, -24)], Color("6d4a2e"))
	for x: float in [-28.0, 0.0, 28.0]:
		_disc(c, Vector2(x, -6), 9.0, Color("3a2a1c"))
		var spoke: Vector2 = Vector2.from_angle(step * 1.5 + x) * 7.0
		c.draw_line(Vector2(x, -6) - spoke, Vector2(x, -6) + spoke, STEEL.darkened(0.3), 2.0)


# Силуэт башни; начало координат — центр клетки. dir — куда смотрит, recoil 0…1.
static func draw_tower_figure(c: CanvasItem, type: String, level: int, branch: String,
		dir: Vector2, recoil: float) -> void:
	_oval(c, Vector2.ZERO, Vector2(32 if level >= 4 else 30, 13), Color(0, 0, 0, 0.4))
	var lift: float = 0.0
	if level >= 4:
		_stone_platform(c)
		lift = -12.0
	match type:
		"crossbow":
			_tower_crossbow(c, level, branch, dir, recoil, lift)
		"ballista":
			_tower_ballista(c, level, branch, dir, recoil, lift)
		"catapult":
			_tower_catapult(c, level, branch, dir, recoil, lift)
		"barrier":
			# Значок: ворота поперёк дороги.
			_barrier(c, level, Vector2(26, -13), Vector2(26, 13), false)


# Два столба и створка с кольями. across — половина ширины на экране, along — ход врагов.
static func _barrier(c: CanvasItem, level: int, across: Vector2, along: Vector2,
		open: bool) -> void:
	var up := Vector2(0.0, -BARRIER_HEIGHT)
	var left: Vector2 = -across
	var right: Vector2 = across
	# Открытая створка повёрнута вдоль дороги у дальнего столба.
	var leaf: Vector2 = left + along * 1.6 if open else right
	for share: float in [0.35, 0.65]:
		_limb(c, left + up * share, leaf + up * share, 4.0, IRON if level >= 3 else WOOD)
	var stakes: int = 4 + level
	for i in range(1, stakes):
		var foot: Vector2 = left.lerp(leaf, float(i) / stakes)
		_limb(c, foot, foot + up * 0.75, 4.0, WOOD)
		_poly(c, [foot + up * 0.75 + Vector2(-3, 0), foot + up * 0.75 + Vector2(3, 0),
			foot + up * 0.95], STEEL)
	for post: Vector2 in [left, right]:
		_limb(c, post, post + up, 8.0, WOOD)
		_disc(c, post + up, 4.0 + level, STEEL if level >= 2 else IRON)


static func _stone_platform(c: CanvasItem) -> void:
	_poly(c, [Vector2(-30, -10), Vector2(0, 4), Vector2(0, 16), Vector2(-30, 2)], Color("565c6e"))
	_poly(c, [Vector2(0, 4), Vector2(30, -10), Vector2(30, 2), Vector2(0, 16)], Color("6b7184"))
	_poly(c, [Vector2(-30, -10), Vector2(0, -24), Vector2(30, -10), Vector2(0, 4)],
		Color("8d93a3"))
	for x: float in [-20.0, -10.0, 10.0, 20.0]:
		c.draw_line(Vector2(x, 9 - absf(x) * 0.45), Vector2(x, 2 - absf(x) * 0.45), OUTLINE, 1.5)


# Плечи, тетива и болт: at — середина ложа.
static func _bow(c: CanvasItem, at: Vector2, dir: Vector2, span: float, color: Color,
		width: float, length: float = 1.0) -> void:
	var side := dir.orthogonal()
	_limb(c, at - dir * 17.0 * length, at + dir * 19.0 * length, 7.0, WOOD)
	var left: Vector2 = at + dir * 7.0 * length + side * span
	var right: Vector2 = at + dir * 7.0 * length - side * span
	_limb(c, at + dir * 17.0 * length, left, width, color)
	_limb(c, at + dir * 17.0 * length, right, width, color)
	c.draw_line(left, at - dir * 8.0, Color("e9e2cc"), 1.2, true)
	c.draw_line(right, at - dir * 8.0, Color("e9e2cc"), 1.2, true)
	c.draw_line(at - dir * 8.0, at + dir * 24.0 * length, Color("2a2a30"), 2.5, true)


static func _wheel(c: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	_disc(c, center, radius, color)
	for i in range(4):
		var spoke: Vector2 = Vector2.from_angle(PI * i / 4.0) * radius
		c.draw_line(center - spoke, center + spoke, OUTLINE, 1.5)


static func _tower_crossbow(c: CanvasItem, level: int, branch: String, dir: Vector2,
		recoil: float, lift: float) -> void:
	var up := Vector2(0, lift)
	_limb(c, Vector2(-18, 0) + up, Vector2(-8, -20) + up, 6.0, WOOD.darkened(0.15))
	_limb(c, Vector2(18, 0) + up, Vector2(8, -20) + up, 6.0, WOOD)
	_limb(c, Vector2(0, 8) + up, Vector2(0, -20) + up, 6.0, WOOD.lightened(0.08))
	if level == 3:
		# Усиленная рама: стойки и раскосы.
		for x: float in [-20.0, 20.0]:
			_limb(c, Vector2(x, -2), Vector2(x, -30), 5.0, IRON)
		_limb(c, Vector2(-20, -6), Vector2(0, -20), 3.0, STEEL)
		_limb(c, Vector2(20, -6), Vector2(0, -20), 3.0, STEEL)
	_poly(c, [Vector2(-19, -22) + up, Vector2(0, -31) + up, Vector2(19, -22) + up,
		Vector2(0, -13) + up], WOOD.lightened(0.18))
	if level >= 2:
		_poly(c, [Vector2(-19, -22) + up, Vector2(0, -13) + up, Vector2(0, -7) + up,
			Vector2(-19, -16) + up], STEEL.darkened(0.25))
		_poly(c, [Vector2(0, -13) + up, Vector2(19, -22) + up, Vector2(19, -16) + up,
			Vector2(0, -7) + up], STEEL)
	var at: Vector2 = Vector2(0, -29) + up - dir * recoil * 6.0
	var side := dir.orthogonal()
	if level >= 3:
		# Ворот для взвода.
		_wheel(c, at - dir * 17.0 + side * 9.0, 7.0, IRON.lightened(0.2))
	var span: float = 21.0 if level >= 2 else 15.0
	var color: Color = STEEL if level >= 2 else WOOD.lightened(0.3)
	var width: float = 5.0 if level >= 2 else 3.5
	if branch == "split":
		for angle: float in [-0.55, 0.55]:
			var each: Vector2 = dir.rotated(angle)
			_bow(c, at + each * 6.0, each, 15.0, STEEL, 4.5)
		return
	_bow(c, at, dir, span, color, width)
	if level == 3:
		_bow(c, at - dir * 10.0, dir, 14.0, STEEL.darkened(0.2), 4.0, 0.6)
	if level == 4:
		# Щит-павеза перед арбалетом.
		var front: Vector2 = Vector2(0, -20) + up + Vector2(dir.x, dir.y * 0.5) * 20.0
		_poly(c, [front + Vector2(-9, -14), front + Vector2(9, -14), front + Vector2(8, 6),
			front + Vector2(0, 12), front + Vector2(-8, 6)], UiTheme.HERO_BLUE.darkened(0.2))
		c.draw_line(front + Vector2(0, -12), front + Vector2(0, 8), Color("e8c14d"), 3.0)
	if branch == "burst":
		# Высокий магазин на три болта.
		_poly(c, [at + Vector2(-9, -28), at + Vector2(9, -28), at + Vector2(9, -6),
			at + Vector2(-9, -6)], WOOD.darkened(0.1))
		for x: float in [-5.0, 0.0, 5.0]:
			c.draw_line(at + Vector2(x, -10), at + Vector2(x, -35), Color("e8edf5"), 2.5)
		c.draw_line(at + Vector2(-9, -16), at + Vector2(9, -16), Color("e8c14d"), 3.0)


static func _tower_ballista(c: CanvasItem, level: int, branch: String, dir: Vector2,
		recoil: float, lift: float) -> void:
	var up := Vector2(0, lift)
	var face: float = -1.0 if dir.x < 0.0 else 1.0
	# Низкий широкий лафет на колёсах.
	_poly(c, [Vector2(-28, -8) + up, Vector2(28, -8) + up, Vector2(22, 2) + up,
		Vector2(-22, 2) + up], WOOD.darkened(0.2))
	if level < 4:
		_wheel(c, Vector2(-23, 2), 9.0, WOOD)
		_wheel(c, Vector2(23, 2), 9.0, WOOD)
	_limb(c, Vector2(0, -6) + up, Vector2(0, -22) + up, 10.0, WOOD)
	if level >= 3:
		_limb(c, Vector2(-20, -8) + up, Vector2(0, -22) + up, 4.0, IRON)
		_limb(c, Vector2(20, -8) + up, Vector2(0, -22) + up, 4.0, IRON)
		c.draw_line(Vector2(-28, -8) + up, Vector2(28, -8) + up, STEEL, 3.0)
	var at: Vector2 = Vector2(0, -26) + up - dir * recoil * 8.0
	var side := dir.orthogonal()
	var reach: float = 36.0 if branch == "siege" else 28.0
	var span: float = 33.0 if branch == "siege" else 22.0 + 2.0 * mini(level, 4)
	if branch == "siege":
		# Противовес сзади.
		var back: Vector2 = at - dir * 28.0
		_poly(c, [back + Vector2(-11, -9), back + Vector2(11, -9), back + Vector2(9, 9),
			back + Vector2(-9, 9)], IRON)
	_limb(c, at - dir * 26.0, at + dir * reach, 9.0, WOOD.darkened(0.05))
	var arms: Color = WOOD.lightened(0.25) if level == 1 else STEEL
	if level >= 4:
		arms = Color("8fa0bd")
	for sign_value: float in [-1.0, 1.0]:
		var tip: Vector2 = at + dir * 4.0 + side * span * sign_value
		_limb(c, at + dir * 20.0 + side * 8.0 * sign_value, tip, 7.0, arms)
		c.draw_line(tip, at - dir * 14.0, Color("e9e2cc"), 2.0, true)
		_disc(c, at + dir * 20.0 + side * 8.0 * sign_value, 4.5, IRON.lightened(0.15))
	# Большой болт.
	_limb(c, at - dir * 14.0, at + dir * (reach + 8.0), 3.0, Color("d8cfae"))
	var head: Vector2 = at + dir * (reach + 8.0)
	_poly(c, [head + dir * 10.0, head + side * 5.0, head - side * 5.0], STEEL)
	if level >= 3:
		_wheel(c, at - dir * 24.0 + Vector2(0, 6), 8.0, IRON.lightened(0.2))
	if level == 4:
		for x: float in [-1.0, 1.0]:
			_poly(c, [Vector2(x * 16, -34) + up, Vector2(x * 29, -30) + up,
				Vector2(x * 28, -8) + up, Vector2(x * 16, -10) + up], IRON.lightened(0.1))
	if branch == "rapid":
		# Барабан с болтами.
		var drum := Vector2(-18.0 * face, -40.0) + up
		_disc(c, drum, 13.0, Color("8a6a42"))
		for i in range(6):
			c.draw_circle(drum + Vector2.from_angle(TAU * i / 6.0) * 8.0, 2.5, Color("e8edf5"))
		c.draw_circle(drum, 3.0, IRON)


static func _tower_catapult(c: CanvasItem, level: int, branch: String, dir: Vector2,
		recoil: float, lift: float) -> void:
	var up := Vector2(0, lift)
	var face: float = -1.0 if dir.x < 0.0 else 1.0
	var frame: Color = WOOD if level < 5 else WOOD.darkened(0.3)
	# Квадратная рама с двумя высокими стойками.
	_limb(c, Vector2(-24, 0) + up, Vector2(0, 8) + up, 6.0, frame.darkened(0.15))
	_limb(c, Vector2(0, 8) + up, Vector2(24, 0) + up, 6.0, frame)
	_limb(c, Vector2(-24, 0) + up, Vector2(0, -8) + up, 5.0, frame.darkened(0.25))
	_limb(c, Vector2(0, -8) + up, Vector2(24, 0) + up, 5.0, frame.darkened(0.2))
	var height: float = -46.0 if level >= 4 else -34.0
	_limb(c, Vector2(-14, 2) + up, Vector2(0, height) + up, 6.0, frame)
	_limb(c, Vector2(14, 2) + up, Vector2(0, height) + up, 6.0, frame.lightened(0.08))
	if level >= 2:
		for x: float in [-10.0, 10.0]:
			c.draw_circle(Vector2(x * 0.75, height * 0.35) + up, 3.5, STEEL)
	if level >= 3:
		_limb(c, Vector2(-18, -10) + up, Vector2(18, -10) + up, 4.0, IRON)
	var pivot := Vector2(0, height) + up
	# Рычаг: взведён назад, при выстреле идёт вперёд.
	var angle: float = lerpf(2.55, 1.05, recoil)
	var long: float = 36.0 if level >= 4 else 28.0
	var arm := Vector2(cos(angle) * face, -sin(angle))
	var cup: Vector2 = pivot + arm * long
	var tail: Vector2 = pivot - arm * 14.0
	_limb(c, tail, cup, 6.0, IRON if branch == "blast" else WOOD.lightened(0.15))
	if level >= 3:
		_poly(c, [tail + Vector2(-9, -2), tail + Vector2(9, -2), tail + Vector2(11, 14),
			tail + Vector2(-11, 14)], IRON)
	_disc(c, pivot, 4.0, STEEL)
	if branch == "tar":
		# Чёрный котёл смолы с дымом.
		_disc(c, cup, 11.0, Color("17151a"))
		c.draw_line(cup + Vector2(-11, -6), cup + Vector2(11, -6), STEEL, 3.0)
		c.draw_circle(cup + Vector2(0, -7), 5.0, FIRE)
		for i in range(3):
			c.draw_circle(cup + Vector2(-4 + i * 5, -16 - i * 8), 5.0 + i * 2.0,
				Color(0.2, 0.18, 0.2, 0.75 - i * 0.18))
		_oval(c, Vector2(20.0 * face, 2) + up, Vector2(9, 6), Color("17151a"))
	elif branch == "blast":
		# Большой шипованный снаряд.
		for i in range(8):
			var spike: Vector2 = Vector2.from_angle(TAU * i / 8.0)
			_poly(c, [cup + spike * 19.0, cup + spike.rotated(0.35) * 10.0,
				cup + spike.rotated(-0.35) * 10.0], Color("e8edf5"))
		_disc(c, cup, 12.0, Color("b23a30"))
		c.draw_circle(cup, 5.0, Color("ffd66b"))
	else:
		_disc(c, cup, 7.0, Color("5a3a24"))
		_poly(c, [cup + Vector2(-6, -3), cup + Vector2(0, -18), cup + Vector2(6, -3)], FIRE)
		c.draw_circle(cup + Vector2(0, -5), 3.0, Color("ffe08a"))
