# Фигуры скоро заменят спрайты: до тех пор файл длиннее обычного предела.
# gdlint: disable=max-file-lines
# Герои, враги, башни, полосы здоровья, выстрелы, связь и знаки атаки.
extends Node2D

const UiTheme = preload("res://game/ui_theme.gd")

const OUTLINE := Color("141218")
const SKIN := Color("d9a57a")
const STEEL := Color("b7bfcc")
const WOOD := Color("7a5433")
const IRON := Color("4b4e5a")
const FIRE := Color("ff9a2e")
const TRACER_TIME: float = 0.15
const ANIM_TIME: float = 0.25
const LOB_TIME: float = 0.35
const BLAST_TIME: float = 0.25
const DEBRIS_TIME: float = 0.9
const ROMAN: Array[String] = ["I", "II", "III", "IV", "V"]
# Высота полосы здоровья над ногами и её ширина.
const BAR_HEIGHT: Dictionary = {
	"hero": 76.0, "archer": 70.0, "engineer": 68.0,
	"infantry": 66.0, "runner": 52.0, "knight": 72.0, "sapper": 66.0, "ram": 90.0,
}
const BAR_WIDTH: Dictionary = {
	"hero": 48.0, "archer": 36.0, "engineer": 36.0, "knight": 40.0, "ram": 84.0,
}
const TOWER_BAR_HEIGHT: float = 70.0
const HERO_KINDS: Array[String] = ["hero", "archer", "engineer"]
# Цвет одежды павшего.
const FALLEN_CLOTH: Dictionary = {
	"guardian": UiTheme.HERO_BLUE, "archer": Color("4f7a46"), "engineer": Color("a8662c"),
}
# Насколько раздвигаются стоящие в одной клетке герои (в клетках).
const HERO_SPREAD: float = 0.55
const RING_TIME: float = 0.45
const SPARK_TIME: float = 0.7

# Оттенок фигуры (замедление); действует на _poly, _disc, _limb и _oval.
static var _tint := Color.WHITE

var main: Node
# Герои в словарях — под ключами -1 - id (страж — -1).
var _prev: Dictionary = {}  # id → позиция до последнего шага
var _last_pos: Dictionary = {}
var _cooldowns: Dictionary = {}
var _attack: Dictionary = {}
var _flash: Dictionary = {}
var _tower_flash: Dictionary = {}
var _recoil: Dictionary = {}
var _aim: Dictionary = {}  # id башни → точка цели в клетках
var _face: Dictionary = {}
var _tracers: Array[Dictionary] = []
var _lobs: Array[Dictionary] = []
var _debris: Array[Dictionary] = []
var _rings: Array[Dictionary] = []  # залп
var _sparks: Dictionary = {}  # id башни → остаток вспышки ремонта
var _clock: float = 0.0


func setup(p_main: Node) -> void:
	main = p_main
	main.sim_event.connect(_on_event)
	main.battle_restarted.connect(reset)


func reset() -> void:
	for store: Dictionary in [_prev, _last_pos, _cooldowns, _attack, _flash, _tower_flash,
			_recoil, _aim, _face, _sparks]:
		store.clear()
	_tracers.clear()
	_lobs.clear()
	_debris.clear()
	_rings.clear()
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


# После шага: замах врага виден по перезарядке удара.
func after_step() -> void:
	for enemy: RefCounted in main.sim.enemies:
		_last_pos[enemy.id] = enemy.pos
		if not _cooldowns.has(enemy.id):
			continue
		var before: Array = _cooldowns[enemy.id]
		var hits: bool = enemy.held or enemy.mode == "attack_tower" or enemy.mode == "taunt"
		if (hits and enemy.attack_cd > before[0] + 0.01) or enemy.gate_cd > before[1] + 0.01:
			_attack[enemy.id] = ANIM_TIME


# Время эффектов стоит, пока стоит бой.
func advance(delta: float) -> void:
	_clock += delta
	for timers: Dictionary in [_attack, _flash, _tower_flash, _recoil, _sparks]:
		for key: Variant in timers.keys():
			timers[key] -= delta
			if timers[key] <= 0.0:
				timers.erase(key)
	for effects: Array[Dictionary] in [_tracers, _lobs, _debris, _rings]:
		for effect: Dictionary in effects:
			effect["left"] -= delta
	var alive: Callable = func(effect: Dictionary) -> bool: return effect["left"] > 0.0
	_tracers = _tracers.filter(alive)
	_lobs = _lobs.filter(alive)
	_debris = _debris.filter(alive)
	_rings = _rings.filter(alive)


