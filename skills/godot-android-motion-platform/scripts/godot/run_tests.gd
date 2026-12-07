extends SceneTree
## Minimal headless test runner, no addon (from PolyDock app/tests/run_tests.gd).
##   godot --headless --path app --import            # first: registers new class_names
##   godot --headless --path app -s res://tests/run_tests.gd [-- filter]
## Discovers `test_*.gd` under ROOTS (recursively). A test script is any RefCounted or Node with
## `var t` (an Asserter is injected) and methods named `test_*`; optional before_each()/after_each();
## `await` inside tests works. Node tests are added to the tree (use for scene/flow tests).
## Exit code 0/1. Wrap it in tools/test.sh that also fails on "SCRIPT ERROR|Parse Error".

const ROOTS := ["res://tests", "res://cartridges"]
var _failures: Array[String] = []
var _passed := 0


class Asserter:
	var failures: Array[String] = []

	func ok(cond: bool, msg: String = "") -> void:
		if not cond:
			failures.append("expected true. " + msg)

	func eq(actual: Variant, expected: Variant, msg: String = "") -> void:
		if not _equal(actual, expected):
			failures.append("expected %s, got %s. %s" % [var_to_str(expected), var_to_str(actual), msg])

	func near(actual: float, expected: float, eps: float = 1e-4, msg: String = "") -> void:
		if absf(actual - expected) > eps:
			failures.append("expected %f ± %f, got %f. %s" % [expected, eps, actual, msg])

	func vec_near(actual: Variant, expected: Variant, eps: float = 1e-4, msg: String = "") -> void:
		var diff: float = (actual - expected).length() if actual is Vector3 or actual is Vector2 else _quat_dist(actual, expected)
		if diff > eps:
			failures.append("expected %s ± %f, got %s. %s" % [expected, eps, actual, msg])

	func is_null(v: Variant, msg: String = "") -> void:
		if v != null:
			failures.append("expected null, got %s. %s" % [v, msg])

	func not_null(v: Variant, msg: String = "") -> void:
		if v == null:
			failures.append("expected non-null. " + msg)

	func fail(msg: String) -> void:
		failures.append(msg)

	static func _quat_dist(a: Quaternion, b: Quaternion) -> float:
		# q and -q are the same rotation.
		return minf((a - b).length(), (a + b).length())

	static func _equal(a: Variant, b: Variant) -> bool:
		if typeof(a) == TYPE_FLOAT or typeof(b) == TYPE_FLOAT:
			return typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT] and is_equal_approx(float(a), float(b))
		return typeof(a) == typeof(b) and a == b


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var files: Array[String] = []
	for root in ROOTS:
		_collect(root, files)
	files.sort()
	for path in files:
		if filter != "" and not path.contains(filter):
			continue
		await _run_file(path)
	print("")
	if _failures.is_empty():
		print("PASS: %d tests" % _passed)
		quit(0)
	else:
		for f in _failures:
			printerr(f)
		print("FAIL: %d failed, %d passed" % [_failures.size(), _passed])
		quit(1)


func _collect(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_collect(dir_path.path_join(sub), out)
	for file in dir.get_files():
		if file.begins_with("test_") and file.ends_with(".gd"):
			out.append(dir_path.path_join(file))


func _run_file(path: String) -> void:
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		_failures.append("%s: failed to load (parse error?)" % path)
		return
	var methods: Array[String] = []
	for m in script.get_script_method_list():
		if m.name.begins_with("test_") and not methods.has(m.name):
			methods.append(m.name)
	print("%s (%d)" % [path, methods.size()])
	for method in methods:
		var inst: Object = script.new()
		var asserter := Asserter.new()
		if "t" in inst:
			inst.t = asserter
		if inst is Node:
			root.add_child(inst)
		if inst.has_method("before_each"):
			await inst.before_each()
		await inst.call(method)
		if inst.has_method("after_each"):
			await inst.after_each()
		if inst is Node:
			inst.queue_free()
		if asserter.failures.is_empty():
			_passed += 1
			print("  ok   %s" % method)
		else:
			print("  FAIL %s" % method)
			for f in asserter.failures:
				_failures.append("%s::%s — %s" % [path, method, f])
