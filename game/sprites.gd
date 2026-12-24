# Спрайты из assets/: atlas.json, загрузка и кэш листов, рисование кадра.
# Кэш живёт, пока живёт объект: вместе со сценой боя листы выгружаются.
extends RefCounted

const ROOT := "res://assets/"
# Разворот фигуры меняется, только когда угол ушёл от прежнего сектора дальше
# этой доли его ширины: без дрожи на границе.
const TURN_HOLD: float = 0.62

var atlas: Dictionary = {}
# Мягкий круг и кольцо-ореол для эффектов (белые, цвет задаёт modulate).
var soft: GradientTexture2D
var halo: GradientTexture2D

var _textures: Dictionary = {}


func _init(atlas_path: String = ROOT + "atlas.json") -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(atlas_path))
	if parsed is Dictionary:
		atlas = parsed
	soft = _radial([0.0, 0.45, 1.0], [1.0, 0.7, 0.0])
	halo = _radial([0.0, 0.55, 0.82, 1.0], [0.0, 0.12, 0.85, 0.0])


static func _radial(offsets: Array, alphas: Array) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(offsets)
	gradient.colors = PackedColorArray(alphas.map(func(alpha: float) -> Color:
		return Color(1.0, 1.0, 1.0, alpha)))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	return texture


func entry(key: String) -> Dictionary:
	return atlas.get(key, {})


func has(key: String) -> bool:
	return atlas.has(key) and ResourceLoader.exists(ROOT + str(atlas[key]["file"]))


func texture(key: String) -> Texture2D:
	if not _textures.has(key):
		_textures[key] = load(ROOT + str(atlas[key]["file"])) if has(key) else null
	return _textures[key]


# Значок вида бойца или null.
func icon(kind: String) -> Texture2D:
	var path: String = ROOT + "icons/unit_%s.png" % kind
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


func loaded_keys() -> Array:
	return _textures.keys().filter(func(key: String) -> bool: return _textures[key] != null)


# Листы, нужные миссии: грузим заранее, чтобы не было рывка в бою.
func mission_keys(balance: Dictionary, mission_id: String) -> Array[String]:
	var mission: Dictionary = balance["missions"][mission_id]
	var keys: Array[String] = ["maps/" + mission_id]
	for key: String in atlas:
		if key.begins_with("walls/") or key.begins_with("maps/%s_rail_" % mission_id):
			keys.append(key)
	var units: Array = mission.get("heroes", ["guardian"]).duplicate()
	for wave: Dictionary in mission["waves"]:
		for group: Dictionary in wave.get("groups", [wave]):
			for type: String in group["pattern"]:
				if not type in units:
					units.append(type)
	if "ram" in units:
		units.append("ram2")
	for unit: String in units:
		keys.append("units/" + unit)
	var max_level: int = mission["max_level"]
	for type: String in mission["towers"]:
		var levels: Array = range(1, mini(max_level, 4) + 1).map(
			func(level: int) -> String: return str(level))
		if max_level >= 5:
			levels.append_array(balance["towers"][type]["branches"].keys())
		for level: String in levels:
			keys.append("towers/%s_%s_base" % [type, level])
			keys.append("towers/%s_%s_weapon" % [type, level])
	# Застава: один лист на уровень и ось дороги.
	for type: String in mission.get("road_towers", []):
		var levels: int = (balance["towers"][type]["levels"] as Array).size()
		for level in range(1, mini(max_level, levels) + 1):
			for axis: String in ["x", "y"]:
				keys.append("towers/%s_%d_%s" % [type, level, axis])
	return keys


func load_mission(balance: Dictionary, mission_id: String) -> void:
	for key: String in mission_keys(balance, mission_id):
		if has(key):
			texture(key)


# Строка листа для направления в клетках поля: 0 = +x, дальше к +y.
static func direction(vector: Vector2, count: int) -> int:
	return posmod(roundi(vector.angle() / (TAU / count)), count)


# То же с удержанием прежнего направления; current < 0 — прежнего нет.
static func turn(current: int, vector: Vector2, count: int) -> int:
	if vector.length_squared() < 0.000001:
		return maxi(current, 0)
	var step: float = TAU / count
	if current >= 0 and absf(angle_difference(current * step, vector.angle())) <= step * TURN_HOLD:
		return current
	return direction(vector, count)


# Столбец кадра: index по кругу внутри анимации; нет анимации — первый кадр.
func column(key: String, anim: String, index: int = 0) -> int:
	var anims: Dictionary = entry(key).get("anims", {})
	if not anims.has(anim):
		return 0
	return int(anims[anim][0]) + posmod(index, int(anims[anim][1]))


func frames(key: String, anim: String) -> int:
	var anims: Dictionary = entry(key).get("anims", {})
	return int(anims[anim][1]) if anims.has(anim) else 0


func source_rect(key: String, row: int, col: int) -> Rect2:
	var frame: Array = entry(key)["frame"]
	var size := Vector2(frame[0], frame[1])
	return Rect2(Vector2(col, row) * size, size)


# Прямоугольник на экране: опора листа встаёт в точку at.
func dest_rect(key: String, at: Vector2, zoom: float) -> Rect2:
	var data: Dictionary = entry(key)
	var size: Array = data.get("frame", data.get("size"))
	var k: float = float(data["scale"]) * zoom
	var anchor: Array = data["anchor"]
	return Rect2(at - Vector2(anchor[0], anchor[1]) * k, Vector2(size[0], size[1]) * k)


# false — спрайта нет, рисовать нечем.
func draw(canvas: CanvasItem, key: String, at: Vector2, zoom: float, row: int = 0,
		col: int = 0, modulate: Color = Color.WHITE) -> bool:
	var sheet: Texture2D = texture(key) if atlas.has(key) else null
	if sheet == null:
		return false
	var data: Dictionary = entry(key)
	if data.has("frame"):
		canvas.draw_texture_rect_region(sheet, dest_rect(key, at, zoom),
			source_rect(key, row, col), modulate)
	else:
		canvas.draw_texture_rect(sheet, dest_rect(key, at, zoom), false, modulate)
	return true


# Мягкое пятно с центром в at и полуосями radius.
func blob(canvas: CanvasItem, at: Vector2, radius: Vector2, color: Color) -> void:
	canvas.draw_texture_rect(soft, Rect2(at - radius, radius * 2.0), false, color)
