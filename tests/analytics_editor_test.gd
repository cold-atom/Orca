@tool
extends "res://tests/editor_test_case.gd"

const Summary = preload("res://addons/orca/scripts/analytics_summary.gd")
const Service = preload("res://addons/orca/scripts/analytics_service.gd")
const Package = preload("res://addons/orca/scripts/update_package.gd")
const SettingsView = preload("res://addons/orca/scripts/settings_view.gd")
const Fixture = preload("res://tests/auto_apply_test.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")

class CapturingService extends Service:
	var sent: Array = []
	func _dispatch() -> Error:
		sent.append(_upload_report.duplicate(true))
		return OK # Exercise the real queue/receipt paths without contacting Cloud.

class LocalService extends Service:
	var port := 0
	func _dispatch() -> Error:
		# Only this disposable fixture substitutes a localhost receiver.
		return _request.request("http://127.0.0.1:%d/v1/analytics/plugin/daily" % port, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(_upload_report))

var failures: Array[String] = []
var instant := 1796256000
var directory := ""
var service: CapturingService


func _init() -> void: call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value: failures.append(message)


func settle() -> void:
	for frame in 12: await process_frame


func make_service() -> CapturingService:
	var result := CapturingService.new()
	result._directory = directory
	result.clock = func(): return instant
	root.add_child(result)
	result._timer.stop()
	return result


func run() -> void:
	OS.set_environment("ORCA_DISABLE_ANALYTICS", "0")
	directory = EditorInterface.get_editor_paths().get_config_dir().path_join("analytics-fixture")
	service = make_service()
	var phase := OS.get_environment("ORCA_ANALYTICS_TEST_PHASE")
	if phase == "concurrent-revoke":
		check(service.choose(false), "a separate editor revokes the shared profile")
		Package.write_json(directory.path_join("child-done.json"), {"done": failures.is_empty()})
	elif phase == "restart":
		var expected := Package.read_json(directory.path_join("expected.json"), 1024)
		check(service.state()["enabled"] and service.state()["installation_id"] == expected.get("id"), "consent/ID survive editor restart independently of project")
		check(service.state()["current"]["counters"]["first_success"] == 1, "first-success marker remains single after restart")
		check(service.choose(false), "restart can disable sharing")
	else:
		_test_schema()
		await _test_consent_queue_and_coordination()
		await _test_controller()
		await _test_transport()
		await _test_panel()
		check(service.choose(true), "prepare remembered reporting state")
		service.accept_turn(900, "work", "local")
		service.finish_turn(900, "completed", "unknown")
		Package.write_json(directory.path_join("expected.json"), {"id": service.state()["installation_id"]})
	service.queue_free()
	await settle()
	for failure in failures: printerr("analytics_editor_test: ", failure)
	print("analytics_editor_test: ", "PASS" if failures.is_empty() else "FAIL", " (", phase, ")")
	quit(0 if failures.is_empty() else 1)


func _test_schema() -> void:
	check(Summary.valid_uuid(Summary.uuid()), "random UUID4 identifiers are canonical")
	var sample := Summary.create(Summary.uuid(), int(instant / Summary.DAY_SECONDS), "1.10.0", "4.7.2", "linux")
	check(Summary.valid(sample), "canonical schema validates")
	for field in ["code", "prompt", "path", "account_id", "model", "raw_error"]:
		check(not Summary.valid(sample.merged({field: "SENSITIVE_SENTINEL"})), "unknown sensitive field is rejected: " + field)
	for bad in [true, "1", -1, 10001, 1.5, NAN]:
		var changed := sample.duplicate(true)
		changed["counters"]["accepted_turns"] = bad
		check(not Summary.valid(changed), "invalid counter type/range is rejected")
	check(Summary.day_number("2026-02-30") == -1 and Summary.day_number("2026-13-01") == -1, "invalid dates are rejected before native parsing")
	check(Summary.provider_category("lmstudio") == "local" and Summary.provider_category("orca_cloud") == "cloud", "provider categories are fixed coarse enums")


