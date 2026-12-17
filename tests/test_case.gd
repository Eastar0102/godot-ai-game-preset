extends RefCounted
## Minimal base class for tests. Test files: tests/test_*.gd, methods: test_*.

var failures: Array[String] = []


func assert_true(cond: bool, msg := "expected true") -> void:
	if not cond:
		failures.append(msg)


func assert_eq(actual: Variant, expected: Variant, msg := "") -> void:
	if actual != expected:
		failures.append("%s expected %s, got %s" % [msg, str(expected), str(actual)])


func assert_almost(actual: float, expected: float, eps := 0.001, msg := "") -> void:
	if absf(actual - expected) > eps:
		failures.append("%s expected ~%s, got %s" % [msg, str(expected), str(actual)])
