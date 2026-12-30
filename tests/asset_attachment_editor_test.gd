@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Files = preload("res://addons/orca/scripts/text_attachments.gd")
const Assets = preload("res://addons/orca/scripts/asset_attachment_inspector.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const PROJECT_ZIP := "res://tests/project.zip"

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	var intake_error := ""
	func _refresh_model_metadata() -> void: pass
	func _show_image_intake_error(error: String) -> void: intake_error = error

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		bodies.append(JSON.parse_string(JSON.stringify(body)))
		_is_requesting = false
	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices": [{"message": message}]})

var _failures := PackedStringArray()
var _view: FixtureChat
var _client: CaptureClient
var _controller: Controller
var _folder := OS.get_environment("ORCA_TEST_ASSET_FIXTURES")


func _init() -> void:
	call_deferred("_run")


func _check(value: bool, failure: String) -> void:
	if not value: _failures.append(failure)


func _run() -> void:
	for frame in 60: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/model", "gpt-3.5-turbo")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-no-network")
	if DisplayServer.get_name() == "headless": root.size = Vector2i(1200, 850)
	var view := ChatScene.instantiate()
	view.set_script(FixtureChat)
	_view = view
	root.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = Vector2(300, 700)
	_controller = _view.agent_controller
	_client = CaptureClient.new()
	_controller.set_api_client_for_testing(_client)
	use_managed_attachment_fixture(_view, _client, "gpt-3.5-turbo")
	_controller.set_mode(Controller.AgentMode.PLAN)
	await process_frame
	_test_formats()
	await _test_workflow()
	_view.queue_free()
	await process_frame
	for failure in _failures: printerr("asset_attachment_editor_test: ", failure)
	if _failures.is_empty(): print("asset_attachment_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _test_formats() -> void:
	for filename in ["Traversal.zip", "Symlink.zip", "Collision.zip", "File parent.zip", "Bad header.zip", "Expansion.zip", "Malformed.gltf"]:
		var bytes := FileAccess.get_file_as_bytes(_folder.path_join(filename))
		_check(Assets.inspect(bytes, filename.get_extension()).has("error"), "reject " + filename)
	var bytes := FileAccess.get_file_as_bytes(_folder.path_join("Bad CRC.zip"))
	var structure := Assets.inspect(bytes, "zip")
	_check(not structure.has("error") and Assets.entry_preview(bytes, structure["sections"]["entries"][1]).has("error"),
		"reject a corrupted stored preview even if the directory and headers agree")
	var font := Assets.inspect(FileAccess.get_file_as_bytes(_folder.path_join("Test face.ttf")), "ttf")
	_check(font.get("summary", {}).get("names", {}).get("family") == "Synthetic Ω Face", "TrueType reports Unicode name-table metadata")
	var families := {"DejaVuSans.ttf": "DejaVu Sans", "NimbusSans-Regular.otf": "Nimbus Sans"}
	for filename: String in families:
		var path := _folder.path_join(filename)
		if not FileAccess.file_exists(path): continue
		font = Assets.inspect(FileAccess.get_file_as_bytes(path), filename.get_extension())
		_check(font.get("summary", {}).get("names", {}).get("family") == families[filename], "inspect actual installed font " + filename)
	var malformed := FileAccess.get_file_as_bytes(_folder.path_join("Test face.otf"))
	malformed[23] = 255
	_check(Assets.inspect(malformed, "otf").has("error"), "font table outside the snapshot is rejected")
	var receipt := {"name": "archive.zip", "kind": "archive", "bytes": Assets.MAX_SOURCE}
	_check(Files.validate([receipt]).is_empty() and Files.validate([receipt, receipt, receipt]) == Assets.LIMIT_ERROR,
		"separate per-message asset limit applies to receipts")


func _select(names: Array[String]) -> void:
	_view.image_button.pressed.emit()
	var picker := _view._image_picker
	_check(is_instance_valid(picker), "normal picker opened")
	if not is_instance_valid(picker): return
	_check(Array(picker.filters).any(func(filter): return filter.begins_with("*.glb,*.GLB")), "picker advertises structured assets")
	var paths := PackedStringArray()
	for filename in names: paths.append(_folder.path_join(filename))
	picker.files_selected.emit(paths)


func _call(id: String, args: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}}


func _inspect(calls: Array) -> Array:
	var count := _client.bodies.size()
	_client.answer({"tool_calls": calls})
	var deadline := Time.get_ticks_msec() + 4000
	while _controller.is_busy() and _client.bodies.size() == count and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(_client.bodies.size() == count + 1, "one follow-up for a complete tool batch")
	if _client.bodies.size() == count: return []
	var messages: Array = _client.bodies.back()["messages"]
	var reports := []
	for index in calls.size():
		var tool: Dictionary = messages[messages.size() - calls.size() + index]
		_check(tool.get("role") == "tool" and tool.get("tool_call_id") == calls[index]["id"], "matching tool result in call order")
		var parser := JSON.new()
		reports.append(parser.data if parser.parse(tool.get("content", "")) == OK and parser.data is Dictionary else {"error": tool.get("content")})
	return reports