func _test_consent_queue_and_coordination() -> void:
	service.accept_turn(1, "work", "local")
	check(not service.state()["enabled"] and not DirAccess.dir_exists_absolute(directory), "off means no identifier, counters, queue or directory")
	check(service.choose(false) and service.state()["choice_made"], "Not now is remembered without an identifier")
	check(service.choose(true), "explicit choice creates reporting consent")
	var first_id: String = service.state()["installation_id"]
	service.finish_turn(1, "completed", "unknown")
	check(service.state()["current"].is_empty(), "pre-consent turns cannot be backfilled")
	var second := make_service()
	service.accept_turn(2, "plan", "local")
	second.accept_turn(2, "work", "byok")
	second._tick()
	second.finish_turn(2, "completed", "unknown")
	service.finish_turn(2, "completed", "unknown")
	service.finish_turn(2, "completed", "unknown")
	var counters: Dictionary = service.state()["current"]["counters"]
	check(counters["accepted_turns"] == 2 and counters["completed_turns"] == 2 and counters["first_success"] == 1, "profile aggregation coordinates controllers and duplicate endings")
	instant += Summary.DAY_SECONDS
	service._tick()
	check(service.sent.size() == 1 and service._request != null, "completed day becomes one immutable outgoing summary")
	second._tick()
	check(second.sent.is_empty(), "one uploader owns the shared profile")
	var generation := service._generation
	service._reply(HTTPRequest.RESULT_SUCCESS, 200, [], '{"accepted":true}'.to_utf8_buffer(), generation)
	check(service.state()["pending"].is_empty(), "exact accepted receipt removes only its own immutable report")
	service.accept_turn(3, "work", "local")
	service.finish_turn(3, "failed", "timeout")
	instant += Summary.DAY_SECONDS
	service._tick()
	var stale_generation := service._generation
	check(second.choose(false), "another service revokes consent during upload")
	service._tick()
	check(service._request == null and service.state()["installation_id"].is_empty() and service.state()["pending"].is_empty(), "fresh disk revision cancels old transmission and clears pending identity")
	check(service.choose(true) and service.state()["installation_id"] != first_id, "new consent never reuses the old identifier")
	service.accept_turn(4, "work", "local")
	service.finish_turn(4, "completed", "unknown")
	instant += Summary.DAY_SECONDS
	service._tick()
	service._reply(HTTPRequest.RESULT_SUCCESS, 200, [], '{"accepted":true}'.to_utf8_buffer(), stale_generation)
	check(service.state()["pending"].size() == 1, "delayed old receipt cannot acknowledge a new consent epoch")
	service._cancel_upload()
	instant -= Summary.DAY_SECONDS
	service.accept_turn(5, "work", "local")
	check(service.state()["current"].is_empty(), "clock rollback cannot reopen a sealed day")
	instant += 10 * Summary.DAY_SECONDS
	service._tick()
	check(service.state()["pending"].is_empty(), "long offline periods expire the bounded queue")
	# Actual separate-process revocation, in a second disposable project and shared XDG profile.
	service.accept_turn(6, "work", "local")
	instant += Summary.DAY_SECONDS
	service._tick()
	OS.set_environment("ORCA_ANALYTICS_TEST_PHASE", "concurrent-revoke")
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--editor", "--path", OS.get_environment("ORCA_ANALYTICS_OTHER_ROOT"), "--no-header", "--audio-driver", "Dummy"])
	OS.set_environment("ORCA_ANALYTICS_TEST_PHASE", "exercise")
	check(pid > 0, "a task-owned second editor starts")
	for attempt in 200:
		if FileAccess.file_exists(directory.path_join("child-done.json")) and not OS.is_process_running(pid): break
		await create_timer(0.05).timeout
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		check(false, "second editor exceeded its deadline")
	service._tick()
	check(Package.read_json(directory.path_join("child-done.json"), 1024).get("done") == true and not service.state()["enabled"] and service._request == null, "separate editor revocation is authoritative in the original process")
	second.queue_free()
	await settle()


func _test_controller() -> void:
	check(service.choose(true), "controller fixture explicitly opts in")
	var controller := Fixture.FixtureController.new()
	root.add_child(controller)
	var client := Fixture.Client.new()
	controller.set_api_client_for_testing(client)
	controller.usage_turn_accepted.connect(service.accept_turn)
	controller.usage_turn_finished.connect(service.finish_turn)
	controller.usage_operation.connect(service.operation)
	var path := "res://tests/analytics_source_fixture.gd"
	var old := "extends RefCounted\n# old comment\n"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(old)
	file.close()
	controller.send_user_message("SENSITIVE_PROMPT: update the comment without running the game")
	client.complete({"role": "assistant", "content": "", "tool_calls": [{"id": "analytics-patch", "type": "function", "function": {"name": "apply_patch", "arguments": JSON.stringify({"filepath": path, "base_hash": old.sha256_text(), "edits": [{"start_line": 2, "end_line": 2, "replacement": "# new comment"}]})}}]})
	check(service.state()["current"]["counters"]["review_script_edits"] == 0, "proposal does not count as an application")
	controller.resolve_edit("analytics-patch", controller._active_turn_id, true)
	client.complete({"role": "assistant", "content": "Updated."})
	controller.revert_edit("analytics-patch")
	controller.set_mode(0)
	controller.send_user_message("Read the file")
	client.complete({"role": "assistant", "content": "", "tool_calls": [{"id": "analytics-read", "type": "function", "function": {"name": "read_file", "arguments": JSON.stringify({"filepath": path})}}]})
	client.complete({"role": "assistant", "content": "Read."})
	controller.set_mode(1)
	controller.send_user_message("Cancel this")
	controller.cancel_current_request()
	controller.send_user_message("Fail this")
	client.requesting = false
	client.request_failed.emit(int(client.requests.back()["options"]["lifecycle_request_id"]), {"category": "timeout", "message": "Synthetic timeout", "phase": "waiting_for_response"})
	var counters: Dictionary = service.state()["current"]["counters"]
	check(counters["accepted_turns"] == 4 and counters["work_turns"] == 3 and counters["plan_turns"] == 1, "real controller counts user turns, not provider/tool followups")
	check(counters["completed_turns"] == 2 and counters["cancelled_turns"] == 1 and counters["failed_turns"] == 1 and counters["error_timeout"] == 1, "terminal classification covers normal completion, Stop and failure")
	check(counters["review_script_edits"] == 1 and counters["recovery_actions"] == 1, "actual validated script application and successful Revert count once")
	check(not JSON.stringify(service.preview()).contains("SENSITIVE_PROMPT") and not JSON.stringify(service.preview()).contains(path), "model/project evidence never enters the report")
	controller.queue_free()
	await settle()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".uid"))
	check(service.choose(false), "controller fixture disables reporting")