func _process(_delta: float) -> void:
	queue_redraw()


func _on_event(event: Dictionary) -> void:
	match event["type"]:
		"shot":
			_on_shot(event)
		"hero_shot":
			var id: int = event["hero_id"]
			_tracers.append({"points": [event["from"], event["to"]],
				"kind": "hero" if id == 0 else "arrow", "left": TRACER_TIME})
			if id != 0:
				_attack[-1 - id] = ANIM_TIME
				_face[-1 - id] = _facing(event["from"], event["to"], _face.get(-1 - id, 1.0))
		"hero_attack":
			var id: int = event["hero_id"]
			var from: Vector2 = main.sim.heroes[id].pos
			_attack[-1 - id] = ANIM_TIME
			var target: Vector2 = _last_pos.get(event["target_id"], from)
			_face[-1 - id] = _facing(from, target, _face.get(-1 - id, 1.0))
		"ability":
			if event["name"] == "volley":
				_rings.append({"pos": event["pos"], "radius": event["radius"], "left": RING_TIME})
				_attack[-1 - event["hero_id"]] = ANIM_TIME
		"tower_repaired":
			_sparks[event["tower_id"]] = SPARK_TIME
		"enemy_hit":
			_flash[event["id"]] = 0.1
		"hero_hit":
			_flash[-1 - event["hero_id"]] = 0.1
		"tower_hit":
			_tower_flash[event["tower_id"]] = 0.12
		"tower_destroyed":
			var cell: Vector2i = event["cell"]
			_debris.append({"pos": Vector2(cell), "color": WOOD, "left": DEBRIS_TIME})
			_aim.erase(event["tower_id"])
		"ram_phase":
			var pos: Vector2 = _last_pos.get(event["id"], Vector2.ZERO)
			_debris.append({"pos": pos, "color": Color("8a3b30"), "left": DEBRIS_TIME})


func _on_shot(event: Dictionary) -> void:
	var id: int = event["tower_id"]
	var from: Vector2 = event["from"]
	var to: Vector2 = event["to"]
	_aim[id] = to
	_recoil[id] = ANIM_TIME
	if event["tower_type"] == "catapult":
		_lobs.append({"from": from, "to": to, "radius": event["radius"],
			"branch": event["branch"], "left": LOB_TIME + BLAST_TIME})
		return
	var kind: String = "heavy" if event["tower_type"] == "ballista" else "bolt"
	var ids: Array = event["target_ids"]
	var targets: int = 1
	if event["branch"] == "split":
		targets = 2
		for i in range(mini(targets, ids.size())):
			var at: Vector2 = to if i == 0 else _last_pos.get(ids[i], to)
			_tracers.append({"points": [from, at], "kind": kind, "left": TRACER_TIME})
	if event["pierce"] and ids.size() > targets:
		var second: Vector2 = _last_pos.get(ids[targets], to)
		var points: Array = [from, to, second] \
			if from.distance_to(second) > from.distance_to(to) else [from, second, to]
		_tracers.append({"points": points, "kind": "pierce", "left": TRACER_TIME})
	elif targets == 1:
		_tracers.append({"points": [from, to], "kind": kind, "left": TRACER_TIME})


func _facing(from: Vector2, to: Vector2, fallback: float) -> float:
	var screen_dx: float = (to.x - from.x) - (to.y - from.y)
	if absf(screen_dx) < 0.001:
		return fallback
	return signf(screen_dx)


func _shown(id: int, pos: Vector2) -> Vector2:
	return (_prev.get(id, pos) as Vector2).lerp(pos, main.alpha())


