# Страж, враги, башни, полосы здоровья, выстрелы и связь.
extends Node2D

const UiTheme = preload("res://game/ui_theme.gd")

const OUTLINE := Color("141218")
const SKIN := Color("d9a57a")
const STEEL := Color("b7bfcc")
const WOOD := Color("7a5433")
const TRACER_TIME: float = 0.15
const ANIM_TIME: float = 0.25

var main: Node
var _prev: Dictionary = {}  # id → позиция до последнего шага; -1 — страж
var _last_pos: Dictionary = {}
var _cooldowns: Dictionary = {}
var _attack: Dictionary = {}
var _flash: Dictionary = {}
var _recoil: Dictionary = {}
var _aim: Dictionary = {}  # id башни → точка цели в клетках
var _face: Dictionary = {}
var _walk: Dictionary = {}
var _tracers: Array[Dictionary] = []
var _clock: float = 0.0


func setup(p_main: Node) -> void:
	main = p_main
	main.sim_event.connect(_on_event)
	main.battle_restarted.connect(reset)


func reset() -> void:
	for store: Dictionary in [_prev, _last_pos, _cooldowns, _attack, _flash, _recoil, _aim, _face, _walk]:
		store.clear()
	_tracers.clear()
	queue_redraw()


# Вызывается перед каждым шагом: позиции для интерполяции.
func snapshot() -> void:
	var sim: RefCounted = main.sim
	_prev.clear()
	_prev[-1] = sim.hero.pos
	for enemy: RefCounted in sim.enemies:
		_prev[enemy.id] = enemy.pos
		_last_pos[enemy.id] = enemy.pos
		_cooldowns[enemy.id] = enemy.attack_cd


# После шага: замах врага виден по перезарядке удара.
func after_step() -> void:
	for enemy: RefCounted in main.sim.enemies:
		_last_pos[enemy.id] = enemy.pos
		if enemy.held and _cooldowns.has(enemy.id) and enemy.attack_cd > _cooldowns[enemy.id] + 0.01:
			_attack[enemy.id] = ANIM_TIME


# Время эффектов стоит, пока стоит бой.
func advance(delta: float) -> void:
	_clock += delta
	for timers: Dictionary in [_attack, _flash, _recoil]:
		for key: Variant in timers.keys():
			timers[key] -= delta
			if timers[key] <= 0.0:
				timers.erase(key)
	for tracer: Dictionary in _tracers:
		tracer["left"] -= delta
	_tracers = _tracers.filter(func(t: Dictionary) -> bool: return t["left"] > 0.0)


func _process(_delta: float) -> void:
	queue_redraw()


func _on_event(event: Dictionary) -> void:
	match event["type"]:
		"shot":
			var id: int = event["tower_id"]
			var from: Vector2 = event["from"]
			var to: Vector2 = event["to"]
			_aim[id] = to
			_recoil[id] = ANIM_TIME
			if event["pierce"]:
				var second: Vector2 = _last_pos.get(event["target_ids"][1], to)
				if from.distance_to(second) > from.distance_to(to):
					_tracers.append({"points": [from, to, second], "pierce": true, "left": TRACER_TIME})
				else:
					_tracers.append({"points": [from, second, to], "pierce": true, "left": TRACER_TIME})
			else:
				_tracers.append({"points": [from, to], "pierce": false, "left": TRACER_TIME})
		"hero_attack":
			_attack[-1] = ANIM_TIME
			var target: Vector2 = _last_pos.get(event["target_id"], main.sim.hero.pos)
			_face[-1] = _facing(main.sim.hero.pos, target, _face.get(-1, 1.0))
		"enemy_hit":
			_flash[event["id"]] = 0.1
		"hero_hit":
			_flash[-1] = 0.1


func _facing(from: Vector2, to: Vector2, fallback: float) -> float:
	var screen_dx: float = (to.x - from.x) - (to.y - from.y)
	if absf(screen_dx) < 0.001:
		return fallback
	return signf(screen_dx)


func _shown(id: int, pos: Vector2) -> Vector2:
	return (_prev.get(id, pos) as Vector2).lerp(pos, main.alpha())