func _test_panel() -> void:
	var view := SettingsView.new()
	view.analytics_service = service
	root.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	view.position = Vector2(20, 20)
	view.size = Vector2(320, 700)
	view._show_section("system")
	await settle()
	var panel = view.find_child("UsageSharing", true, false)
	check(panel != null and panel._status.text == "Usage sharing is off.", "actual System settings show off state")
	panel._enable.pressed.emit()
	check(service.state()["enabled"] and panel._disable.visible, "explicit Enable sharing action grants consent")
	panel._show_report()
	await settle()
	check(panel._report.editable == false and panel._report.text.contains(Service.ENDPOINT), "report preview is selectable read-only JSON with fixed destination")
	panel._preview.hide()
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		for child in panel.find_children("*", "Control", true, false):
			if child is Label or child is Button: child.add_theme_font_size_override("font_size", 24)
		await settle()
		check(panel.get_combined_minimum_size().x <= view.size.x, "narrow large-font disclosure/actions fit: " + locale)
	Localization.select_language("en")
	panel._disable.pressed.emit()
	check(not service.state()["enabled"] and not panel._disable.visible, "Disable sharing clears consent and updates UI")
	view.queue_free()
	await settle()


func _test_transport() -> void:
	for scenario in ["accepted", "invalid_receipt", "redirect"]:
		var server := TCPServer.new()
		check(server.listen(0, "127.0.0.1") == OK, "localhost analytics receiver starts")
		var sender := LocalService.new()
		sender.port = server.get_local_port()
		sender._directory = directory.path_join("transport-" + scenario)
		sender.clock = func(): return instant
		root.add_child(sender)
		sender._timer.stop()
		check(sender.choose(true), "transport fixture has explicit consent")
		sender.accept_turn(1, "work", "local")
		sender.finish_turn(1, "completed", "unknown")
		instant += Summary.DAY_SECONDS
		sender._tick()
		var peer: StreamPeerTCP
		var received := PackedByteArray()
		var complete := false
		for frame in 300:
			if peer == null and server.is_connection_available(): peer = server.take_connection()
			if peer != null:
				peer.poll()
				var available := peer.get_available_bytes()
				if available > 0: received.append_array(peer.get_data(mini(available, 8192))[1])
				var wire := received.get_string_from_utf8()
				var boundary := wire.find("\r\n\r\n")
				if boundary >= 0:
					var header := wire.left(boundary).to_lower()
					var length := 0
					for line in header.split("\r\n"):
						if line.begins_with("content-length:"): length = int(line.get_slice(":", 1).strip_edges())
					if length > 0 and received.size() >= boundary + 4 + length:
						var body := received.slice(boundary + 4, boundary + 4 + length).get_string_from_utf8()
						check(header.begins_with("post /v1/analytics/plugin/daily ") and not header.contains("authorization:") and not header.contains("cookie:"), "native HTTP uses metadata-only account-independent transport")
						check(length <= Summary.MAX_BYTES and Summary.valid(JSON.parse_string(body)), "native HTTP sends the closed canonical schema")
						var reply := '{"accepted":true}' if scenario == "accepted" else '{"accepted":1}'
						var response := "HTTP/1.1 200 OK\r\n" if scenario != "redirect" else "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:%d/forbidden\r\n" % sender.port
						peer.put_data((response + "Content-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [reply.length(), reply]).to_utf8_buffer())
						complete = true
						break
			await process_frame
		check(complete, "native request completed its bounded upload: " + scenario)
		for frame in 100:
			if sender._request == null: break
			if peer != null: peer.poll()
			await process_frame
		check(sender._request == null, "native HTTP completion releases transport: " + scenario)
		check(sender.state()["pending"].is_empty() == (scenario == "accepted"), "only exact valid acknowledgement removes a report: " + scenario)
		check(not server.is_connection_available(), "redirect never follows to another receiver path")
		if peer != null: peer.disconnect_from_host()
		server.stop()
		sender.choose(false)
		sender.queue_free()
		await settle()