# Куда смотрит враг: по фактическому движению, стоящий — на свою цель.
func _enemy_face(enemy: RefCounted) -> float:
	var sim: RefCounted = main.sim
	var fallback: float = _face.get(enemy.id, 1.0)
	var from: Vector2 = _prev.get(enemy.id, enemy.pos)
	if from.distance_to(enemy.pos) > 0.001:
		return _facing(from, enemy.pos, fallback)
	if enemy.mode == "attack_tower":
		var tower: RefCounted = sim.find_tower(enemy.target_tower_id)
		if tower != null:
			return _facing(enemy.pos, Vector2(tower.cell), fallback)
	if enemy.mode == "taunt":
		return _facing(enemy.pos, sim.hero.pos, fallback)
	return _facing(enemy.pos, sim.map.pos_at(enemy.dist + 0.3, enemy.lane), fallback)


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
		var at: Vector2 = hero_anchor(hero)
		anchors.append(at)
		var kind: String = _hero_kind(hero)
		if hero.alive:
			items.append({"depth": at.x + at.y + 0.01,
				"draw": _draw_unit.bind(kind, -1 - hero.id, at)})
			bars.append({"pos": at, "kind": kind, "share": hero.hp / hero.max_hp,
				"held": false, "mode": ""})
		else:
			items.append({"depth": at.x + at.y - 0.3,
				"draw": _draw_fallen.bind(at, FALLEN_CLOTH[hero.type])})
	for enemy: RefCounted in sim.enemies:
		var pos: Vector2 = _shown(enemy.id, enemy.pos)
		# Удержанные смещаются к своей стороне, чтобы не слипаться с героем.
		if enemy.held:
			var holder: Vector2 = anchors[enemy.held_by]
			var back: Vector2 = sim.map.pos_at(maxf(0.0, enemy.dist - 0.5), enemy.lane)
			var away: Vector2 = back - enemy.pos
			if enemy.mode != "road":
				away = enemy.pos - holder
			var slot: int = sim.heroes[enemy.held_by].held_ids.find(enemy.id)
			var side := Vector2(-away.y, away.x).normalized()
			pos += away.normalized() * 0.42 + side * (0.48 if slot == 1 else -0.22)
			_face[enemy.id] = _facing(pos, holder, _face.get(enemy.id, 1.0))
		else:
			_face[enemy.id] = _enemy_face(enemy)
		items.append({"depth": pos.x + pos.y, "draw": _draw_unit.bind(enemy.type, enemy.id, pos)})
		bars.append({"pos": pos, "kind": enemy.type, "share": enemy.hp / enemy.max_hp,
			"held": enemy.held, "mode": enemy.mode})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["depth"] < b["depth"])
	_draw_zones()
	_draw_link_line(anchors[0])
	_draw_selection(anchors)
	for item: Dictionary in items:
		(item["draw"] as Callable).call(self)
		draw_set_transform(Vector2.ZERO)
		_tint = Color.WHITE
	# Таблички уровня — поверх фигур: соседняя башня их не закрывает.
	var levels_matter: bool = sim.mission["max_level"] > 2
	for tower: RefCounted in sim.towers:
		if levels_matter or tower.level >= 2:
			_draw_level_plate(tower)
	_draw_repairs()
	_draw_tracers()
	_draw_lobs()
	_draw_rings()
	_draw_debris()
	for bar: Dictionary in bars:
		_draw_bar(bar)
	for tower: RefCounted in sim.towers:
		if tower.hp < tower.max_hp:
			_draw_tower_bar(tower)
	_draw_link_icon()
	_draw_preview_mark()
	draw_set_transform(Vector2.ZERO)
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


func _hero_kind(hero: RefCounted) -> String:
	return "hero" if hero.id == 0 else hero.type


# Кольцо под выбранным героем и его маршрут; с одним стражем не нужны.
func _draw_selection(anchors: Array[Vector2]) -> void:
	var sim: RefCounted = main.sim
	var id: int = main.ui_state["selected_hero_id"]
	var hero: RefCounted = sim.heroes[id]
	if sim.heroes.size() < 2 or not hero.alive or sim.phase == "finished":
		return
	var iso: RefCounted = main.iso
	var dark := Color(0.04, 0.04, 0.06, 0.8)
	var light := Color("ffe08a")
	if hero.moving and not hero.path.is_empty():
		var from: Vector2 = iso.to_screen(anchors[id])
		for point: Vector2 in hero.path:
			var to: Vector2 = iso.to_screen(point)
			draw_line(from, to, dark, 5.0, true)
			draw_dashed_line(from, to, light, 2.5, 9.0)
			from = to
		draw_circle(from, 5.0, light)
	var ring: PackedVector2Array = iso.ring(anchors[id], 0.4, 28)
	draw_polyline(ring, dark, 7.0, true)
	draw_polyline(ring, light, 3.5, true)


