extends Node
## Compiled into CM editor binaries. Not installed in projects or export templates.
## The case format is data-only. Every operation is explicitly dispatched below.

const MAX_STEPS := 4096
const MAX_TICKS := 360000
const MAX_CASE_BYTES := 1024 * 1024
const TREE_LIMIT := 512
const NAMES := ["wait", "wait_until", "key", "action", "click", "mouse", "tree", "focus", "inspect", "expect", "capture", "sample", "profile_frames"]

class Issues extends Logger:
	var lock := Mutex.new()
	var items: Array[Dictionary] = []
	var errors := 0

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _notify: bool, kind: int, _traces: Array[ScriptBacktrace]) -> void:
		lock.lock()
		if kind != ERROR_TYPE_WARNING:
			errors += 1
		if items.size() < 128:
			items.append({"type": kind, "file": file, "line": line, "function": function, "message": (rationale if not rationale.is_empty() else code).left(1024)})
		lock.unlock()

var issues := Issues.new()
var plan: Array = []
var results: Array[Dictionary] = []
var failures: Array[Dictionary] = []
var pressed_keys := {}
var pressed_actions := {}
var output := ""
var scenario_path := ""
var tick := 0
var step_index := 0
var due := 0
var waiting_since := -1
var drawing := false
var finishing := false
var started_at := 0
var deadline := MAX_TICKS
var last_draw_tick := -1
var labels := {}

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = -100000
	process_physics_priority = -100000
	set_physics_process(false)
	OS.add_logger(issues)
	started_at = Time.get_ticks_msec()
	_begin.call_deferred()

func _exit_tree() -> void:
	OS.remove_logger(issues)

func _is_number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value)

func _whole(value: Variant, low: int, high: int) -> bool:
	return _is_number(value) and value >= low and value <= high and value == floorf(value)

func _string(value: Variant) -> bool:
	return value is String and value.length() > 0 and value.length() <= 512

func _validate(step: Dictionary) -> String:
	var op: Variant = step.get("op")
	if not _string(op) or not NAMES.has(op):
		return "Unknown or missing operation."
	if step.has("label") and not _string(step.label):
		return "Label must be a nonempty string."
	if step.has("path") and (not _string(step.path) or ":" in step.path):
		return "Invalid scene node path."
	match op:
		"wait":
			if not _whole(step.get("frames"), 1, MAX_TICKS):
				return "wait.frames must be a positive integer."
		"key", "action":
			if not _string(step.get("name")) or not step.get("down") is bool:
				return "Input needs name and boolean down."
			if op == "key" and OS.find_keycode_from_string(step.name) in [KEY_NONE, KEY_UNKNOWN]:
				return "Unknown key."
		"mouse", "click":
			if not _is_number(step.get("x")) or not _is_number(step.get("y")):
				return "Expected finite x and y."
			if op == "click" and (not step.get("down") is bool or not _whole(step.get("button", 1), 1, 3)):
				return "Click needs a boolean down and button 1, 2 or 3."
		"profile_frames":
			if not _whole(step.get("frames"), 1, 36000) or not _whole(step.get("warmup", 12), 0, 3600):
				return "profile_frames expects frames 1..36000 and warmup 0..3600."
		"capture":
			var label: String = step.get("label", "")
			if not label.is_valid_identifier() or label.length() > 80 or labels.has(label):
				return "Capture label must be a unique identifier of at most 80 characters."
			labels[label] = true
		"tree":
			if not _whole(step.get("limit", 128), 1, TREE_LIMIT) or not _whole(step.get("depth", 5), 0, 32):
				return "Expected depth 0..32 and limit 1..512."
		"expect", "inspect", "wait_until":
			if not _string(step.get("property")):
				return "Missing property."
			if op == "wait_until" and not _whole(step.get("timeout_ticks"), 1, MAX_TICKS):
				return "wait_until needs a bounded timeout_ticks."
			if op != "inspect" and not step.has("equals"):
				return "Missing equals."
			if not _is_number(step.get("tolerance", 0)) or step.get("tolerance", 0) < 0:
				return "Tolerance must be nonnegative."
	return ""

