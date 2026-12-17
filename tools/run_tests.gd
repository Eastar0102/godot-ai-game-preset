extends SceneTree
## Headless test runner: godot --headless --path . -s res://tools/run_tests.gd
## Runs every test_* method in tests/test_*.gd. Exit code 0 = all passed.


func _initialize() -> void:
	var passed := 0
	var failed := 0
	var files := DirAccess.get_files_at("res://tests")
	files.sort()
	for file in files:
		if not (file.begins_with("test_") and file.ends_with(".gd")) or file == "test_case.gd":
			continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			print("FAIL  %s  (could not load script)" % file)
			failed += 1
			continue
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			var inst: Object = script.new()
			inst.call(name)
			if inst.failures.is_empty():
				passed += 1
				print("ok    %s::%s" % [file, name])
			else:
				failed += 1
				print("FAIL  %s::%s" % [file, name])
				for msg in inst.failures:
					print("        ", msg)
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
