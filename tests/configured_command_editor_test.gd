@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Commands = preload("res://addons/orca/scripts/configured_commands.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")

var failures := PackedStringArray()
var view
var controller
var api: Harness.TestApi
var directory := OS.get_environment("ORCA_COMMAND_TEST_CWD")
var executable := OS.get_environment("ORCA_COMMAND_TEST_EXE")
var fixture := ProjectSettings.globalize_path("res://tests/fixtures/configured_command_fixture.py")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-not-a-real-key")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	root.add_child(view)
	controller = view.agent_controller
	api = Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	view._on_new_session_pressed()
	var panel = view.settings_view.find_child("ConfiguredCommands", true, false)
	_expect(is_instance_valid(panel), "the System settings panel exists")
	if not is_instance_valid(panel):
		_finish()
		return
	panel._id.text = "build"
	panel._executable.text = executable
	panel._directory.text = directory
	var literal := ["two words", "$(literal)", "x".repeat(1800), "y".repeat(1800), "z".repeat(1800)]
	panel._arguments.text = "\n".join(_arguments("inspect", ["0", literal[0], literal[1], literal[2], literal[3], literal[4]]))
	panel._timeout.value = 5
	panel._save()
	_expect(Commands.records().has("build") and panel._rows.get_child_count() == 1, "the user can save a fixed command in the dock")
	_expect(Commands.save("shell", "/bin/bash", directory, PackedStringArray(), 5) != "", "shell executables are not a configured-command entry point")
	_expect(Commands.save("test-failure", executable, directory, _arguments("inspect", ["7"]), 5).is_empty(), "configure a deterministic nonzero exit")
	_expect(Commands.save("slow", executable, directory, _arguments("spawn"), 10).is_empty(), "configure a cancellable process tree")
	var tail := "前明細: Café".to_utf8_buffer().slice(1)
	var receipt := Commands._from_native(PackedStringArray(["RESULT", "exited", "0", str(tail.size()), "1"]), tail)
	_expect(receipt.local_output == "明細: Café" and receipt.output_dropped == 3, "a truncated UTF-8 character must not corrupt the rest of the command output")

	controller.set_mode(Controller.AgentMode.PLAN)
	_send("Plan the build.")
	_expect(_schema().is_empty(), "Plan does not expose command execution")
	_call("plan", {"command_id": "build"})
	await _await_result("plan")
	_expect(_result("plan").contains("only in Work mode") and not FileAccess.file_exists(directory.path_join("ran.txt")), "Plan denies direct calls without execution")
	await _finish_turn()

	controller.set_mode(Controller.AgentMode.BUILD)
	_expect(controller.set_project_auto_apply_enabled(true), "enable project Auto apply for the independent command approval check")
	_send("Run the saved build.")
	var schema := _schema()
	_expect(schema.get("properties", {}).get("command_id", {}).get("enum") == ["build", "slow", "test-failure"], "Work exposes only saved command IDs")
	_expect(not JSON.stringify(api.requests[-1]).contains(directory) and not JSON.stringify(api.requests[-1]).contains(executable), "the provider cannot see saved paths or argument values")
	_call("extra", {"command_id": "build", "arguments": ["untrusted override"]})
	await _await_result("extra")
	_expect(_result("extra").contains("exactly one saved command_id"), "model-supplied argument overrides fail closed")
	_call("good", {"command_id": "build"})
	var card = view._tool_cards.get("good")
	_expect(is_instance_valid(card) and card.has_signal("stop_requested"), "saved Work command shows a review card")
	if is_instance_valid(card) and card.has_signal("stop_requested"):
		_expect(card._details.text.contains(directory), "review includes the actual working directory")
		view.size = UiMetrics.scaled_vector(Vector2(300, 800))
		await _check_command_identity(card, "approval")
		_expect(not FileAccess.file_exists(directory.path_join("ran.txt")), "Auto apply cannot authorize the command")
		card._allow.pressed.emit()
		await _await_result("good")
		_expect(_result("good").contains("code 0"), "the model receives the observed zero exit status")
		var evidence = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("ran.txt")))
		_expect(evidence is Dictionary and evidence["cwd"] == directory and evidence["argv"] == literal, "the command ran in the selected directory with literal argv")
		_expect(card._details.text.contains("private-fixture-stderr"), "combined stdout and stderr remain visible locally")
		await _check_command_identity(card, "completion")
		_expect(not JSON.stringify(api.requests[-1]["messages"]).contains("private-fixture-stderr"), "local output must not reach the model")
	await _finish_turn()

	_send("Run the failing test.")
	_call("rejected", {"command_id": "test-failure"})
	view._tool_cards["rejected"]._reject.pressed.emit()
	await _await_result("rejected")
	_expect(_result("rejected").contains("not run"), "rejecting a command returns a matching non-execution result")
	_call("nonzero", {"command_id": "test-failure"})
	view._tool_cards["nonzero"]._allow.pressed.emit()
	await _await_result("nonzero")
	_expect(_result("nonzero").contains("code 7"), "the actual nonzero exit code reaches the model")
	await _finish_turn()

	_send("Run the saved build again.")
	_call("stale", {"command_id": "build"})
	var record: Dictionary = Commands.records().get("build", {})
	_expect(Commands.save("build", executable, directory, _arguments("inspect", ["8"]), 5, record.get("revision", "")).is_empty(), "an external settings edit updates the binding")
	view._tool_cards["stale"]._allow.pressed.emit()
	await _await_result("stale")
	_expect(_result("stale").contains("changed or was removed before launch"), "changing the configured argv invalidates a pending approval")
	await _finish_turn()
	_expect(not JSON.stringify(view._session.get("events", [])).contains("private-fixture-stderr"), "history stores only the sanitized status")

	_send("Run the slow configured command.")
	_call("stop", {"command_id": "slow"})
	card = view._tool_cards["stop"]
	card._allow.pressed.emit()
	var end := Time.get_ticks_msec() + 4000
	while not FileAccess.file_exists(directory.path_join("started.txt")) and Time.get_ticks_msec() < end: await process_frame
	_expect(FileAccess.file_exists(directory.path_join("started.txt")), "the configured process really launched its child")
	card._stop.pressed.emit()
	end = Time.get_ticks_msec() + 4000
	while controller.is_busy() and Time.get_ticks_msec() < end: await process_frame
	_expect(not controller.is_busy() and card._status.text.contains("was stopped"), "Stop resolves the running command rather than only hiding its card")
	await create_timer(1.1).timeout
	_expect(not FileAccess.file_exists(directory.path_join("late.txt")), "the owned child did not survive cancellation")
	await _test_nul_separated_output()
	await _test_native_directory_name()
	await _test_disable_during_command()
	_finish()