# Искры у башни, которую чинят.
func _draw_repairs() -> void:
	var iso: RefCounted = main.iso
	for tower: RefCounted in main.sim.towers:
		if not tower.repairing and not _sparks.has(tower.id):
			continue
		var at: Vector2 = iso.to_screen(Vector2(tower.cell), 34.0)
		var count: int = 8 if _sparks.has(tower.id) else 4
		for i in range(count):
			var phase: float = fmod(_clock * 1.6 + float(i) / count, 1.0)
			var spot: Vector2 = at + Vector2(sin(i * 2.4) * 24.0, 16.0 - phase * 38.0) * iso.zoom
			var size: float = (5.0 if _sparks.has(tower.id) else 3.5) * (1.0 - phase * 0.6) * iso.zoom
			for dir: Vector2 in [Vector2(size, 0), Vector2(0, size)]:
				draw_line(spot - dir, spot + dir, OUTLINE, 4.0)
				draw_line(spot - dir, spot + dir, Color("a8f08a"), 2.0)


# Залп: кольцо по области и падающие стрелы.
func _draw_rings() -> void:
	var iso: RefCounted = main.iso
	for effect: Dictionary in _rings:
		var share: float = effect["left"] / RING_TIME
		var center: Vector2 = effect["pos"]
		var radius: float = effect["radius"]
		var ring: PackedVector2Array = iso.ring(center, radius, 32)
		draw_colored_polygon(ring.slice(0, ring.size() - 1), Color(1.0, 0.9, 0.5, 0.25 * share))
		draw_polyline(ring, Color(1.0, 0.9, 0.55, share), 4.0, true)
		for i in range(7):
			var offset: Vector2 = Vector2.from_angle(i * 2.4) * radius * (0.2 + 0.11 * i)
			var tip: Vector2 = iso.to_screen(center + offset, 50.0 * share)
			draw_line(tip + Vector2(-5, -22) * iso.zoom, tip, OUTLINE, 4.0, true)
			draw_line(tip + Vector2(-5, -22) * iso.zoom, tip, Color("ffe6a8"), 2.0, true)


func _draw_unit(_canvas: CanvasItem, kind: String, id: int, pos: Vector2) -> void:
	var iso: RefCounted = main.iso
	var sim: RefCounted = main.sim
	var enemy: RefCounted = sim.find_enemy(id) if id > 0 else null
	var hero: RefCounted = sim.heroes[-1 - id] if id < 0 else null
	var moving: bool = hero != null and hero.moving
	if enemy != null:
		var standing: bool = enemy.mode == "attack_tower" or (kind == "ram"
			and enemy.dist >= sim.map.lane_length(enemy.lane) - 0.001)
		moving = not enemy.held and not standing
	if hero != null and hero.moving and not hero.path.is_empty():
		_face[id] = _facing(hero.pos, hero.path[0], _face.get(id, 1.0))
	var step: float = 0.0
	if moving:
		var speed: float = main.balance["enemies"][kind]["speed"] if enemy != null \
			else main.balance["hero"]["speed"] if id == -1 else hero.stats["speed"]
		var time: float = sim.time + main.alpha() * sim.DT + float(_clock if hero != null else 0.0)
		step = sin(time * speed * 7.0 + id)
	var lunge: float = sin((_attack.get(id, 0.0) / ANIM_TIME) * PI) * 8.0 if _attack.has(id) else 0.0
	var face: float = _face.get(id, 1.0)
	var feet: Vector2 = iso.to_screen(pos)
	draw_set_transform(feet, 0.0, Vector2.ONE * iso.zoom)
	var shadow := Vector2(19.0 if kind == "knight" or kind == "hero" else 14.0, 7.0)
	if kind == "ram":
		shadow = Vector2(44.0, 15.0)
	_oval(self, Vector2.ZERO, shadow, Color(0, 0, 0, 0.4))
	var slowed: bool = enemy != null and enemy.slow_left > 0.001
	if slowed:
		_oval(self, Vector2.ZERO, shadow * 1.25, Color(0.3, 0.65, 1.0, 0.4))
		_tint = Color(0.55, 0.75, 1.35)
	var smoked: bool = id == -1 and _ability_on("smoke")
	draw_set_transform(feet + Vector2(lunge * face, -absf(step) * 2.0) * iso.zoom, 0.0,
		Vector2(face, 1.0) * iso.zoom)
	draw_figure(self, kind, step, lunge / 8.0, enemy.phase if enemy != null else 1)
	if _flash.has(id):
		draw_circle(Vector2(0.0, -24.0), 9.0, Color(1.0, 0.95, 0.8, 0.55))
	if id == -1 and _ability_on("shield"):
		draw_circle(Vector2(0, -30), 36.0, Color(1.0, 0.85, 0.35, 0.2))
		draw_arc(Vector2(0, -30), 36.0, 0.0, TAU, 32, Color("ffe08a"), 3.5, true)
	if smoked:
		for i in range(9):
			var angle: float = TAU * i / 9.0 + _clock * 1.3
			var at := Vector2(cos(angle) * 22.0, -26.0 + sin(angle * 2.0) * 22.0)
			draw_circle(at, 13.0, Color(0.72, 0.74, 0.8, 0.55))


