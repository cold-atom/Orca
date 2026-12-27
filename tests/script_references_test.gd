extends SceneTree

const References = preload("res://addons/orca/scripts/script_references.gd")
const TextFiles = preload("res://addons/orca/scripts/text_attachments.gd")
const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Client = preload("res://addons/orca/scripts/api_client.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Tray = preload("res://addons/orca/scripts/script_reference_tray.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")

class TestController extends "res://addons/orca/scripts/agent_controller.gd":
	var profile := {"provider": "local_openai", "base_url": "http://127.0.0.1:18473/v1", "model": "reference-model", "api_key": ""}
	func _capture_provider_config() -> Dictionary:
		return profile.duplicate(true)
	func _load_project_instructions() -> Dictionary:
		return {"success": true, "found": false}
	func _discover_project_skills() -> Dictionary:
		return {"success": true, "skills": []}

class FakeClient extends Node:
	signal stream_started(request_id: int)
	signal stream_delta(request_id: int, content: String)
	signal request_completed(request_id: int, response: Dictionary)
	signal request_failed(request_id: int, error: Dictionary)
	signal request_cancelled(request_id: int)
	var requests: Array[Dictionary] = []
	var requesting := false
	func send_chat_completion(messages: Array, tools: Array, config: Dictionary, options: Dictionary) -> void:
		requests.append({"messages": messages.duplicate(true), "tools": tools.duplicate(true), "config": config.duplicate(true), "options": options.duplicate(true)})
		requesting = true
	func is_requesting() -> bool:
		return requesting
	func last_request_may_have_usage() -> bool:
		return false
	func cancel_request() -> void:
		requesting = false
		request_cancelled.emit(int(requests.back()["options"]["lifecycle_request_id"]))
	func complete(message: Dictionary) -> void:
		requesting = false
		request_completed.emit(int(requests.back()["options"]["lifecycle_request_id"]), {"choices": [{"message": message}]})
	func fail() -> void:
		requesting = false
		request_failed.emit(int(requests.back()["options"]["lifecycle_request_id"]), {"message": "Synthetic reference failure", "category": "connection"})

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		bodies.append(body.duplicate(true))
		_is_requesting = false
	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices":[{"message":message}]})
	func answer_json(message: Dictionary, finish_reason: String) -> void:
		_is_requesting = true
		_raw_response = JSON.stringify({"choices": [{"message": message, "finish_reason": finish_reason}]}).to_utf8_buffer()
		_complete_json_response(_request_serial)
	func fail_http(status: int, message: String) -> void:
		_is_requesting = true
		_request_phase = "receiving_response"
		_response_code = status
		var body := JSON.stringify({"error": {"message": message}})
		_fail_request(_request_serial, _format_http_error(status, body), "http", status == 503)
	func fail_stream(message: String) -> void:
		_is_requesting = true
		_request_phase = "receiving_response"
		_response_code = 200
		_consume_sse_bytes(("data: " + JSON.stringify({"error": {"message": message}}) + "\n\n").to_utf8_buffer())
		_fail_request(_request_serial, _stream_error, _stream_error_category(), false)

class ConsoleCapture extends Logger:
	var output := ""
	func _log_message(message, _is_stderr) -> void:
		if message.begins_with("Orca API request failed") or message.begins_with("Orca Error:"):
			output += message

class TestChat extends "res://addons/orca/scripts/chat_window.gd":
	var errors: Array[String] = []
	func _selected_image_capability() -> String:
		return "unsupported"
	func _show_image_intake_error(error: String) -> void:
		errors.append(error)

var _failures := PackedStringArray()
var _directory := ""
var _paths: Array = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_directory = "res://.orca_script_references_test_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_directory))
	for index in 5:
		var path := _directory.path_join("reference_%d.gd" % index)
		_paths.append(path)
		_write(path, "extends Node\n# saved source %d\n" % index)
	_test_preparation_and_validation()
	_test_text_files()
	_test_transport_and_budget()
	await _test_controller_and_storage()
	await _test_large_transport()
	await _test_json_attachment_call_ids()
	await _test_project_pdf_text_tools()
	await _test_composer_intake()
	var directory := DirAccess.open(_directory)
	for file in directory.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_directory.path_join(file)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_directory))
	_expect(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_directory)), "owned script fixtures must be removed")
	if _failures.is_empty():
		print("script_references_test: PASS")
		quit(0)
	else:
		for error in _failures:
			printerr("script_references_test: ", error)
		quit(1)