func _draw() -> void:
	if main == null or main.sim == null:
		return
	var sim: RefCounted = main.sim
	var items: Array[Dictionary] = main.field_view.depth_props()
	for tower: RefCounted in sim.towers:
		items.append({"depth": float(tower.cell.x + tower.cell.y), "draw": _draw_tower.bind(tower)})
	var bars: Array[Dictionary] = []
	var hero_pos: Vector2 = _shown(-1, sim.hero.pos)
	if sim.hero.alive:
		items.append({"depth": hero_pos.x + hero_pos.y + 0.01, "draw": _draw_unit.bind("hero", -1, hero_pos)})
		bars.append({"pos": hero_pos, "kind": "hero", "share": sim.hero.hp / sim.hero.max_hp, "held": false})
	else:
		items.append({"depth": hero_pos.x + hero_pos.y - 0.3, "draw": _draw_fallen.bind(hero_pos)})
	for enemy: RefCounted in sim.enemies:
		var pos: Vector2 = _shown(enemy.id, enemy.pos)
		# Удержанные смещаются к своей стороне, чтобы не слипаться со стражем.
		if enemy.held:
			var away: Vector2 = sim.map.pos_at(maxf(0.0, enemy.dist - 0.5)) - enemy.pos
			var slot: int = sim.hero.held_ids.find(enemy.id)
			var side := Vector2(-away.y, away.x).normalized()
			pos += away.normalized() * 0.42 + side * (0.48 if slot == 1 else -0.22)
			_face[enemy.id] = _facing(pos, hero_pos, _face.get(enemy.id, 1.0))
		else:
			var ahead: Vector2 = sim.map.pos_at(enemy.dist + 0.3)
			_face[enemy.id] = _facing(enemy.pos, ahead, _face.get(enemy.id, 1.0))
		items.append({"depth": pos.x + pos.y, "draw": _draw_unit.bind(enemy.type, enemy.id, pos)})
		bars.append({"pos": pos, "kind": enemy.type, "share": enemy.hp / enemy.max_hp, "held": enemy.held})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["depth"] < b["depth"])
	_draw_link_line(hero_pos)
	for item: Dictionary in items:
		(item["draw"] as Callable).call(self)
		draw_set_transform(Vector2.ZERO)
	# Таблички уровня — поверх фигур: соседняя башня их не закрывает.
	for tower: RefCounted in sim.towers:
		if tower.level >= 2:
			_draw_level_plate(tower)
	_draw_tracers()
	for bar: Dictionary in bars:
		_draw_bar(bar)
	_draw_link_icon()
	_draw_preview_mark()


func _draw_unit(_canvas: CanvasItem, kind: String, id: int, pos: Vector2) -> void:
	var iso: RefCounted = main.iso
	var sim: RefCounted = main.sim
	var moving: bool = sim.hero.moving if id == -1 else not _is_held(id)
	if id == -1 and sim.hero.moving and not sim.hero.path.is_empty():
		_face[-1] = _facing(sim.hero.pos, sim.hero.path[0], _face.get(-1, 1.0))
	var step: float = 0.0
	if moving:
		var speed: float = main.balance["hero"]["speed"] if id == -1 else main.balance["enemies"][kind]["speed"]
		step = sin((sim.time + main.alpha() * sim.DT + float(_clock if id == -1 else 0.0)) * speed * 7.0 + id)
	var lunge: float = sin((_attack.get(id, 0.0) / ANIM_TIME) * PI) * 8.0 if _attack.has(id) else 0.0
	var face: float = _face.get(id, 1.0)
	var feet: Vector2 = iso.to_screen(pos)
	draw_set_transform(feet, 0.0, Vector2.ONE * iso.zoom)
	_oval(self, Vector2.ZERO, Vector2(19.0 if kind == "knight" or kind == "hero" else 14.0, 7.0), Color(0, 0, 0, 0.4))
	draw_set_transform(feet + Vector2(lunge * face, -absf(step) * 2.0) * iso.zoom, 0.0,
		Vector2(face, 1.0) * iso.zoom)
	draw_figure(self, kind, step, lunge / 8.0)
	if _flash.has(id):
		draw_circle(Vector2(0.0, -24.0), 9.0, Color(1.0, 0.95, 0.8, 0.55))


func _is_held(id: int) -> bool:
	return main.sim.hero.held_ids.has(id)


static func _poly(c: CanvasItem, points: Array, fill: Color) -> void:
	var packed := PackedVector2Array(points)
	c.draw_colored_polygon(packed, fill)
	packed.append(packed[0])
	c.draw_polyline(packed, OUTLINE, 1.5, true)


