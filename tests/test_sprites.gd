# Спрайты: atlas.json, выбор направления и кадра, набор листов миссии, импорт.
extends "res://tests/test_case.gd"

const Sprites = preload("res://game/sprites.gd")
const Balance = preload("res://sim/balance.gd")
const Iso = preload("res://game/iso.gd")
const FieldView = preload("res://game/field_view.gd")

const MISSIONS: Array[String] = ["gates", "bridges_north", "bridges_south", "siege"]


func test_direction_follows_atlas_rule() -> void:
	assert_eq(Sprites.direction(Vector2(1, 0), 8), 0)
	assert_eq(Sprites.direction(Vector2(1, 1), 8), 1)
	assert_eq(Sprites.direction(Vector2(0, 1), 8), 2)
	assert_eq(Sprites.direction(Vector2(-1, 0), 8), 4)
	assert_eq(Sprites.direction(Vector2(0, -1), 8), 6)
	assert_eq(Sprites.direction(Vector2(1, -1), 8), 7)
	assert_eq(Sprites.direction(Vector2(0, 1), 16), 4)


func test_turn_does_not_jitter_on_sector_border() -> void:
	var border: float = TAU / 16.0
	assert_eq(Sprites.turn(0, Vector2.from_angle(border + 0.03), 8), 0, "держит прежнее")
	assert_eq(Sprites.turn(1, Vector2.from_angle(border - 0.03), 8), 1, "и с другой стороны")
	assert_eq(Sprites.turn(0, Vector2.from_angle(border * 2.0), 8), 1, "настоящий поворот")
	assert_eq(Sprites.turn(-1, Vector2.from_angle(border + 0.03), 8), 1, "без прежнего")
	assert_eq(Sprites.turn(5, Vector2.ZERO, 8), 5, "на месте не крутится")


func test_atlas_frames_fit_sheets() -> void:
	var sprites := Sprites.new()
	assert_true(sprites.atlas.size() > 0, "atlas.json прочитан")
	for key: String in sprites.atlas:
		var data: Dictionary = sprites.entry(key)
		assert_true(sprites.has(key), "нет файла " + key)
		var sheet: Texture2D = sprites.texture(key)
		if sheet == null or not data.has("frame"):
			continue
		var full := Rect2(Vector2.ZERO, sheet.get_size())
		var last: Rect2 = sprites.source_rect(key, int(data["directions"]) - 1,
			int(data["columns"]) - 1)
		assert_true(full.encloses(last), "%s: кадр %s за листом %s" % [key, last, full])


func test_anchor_lands_on_point() -> void:
	var sprites := Sprites.new()
	var data: Dictionary = sprites.entry("units/guardian")
	var rect: Rect2 = sprites.dest_rect("units/guardian", Vector2(100, 200), 2.0)
	var anchor: Vector2 = Vector2(data["anchor"][0], data["anchor"][1]) * float(data["scale"]) * 2.0
	assert_eq(rect.position + anchor, Vector2(100, 200))
	assert_eq(sprites.column("units/guardian", "walk", 7), 2, "кадры по кругу")
	assert_eq(sprites.column("units/guardian", "idle"), 0)


func test_mission_sheets_only() -> void:
	var balance: Dictionary = Balance.load_balance()
	var sprites := Sprites.new()
	var keys: Array[String] = sprites.mission_keys(balance, "gates")
	assert_true("units/infantry" in keys and "units/guardian" in keys)
	assert_false("units/archer" in keys, "стрелка в первой миссии нет")
	assert_false("towers/ballista_1_base" in keys, "баллисты в первой миссии нет")
	assert_false("towers/crossbow_3_base" in keys, "предел уровня")
	sprites.load_mission(balance, "gates")
	for path: Variant in sprites.loaded_keys():
		assert_true(path in keys, "лишний лист %s" % path)


func test_every_mission_has_all_sprites() -> void:
	var balance: Dictionary = Balance.load_balance()
	var sprites := Sprites.new()
	for mission: String in MISSIONS:
		for key: String in sprites.mission_keys(balance, mission):
			assert_true(sprites.has(key), "%s: нет %s" % [mission, key])


# Без mipmaps фигуры при уменьшении «сыплются».
func test_imports_have_mipmaps() -> void:
	var sprites := Sprites.new()
	for key: String in sprites.atlas:
		# Только спрайты поля боя: у экранов свои картинки.
		if not key.get_slice("/", 0) in ["units", "towers", "walls", "maps"]:
			continue
		var path: String = "res://assets/%s.import" % sprites.entry(key)["file"]
		var text: String = FileAccess.get_file_as_string(path)
		assert_true(text.contains("mipmaps/generate=true"), path)
		if key.begins_with("units/") or key.begins_with("towers/"):
			assert_true(text.contains("compress/mode=2"), "без VRAM-сжатия: " + path)


func test_gate_states() -> void:
	assert_eq(FieldView.gate_state(0.0), 0)
	assert_eq(FieldView.gate_state(0.3), 1)
	assert_eq(FieldView.gate_state(0.6), 2)
	assert_eq(FieldView.gate_state(1.0), 3)