func _ability_on(name: String) -> bool:
	var state: Dictionary = main.sim.abilities.get(name, {})
	return state.get("left", 0.0) > 0.0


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


# Лежащее тело и щит погибшего героя; cloth — цвет его одежды.
func _draw_fallen(_canvas: CanvasItem, pos: Vector2, cloth: Color) -> void:
	var iso: RefCounted = main.iso
	draw_set_transform(iso.to_screen(pos), 0.0, Vector2.ONE * iso.zoom)
	_oval(self, Vector2(0, 0), Vector2(30, 11), Color(0, 0, 0, 0.35))
	_poly(self, [Vector2(-20, -8), Vector2(6, -12), Vector2(14, 4), Vector2(-24, 3)],
		cloth.darkened(0.3))
	_limb(self, Vector2(-14, -4), Vector2(8, -5), 9.0, STEEL.darkened(0.3))
	_disc(self, Vector2(17, -6), 7.0, STEEL.darkened(0.2))
	_limb(self, Vector2(-30, 8), Vector2(-4, 10), 3.0, Color("cfd5e0"))
	_poly(self, [Vector2(8, -2), Vector2(27, 1), Vector2(22, 12), Vector2(9, 11)],
		cloth)
	draw_line(Vector2(17, 1), Vector2(15, 9), Color("e8c14d"), 2.5)


func _draw_tower(_canvas: CanvasItem, tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var base: Vector2 = iso.to_screen(Vector2(tower.cell))
	draw_set_transform(base, 0.0, Vector2.ONE * iso.zoom)
	var aim: Vector2 = _aim.get(tower.id, Vector2(tower.cell) + Vector2(0, -1))
	var dir: Vector2 = (iso.to_screen(aim) - base).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var recoil: float = _recoil.get(tower.id, 0.0) / ANIM_TIME
	draw_tower_figure(self, tower.type, tower.level, tower.branch, dir, recoil)
	if _tower_flash.has(tower.id):
		draw_circle(Vector2(0.0, -26.0), 20.0, Color(1.0, 0.45, 0.3, 0.55))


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


func _draw_level_plate(tower: RefCounted) -> void:
	draw_set_transform(main.iso.to_screen(Vector2(tower.cell)), 0.0, Vector2.ONE * main.iso.zoom)
	var top: float = 0.0 if tower.level >= 4 else -8.0
	draw_rect(Rect2(-13, top, 26, 20), OUTLINE)
	draw_rect(Rect2(-13, top, 26, 20), UiTheme.GOLD, false, 1.5)
	draw_string(ThemeDB.fallback_font, Vector2(-13, top + 16.0), ROMAN[tower.level - 1],
		HORIZONTAL_ALIGNMENT_CENTER, 26, 18, UiTheme.GOLD)
	draw_set_transform(Vector2.ZERO)


func _draw_zones() -> void:
	var iso: RefCounted = main.iso
	for zone: Dictionary in main.sim.zones:
		var center: Vector2 = zone["pos"]
		var radius: float = zone["radius"]
		var ring: PackedVector2Array = iso.ring(center, radius, 32)
		draw_colored_polygon(ring.slice(0, ring.size() - 1), Color(0.12, 0.05, 0.02, 0.6))
		draw_polyline(ring, Color(1.0, 0.5, 0.1, 0.9), 3.0, true)
		for i in range(7):
			var offset: Vector2 = Vector2.from_angle(i * 2.4) * radius * (0.25 + 0.1 * (i % 6))
			var at: Vector2 = iso.to_screen(center + offset)
			var flame: float = 12.0 + 6.0 * sin(_clock * 11.0 + i * 1.7)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-5, 0) * iso.zoom,
				at + Vector2(0, -flame) * iso.zoom, at + Vector2(5, 0) * iso.zoom]), FIRE)


