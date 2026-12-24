# godot --headless --path . -s tests/run_tests.gd [-- фильтр_файла]
extends SceneTree


class ErrorCatcher extends Logger:
	var count: int = 0
	var last: String = ""

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_WARNING:
			return
		count += 1
		last = "%s (%s:%d)" % [rationale if rationale != "" else code, file, line]

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _catcher := ErrorCatcher.new()


func _initialize() -> void:
	OS.add_logger(_catcher)
	# Тестам сцены нужно готовое дерево; дальше они могут ждать кадры через await.
	await process_frame
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var filter: String = args[0] if not args.is_empty() else ""
	var passed: int = 0
	var failed: int = 0
	var files: PackedStringArray = DirAccess.get_files_at("res://tests")
	files.sort()
	for file in files:
		if not (file.begins_with("test_") and file.ends_with(".gd")) or file == "test_case.gd":
			continue
		if filter != "" and not file.contains(filter):
			continue
		var errors_before: int = _catcher.count
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate() or _catcher.count != errors_before:
			print("FAIL %s: не компилируется. %s" % [file, _catcher.last])
			failed += 1
			continue
		for method: Dictionary in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			errors_before = _catcher.count
			var test: RefCounted = script.new()
			# Обычный тест возвращается сразу, асинхронный — после своего последнего await.
			await test.call(name)
			var problems: Array = test.errors.duplicate()
			if _catcher.count != errors_before:
				problems.append("ошибка выполнения: " + _catcher.last)
			if problems.is_empty():
				passed += 1
				print("PASS %s: %s" % [file, name])
			else:
				failed += 1
				print("FAIL %s: %s" % [file, name])
				for problem: String in problems:
					print("     " + problem)
	print("Итог: пройдено %d, провалено %d" % [passed, failed])
	if passed + failed == 0:
		print("FAIL: тесты не найдены")
	OS.remove_logger(_catcher)
	quit(0 if failed == 0 and passed > 0 else 1)