func _test_workflow() -> void:
	_select(["Gate.glb", "Traversal.zip"])
	_check(_view._draft_files.is_empty() and _view.intake_error == Assets.ZIP_ERROR, "invalid ZIP rejects a mixed selection atomically")
	_select(["Gate.glb", "Gate.gltf", "Test face.otf"])
	if _view._draft_files.size() != 3:
		_check(false, "picker accepted structural snapshots: " + _view.intake_error)
		return
	var source: Dictionary = _view._draft_files[0]
	_check(_controller._submission_error([], [], [source], {"provider": "orca_cloud", "hosted_text_attachments": true}) == Assets.PROFILE_ERROR,
		"existing managed large-text flag cannot enable assets")
	_view._show_text_preview(source)
	_check(_view._preview_text.visible and _view._preview_text.text.contains('"meshes": 1'), "narrow dock previews local metadata before Send")
	_view._image_preview.hide()
	var digest := FileAccess.get_sha256(PROJECT_ZIP)
	var drop := {"type": "files", "files": [PROJECT_ZIP]}
	_check(_view._can_drop_image_data(Vector2.ZERO, drop, _view.prompt_input), "normal FileSystem hover admits project ZIP")
	_view._drop_image_data(Vector2.ZERO, drop, _view.prompt_input)
	_check(_view._draft_files.size() == 4 and not Tools._read_file(PROJECT_ZIP).get("success", true), "ZIP uses attachment operations instead of project text reads")
	_check(DirAccess.remove_absolute(_folder.path_join("Gate.glb")) == OK, "delete exact GLB source before Send")
	_view.prompt_input.text = "Inspect the gate animation, font, and the selected design note."
	_view._on_send_button_pressed()
	if _client.bodies.size() != 1:
		_check(false, "Text-only Agent sent the structured asset receipts")
		return
	if OS.get_environment("ORCA_TEST_MANAGED_ATTACHMENTS") == "1":
		_check(_client._configured_provider == "orca_cloud", "the dock uses the managed transport for structured assets")
	var initial := JSON.stringify(_client.bodies.back())
	_check(initial.contains("asset_items") and initial.contains("archive_entry") and not initial.contains("emerald bridge") \
		and not initial.contains("Synthetic Ω Face") and not initial.contains(_folder), "initial body has schemas and filename/size receipts only")
	var listed := await _inspect([_call("list", {"action": "list"})])
	if listed.is_empty() or listed[0].get("files", []).size() != 4:
		_check(false, "list returned all four typed snapshots")
		return
	var handles: Array = listed[0]["files"].map(func(file): return file["id"])
	var reports := await _inspect([
		_call("mesh", {"action": "asset_items", "id": handles[0], "section": "meshes"}),
		_call("animation", {"action": "asset_items", "id": handles[0], "section": "animations"}),
		_call("gltf", {"action": "info", "id": handles[1]}),
		_call("font", {"action": "info", "id": handles[2]}),
		_call("entries", {"action": "asset_items", "id": handles[3], "section": "entries", "page_size": 2}),
	])
	if reports.size() != 5: return
	var meshes: Array = reports[0].get("items", [{}])
	var animations: Array = reports[1].get("items", [{}])
	var json_structure: Dictionary = reports[2].get("structure", {})
	_check(meshes[0].get("name") == "Gate" and meshes[0].get("indexed_primitives") == 1 and meshes[0].get("declared_vertex_count") == 3 \
		and animations[0].get("declared_time_range_s") == [0.0, 1.75], "deleted GLB retains mesh and animation declarations")
	_check(json_structure.get("buffers_with_uri") == 1 and json_structure.get("images_with_uri") == 1 \
		and json_structure.get("references_resolved") == false, "glTF references are counted without paths, reads or requests")
	_check(reports[3].get("structure", {}).get("format") == "OpenType CFF" \
		and reports[3].get("structure", {}).get("glyph_count") == 24, "font info reports typed structural metadata without loading the font")
	_check(reports[4].get("next_index") == 2 and reports[4].get("items", []).size() == 2, "ZIP lists a bounded page with a continuation index")
	reports = await _inspect([
		_call(handles[3], {"action": "archive_entry", "id": handles[3], "entry_index": 1}),
		_call("compressed", {"action": "archive_entry", "id": handles[3], "entry_index": 2}),
		_call("path", {"action": "archive_entry", "id": handles[3], "entry_index": 1, "path": "notes/design.md"}),
	])
	if reports.size() != 3: return
	_check(reports[0].get("entry", {}).get("text_preview") == "Exact stored excerpt: emerald bridge\n", "exact requested stored text preview")
	_check(reports[1].get("entry", {}).get("method") == "deflate" and reports[1].get("entry", {}).get("preview_available") == false \
		and reports[2].has("error"), "deflate is metadata only and paths cannot be used as arguments")
	var wire := JSON.stringify(_client.bodies)
	_check(not wire.contains("PRIVATE-NOT-RESOLVED") and not wire.contains("example.invalid") \
		and not wire.contains("PRIVATE_COMPRESSED_CONTENT") and not wire.contains("image_url"), "wire excludes URIs, uninspected data and image parts")
	_client.answer({"content": "I reviewed the requested structure and selected note."})
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	var history := JSON.stringify(saved)
	_check(history.contains("Gate.glb") and history.contains("project.zip") and not history.contains(handles[3]) \
		and not history.contains("emerald bridge") and not history.contains("declared_time_range_s"), "History keeps file receipts without handles and evidence")
	_check(FileAccess.get_sha256(PROJECT_ZIP) == digest and not DirAccess.dir_exists_absolute("res://notes") \
		and not FileAccess.file_exists("res://escape.txt"), "no project copy or extraction")
	var count := _client.bodies.size()
	_view.prompt_input.text = "Can you recheck the archive?"
	_view._on_send_button_pressed()
	if _client.bodies.size() != count + 1:
		_check(false, "next ordinary request was sent")
		return
	var follow_up := JSON.stringify(_client.bodies.back())
	_check(not follow_up.contains(handles[3]) and not follow_up.contains("emerald bridge") and not follow_up.contains("archive_entry"),
		"new turns keep receipts but cannot replay the tools, handles or excerpt")
	_client.answer({"content": "Reattach the archive for a new inspection."})