func _draw_tracers() -> void:
	var iso: RefCounted = main.iso
	for tracer: Dictionary in _tracers:
		var points: Array = tracer["points"]
		var line := PackedVector2Array([iso.to_screen(points[0], 29.0)])
		for i in range(1, points.size()):
			line.append(iso.to_screen(points[i], 24.0))
		var last: Vector2 = line[line.size() - 1]
		var dir: Vector2 = line[line.size() - 2].direction_to(last)
		match tracer["kind"]:
			"pierce":
				# Сквозной: широкий голубой луч с белой жилой, кольца на целях.
				draw_polyline(line, Color(0.35, 0.8, 1.0, 0.55), 9.0 * iso.zoom, true)
				draw_polyline(line, Color.WHITE, 3.0 * iso.zoom, true)
				for i in range(1, line.size()):
					draw_arc(line[i], 9.0 * iso.zoom, 0.0, TAU, 16, Color("9fe4ff"), 2.5, true)
			"heavy":
				# Тяжёлый болт баллисты: толстое древко и широкий наконечник.
				var back: Vector2 = last - dir * minf(58.0 * iso.zoom, line[0].distance_to(last))
				draw_line(back, last, OUTLINE, 9.0, true)
				draw_line(back, last, Color("e8edf5"), 5.0, true)
				var side: Vector2 = dir.orthogonal() * 8.0
				draw_colored_polygon(PackedVector2Array([last + dir * 12.0, last + side,
					last - side]), STEEL)
			"arrow":
				var start: Vector2 = last - dir * minf(30.0 * iso.zoom, line[0].distance_to(last))
				draw_line(start, last, OUTLINE, 3.5, true)
				draw_line(start, last, Color("c9f0a0"), 1.5, true)
			"hero":
				draw_line(line[0], last, OUTLINE, 4.0, true)
				draw_line(line[0], last, Color("9fe4ff"), 2.0, true)
			_:
				var tail: Vector2 = last - dir * minf(34.0 * iso.zoom, line[0].distance_to(last))
				draw_line(tail, last, OUTLINE, 4.5, true)
				draw_line(tail, last, Color("ffe6a8"), 2.0, true)


# Снаряд катапульты по дуге, затем вспышка по радиусу.
func _draw_lobs() -> void:
	var iso: RefCounted = main.iso
	for lob: Dictionary in _lobs:
		if lob["left"] > BLAST_TIME:
			var t: float = 1.0 - (lob["left"] - BLAST_TIME) / LOB_TIME
			var from: Vector2 = lob["from"]
			var ground: Vector2 = from.lerp(lob["to"], t)
			var at: Vector2 = iso.to_screen(ground, 40.0 * (1.0 - t) + sin(t * PI) * 80.0)
			var size: float = 9.0 if lob["branch"] == "blast" else 6.5
			var color: Color = Color("2a2024") if lob["branch"] == "tar" else FIRE
			draw_circle(iso.to_screen(ground), 4.0 * iso.zoom, Color(0, 0, 0, 0.4))
			draw_circle(at, (size + 2.0) * iso.zoom, OUTLINE)
			draw_circle(at, size * iso.zoom, color)
			draw_circle(at, size * 0.45 * iso.zoom, Color("ffe08a"))
		else:
			var share: float = lob["left"] / BLAST_TIME
			var radius: float = lob["radius"] * (1.0 - share * 0.4)
			var ring: PackedVector2Array = iso.ring(lob["to"], radius, 32)
			draw_colored_polygon(ring.slice(0, ring.size() - 1),
				Color(1.0, 0.6, 0.15, 0.4 * share))
			draw_polyline(ring, Color(1.0, 0.85, 0.4, share), 4.0, true)