func _begin() -> void:
	scenario_path = str(get_meta(&"case_path"))
	output = str(get_meta(&"out_path"))
	if output.is_empty():
		output = "user://cm-reports"
	output = ProjectSettings.globalize_path(output).simplify_path()
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("CM_PROBE cannot create output directory ", output)
		get_tree().quit(2)
		return
	var source := FileAccess.open(scenario_path, FileAccess.READ)
	if source == null or source.get_length() > MAX_CASE_BYTES:
		_stop("Missing or oversized case file.", 2)
		return
	var parser := JSON.new()
	if parser.parse(source.get_as_text()) != OK:
		_stop("JSON line %s: %s" % [parser.get_error_line(), parser.get_error_message()], 2)
		return
	var spec: Variant = parser.data
	if not spec is Dictionary or spec.get("schema") != 1 or not spec.get("steps") is Array:
		_stop("Expected a schema 1 object with a steps array.", 2)
		return
	plan = spec.steps
	if plan.is_empty() or plan.size() > MAX_STEPS or not _whole(spec.get("timeout_ticks", MAX_TICKS), 1, MAX_TICKS):
		_stop("Expected 1..4096 steps and timeout_ticks within 1..360000.", 2)
		return
	deadline = int(spec.get("timeout_ticks", MAX_TICKS))
	for i in plan.size():
		var reason := _validate(plan[i]) if plan[i] is Dictionary else "Expected a step object."
		if not reason.is_empty():
			step_index = i
			_stop(reason, 2)
			return
	# Run before game physics. The current scene has already received _ready().
	set_physics_process(true)

func _metrics() -> Dictionary:
	return {
		"fps": Engine.get_frames_per_second(),
		"objects": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"static_bytes": int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	}

func _node_at(path: String) -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	return scene.get_node_or_null(NodePath(path))

func _visible(node: Node) -> bool:
	if node is CanvasItem or node is Node3D:
		return node.is_visible_in_tree()
	if node is CanvasLayer or node is Window:
		return node.visible
	return node.is_inside_tree()

func _describe(node: Node) -> Dictionary:
	var item := {"path": str(node.get_path()), "type": node.get_class(), "visible": _visible(node)}
	if node.get_script() is Script:
		item["script"] = node.get_script().resource_path
	if node is Node3D:
		item["xyz"] = _json_value(node.global_position)
	if node is Control:
		var rect: Rect2 = node.get_global_rect()
		item["rect"] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	if node is Label or node is Button:
		item["text"] = node.text.left(192)
	return item

func _tree(node: Node, depth: int, limit: int) -> Dictionary:
	# Breadth first, so procedural worlds cannot hide the top-level UI.
	var queue: Array[Node] = [node]
	var levels: Array[int] = [0]
	var entries: Array[Dictionary] = []
	var truncated := false
	var cursor := 0
	while cursor < queue.size():
		var current := queue[cursor]
		var level := levels[cursor]
		cursor += 1
		entries.append(_describe(current))
		if level >= depth:
			continue
		for child_index in current.get_child_count():
			if queue.size() >= limit:
				truncated = true
				break
			queue.append(current.get_child(child_index))
			levels.append(level + 1)
	return {"nodes": entries, "truncated": truncated}

func _json_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_INT, TYPE_BOOL, TYPE_STRING, TYPE_NIL:
			return value
		TYPE_FLOAT:
			return value if is_finite(value) else str(value)
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(value)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [value.x, value.y]
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return [value.x, value.y, value.z]
		TYPE_COLOR:
			return [value.r, value.g, value.b, value.a]
		_:
			return {"unsupported_type": type_string(typeof(value))}

func _equal(lhs: Variant, rhs: Variant, tolerance: float) -> bool:
	if _is_number(lhs) and _is_number(rhs):
		return absf(float(lhs) - float(rhs)) <= tolerance
	if lhs is Array and rhs is Array:
		if lhs.size() != rhs.size():
			return false
		for i in lhs.size():
			if not _equal(lhs[i], rhs[i], tolerance):
				return false
		return true
	return typeof(lhs) == typeof(rhs) and lhs == rhs

func _read(node: Node, property: String, item: Dictionary) -> bool:
	if property == "@exists":
		item["value"] = node != null
		return true
	if node == null:
		return false
	match property:
		"@visible": item["value"] = _visible(node)
		"@type": item["value"] = node.get_class()
		"@focus": item["value"] = node is Control and node.has_focus()
		_:
			if not property.is_valid_identifier() or not property in node:
				return false
			var value: Variant = _json_value(node.get(property))
			if value is Dictionary:
				return false
			item["value"] = value
	return true