func _check_command_identity(card, phase: String) -> void:
	var details: TextEdit = card._details
	var labels: Array[Node] = details.get_parent().get_children().filter(func(child): return child is Label)
	var font_size: int = card.get_theme_font_size("font_size", "Label")
	for multiplier: float in [1.0, 1.5, 2.0]:
		for child: Label in labels:
			child.add_theme_font_size_override("font_size", roundi(font_size * multiplier))
		details.add_theme_font_size_override("font_size", roundi(font_size * multiplier))
		for frame in 4: await process_frame
		var identity := labels.filter(func(label):
			return label.is_visible_in_tree() and label.get_global_rect().end.y <= details.global_position.y + 1.0)
		_expect(identity.any(func(label): return label.text.contains("build"))
			and identity.any(func(label): return label.text.contains(executable)),
			"L04: the exact command ID and executable remain above scrolling details at %s, %.1f× font (first detail line %d)"
			% [phase, multiplier, details.get_first_visible_line()])
		_expect(is_equal_approx(view.size.x, UiMetrics.scaled(300))
			and card.get_global_rect().end.x <= view.get_global_rect().end.x + 1.0
			and labels.all(func(label): return not label.visible or label.get_global_rect().end.x <= card.get_global_rect().end.x),
			"command identity and details fit the 300-unit dock at %s, %.1f× font" % [phase, multiplier])


func _test_nul_separated_output() -> void:
	_expect(Commands.save("records", executable, directory, _arguments("records"), 5).is_empty(),
		"configure a command that emits two NUL-separated filenames")
	var output := "雪.txt".to_utf8_buffer()
	output.append(0)
	output.append_array("end.txt".to_utf8_buffer())
	output.append(0)
	var receipt := Commands._from_native(PackedStringArray(["RESULT", "exited", "0", str(output.size()), "0"]), output)
	_expect(receipt.local_output == "雪.txt\\0end.txt\\0" and receipt.output_dropped == 0,
		"L05: a Unicode tail with NUL separators retains every record with zero dropped bytes: " + JSON.stringify(receipt))
	_send("Run the saved filename list.")
	_call("named_records", {"command_id": "records"})
	var card = view._tool_cards.get("named_records")
	_expect(is_instance_valid(card), "the listing opens an exact command review")
	if not is_instance_valid(card): return
	card._allow.pressed.emit()
	await _await_result("named_records")
	_expect(card._details.text.ends_with("雪.txt\\0end.txt\\0"), "L05: the live command card shows both filename records")
	_expect(_result("named_records").contains("code 0") and not JSON.stringify(api.requests[-1]).contains("雪.txt")
		and not JSON.stringify(view._session["events"]).contains("end.txt"), "the output still stays out of provider requests and History")
	await _finish_turn()