func _test_preparation_and_validation() -> void:
	var prepared := References.prepare([_paths[0], _paths[0]])
	_expect(prepared.get("success", false) and prepared["references"].size() == 1, "preparation must deduplicate exact paths")
	_expect(prepared["references"][0]["content"].contains("saved source 0"), "saved scripts must be read as bounded source without loading resources")
	var binary := FileAccess.open(_paths[1], FileAccess.WRITE)
	binary.store_buffer(PackedByteArray([0, 97]))
	binary.close()
	_expect(not References.prepare([_paths[1]]).get("success", true), "NUL file data must be rejected before decoding")
	_write(_paths[1], "extends Node\n")
	for path in ["/tmp/outside.gd", "res://../outside.gd", "res://addons/orca/scripts/orca.gd", "res://missing.gd", "res://script.tscn", "res://scene.tscn::BuiltIn", "res://a\nfile.gd"]:
		_expect(not References.prepare([path]).get("success", true), "unsafe/missing/non-script reference must fail: " + path)
	_expect(not References.prepare(_paths).get("success", true), "more than four scripts must be rejected atomically")
	if OS.get_name() == "Linux":
		var link := _directory.path_join("linked.gd")
		_expect(OS.execute("ln", ["-s", ProjectSettings.globalize_path(_paths[0]), ProjectSettings.globalize_path(link)]) == 0, "owned symlink fixture should be created")
		_expect(not References.prepare([link]).get("success", true), "symbolic-link references must reject before source read")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(link))
	var source := "# 日本語\n".repeat(500)
	var record := References.from_source(_paths[0], source, "editor")
	_expect(record["truncated"] and record["included_lines"] <= References.MAX_LINES and record["content"].to_utf8_buffer().size() <= References.MAX_CONTENT_BYTES, "large sources must carry bounded, explicit truncation")
	_expect(record["source_kind"] == "editor" and not record.has("sha256") and not record.has("disk_sha256"), "unsaved snapshots must never carry a disk patch hash")
	record = References.from_source(_paths[0], "日".repeat(References.MAX_CONTENT_BYTES), "disk")
	_expect(References.validate_references([record]).is_empty() and record["content"].to_utf8_buffer().size() <= References.MAX_CONTENT_BYTES, "byte truncation must retain valid UTF-8 even inside a long line")
	_expect(References.from_source(_paths[0], "x".repeat(References.MAX_SOURCE_BYTES + 1)).is_empty(), "oversized source must be rejected")
	var malformed := record.duplicate(true)
	malformed["included_lines"] = 1.5
	_expect(not References.validate_references([malformed]).is_empty(), "fractional metadata must be rejected")
	malformed = record.duplicate(true)
	malformed["content"] = "x".repeat(References.MAX_CONTENT_BYTES + 1)
	_expect(not References.validate_references([malformed]).is_empty(), "oversized snapshot content must be rejected")
	malformed = record.duplicate(true)
	malformed["secret"] = "discard me"
	_expect(not References.sanitize_record(malformed).has("secret"), "records must use an exact persistence allowlist")
	_expect(not References.validate_references([record, record]).is_empty(), "canonical message references must reject duplicates")
	_expect(not References.validate_messages([{"role": "assistant", "content": "", "script_references": [record]}]).is_empty(), "references belong only to user messages")


func _test_text_files() -> void:
	var path := _directory.path_join("Design notes.MD")
	_write(path, "\uFEFF# 日本語\r\nJump height: 42\r")
	var expected := {"name": path, "content": "# 日本語\nJump height: 42\n"}
	_expect(TextFiles.prepare_file(path).get("file") == expected, "project UTF-8 text keeps its project name and normalizes BOM and line endings")
	_expect(TextFiles.validate([expected], _paths.slice(0, 3)).is_empty() and not TextFiles.validate([expected], _paths.slice(0, 4)).is_empty(), "script and text counts must share the tray limit")
	for name in ["readme.txt", "notes.md", "log.log", "tuning.csv", "save.JSON", "player.tscn", "world.tres", "project.godot", "script.gd", "icon.svg", "water.gdshader", "controller.cs"]:
		_expect(TextFiles.valid_name(name), "allow supported text: " + name)
	for name in ["../file.txt", "a\\file.md", "/outside.txt", "C:/secret.log", "user://secret.txt", ".hidden.txt", "res://../escape.md", "res://addons/orca/README.md", "res://.orca-update/backup.md", _paths[0], "archive.7z", "video.mkv", "music.m4a", "malformed\nname.txt"]:
		_expect(not TextFiles.valid_name(name), "reject unsupported or unsafe names: " + name)
	_expect(TextFiles.valid_name("video.MP4") and TextFiles.valid_name("music.mp3") and TextFiles.valid_name("archive.ZIP"),
		"media and ZIP take the shared attachment path")
	if OS.get_name() == "Linux":
		var link := _directory.path_join("linked.md")
		_expect(OS.execute("ln", ["-s", ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(link)]) == 0, "create link fixture")
		_expect(TextFiles.prepare_file(link).has("error") and not TextFiles.local_path_allowed(ProjectSettings.globalize_path(link)), "links must not be readable via project or external intake")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(link))
	for bytes in [PackedByteArray(), PackedByteArray([0, 31]), PackedByteArray([97, 255, 128]), PackedByteArray([97, 1, 98])]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if not bytes.is_empty():
			file.store_buffer(bytes)
		file.close()
		_expect(TextFiles.prepare_file(path).has("error"), "reject empty, binary or malformed UTF-8 without decoding errors")
	_write(path, "a".repeat(TextFiles.MAX_BYTES))
	_expect(TextFiles.prepare_file(path).has("file"), "exact 64 KiB must be accepted")
	_write(path, "é".repeat(TextFiles.MAX_BYTES / 2 + 1))
	_expect(TextFiles.prepare_file(path).has("error"), "oversized text must be rejected before reading, without silent truncation")
	var messages := [{"role": "user", "content": "Inspect", "text_attachments": [expected]}]
	var wire := TextFiles.request_messages(messages)
	_expect(not wire[0].has("text_attachments") and wire[0]["content"].contains("Jump height: 42") and messages[0]["content"] == "Inspect", "materialize text on provider copies only")
	_expect(Budget.estimate_tokens(messages, []) == Budget.estimate_tokens(wire, []) and Budget.estimate_tokens(messages, []) > Budget.estimate_tokens([{"role": "user", "content": "Inspect"}], []), "budget must charge for the same decoded text as transport")
	_expect(not TextFiles.validate_messages([{"role": "assistant", "content": "", "text_attachments": [expected]}]).is_empty(), "assistant or tool messages cannot carry attachments")
	var large := {"name": "large.txt", "content": "y".repeat(TextFiles.MAX_BYTES)}
	var history := [{"role": "system", "content": "system"}, {"role": "user", "content": "", "text_attachments": [large]}, {"role": "assistant", "content": "Ok"}, {"role": "user", "content": "Now"}]
	_expect(not Budget.prepare(history.slice(0, 2), [], 4096).get("success", true), "current attachment must never silently disappear under pressure")
	var compacted := Budget.prepare(history, [], 4096)
	_expect(compacted.get("success", false) and compacted.get("compacted", false) and JSON.stringify(compacted["messages"]).contains("large.txt") and not JSON.stringify(compacted["messages"]).contains("yyyyyy"), "prior attachments compact to a filename and explicit omission")