func _dispatch(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	if down:
		pressed_keys[code] = true
	else:
		pressed_keys.erase(code)
	_dispatch(event)

func _action(action_name: String, down: bool) -> void:
	if down:
		pressed_actions[action_name] = true
		Input.action_press(action_name)
	else:
		pressed_actions.erase(action_name)
		Input.action_release(action_name)

func _profile_frames(item: Dictionary, frames: int, warmup: int) -> void:
	if DisplayServer.get_name() == "headless":
		_stop("Frame profiling needs a rendering display. Remove --headless.", 2)
		return
	if int(get_meta(&"fixed_fps", -1)) != -1:
		_stop("Frame profiling needs real time. Remove --fixed-fps and --write-movie.", 2)
		return
	drawing = true
	last_draw_tick = tick
	var intervals := PackedInt64Array()
	intervals.resize(frames)
	var peak_calls := 0
	var peak_primitives := 0
	var peak_video := 0
	var peak_static := 0
	var over_16 := 0
	var over_33 := 0
	var start := 0
	var previous := 0
	# Warmup is excluded. One render establishes the initial time; subsequent
	# signals bound complete intervals, independent of the physics tick count.
	for i in range(-warmup, frames + 1):
		await RenderingServer.frame_post_draw
		if finishing:
			return
		var now := Time.get_ticks_usec()
		last_draw_tick = tick
		if i < 0:
			continue
		if i == 0:
			start = now
		else:
			var elapsed := now - previous
			intervals[i - 1] = elapsed
			if elapsed * 60 > 1000000:
				over_16 += 1
			if elapsed * 30 > 1000000:
				over_33 += 1
			peak_calls = maxi(peak_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			peak_primitives = maxi(peak_primitives, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
			peak_video = maxi(peak_video, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))
			peak_static = maxi(peak_static, int(Performance.get_monitor(Performance.MEMORY_STATIC)))
		previous = now
	var duration := (previous - start) / 1000.0
	if duration <= 0.0:
		_stop("Clock did not advance during frame profiling.", 1)
		return
	intervals.sort()
	var target_size: Callable = get_meta(&"target_size")
	var pixels: Vector2 = target_size.call()
	item["profile"] = {
		"frames": frames, "warmup": warmup, "duration_ms": duration,
		"fps": frames * 1000.0 / duration, "mean_ms": duration / frames,
		"min_ms": intervals[0] / 1000.0, "max_ms": intervals[-1] / 1000.0,
		"p50_ms": intervals[ceili(frames * 0.50) - 1] / 1000.0,
		"p95_ms": intervals[ceili(frames * 0.95) - 1] / 1000.0,
		"p99_ms": intervals[ceili(frames * 0.99) - 1] / 1000.0,
		"over_60hz_budget": over_16, "over_30hz_budget": over_33,
		"peak_draw_calls": peak_calls, "peak_primitives": peak_primitives,
		"peak_video_bytes": peak_video, "peak_static_bytes": peak_static,
		"size": [pixels.x, pixels.y], "adapter": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"vsync": DisplayServer.window_get_vsync_mode(), "max_fps": Engine.max_fps
	}
	drawing = false

func _capture(item: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		_stop("Capture needs a rendering display. Remove --headless.", 2)
		return
	drawing = true
	last_draw_tick = tick
	await RenderingServer.frame_post_draw
	if finishing:
		return
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		_stop("No viewport pixels.", 1)
		return
	var filename := "%s.png" % item.label
	if image.save_png(output.path_join(filename)) != OK:
		_stop("Cannot save " + filename, 2)
		return
	item["image"] = filename
	item["size"] = [image.get_width(), image.get_height()]
	item["metrics"] = _metrics()
	var low := 1.0
	var high := 0.0
	for y in range(0, image.get_height(), maxi(1, image.get_height() / 48)):
		for x in range(0, image.get_width(), maxi(1, image.get_width() / 80)):
			var luminance := image.get_pixel(x, y).get_luminance()
			low = minf(low, luminance)
			high = maxf(high, luminance)
	item["luma_range"] = [low, high]
	drawing = false
	if high - low < 0.01:
		_stop("Viewport appears blank.", 1)

func _physics_process(_delta: float) -> void:
	tick += 1
	if finishing:
		return
	if tick > deadline:
		_stop("Scenario timed out.", 1)
		return
	if drawing:
		if tick - last_draw_tick > 300:
			_stop("Renderer did not present a frame.", 1)
		return
	if tick < due:
		return
	if step_index == plan.size():
		_finish(0)
		return
	var step: Dictionary = plan[step_index]
	var op: String = step.op
	var item := {"step": step_index, "tick": tick, "op": op, "label": step.get("label", "")}
	if waiting_since < 0:
		results.append(item)
	else:
		item = results[-1]
	match op:
		"wait_until":
			# Keep one report entry per operation, including the final observation.
			if waiting_since < 0:
				waiting_since = tick
			var path: String = step.get("path", ".")
			item["path"] = path
			item["property"] = step.property
			item["expected"] = step.equals
			item["waited_ticks"] = tick - waiting_since
			item["value"] = null
			item["readable"] = _read(_node_at(path), step.property, item)
			item["ok"] = item.readable and _equal(item.value, step.equals, step.get("tolerance", 0.0))
			if not item.ok:
				if item.waited_ticks >= step.timeout_ticks:
					_stop("Condition timed out: %s.%s" % [path, step.property], 1)
				return
			waiting_since = -1
		"wait":
			due = tick + int(step.frames)
		"sample":
			item["metrics"] = _metrics()
		"profile_frames":
			_profile_frames(item, int(step.frames), int(step.get("warmup", 12)))
		"key":
			_key(OS.find_keycode_from_string(step.name), step.down)
		"action":
			if not InputMap.has_action(step.name):
				_stop("Unknown InputMap action: " + step.name, 1)
				return
			_action(step.name, step.down)
		"mouse":
			var motion := InputEventMouseMotion.new()
			motion.relative = Vector2(step.x, step.y)
			motion.screen_relative = motion.relative
			_dispatch(motion)
		"click":
			var event := InputEventMouseButton.new()
			event.position = Vector2(step.x, step.y)
			event.global_position = event.position
			event.button_index = int(step.get("button", 1)) as MouseButton
			event.pressed = step.down
			_dispatch(event)
		"capture":
			_capture(item)
		_:
			var path: String = step.get("path", ".")
			var node := _node_at(path)
			item["path"] = path
			match op:
				"tree":
					if not node:
						_stop("Tree root not found: " + path, 1)
						return
					item["tree"] = _tree(node, int(step.get("depth", 5)), int(step.get("limit", 128)))
				"focus":
					if not node is Control or not node.is_visible_in_tree() or node.focus_mode == Control.FOCUS_NONE:
						_stop("Cannot focus: " + path, 1)
						return
					node.grab_focus()
				"inspect", "expect":
					item["property"] = step.property
					if not _read(node, step.property, item):
						_stop("Node or readable property not found: %s.%s" % [path, step.property], 1)
						return
					if op == "expect":
						item["expected"] = step.equals
						item["ok"] = _equal(item.value, step.equals, step.get("tolerance", 0.0))
						if not item.ok:
							_stop("Assertion failed: %s.%s" % [path, step.property], 1)
							return
	step_index += 1

func _stop(reason: String, code: int) -> void:
	failures.append({"step": step_index, "tick": tick, "reason": reason})
	_finish(code)

func _finish(code: int) -> void:
	if finishing:
		return
	finishing = true
	for key in pressed_keys.keys():
		_key(key, false)
	for action in pressed_actions.keys():
		_action(action, false)
	issues.lock.lock()
	var diagnostics := issues.items.duplicate()
	var error_count := issues.errors
	issues.lock.unlock()
	if error_count > 0 and code == 0:
		code = 1
	var report := {
		"schema": 1, "case": scenario_path.get_file(), "ok": code == 0, "exit_code": code,
		"engine": Engine.get_version_info(), "ticks": tick,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"elapsed_ms": Time.get_ticks_msec() - started_at,
		"display": DisplayServer.get_name(), "steps": results,
		"errors": error_count, "diagnostics": diagnostics, "failures": failures
	}
	var filename := output.path_join("report.json")
	var result := FileAccess.open(filename, FileAccess.WRITE)
	if result == null:
		printerr("CM_PROBE cannot write ", filename)
		get_tree().quit(2)
		return
	result.store_string(JSON.stringify(report, "\t") + "\n")
	result.flush()
	if result.get_error() != OK:
		printerr("CM_PROBE write failed ", filename)
		code = 2
	result.close()
	print("CM_PROBE ", JSON.stringify({"exit_code": code, "file": filename, "steps": results.size(), "ticks": tick}))
	get_tree().quit(code)