func _test_native_directory_name() -> void:
	var path := directory.path_join("Build workspace: v1")
	DirAccess.make_dir_absolute(path)
	var args := _arguments("inspect", ["0"])
	_expect(Commands.save("native-name", executable, path, args, 5).is_empty(), "POSIX working directory is accepted by Settings")
	var with_slash := Commands.save("slash", executable, path + "/", args, 5)
	_expect(with_slash.is_empty() and Commands.records().get("slash", {}).get("directory") == path,
		"a directory's trailing slash is normalized at Settings save: " + with_slash)
	_send("Run the approved test in the POSIX workspace.")
	_call("posix-name", {"command_id": "native-name"})
	var card = view._tool_cards.get("posix-name")
	_expect(is_instance_valid(card), "native directory command has a review")
	if is_instance_valid(card): card._allow.pressed.emit()
	await _await_result("posix-name")
	_expect(_result("posix-name").contains("code 0") and FileAccess.file_exists(path.path_join("ran.txt")),
		"the approved command actually launches in the accepted POSIX directory")
	await _finish_turn()


func _test_disable_during_command() -> void:
	var long_args := _arguments("inspect", ["0", "x".repeat(1800), "y".repeat(1800), "z".repeat(1800)])
	_expect(Commands.save("transfer", executable, directory, long_args, 5).is_empty(), "prepare staggered argument transfer")
	for phase: String in ["transfer", "slow"]:
		var output := directory.path_join("ran.txt" if phase == "transfer" else "started.txt")
		if FileAccess.file_exists(output): DirAccess.remove_absolute(output)
		if not EditorInterface.is_plugin_enabled("orca"): EditorInterface.set_plugin_enabled("orca", true)
		for _frame in 8: await process_frame
		var plugin = Harness.orca_plugin(root)
		_expect(is_instance_valid(plugin) and is_instance_valid(plugin.chat_window), "the real dock is enabled before command " + phase)
		if not is_instance_valid(plugin) or not is_instance_valid(plugin.chat_window): return
		var dock = plugin.chat_window
		dock._start_new_session()
		var owner = dock.agent_controller
		_expect(owner.set_mode(Controller.AgentMode.BUILD), "use Work for the reloaded dock's command review")
		var transport := Harness.TestApi.new()
		owner.set_api_client_for_testing(transport)
		var sent: bool = owner.send_user_message("Run the exact fixture command.")
		_expect(sent and transport.busy, "the real dock starts a fixture request: " + phase)
		transport.complete({"content": "", "tool_calls": [{"id": phase, "type": "function",
			"function": {"name": Commands.NAME, "arguments": JSON.stringify({"command_id": phase})}}]})
		owner.resolve_configured_command(phase, owner._active_turn_id, true)
		_expect(owner._active_command_call_id == phase, "the owned command is waiting on the helper: %s; %s"
			% [phase, str(owner.message_history.back().get("content", "")).left(180)])
		if phase == "slow":
			var deadline := Time.get_ticks_msec() + 4000
			while not FileAccess.file_exists(output) and Time.get_ticks_msec() < deadline: await process_frame
			_expect(FileAccess.file_exists(output), "a real owned command group started before disable")
		EditorInterface.set_plugin_enabled("orca", false)
		_expect(not is_instance_valid(owner), "unloading Orca releases the original command controller")
		await create_timer(1.2).timeout
		_expect(not FileAccess.file_exists(directory.path_join("late.txt")), "the running command's child exits with the owner pipe")
		if phase == "transfer":
			_expect(not FileAccess.file_exists(output), "unloading during argument transfer never launches the command")


func _arguments(mode: String, extra: Array[String] = []) -> PackedStringArray:
	var values := PackedStringArray(["-u", fixture, mode])
	values.append_array(PackedStringArray(extra))
	return values


func _send(text: String) -> void:
	view.prompt_input.text = text
	view._on_send_button_pressed()


func _call(id: String, arguments: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function",
		"function": {"name": Commands.NAME, "arguments": JSON.stringify(arguments)}}]})


func _schema() -> Dictionary:
	for tool in api.requests[-1]["tools"]:
		if tool["function"]["name"] == Commands.NAME: return tool["function"]["parameters"]
	return {}


func _result(id: String) -> String:
	var matching: Array = api.requests[-1]["messages"].filter(func(message): return message.get("role") == "tool" and message.get("tool_call_id") == id)
	return str(matching[0]["content"]) if matching.size() == 1 else ""


func _await_result(id: String) -> void:
	var end := Time.get_ticks_msec() + 7500
	while _result(id).is_empty() and Time.get_ticks_msec() < end: await process_frame
	_expect(not _result(id).is_empty(), "exactly one matching tool result: " + id)


func _finish_turn() -> void:
	if api.busy: api.complete({"content": "Fixture complete."})
	for frame in 3: await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)


func _finish() -> void:
	view.queue_free()
	for frame in 3: await process_frame
	for failure in failures: print("FAIL: ", failure)
	print("configured_command_editor_test: " + ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)