func _test_transport_and_budget() -> void:
	var record := References.from_source(_paths[0], "extends Node\n# transport reference")
	var messages := [{"role": "system", "content": "system"}, {"role": "user", "content": "Compare these scripts", "script_references": [record], "text_attachments": [{"name": "notes.md", "content": "Sample notes"}]}]
	var original := messages.duplicate(true)
	var materialized := TextFiles.request_messages(messages)
	_expect(materialized[1]["content"].contains(record["content"].replace("\n", "\\n")) and not materialized[1].has("script_references"), "wire copies must include bounded source as user context, removing attachment metadata")
	_expect(messages == original and TextFiles.request_messages(materialized) == materialized, "materialization must be non-mutating and idempotent")
	_expect(Budget.estimate_tokens(messages, []) == Budget.estimate_tokens(materialized, []) and Budget.estimate_tokens(messages, []) > Budget.estimate_tokens([{ "role": "user", "content": "Compare these scripts"}], []), "budgeting must count exactly the materialized source")
	var large := References.from_source(_paths[0], "x".repeat(References.MAX_CONTENT_BYTES))
	var history := [{"role": "system", "content": "system"}, {"role": "user", "content": "Earlier", "script_references": [large]}, {"role": "assistant", "content": "Done"}, {"role": "user", "content": "New turn"}]
	var compacted := Budget.prepare(history, [], 4096)
	_expect(compacted.get("success", false) and compacted.get("compacted", false) and not compacted["messages"].any(func(message): return message.has("script_references")), "context pressure must remove complete historical reference snapshots atomically while retaining bounded path identity")
	_expect(not Budget.prepare(history.slice(0, 2), [], 4096).get("success", true), "oversized current source context must fail instead of silently omitting attachments")
	var client := CaptureClient.new()
	get_root().add_child(client)
	var profile := {"provider": "local_openai", "base_url": "http://127.0.0.1:18473/v1", "model": "reference-model", "api_key": ""}
	client.send_chat_completion(messages, [], profile)
	_expect(client.bodies.size() == 1 and not client.bodies[0].has("tools") and client.bodies[0]["messages"][1]["content"] == materialized[1]["content"], "Chat-only profiles must receive script source without enabling tools")
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	var pixels: Dictionary = Images.prepare_image(image)["image"]
	messages[1]["images"] = [pixels]
	profile = {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic-only"}
	client.send_chat_completion(messages, [], profile)
	_expect(client.bodies.size() == 2 and client.bodies.back()["messages"][1]["content"][0]["text"].contains("transport reference") and client.bodies.back()["messages"][1]["content"][1]["type"] == "image_url", "script and image context must coexist in one multimodal user message")
	profile = {"provider": "azure", "base_url": "http://127.0.0.1:18473/openai/v1", "model": "reference-deployment", "api_key": "synthetic-only", "api_mode": "responses"}
	messages[1].erase("images")
	client.send_chat_completion(messages, [], profile)
	_expect(client.bodies.size() == 3 and client.bodies.back()["input"][1]["content"].contains("transport reference") and client.bodies.back()["input"][1]["content"].contains("Sample notes") and not JSON.stringify(client.bodies.back()).contains('"script_references"') and not JSON.stringify(client.bodies.back()).contains('"text_attachments"'), "Responses must include the same source and text without private metadata")
	var errors: Array = []
	client.request_failed.connect(func(_id: int, error: Dictionary): errors.append(error))
	messages[1]["script_references"][0]["source_kind"] = "unknown"
	client.send_chat_completion(messages, [], profile)
	_expect(client.bodies.size() == 3 and not errors.is_empty(), "malformed references must fail before transport")
	messages[1].erase("script_references")
	messages[1]["text_attachments"][0]["path"] = "/invalid/private.txt"
	errors.clear()
	client.send_chat_completion(messages, [], profile)
	_expect(client.bodies.size() == 3 and not errors.is_empty(), "malformed text records must fail before transport")
	var cloud := {"provider": "orca_cloud", "base_url": Client.ProviderRegistry.get_provider("orca_cloud").definition()["base_url"], "model": "fixture", "api_key": "synthetic-account-token"}
	client.send_chat_completion(original, [], cloud)
	_expect(client.bodies.size() == 4 and client.bodies.back()["messages"][1] == materialized[1], "Cloud should receive only the same user text without any new wire fields")
	var anthropic := {"provider": "anthropic", "base_url": "https://api.anthropic.com/v1", "model": "claude-sonnet-4-6", "api_key": "synthetic-only", "api_mode": "anthropic_messages"}
	client.send_chat_completion(original, [], anthropic)
	_expect(client.bodies.size() == 5 and client.bodies.back()["messages"][0]["content"] == [{"type": "text", "text": materialized[1]["content"]}], "native Anthropic should receive a single text block with both files")
	client.queue_free()


func _test_controller_and_storage() -> void:
	var controller := TestController.new()
	get_root().add_child(controller)
	var client := FakeClient.new()
	controller.set_api_client_for_testing(client)
	controller.set_mode(Controller.AgentMode.PLAN)
	var record := References.from_source(_paths[0], "extends Node\n# historical source")
	var files := [{"name": "plan.txt", "content": "Original text"}]
	_expect(controller.send_user_message("Compare", [], [record], files) and client.requests.back()["tools"].is_empty(), "Plan/Chat-only submission must accept references and files without project mutation/tools")
	files[0]["content"] = "Newer draft"
	_expect(controller.message_history.back()["text_attachments"][0]["content"] == "Original text", "caller mutation cannot change admitted text")
	record["content"] = "Changed caller copy"
	_expect(client.requests.back()["messages"].back()["script_references"][0]["content"].contains("historical source"), "active-turn snapshots must be isolated from caller mutation")
	client.complete({"role": "assistant", "content": "Compared"})
	controller.profile = {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic-only"}
	var tool_record := References.from_source(_paths[1], "extends Node\n# tool-turn snapshot")
	_expect(controller.send_user_message("Read relevant context", [], [tool_record]), "Agent-enabled profiles must accept referenced turns")
	client.complete({"role": "assistant", "content": "Inspecting", "tool_calls": [{"id": "reference_read", "type": "function", "function": {"name": "read_file", "arguments": JSON.stringify({"filepath": _paths[1]})}}]})
	for frame in 4:
		await process_frame
	_expect(client.requests.back()["messages"].back().get("tool_call_id") == "reference_read" and JSON.stringify(client.requests.back()["messages"]).contains("tool-turn snapshot"), "matching tool continuations must retain the original immutable reference snapshot")
	client.complete({"role": "assistant", "content": "Read completed"})
	var snapshot := controller.snapshot_session_state()
	var store := Store.new("user://orca_script_reference_store_%d" % Time.get_ticks_usec())
	var session := store.create_session(0, "local", "reference-model")
	session["continuation"] = snapshot["continuation"]
	session["events"] = [{"type": "message", "kind": "user", "text": "Compare", "script_references": snapshot["continuation"][0]["script_references"], "text_attachments": snapshot["continuation"][0]["text_attachments"]}]
	_expect(store.save_session(session).get("success", false), "script snapshots and visible references must persist")
	var loaded := store.load_session(session["id"])
	_expect(loaded["events"][0]["text_attachments"] == [{"name": "plan.txt", "content": "Original text"}], "file chips must preserve their original preview in history")
	var bad := loaded.duplicate(true)
	bad["continuation"][0]["text_attachments"][0]["name"] = "/invalid/private.txt"
	_expect(not store.save_session(bad).get("success", true) and store._sanitize_session(bad)["truncated"] and not controller.restore_session_state(0, bad["continuation"], {}), "malformed attachment history must not save or resume")
	_expect(loaded["events"][0]["script_references"] == snapshot["continuation"][0]["script_references"] and loaded["continuation"] == snapshot["continuation"], "restoration must retain exact bounded source snapshots and references")
	_expect(controller.restore_session_state(0, loaded["continuation"], {}, []), "valid script history must remain resumable")
	_expect(controller.send_user_message("Follow up"), "a later message must continue a referenced conversation")
	_expect(client.requests.back()["messages"][-1].get("script_references", []).is_empty() and JSON.stringify(client.requests.back()["messages"]).contains("historical source"), "references must stay attached to their original message, not be recopied into later turns")
	client.complete({"role": "assistant", "content": "Followed up"})
	loaded["continuation"][0]["script_references"][0]["total_lines"] = -1
	_expect(not store.save_session(loaded).get("success", true) and store._sanitize_session(loaded)["truncated"], "invalid stored references must reject saving and mark restoration view-only")
	store.delete_all_sessions()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root() + "/index.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root()))
	controller.queue_free()
	await process_frame


func _call(id: String, args: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}}


func _enable_local(controller: TestController) -> void:
	var binding: Dictionary = Probe.create_binding(controller.profile)["binding"]
	binding["enabled"] = true
	controller.profile["agent_compatibility"] = binding


func _test_large_transport() -> void:
	var controller := TestController.new()
	root.add_child(controller)
	var client := CaptureClient.new()
	controller.set_api_client_for_testing(client)
	controller.set_mode(Controller.AgentMode.PLAN)
	var path := ProjectSettings.globalize_path("user://private %d.log" % Time.get_ticks_usec())
	_write(path, "DO_NOT_FORWARD_UNRELATED\n" + "routine trace\n".repeat(5000) + "before\nCRITICAL E347\ncontext after\n")
	var draft: Dictionary = TextFiles.prepare_file(path, controller.attachments)["file"]
	DirAccess.remove_absolute(path)
	_expect(controller.submission_error([], [], [draft]) == Manager.PROFILE_ERROR and not controller.send_user_message("Find the error", [], [], [draft]) and client.bodies.is_empty(), "Chat-only profile blocks large submissions before transport")
	_enable_local(controller)
	_expect(controller.send_user_message("Find the error", [], [], [draft]), "local Agent Plan admits large logs")
	if client.bodies.is_empty():
		_failures.append("no initial request")
		controller.free()
		return
	var initial: Dictionary = client.bodies.back()
	var wire := JSON.stringify(initial)
	_expect(wire.contains(Manager.NAME) and wire.contains(path.get_file()) and not wire.contains("CRITICAL") and not wire.contains("apply_patch"), "Plan sends metadata and read-only schema")
	var turn := controller._active_turn_id
	client.answer({"tool_calls": [_call("list", {"action":"list"})]})
	var listed = JSON.parse_string(client.bodies.back()["messages"].back()["content"])
	var id: String = listed["files"][0]["id"]
	_expect(wire.contains(id), "active ID visible on first request")
	var search := _call("find", {"action":"search", "id":id, "query":"CRITICAL"})
	var wrong := _call("wrong", {"action":"read", "id":"f".repeat(24)})
	_expect(not controller._validate_tool_batch([search, {"function":{"name":"apply_patch","arguments":"{}"}}]).success, "attachment batch cannot admit mutation")
	controller.profile["model"] = "different-model"
	client.answer({"tool_calls":[search,wrong]})
	var batch: Array = client.bodies.back()["messages"]
	_expect(batch[-2].tool_call_id == "find" and batch[-1].tool_call_id == "wrong" and batch[-1].content.contains("unavailable"), "each successful or denied call gets one result")
	var hit: Dictionary = JSON.parse_string(batch[-2].content)
	_expect(hit.rows.size() == 1 and hit.rows[0].line == 5003 and hit.rows[0].text == "CRITICAL E347" and not JSON.stringify(batch).contains("context after"), "literal match has precise location without neighboring content")
	client.answer({"tool_calls":[_call("read", {"action":"read","id":id,"start_line":5002,"limit":3})]})
	var page: Dictionary = JSON.parse_string(client.bodies.back().messages.back().content)
	_expect(page.rows.size() == 3 and page.rows[0].text == "before" and page.rows[2].text == "context after", "read surrounding numbered lines from deleted revision")
	var sent := JSON.stringify(client.bodies)
	_expect(not sent.contains("DO_NOT_FORWARD_UNRELATED") and not sent.contains(path.get_base_dir()) and not sent.contains('"text_attachments"') and not sent.contains("different-model"), "actual wire omits unrelated text, private directory, internal fields and mid-turn profile changes")
	client.answer({"content":"Error E347 on line 5003."})
	var state := controller.snapshot_session_state()
	var retained := JSON.stringify(controller.message_history)
	_expect(not retained.contains(id) and not retained.contains("context after") and not retained.contains("CRITICAL") and not controller.attachments.available(turn), "settled history retires lookups, queries and excerpts")
	_expect(not JSON.stringify(state).contains(id) and state.continuation[0].text_attachments == Manager.receipts([draft]), "session snapshot contains only metadata")
	_expect(controller.restore_session_state(1, state.continuation, {}) and not controller.send_user_message("new session", [], [], [draft]), "restore invalidates stale drafts")
	controller.profile = {"provider":"openai","base_url":"https://api.openai.com/v1","model":"gpt-4o","api_key":"synthetic"}
	_expect(controller.send_user_message("Continue"), "restored receipt allows normal follow-up")
	wire = JSON.stringify(client.bodies.back())
	_expect(not wire.contains(Manager.NAME) and not wire.contains(id) and not wire.contains("context after"), "no schema or previous source on another model")
	client.answer({"tool_calls":[search]})
	_expect(client.bodies.back().messages.back().content.contains("unavailable"), "runtime denies forged history access")
	client.answer({"content":"Please reattach."})
	var picture := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	picture.fill(Color.WHITE)
	_write(path, "large new string\n".repeat(5000))
	var current: Dictionary = TextFiles.prepare_file(path, controller.attachments)["file"]
	DirAccess.remove_absolute(path)
	_expect(controller.send_user_message("Work", [Images.prepare_image(picture)["image"]], [], [current]), "Work vision profile accepts mixed input")
	wire = JSON.stringify(client.bodies.back())
	_expect(wire.contains("image_url") and wire.contains("apply_patch") and wire.contains(Manager.NAME) and not wire.contains("large new string"), "Work receives image plus text metadata")
	controller._loop_final_request = true
	var denied := await controller._execute_tool_call(_call("final", {"action":"list"}))
	_expect(denied.outcome == "failed" and not controller._get_tool_definitions().any(func(tool): return tool.function.name == Manager.NAME), "finalization cannot inspect")
	controller._loop_final_request = false
	controller.cancel_current_request()
	_expect(controller.start_new_session() and not controller.send_user_message("stale", [], [], [current]), "Stop and New Session release snapshots")
	controller.queue_free()
	await process_frame


func _test_json_attachment_call_ids() -> void:
	const EXCERPT := "EXCERPT_ONLY_FROM_ATTACHMENT"
	var path := _directory.path_join("json_call_ids.log")
	_write(path, "Routine line\n".repeat(6000) + EXCERPT + "\n")
	for call_id in [7, null, "7"]:
		var controller := TestController.new()
		root.add_child(controller)
		controller.set_mode(Controller.AgentMode.PLAN)
		_enable_local(controller)
		var client := CaptureClient.new()
		controller.set_api_client_for_testing(client)
		var failures: Array[Dictionary] = []
		client.request_failed.connect(func(_id: int, error: Dictionary): failures.append(error))
		var draft: Dictionary = TextFiles.prepare_file(path, controller.attachments)["file"]
		_expect(controller.send_user_message("Inspect the log", [], [], [draft]), "attachment turn must start")
		client.answer_json({"tool_calls": [_call("7", {"action": "list"})]}, "tool_calls")
		var listing: Dictionary = JSON.parse_string(client.bodies.back()["messages"].back()["content"])
		var handle: String = listing.files[0].id
		var call := _call("7", {"action": "read", "id": handle, "start_line": 6001})
		call["id"] = call_id
		var accepted: bool = typeof(call_id) == TYPE_STRING
		_expect(controller._validate_tool_batch([call]).success == accepted, "controller must admit only string call IDs")
		client.answer_json({"tool_calls": [call]}, "tool_calls")
		if accepted:
			var result: Dictionary = client.bodies.back()["messages"].back()
			_expect(client.bodies.size() == 3 and failures.is_empty() and result.get("tool_call_id") == "7" and result.content.contains(EXCERPT), "the same string ID can be reused in a later JSON batch")
		else:
			_expect(client.bodies.size() == 2 and failures.size() == 1 and failures[0].category == "malformed_response", "invalid JSON ID must fail before executing the read or dispatching another request")
		if controller.is_busy():
			client.answer_json({"content": "Finished."}, "stop")
		var live := JSON.stringify(controller.message_history)
		var saved := JSON.stringify(controller.snapshot_session_state())
		_expect(not live.contains(EXCERPT) and not live.contains(handle), "settled live history must exclude attachment excerpts and handles")
		_expect(not saved.contains(EXCERPT) and not saved.contains(handle), "saved continuation must exclude attachment excerpts and handles")
		controller.profile = {"provider": "openai", "base_url": "https://api.openai.com/v1", "model": "gpt-4o", "api_key": "synthetic"}
		_expect(controller.send_user_message("Continue on the other model"), "the same conversation must remain usable after switching models")
		var wire := JSON.stringify(client.bodies.back())
		_expect(not wire.contains(EXCERPT) and not wire.contains(handle), "a model switch must not forward prior attachment evidence")
		client.answer_json({"content": "Okay."}, "stop")
		controller.queue_free()
		await process_frame


func _test_project_pdf_text_tools() -> void:
	const MARKER := "PDF_TEXT_TOOL_MARKER"
	var stream := "BT /F1 12 Tf 15 240 Td (%s) Tj ET" % MARKER
	var pdf := "%PDF-1.4\n"
	var xref := PackedStringArray(["0000000000 65535 f \n"])
	var objects := [
		"<< /Type /Catalog /Pages 2 0 R >>",
		"<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
		"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 300] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
		"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
		"<< /Length %d >>\nstream\n%s\nendstream" % [stream.length(), stream],
	]
	for index in objects.size():
		xref.append("%010d 00000 n \n" % pdf.length())
		pdf += "%d 0 obj\n%s\nendobj\n" % [index + 1, objects[index]]
	pdf += "xref\n0 6\n%s trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % ["".join(xref), pdf.length()]
	var documents := {
		_directory.path_join("layout.PDF"): pdf,
		_directory.path_join("renamed.txt"): pdf,
		_directory.path_join("bom.txt"): "\uFEFF" + pdf,
		_directory.path_join("extension_only.PdF"): MARKER,
	}
	for path in documents:
		_write(path, documents[path])
	var script := _directory.path_join("pdf_control.gd")
	var note := _directory.path_join("pdf_control.txt")
	_write(script, "extends Node\n# " + MARKER)
	_write(note, "Documentation for %PDF-1.4: " + MARKER)
	var controller := TestController.new()
	root.add_child(controller)
	_enable_local(controller)
	var client := CaptureClient.new()
	controller.set_api_client_for_testing(client)
	for mode in [Controller.AgentMode.PLAN, Controller.AgentMode.BUILD]:
		controller.set_mode(mode)
		_expect(controller.send_user_message("Check the saved project files"), "start a project read turn")
		for path in documents:
			var read := await controller._execute_tool_call(_project_tool_call("read_file", {"filepath": path}))
			_expect(read.outcome == "failed" and read.result.contains("paperclip") and not read.result.contains(MARKER) and not read.result.contains("SHA-256:"), "explicit PDF read must give attachment guidance without returning source or a patch hash")
			var search := await controller._execute_tool_call(_project_tool_call("search_files", {"path": path, "query": MARKER}))
			_expect(search.execution.data.matches.is_empty() and search.execution.data.skip_counts.get("pdf") == 1 and not search.result.contains(MARKER), "single-file search must skip PDFs by supported signature or extension")
		var directory := await controller._execute_tool_call(_project_tool_call("search_files", {"path": _directory, "query": MARKER}))
		var hits: Array = directory.execution.data.matches.map(func(match_data): return match_data.filepath)
		_expect(hits.size() == 2 and note in hits and script in hits and directory.execution.data.skip_counts.get("pdf") == documents.size(), "directory search must omit PDFs and still return ordinary text and script matches")
		for path in [note, script]:
			var read := await controller._execute_tool_call(_project_tool_call("read_file", {"filepath": path}))
			_expect(read.outcome == "completed" and read.result.contains(MARKER) and read.execution.data.has("sha256"), "plain text and script controls still return source and a hash")
		client.answer({"content": "Finished."})
	controller.queue_free()
	await process_frame


func _project_tool_call(name: String, args: Dictionary) -> Dictionary:
	return {"id": name, "type": "function", "function": {"name": name, "arguments": JSON.stringify(args)}}


func _test_composer_intake() -> void:
	get_root().size = Vector2i(300, 800)
	var view = ChatScene.instantiate()
	view.set_script(TestChat)
	get_root().add_child(view)
	await process_frame
	view._setup_image_attachments()
	view.agent_controller = TestController.new()
	view.add_child(view.agent_controller)
	var client := FakeClient.new()
	view.agent_controller.set_api_client_for_testing(client)
	view.agent_controller.request_state_changed.connect(view._on_turn_request_state_changed)
	view.agent_controller.message_received.connect(view._on_turn_message_received)
	view.agent_controller.error_occurred.connect(view._on_turn_error_occurred)
	view.agent_controller.request_cancelled.connect(view._on_turn_request_cancelled)
	view.agent_controller.tool_execution_started.connect(view._on_turn_tool_execution_started)
	view.agent_controller.tool_execution_completed.connect(view._on_turn_tool_execution_completed)
	var store := Store.new("user://orca_script_reference_ui_%d" % Time.get_ticks_usec())
	view.session_store = store
	view._session = {}
	view.prompt_input.text = "Compare another script"
	view.prompt_input.select_all()
	var data := {"type": "files", "files": PackedStringArray([_paths[0]])}
	for frame in 4:
		await process_frame
	var drag_source := Control.new()
	drag_source.size = Vector2(10, 10)
	get_root().add_child(drag_source)
	var move := InputEventMouseMotion.new()
	move.position = view.prompt_input.global_position + view.prompt_input.size / 2
	get_root().push_input(move)
	drag_source.force_drag(data, null)
	get_root().push_input(move)
	await process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = move.position
	get_root().push_input(release)
	await process_frame
	_expect(view._draft_script_paths == [_paths[0]] and view.prompt_input.text == "Compare another script", "real Control drag release over TextEdit must attach a script without inserting paths")
	drag_source.queue_free()
	_expect(view._can_drop_image_data(Vector2.ZERO, data, view.prompt_input), "text-only composer must accept internal script file drag")
	view._drop_image_data(Vector2.ZERO, data, view.prompt_input)
	view._drop_image_data(Vector2.ZERO, data, view.prompt_input)
	_expect(view._draft_script_paths == [_paths[0]] and view.prompt_input.text == "Compare another script" and view.prompt_input.has_selection(), "drops must deduplicate and preserve prompt/selection")
	_expect(not view._can_drop_image_data(Vector2.ZERO, {"type": "files", "files": [_paths[0], "res://unsupported.7z"]}, view.prompt_input), "mixed unsupported batches must reject atomically")
	_expect(not view._can_drop_image_data(Vector2.ZERO, {"type": "script_list_element", "script_list_element": view.prompt_input}, view.prompt_input), "arbitrary editor-control drag references must be rejected")
	view._set_request_active(true)
	_expect(view._attach_files([_paths[1]]), "busy turns must allow next-message reference drafts")
	view._set_request_active(false)
	view._remove_script_reference(1)
	_write(_paths[0], "extends Node\n# changed after drop\n")
	_expect(view._prepare_script_references()["references"][0]["content"].contains("changed after drop"), "source must be refreshed at Send rather than cached at drop")
	view._attach_files(_paths.slice(1, 4))
	_expect(not view._attach_files([_paths[4]]) and view._draft_script_paths.size() == 4, "reference count overflow must preserve accepted drafts")
	for frame in 6:
		await process_frame
	_expect(view._script_reference_tray.size.x <= view.composer.size.x and view._script_reference_tray.size.y < 180 and view.get_combined_minimum_size().x <= 300, "four reference chips must remain bounded at narrow dock widths")
	view._draft_script_paths = [_paths[0]]
	view._refresh_script_reference_tray()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_paths[0]))
	view._on_send_button_pressed()
	_expect(view._draft_script_paths == [_paths[0]] and view.prompt_input.text == "Compare another script" and client.requests.is_empty(), "missing-file preflight must preserve the complete draft and avoid transport")
	_write(_paths[0], "extends Node\n# changed after drop\n")
	view._on_send_button_pressed()
	_expect(view._draft_script_paths.is_empty() and client.requests.back()["messages"].back()["script_references"][0]["content"].contains("changed after drop"), "submission must send current snapshots and clear only submitted draft references")
	_expect(view.chat_feed.find_children("*", "PanelContainer", true, false).any(func(node): return node is Tray), "submitted messages must display script reference chips")
	var saved := store.load_session(view._session["id"])
	view._clear_chat_feed()
	view._render_session_event(saved["events"][0])
	_expect(view.chat_feed.find_children("*", "PanelContainer", true, false).any(func(node): return node is Tray), "restored user messages must display the same referenced scripts")
	view._attach_files([_paths[1]])
	client.fail()
	_expect(view._draft_script_paths == [_paths[1]], "provider failure must preserve newer reference drafts")
	view._draft_script_paths.clear()
	view.prompt_input.text = "Retry reference"
	view._attach_files([_paths[0]])
	view._on_send_button_pressed()
	client.fail()
	_expect(view._draft_script_paths == [_paths[0]] and view.prompt_input.text == "Retry reference", "pre-tool provider failure must restore the submitted reference draft if no newer draft exists")
	var note := _directory.path_join("readme.md")
	_write(note, "Version 1")
	var external := ProjectSettings.globalize_path("user://outside %d.gd" % Time.get_ticks_usec())
	_write(external, "# external file")
	_expect(not view._attach_files([external]), "an internal payload cannot attach an arbitrary absolute path")
	view.image_button.pressed.emit()
	view._image_picker.files_selected.emit(PackedStringArray([external, ProjectSettings.globalize_path(note), ProjectSettings.globalize_path(_paths[0])]))
	_expect(view._draft_files == [{"name": external.get_file(), "content": "# external file"}, {"name": note, "content": "Version 1"}] and view._draft_script_paths == [_paths[0]], "picker strips host paths and routes project scripts through source-at-Send")
	DirAccess.remove_absolute(external)
	_write(note, "Version 2")
	view._script_reference_tray._grid.get_child(2).get_child(0).pressed.emit()
	_expect(view._image_preview.visible and not view._preview_text.editable and view._preview_text.text == "Version 1", "preview shows the immutable attachment after a disk change")
	view._image_preview.hide()
	view._script_reference_tray._grid.get_child(1).get_child(1).pressed.emit()
	_expect(view._draft_files.size() == 1 and view._draft_files[0]["name"] == note and view._draft_script_paths.size() == 1, "removing a text chip preserves project script references")
	view._remove_script_reference(0)
	view.prompt_input.text = ""
	view._sync_send_availability()
	_expect(not view.send_button.disabled, "a text attachment alone must enable Send")
	view._on_send_button_pressed()
	_expect(view._draft_files.is_empty() and client.requests.back()["messages"].back()["text_attachments"][0]["content"] == "Version 1", "send the previewed text, even without a prompt")
	client.fail()
	_expect(view._draft_files.size() == 1, "pre-tool errors restore a file-only draft")
	view._on_send_button_pressed()
	view._attach_files([note])
	client.fail()
	_expect(view._draft_files.size() == 1 and view._draft_files[0]["content"] == "Version 2", "newer text drafts survive provider failure")
	view._draft_files.clear()
	_write(note, "Preview only\n".repeat(6000))
	_expect(view._attach_files([note]), "large file through project intake")
	var draft: Dictionary = view._draft_files[0]
	view._script_reference_tray._grid.get_child(0).get_child(0).pressed.emit()
	_expect(view._preview_text.text.begins_with("Preview only") and view._preview_text.text.length() < 8200, "preview is bounded")
	view._image_preview.hide()
	var count := client.requests.size()
	view._on_send_button_pressed()
	_expect(client.requests.size() == count and view._draft_files == [draft], "Chat-only preflight preserves the complete draft")
	_enable_local(view.agent_controller)
	view._on_send_button_pressed()
	client.fail()
	_expect(view._draft_files == [draft], "failure restores immutable large draft")
	view._on_send_button_pressed()
	var turn: int = view.agent_controller._active_turn_id
	_write(note, "newer draft\n".repeat(6000))
	view._attach_files([note])
	client.complete({"tool_calls":[_call("listed", {"action":"list"})]})
	var list: Dictionary = JSON.parse_string(client.requests.back().messages.back().content)
	var id: String = list.files[0].id
	client.complete({"tool_calls":[_call("found", {"action":"search","query":"Preview only","id":id,"limit":1})]})
	_expect(client.requests.back().messages.back().content.contains("Preview only") and not JSON.stringify(client.requests.back()).contains("newer draft"), "next draft is isolated from active turn")
	client.fail()
	saved = store.load_session(view._session["id"])
	var serialized := JSON.stringify(saved)
	_expect(not serialized.contains("Preview only") and not serialized.contains(id) and not serialized.contains("newer draft") and serialized.contains("inspect_attachment"), "stored user and activity receipts exclude ID, query and snippets")
	_expect(not view.agent_controller.attachments.available(turn) and view._draft_files[0].snapshot.text.begins_with("newer draft"), "tool failure expires active turn only")
	view._on_send_button_pressed()
	turn = view.agent_controller._active_turn_id
	view.agent_controller.tool_execution_started.connect(func(_t, _call_id, _name, _args): view.agent_controller.cancel_current_request(), CONNECT_ONE_SHOT)
	client.complete({"tool_calls":[_call("stop1", {"action":"list"}),_call("stop2", {"action":"list"})]})
	_expect(not view.agent_controller.attachments.available(turn) and view._submitted_image_draft.is_empty() and not view._request_active and view._session_resumable and view.agent_controller.message_history.back().content.contains("RECOVERY CHECKPOINT"), "Stop during batch settles every call, keeps resumable history and releases source")
	view._session_resumable = false
	_expect(not view._attach_files([_paths[1]]), "view-only sessions must reject attachment intake")
	_test_attachment_provider_errors(view, note)
	store.delete_all_sessions()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root() + "/index.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root()))
	view.queue_free()
	await process_frame


