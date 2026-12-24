extends RefCounted

var errors: Array[String] = []


func fail(message: String) -> void:
	errors.append(message)


func assert_true(value: bool, message: String = "") -> void:
	if not value:
		fail("ожидалась истина. %s" % message)


func assert_false(value: bool, message: String = "") -> void:
	if value:
		fail("ожидалась ложь. %s" % message)


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	if typeof(actual) != typeof(expected) and not (_is_number(actual) and _is_number(expected)):
		fail("тип: получено %s, ожидалось %s. %s" % [actual, expected, message])
	elif actual != expected:
		fail("получено %s, ожидалось %s. %s" % [actual, expected, message])


func assert_near(actual: float, expected: float, tolerance: float = 0.001, message: String = "") -> void:
	if absf(actual - expected) > tolerance:
		fail("получено %f, ожидалось %f. %s" % [actual, expected, message])


func _is_number(value: Variant) -> bool:
	return value is int or value is float