func _draw_debris() -> void:
	var iso: RefCounted = main.iso
	for effect: Dictionary in _debris:
		var t: float = 1.0 - effect["left"] / DEBRIS_TIME
		var base: Vector2 = iso.to_screen(effect["pos"])
		var color := Color(effect["color"] as Color, 1.0 - t * t)
		for i in range(10):
			var angle: float = TAU * i / 10.0
			var fall: float = -34.0 * (1.0 - t) - sin(t * PI) * (20.0 + 7.0 * (i % 4))
			var at: Vector2 = base + Vector2(cos(angle) * 52.0 * t,
				sin(angle) * 22.0 * t + fall) * iso.zoom
			var half: Vector2 = Vector2.from_angle(angle + t * 9.0) * 8.0 * iso.zoom
			draw_line(at - half, at + half, color, 5.0 * iso.zoom)


func _draw_bar(bar: Dictionary) -> void:
	var iso: RefCounted = main.iso
	var kind: String = bar["kind"]
	var at: Vector2 = iso.to_screen(bar["pos"], BAR_HEIGHT[kind])
	var width: float = BAR_WIDTH.get(kind, 30.0) * iso.zoom
	var thick: float = 9.0 if kind == "ram" else 6.0
	var rect := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, thick))
	draw_rect(rect.grow(2.0), Color(0.04, 0.04, 0.06, 0.92))
	var color: Color = Color("6fc1ff") if kind in HERO_KINDS else Color("e6664f")
	draw_rect(Rect2(rect.position, Vector2(width * clampf(bar["share"], 0.0, 1.0), thick)), color)
	if kind == "ram":
		# Отметка половины: там ломается обшивка.
		draw_line(at + Vector2(0, -1), at + Vector2(0, thick + 1), Color.WHITE, 2.0)
	var c: Vector2 = at + Vector2(0, -12)
	if bar["held"]:
		# Скрещённые мечи: враг удержан.
		draw_circle(c, 9.0, Color(0.04, 0.04, 0.06, 0.92))
		for dx: float in [-5.0, 5.0]:
			draw_line(c + Vector2(dx, -5), c + Vector2(-dx, 5), Color("ffd66b"), 2.0, true)
			draw_line(c + Vector2(-dx * 1.0, 1), c + Vector2(-dx * 0.4, 6), Color("ffd66b"), 2.0,
				true)
	elif bar["mode"] == "hunt" or bar["mode"] == "attack_tower":
		# Кирка: враг идёт на башню.
		draw_circle(c, 11.0, Color("e0862c"))
		draw_line(c + Vector2(-4, 6), c + Vector2(3, -3), OUTLINE, 3.0, true)
		draw_arc(c + Vector2(-1, 1), 7.0, -PI * 0.75, PI * 0.25, 12, OUTLINE, 3.0, true)
	elif bar["mode"] == "taunt":
		# Восклицательный знак: враг отвечает на «Вызов».
		draw_circle(c, 11.0, Color("d9503f"))
		draw_line(c + Vector2(0, -6), c + Vector2(0, 2), Color.WHITE, 3.5)
		draw_circle(c + Vector2(0, 6), 2.0, Color.WHITE)


func _draw_tower_bar(tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var at: Vector2 = iso.to_screen(Vector2(tower.cell), TOWER_BAR_HEIGHT)
	var width: float = 46.0 * iso.zoom
	var rect := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, 7.0))
	draw_rect(rect.grow(2.0), Color(0.04, 0.04, 0.06, 0.92))
	var share: float = clampf(tower.hp / tower.max_hp, 0.0, 1.0)
	var color: Color = UiTheme.GOOD if share > 0.5 else UiTheme.GOLD if share > 0.25 \
		else UiTheme.DANGER
	draw_rect(Rect2(rect.position, Vector2(width * share, 7.0)), color)


func _linked_tower() -> RefCounted:
	return main.sim.find_tower(main.sim.link_target_id)


func _draw_link_line(hero_pos: Vector2) -> void:
	var tower: RefCounted = _linked_tower()
	if tower == null:
		return
	var iso: RefCounted = main.iso
	var from: Vector2 = iso.to_screen(hero_pos)
	var to: Vector2 = iso.to_screen(Vector2(tower.cell))
	if main.sim.link_active:
		draw_line(from, to, Color(0.3, 0.75, 1.0, 0.45), 9.0, true)
		draw_line(from, to, Color("d6f3ff"), 3.0, true)
	else:
		draw_dashed_line(from, to, Color("d6f3ff"), 3.0, 10.0)