func _test_attachment_provider_errors(view: TestChat, note: String) -> void:
	const EXCERPT := "PRIVATE_EXCERPT_IN_REJECTED_REQUEST"
	var picture := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	picture.fill(Color.CORNFLOWER_BLUE)
	var data_url: String = Images.PNG_PREFIX + Images.prepare_image(picture)["image"]["data"]
	var client := CaptureClient.new()
	view.agent_controller.set_api_client_for_testing(client)
	var console := ConsoleCapture.new()
	OS.add_logger(console)
	_write(note, "Routine log\n".repeat(6000) + EXCERPT + "\n")
	for channel in ["http", "sse"]:
		view._start_new_session()
		_expect(view._attach_files([note]), "attach the synthetic private log for the error fixture")
		view.prompt_input.text = "Inspect the final line."
		view._on_send_button_pressed()
		client.answer_json({"tool_calls": [_call("list_for_error", {"action": "list"})]}, "tool_calls")
		var listing: Dictionary = JSON.parse_string(client.bodies.back().messages.back().content)
		var handle: String = listing.files[0].id
		client.answer_json({"tool_calls": [_call("read_for_error", {"action": "read", "id": handle, "start_line": 6001})]}, "tool_calls")
		_expect(client.bodies.back().messages.back().content.contains(EXCERPT), "failure follows a request containing the actual private excerpt")
		var echo := "%s %s %s" % [EXCERPT, handle, data_url]
		console.output = ""
		if channel == "http":
			client.fail_http(503, echo)
		else:
			client.fail_stream(echo)
		var session: Dictionary = view.session_store.load_session(view._session["id"])
		var status: String = session.events.back().text
		var checkpoint := JSON.stringify(session.continuation)
		_expect(status.contains("HTTP 503") and status.contains("retry") if channel == "http" else status.contains("streaming error"), "safe provider error preserves useful status and retry guidance")
		_expect(session.resumable and checkpoint.contains("RECOVERY CHECKPOINT") and not console.output.is_empty(), "provider failure writes a resumable checkpoint and logs a local diagnostic")
		var visible := console.output + JSON.stringify(session.events) + checkpoint
		_expect(not visible.contains(EXCERPT) and not visible.contains(handle) and not visible.contains(Images.PNG_PREFIX), "attachment error echoes must not reach the console, saved events or recovery")
		_expect(view._restore_session(session), "reload the recovered conversation through History")
		view.prompt_input.text = "Follow up without reattaching."
		view._on_send_button_pressed()
		var wire := JSON.stringify(client.bodies.back())
		_expect(not wire.contains(EXCERPT) and not wire.contains(handle) and not wire.contains(Images.PNG_PREFIX), "follow-up does not contain failed evidence or its error echo")
		client.answer_json({"content": "Ordinary reply after recovery."}, "stop")
		session = view.session_store.load_session(view._session["id"])
		_expect(session.events.back().text == "Ordinary reply after recovery.", "provider error handling does not filter ordinary replies")
	view.prompt_input.text = "Plain request."
	view._on_send_button_pressed()
	client.fail_http(400, "Ordinary diagnostic detail.")
	_expect(console.output.contains("Ordinary diagnostic detail."), "error detail returns on a later request without private evidence")
	OS.remove_logger(console)


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