static func _oval(c: CanvasItem, center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(20):
		points.append(center + Vector2.from_angle(TAU * i / 20.0) * radius)
	c.draw_colored_polygon(points, color)


static func _disc(c: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	c.draw_circle(center, radius + 1.5, OUTLINE)
	c.draw_circle(center, radius, color)


static func _limb(c: CanvasItem, from: Vector2, to: Vector2, width: float, color: Color) -> void:
	c.draw_line(from, to, OUTLINE, width + 3.0, true)
	c.draw_line(from, to, color, width, true)


# Фигура смотрит вправо, начало координат — у ног. step −1…1, strike 0…1.
static func draw_figure(c: CanvasItem, kind: String, step: float = 0.0, strike: float = 0.0) -> void:
	match kind:
		"hero":
			_limb(c, Vector2(-5, -18), Vector2(-6 - step * 6, -1), 6.0, Color("39415a"))
			_limb(c, Vector2(5, -18), Vector2(6 + step * 6, -1), 6.0, Color("4a5470"))
			_poly(c, [Vector2(-6, -44), Vector2(-22 - absf(step) * 3, -8), Vector2(-8, -12), Vector2(2, -40)], UiTheme.HERO_BLUE)
			_poly(c, [Vector2(-10, -42), Vector2(10, -42), Vector2(9, -16), Vector2(-9, -16)], STEEL)
			c.draw_line(Vector2(-9, -24), Vector2(9, -24), Color("e8c14d"), 3.0)
			_disc(c, Vector2(0, -50), 9.0, STEEL)
			c.draw_line(Vector2(0, -51), Vector2(9, -51), OUTLINE, 3.0)
			_poly(c, [Vector2(-9, -56), Vector2(-3, -68), Vector2(7, -59), Vector2(0, -58)], UiTheme.HERO_BLUE)
			var tip: Vector2 = Vector2(-10, -66).lerp(Vector2(34, -34), strike)
			_limb(c, Vector2(-8, -36), tip, 4.0, Color("e8edf5"))
			_poly(c, [Vector2(3, -40), Vector2(21, -40), Vector2(20, -22), Vector2(12, -10), Vector2(4, -22)], UiTheme.HERO_BLUE)
			c.draw_line(Vector2(12, -37), Vector2(12, -15), Color("e8c14d"), 3.0)
			c.draw_line(Vector2(6, -30), Vector2(18, -30), Color("e8c14d"), 3.0)
		"infantry":
			_limb(c, Vector2(-4, -14), Vector2(-5 - step * 5, -1), 4.0, Color("4a3a30"))
			_limb(c, Vector2(4, -14), Vector2(5 + step * 5, -1), 4.0, Color("5a4638"))
			_limb(c, Vector2(-8 + strike * 8, -8), Vector2(8 + strike * 14, -54 + strike * 16), 2.5, WOOD)
			_poly(c, [Vector2(8 + strike * 14, -54 + strike * 16), Vector2(7 + strike * 14, -62 + strike * 16),
				Vector2(14 + strike * 14, -59 + strike * 16)], STEEL)
			_poly(c, [Vector2(-7, -32), Vector2(7, -32), Vector2(8, -12), Vector2(-8, -12)], Color("a8473a"))
			_disc(c, Vector2(0, -38), 6.5, SKIN)
			_poly(c, [Vector2(-8, -39), Vector2(0, -50), Vector2(8, -39)], STEEL)
			_disc(c, Vector2(8, -22), 9.0, Color("8a6a42"))
			c.draw_circle(Vector2(8, -22), 3.0, STEEL)
		"runner":
			_limb(c, Vector2(-5, -15), Vector2(-12 - step * 9, -1), 4.0, Color("2f3527"))
			_limb(c, Vector2(1, -15), Vector2(6 + step * 9, -1), 4.0, Color("3c4431"))
			_poly(c, [Vector2(-10, -16), Vector2(2, -13), Vector2(17, -28), Vector2(5, -34)], Color("7d8a45"))
			_disc(c, Vector2(15, -33), 5.0, SKIN)
			_poly(c, [Vector2(1, -34), Vector2(12, -44), Vector2(22, -36), Vector2(14, -37), Vector2(10, -28)], Color("5b6533"))
			_limb(c, Vector2(5, -24), Vector2(19 + strike * 9, -18), 3.0, SKIN)
			c.draw_line(Vector2(19 + strike * 9, -18), Vector2(28 + strike * 9, -21), Color("e8edf5"), 2.5)
		"knight":
			_limb(c, Vector2(-7, -18), Vector2(-9 - step * 4, -1), 8.0, Color("33343d"))
			_limb(c, Vector2(7, -18), Vector2(9 + step * 4, -1), 8.0, Color("41424d"))
			_limb(c, Vector2(-12, -34), Vector2(-16, -62).lerp(Vector2(30, -44), strike), 5.0, Color("8d929e"))
			_poly(c, [Vector2(-17, -44), Vector2(15, -44), Vector2(12, -14), Vector2(-14, -14)], Color("5b5f6d"))
			c.draw_circle(Vector2(-14, -42), 7.0, Color("777c8a"))
			_poly(c, [Vector2(-9, -62), Vector2(9, -62), Vector2(10, -43), Vector2(-10, -43)], Color("70757f"))
			c.draw_line(Vector2(-3, -53), Vector2(10, -53), OUTLINE, 3.5)
			c.draw_line(Vector2(4, -53), Vector2(4, -45), OUTLINE, 2.5)
			_poly(c, [Vector2(4, -46), Vector2(24, -46), Vector2(24, -6), Vector2(4, -6)], Color("7d2f2b"))
			c.draw_line(Vector2(14, -43), Vector2(14, -9), STEEL, 3.0)
			c.draw_line(Vector2(7, -32), Vector2(21, -32), STEEL, 3.0)


# Лежащее тело и щит погибшего стража.
func _draw_fallen(_canvas: CanvasItem, pos: Vector2) -> void:
	var iso: RefCounted = main.iso
	draw_set_transform(iso.to_screen(pos), 0.0, Vector2.ONE * iso.zoom)
	_oval(self, Vector2(0, 0), Vector2(30, 11), Color(0, 0, 0, 0.35))
	_poly(self, [Vector2(-20, -8), Vector2(6, -12), Vector2(14, 4), Vector2(-24, 3)], UiTheme.HERO_BLUE.darkened(0.3))
	_limb(self, Vector2(-14, -4), Vector2(8, -5), 9.0, STEEL.darkened(0.3))
	_disc(self, Vector2(17, -6), 7.0, STEEL.darkened(0.2))
	_limb(self, Vector2(-30, 8), Vector2(-4, 10), 3.0, Color("cfd5e0"))
	_poly(self, [Vector2(8, -2), Vector2(27, 1), Vector2(22, 12), Vector2(9, 11)], UiTheme.HERO_BLUE)
	draw_line(Vector2(17, 1), Vector2(15, 9), Color("e8c14d"), 2.5)


func _draw_tower(_canvas: CanvasItem, tower: RefCounted) -> void:
	var iso: RefCounted = main.iso
	var base: Vector2 = iso.to_screen(Vector2(tower.cell))
	var upgraded: bool = tower.level >= 2
	draw_set_transform(base, 0.0, Vector2.ONE * iso.zoom)
	_oval(self, Vector2.ZERO, Vector2(30, 13), Color(0, 0, 0, 0.4))
	_limb(self, Vector2(-18, 0), Vector2(-8, -20), 6.0, WOOD.darkened(0.15))
	_limb(self, Vector2(18, 0), Vector2(8, -20), 6.0, WOOD)
	_limb(self, Vector2(0, 8), Vector2(0, -20), 6.0, WOOD.lightened(0.08))
	_poly(self, [Vector2(-19, -22), Vector2(0, -31), Vector2(19, -22), Vector2(0, -13)], WOOD.lightened(0.18))
	if upgraded:
		_poly(self, [Vector2(-19, -22), Vector2(0, -13), Vector2(0, -7), Vector2(-19, -16)], STEEL.darkened(0.25))
		_poly(self, [Vector2(0, -13), Vector2(19, -22), Vector2(19, -16), Vector2(0, -7)], STEEL)
	var aim: Vector2 = _aim.get(tower.id, Vector2(tower.cell) + Vector2(0, -1))
	var pivot := Vector2(0, -29)
	var dir: Vector2 = (iso.to_screen(aim) - base).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.RIGHT
	var side := dir.orthogonal()
	var kick: float = _recoil.get(tower.id, 0.0) / ANIM_TIME * 6.0
	var at: Vector2 = pivot - dir * kick
	_limb(self, at - dir * 17.0, at + dir * 19.0, 7.0, WOOD)
	var span: float = 21.0 if upgraded else 15.0
	var limb_color: Color = STEEL if upgraded else WOOD.lightened(0.3)
	var left: Vector2 = at + dir * 7.0 + side * span
	var right: Vector2 = at + dir * 7.0 - side * span
	_limb(self, at + dir * 17.0, left, 5.0 if upgraded else 3.5, limb_color)
	_limb(self, at + dir * 17.0, right, 5.0 if upgraded else 3.5, limb_color)
	draw_line(left, at - dir * 8.0, Color("e9e2cc"), 1.2, true)
	draw_line(right, at - dir * 8.0, Color("e9e2cc"), 1.2, true)
	draw_line(at - dir * 8.0, at + dir * 24.0, Color("2a2a30"), 2.5, true)


func _draw_level_plate(tower: RefCounted) -> void:
	draw_set_transform(main.iso.to_screen(Vector2(tower.cell)), 0.0, Vector2.ONE * main.iso.zoom)
	draw_rect(Rect2(-12, -8, 24, 20), OUTLINE)
	draw_rect(Rect2(-12, -8, 24, 20), UiTheme.GOLD, false, 1.5)
	draw_string(ThemeDB.fallback_font, Vector2(-12, 8), "II", HORIZONTAL_ALIGNMENT_CENTER, 24, 18, UiTheme.GOLD)
	draw_set_transform(Vector2.ZERO)


func _draw_tracers() -> void:
	var iso: RefCounted = main.iso
	for tracer: Dictionary in _tracers:
		var points: Array = tracer["points"]
		var line := PackedVector2Array([iso.to_screen(points[0], 29.0)])
		for i in range(1, points.size()):
			line.append(iso.to_screen(points[i], 24.0))
		var last: Vector2 = line[line.size() - 1]
		var dir: Vector2 = line[line.size() - 2].direction_to(last)
		if tracer["pierce"]:
			# Сквозной: широкий голубой луч с белой жилой, кольца на целях.
			draw_polyline(line, Color(0.35, 0.8, 1.0, 0.55), 9.0 * iso.zoom, true)
			draw_polyline(line, Color.WHITE, 3.0 * iso.zoom, true)
			for i in range(1, line.size()):
				draw_arc(line[i], 9.0 * iso.zoom, 0.0, TAU, 16, Color("9fe4ff"), 2.5, true)
		else:
			var tail: Vector2 = last - dir * minf(34.0 * iso.zoom, line[0].distance_to(last))
			draw_line(tail, last, OUTLINE, 4.5, true)
			draw_line(tail, last, Color("ffe6a8"), 2.0, true)


func _draw_bar(bar: Dictionary) -> void:
	var iso: RefCounted = main.iso
	var kind: String = bar["kind"]
	var heights: Dictionary = {"hero": 76.0, "infantry": 66.0, "runner": 52.0, "knight": 72.0}
	var at: Vector2 = iso.to_screen(bar["pos"], heights[kind])
	var width: float = (48.0 if kind == "hero" else 40.0 if kind == "knight" else 30.0) * iso.zoom
	var rect := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, 6.0))
	draw_rect(rect.grow(2.0), Color(0.04, 0.04, 0.06, 0.92))
	var color: Color = Color("6fc1ff") if kind == "hero" else Color("e6664f")
	draw_rect(Rect2(rect.position, Vector2(width * clampf(bar["share"], 0.0, 1.0), 6.0)), color)
	if bar["held"]:
		# Скрещённые мечи: враг удержан.
		var c: Vector2 = at + Vector2(0, -12)
		draw_circle(c, 9.0, Color(0.04, 0.04, 0.06, 0.92))
		for dx: float in [-5.0, 5.0]:
			draw_line(c + Vector2(dx, -5), c + Vector2(-dx, 5), Color("ffd66b"), 2.0, true)
			draw_line(c + Vector2(-dx * 1.0, 1), c + Vector2(-dx * 0.4, 6), Color("ffd66b"), 2.0, true)


func _linked_tower() -> RefCounted:
	for tower: RefCounted in main.sim.towers:
		if tower.id == main.sim.link_target_id:
			return tower
	return null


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
	var at: Vector2 = main.iso.to_screen(Vector2(tower.cell), 68.0)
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
		draw_polyline(PackedVector2Array([at + Vector2(-8, 0), at + Vector2(-2, 7), at + Vector2(9, -6)]),
			Color("8fe07a"), 4.0, true)
	else:
		draw_line(at + Vector2(-7, -7), at + Vector2(7, 7), Color("ff6a55"), 4.0, true)
		draw_line(at + Vector2(7, -7), at + Vector2(-7, 7), Color("ff6a55"), 4.0, true)