# Звено над связанной башней.
func _draw_link_icon() -> void:
	var tower: RefCounted = _linked_tower()
	if tower == null:
		return
	var height: float = 90.0 if tower.hp < tower.max_hp else 68.0
	var at: Vector2 = main.iso.to_screen(Vector2(tower.cell), height)
	var color: Color = Color("9fe4ff") if main.sim.link_active else Color("8d93a3")
	draw_circle(at, 15.0, Color(0.04, 0.04, 0.06, 0.92))
	draw_arc(at + Vector2(-4, 3), 6.0, 0.0, TAU, 16, color, 3.0, true)
	draw_arc(at + Vector2(4, -3), 6.0, 0.0, TAU, 16, color, 3.0, true)


# Галочка или крест поверх всего на клетке предпросмотра.
func _draw_preview_mark() -> void:
	var preview: Dictionary = main.ui_state.get("build_preview", {})
	if preview.is_empty():
		return
	var at: Vector2 = main.iso.to_screen(Vector2(preview["cell"] as Vector2i), 30.0)
	draw_circle(at, 16.0, Color(0.04, 0.04, 0.06, 0.92))
	if preview["ok"]:
		draw_polyline(PackedVector2Array([at + Vector2(-8, 0), at + Vector2(-2, 7),
			at + Vector2(9, -6)]), Color("8fe07a"), 4.0, true)
	else:
		draw_line(at + Vector2(-7, -7), at + Vector2(7, 7), Color("ff6a55"), 4.0, true)
		draw_line(at + Vector2(7, -7), at + Vector2(-7, 7), Color("ff6a55"), 4.0, true)


# Где на экране стоит знак атаки линии: снаружи входа, внутри области поля.
func warning_rect(lane: int, types: int) -> Rect2:
	var iso: RefCounted = main.iso
	var size := Vector2(maxf(148.0, 16.0 + types * 38.0), 82.0)
	var start: Vector2 = main.sim.map.pos_at(0.0, lane)
	var center: Vector2 = iso.to_screen(start) + Vector2(128.0, 32.0) * iso.zoom
	var view: Vector2 = get_viewport_rect().size
	var margins: Dictionary = UiTheme.safe_margins(get_viewport())
	var low := Vector2(margins["left"], margins["top"] + UiTheme.TOP_BAR + 8.0)
	var high := Vector2(view.x - margins["right"],
		view.y - maxf(UiTheme.BOTTOM_BAR, margins["bottom"] + 80.0) - 6.0)
	return Rect2((center - size * 0.5).clamp(low, high - size), size)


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
		draw_rect(rect.grow(2.0 + pulse * 5.0), Color(1.0, 0.75, 0.2, 0.25 + 0.3 * pulse))
		draw_rect(rect, Color(0.09, 0.07, 0.07, 0.95))
		draw_rect(rect, Color("ffd04a"), false, 3.0)
		var step: float = rect.size.x / types.size()
		for i in range(types.size()):
			var scale_value: float = 0.45 if types[i] == "ram" else 0.6
			draw_set_transform(rect.position + Vector2(step * (i + 0.5), 46.0), 0.0,
				Vector2(-scale_value, scale_value))
			draw_figure(self, types[i])
		draw_set_transform(Vector2.ZERO)
		var start: Vector2 = sim.map.pos_at(0.0, lane)
		var inward: Vector2 = (iso.to_screen(sim.map.pos_at(1.0, lane))
			- iso.to_screen(start)).normalized()
		_arrow(rect.position + Vector2(26.0, 65.0), inward, 15.0)
		var text: String = "1-я волна" if sim.phase == "ready" else "%d с" % ceili(warning["in"])
		draw_string(font, rect.position + Vector2(44.0, 73.0), text, HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x - 50.0, 22 if sim.phase != "ready" else 18, Color("ffe08a"))
		# Крупная стрелка на самом входе, по ходу дороги.
		_arrow(iso.to_screen(start) + inward * pulse * 10.0, inward, 24.0 * iso.zoom)


func _arrow(at: Vector2, dir: Vector2, size: float) -> void:
	var side: Vector2 = dir.orthogonal() * size * 0.75
	var points := PackedVector2Array([at + dir * size, at - dir * size * 0.6 + side,
		at - dir * size * 0.2, at - dir * size * 0.6 - side])
	draw_colored_polygon(points, Color("ffd04a"))
	points.append(points[0])
	draw_polyline(points, OUTLINE, 2.0, true)
