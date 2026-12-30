@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const PdfWorker = preload("res://addons/orca/scripts/pdf_attachment_worker.gd")
const Files = preload("res://addons/orca/scripts/text_attachments.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Vision = preload("res://addons/orca/scripts/image_capability.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const ChatContinuation = preload("res://addons/orca/scripts/chat_continuation.gd")
const Zhipu = preload("res://addons/orca/scripts/providers/zhipu_provider.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const PROJECT_PDF := "res://tests/Project layout.pdf"
const DENSE_PDF := "Long filename for the four-page platformer project handover.pdf"

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	var intake_error := ""
	func _refresh_model_metadata() -> void: pass
	func _show_image_intake_error(error: String) -> void: intake_error = error

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var bodies: Array[Dictionary] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		bodies.append(body.duplicate(true))
		_is_requesting = false
	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices": [{"message": message}]})

var _failures := PackedStringArray()
var _view: FixtureChat
var _client: CaptureClient
var _controller: Controller
var _fixtures := OS.get_environment("ORCA_TEST_PDF_FIXTURES")
var _external := ""


func _init() -> void:
	call_deferred("_run")


func _check(value: bool, description: String) -> void:
	if not value: _failures.append(description)


func _run() -> void:
	for frame in 60: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/model", "gpt-4o")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-offline-only")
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
	use_managed_attachment_fixture(_view, _client, "gpt-4o")
	_controller.set_mode(Controller.AgentMode.PLAN)
	await process_frame
	var before := FileAccess.get_sha256(PROJECT_PDF)
	_external = _fixtures.path_join("Inventory Design.PDF")
	if await _test_picker_and_plan():
		var dense := _fixtures.path_join(DENSE_PDF)
		await _test_pdf_draft_close(dense)
		await _test_dense_handover(dense)
		await _test_pdf_inspection_limit()
		await _test_text_and_stop(settings)
	_check(not before.is_empty() and FileAccess.get_sha256(PROJECT_PDF) == before, "no project PDF changes")
	_check(not FileAccess.file_exists("res://" + _external.get_file()), "no project copy of the external PDF")
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	for failure in _failures: printerr("pdf_attachment_editor_test: ", failure)
	if _failures.is_empty(): print("pdf_attachment_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _select(paths: Array[String]) -> void:
	_view.image_button.pressed.emit()
	var picker := _view._image_picker
	_check(is_instance_valid(picker), "the paperclip opened its normal picker")
	if not is_instance_valid(picker): return
	_check(Array(picker.filters).any(func(filter): return filter.begins_with("*.pdf,*.PDF")), "the shared picker includes a PDF filter")
	picker.files_selected.emit(PackedStringArray(paths))


func _request_after(count: int, timeout_ms: int) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while _client.bodies.size() == count and _controller.is_busy() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(_client.bodies.size() == count + 1, "exactly one outgoing continuation after a complete batch")
	return _client.bodies.back() if _client.bodies.size() > count else {}


func _call(id: String, args: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}}


func _invoke(calls: Array, timeout_ms: int = 12000) -> Dictionary:
	var count := _client.bodies.size()
	_client.answer({"tool_calls": calls})
	return await _request_after(count, timeout_ms)


func _report(message: Dictionary) -> Dictionary:
	var data = JSON.parse_string(str(message.get("content", "")))
	_check(data is Dictionary, "attachment report is valid JSON")
	return data if data is Dictionary else {}


func _test_picker_and_plan() -> bool:
	_check(not _view._attach_files([_external]), "an arbitrary absolute payload cannot attach a PDF")
	var note := _fixtures.path_join("readme.md")
	_select([note, _fixtures.path_join("Not a PDF.pdf")])
	_check(_view._draft_files.is_empty() and not _view.intake_error.is_empty(), "invalid PDF rejects the mixed picker batch atomically")
	_select([_external, note])
	if _view._draft_files.size() != 2:
		_check(false, "picker accepts the exact external PDF and Markdown")
		return false
	var draft: Dictionary = _view._draft_files[0]
	var expected := {"name": _external.get_file(), "kind": "pdf", "bytes": Files.byte_count(draft)}
	_check(Manager.receipts([draft]) == [expected], "only the external basename, kind and size survive the intake path")
	_check(not Files.validate([expected.merged({"id": "forged"})]).is_empty() and not Files.validate([{"name": expected.name, "content": "forged"}]).is_empty(), "PDF history cannot store arbitrary fields or inline content")
	_check(_controller._submission_error([], [], [draft], {"provider": "orca_cloud", "hosted_text_attachments": true}) == Manager.PDF_PROFILE_ERROR, "a legacy Cloud attachment flag cannot authorize PDF")
	_check(_controller._submission_error([], [], [draft], {"provider": "local_openai", "model": "fixture", "base_url": "http://127.0.0.1:18473/v1"}) == Manager.PDF_PROFILE_ERROR, "Chat-only profiles keep the draft")
	_check(not Manager.new().draft_error([draft]).is_empty(), "PDF draft is bound to the controller session")
	var link := _fixtures.path_join("Link.pdf")
	_check(DirAccess.open(_fixtures).create_link(_external, link) == OK, "fixture created a source link")
	_select([link])
	_check(_view._draft_files.size() == 2, "PDF picker rejects symbolic links and retains its draft")
	DirAccess.remove_absolute(link)
	var drop := {"type": "files", "files": [PROJECT_PDF]}
	_check(_view._can_drop_image_data(Vector2.ZERO, drop, _view.prompt_input), "hover accepts an internal PDF without parsing")
	_view._drop_image_data(Vector2.ZERO, drop, _view.prompt_input)
	_check(_view._draft_files.size() == 3, "the actual conversation drop target admits a project PDF")
	_check(not _view.send_button.disabled, "an attachment can enable Send with an empty prompt")
	Localization.select_language("es")
	await process_frame
	var chip: Button = _view._script_reference_tray._grid.get_child(0).get_child(0)
	_check(chip.text == _external.get_file() and chip.tooltip_text.contains("PDF") and not chip.tooltip_text.contains("sending turn"), "narrow localized chip retains the literal basename")
	chip.pressed.emit()
	_check(_view._preview_text.visible and not _view._preview_text.editable and _view._preview_text.text.begins_with(Localization.message("PDF · %d bytes") % expected.bytes), "PDF preview describes its local snapshot and one-turn intake")
	_view._image_preview.hide()
	Localization.select_language("en")
	_check(DirAccess.remove_absolute(_external) == OK, "delete the original before inspecting the captured revision")
	_view.prompt_input.text = "Use pages 8–12 and look at the scan on page 2."
	_view._on_send_button_pressed()
	if _client.bodies.is_empty():
		_check(false, "Plan accepts PDF with the verified worker and a vision Agent profile")
		return false
	var initial: Dictionary = _client.bodies.back()
	if OS.get_environment("ORCA_TEST_MANAGED_ATTACHMENTS") == "1":
		_check(_client._configured_provider == "orca_cloud", "the dock uses the managed transport for the PDF turn")
	var wire := JSON.stringify(initial)
	_check(wire.contains("start_page") and wire.contains("render") and wire.contains(expected.name) and wire.contains("Inventory begins here"), "initial request advertises PDF capabilities and mixed document metadata")
	_check(not wire.contains(_fixtures) and not wire.contains("Inventory slot rules") and not wire.contains("Orca design") and not wire.contains("apply_patch") and not wire.contains("image_url"), "Plan sends no raw PDF, page text, metadata title, render or mutation schema early")
	var body := await _invoke([_call("listed", {"action": "list"})])
	if body.is_empty(): return false
	var list := _report(body.messages.back())
	var listed: Array = list.get("files", [])
	if listed.size() != 2:
		_check(false, "list offers the two PDF snapshots in selection order")
		return false
	var attachment: String = listed[0]["id"]
	var project_attachment: String = listed[1]["id"]
	_check(attachment != project_attachment and listed[0]["kind"] == "pdf", "PDF revisions have distinct typed IDs")
	body = await _invoke([
		_call(attachment, {"action": "info", "id": attachment}),
		_call("range", {"action": "read", "id": attachment, "start_page": 8, "end_page": 12}),
		_call("wrong_kind", {"action": "read", "id": attachment, "start_line": 1}),
	])
	if body.is_empty(): return false
	var info := _report(body.messages[-3])
	var pages := _report(body.messages[-2])
	_check(info.get("page_count") == 20 and info.get("metadata", {}).get("Title") == "Orca design – 界", "real page count and Unicode metadata from the deleted snapshot")
	_check(body.messages[-3].tool_call_id == attachment, "the provider's tool-call ID remains exact on the active wire")
	var activities: Array = _view._session.get("events", []).filter(func(event): return event.get("name") == Manager.NAME)
	if activities.size() == 4:
		var event: Dictionary = activities[1]
		var card = _view._tool_cards.get(event.id)
		_check(event.id != attachment and event.outcome == "completed" and is_instance_valid(card) and card._details.text.contains('"page_count": 20'), "the independently identified live PDF card and its own receipt receive completion")
	else:
		_check(false, "each list and inspection has its own activity receipt")
	_check(pages.get("rows", []).size() == 5 and pages.get("through_page") == 12 and str(body.messages[-2].content).contains("Inventory slot rules"), "pages 8–12 arrive with numbered extracted evidence")
	_check(body.messages[-1].tool_call_id == "wrong_kind" and str(body.messages[-1].content).contains("Unexpected PDF argument"), "mixed invalid calls retain one matching result")
	body = await _invoke([
		_call("found", {"action": "search", "id": attachment, "query": " CRITICAL [E347] ", "start_page": 17}),
		_call("scan", {"action": "read", "id": attachment, "start_page": 2}),
	])
	if body.is_empty(): return false
	var found := _report(body.messages[-2])
	var matches: Array = found.get("rows", [])
	_check(matches.size() == 1 and matches[0].get("page") == 18 and matches[0].get("match_offset") == 1 \
		and matches[0].get("text") == " CRITICAL [E347] " and found.get("through_page") == 20, "literal search preserves edge spaces and the exact page and offset")
	var scan := _report(body.messages[-1])
	_check(scan.get("no_text_pages") == [2.0] and scan.get("rows") == [] and scan.get("ocr_available") == false, "no embedded text is evidence about extraction, with no OCR claim")
	body = await _invoke([_call("split", {"action": "read", "id": attachment, "start_page": 4, "end_page": 5})])
	if body.is_empty(): return false
	var split := _report(body.messages[-1])
	var offset := int(split.get("next_offset", 1))
	_check(split.get("through_page") == 3 and split.get("next_page") == 4 and offset > 385 \
		and split.get("text_limit_pages") == [4.0], "a dense real page returns a larger fragment and its exact cursor")
	body = await _invoke([_call("next_fragment", {"action": "read", "id": attachment, "start_page": 4, "end_page": 5, "offset": offset})])
	if body.is_empty(): return false
	var fragment := _report(body.messages[-1])
	var rows: Array = fragment.get("rows", [])
	_check(not rows.is_empty() and rows[0].get("offset") == offset \
		and fragment.get("next_offset") == offset + str(rows[0].get("text", "")).length(), "resume the same page at the exact next Unicode offset")
	var response := await _invoke([
		_call("render", {"action": "render", "id": attachment, "start_page": 2}),
		_call("forged", {"action": "info", "id": "f".repeat(24), "path": _external}),
	], PdfWorker.RENDER_DEADLINE_MS + 1500)
	if response.is_empty(): return false
	var messages: Array = response["messages"]
	var evidence = messages[-1]["content"]
	_check(messages[-3].get("tool_call_id") == "render" and messages[-2].get("tool_call_id") == "forged" and messages[-1].role == "user", "page input follows the complete matching Chat tool batch")
	if evidence is Array and evidence.size() == 2:
		var picture := Image.new()
		var pixels := Marshalls.base64_to_raw(evidence[1]["image_url"]["url"].trim_prefix(Images.PNG_PREFIX))
		_check(picture.load_png_from_buffer(pixels) == OK and picture.get_size() == Vector2i(1200, 800), "only the requested rotated page is rendered")
		if not picture.is_empty():
			_check(picture.get_pixel(600, 400).is_equal_approx(Color8(18, 175, 50)), "vision pixels show the scanned image rather than an empty page")
	else:
		_check(false, "vision input contains one image and its attachment/page label")
	var live := JSON.stringify(_controller.message_history)
	_check(not JSON.stringify(_client.bodies).contains("PRIVATE_UNREQUESTED_CONTENT") and live.count(Manager.PAGE_FIELD) == 1, "only selected content reaches the provider")
	_test_other_transports(_controller.message_history, response.tools)
	_client.answer({"content": "Reviewed pages 8–12 and the image of page 2."})
	var session: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved := JSON.stringify(session)
	_check(not session.get("truncated", true) and saved.contains(expected.name) and not saved.contains(Manager.PAGE_FIELD) and not saved.contains(attachment) and not saved.contains("CRITICAL [E347]") and not saved.contains("Orca design"), "History retains only PDF filename, kind, size and sanitized tool receipts")
	_check(not JSON.stringify(_controller.message_history).contains(Manager.PAGE_FIELD) and not _controller.send_user_message("Old PDF", [], [], [expected]), "settlement clears pixels and cannot read from receipts")
	_check(_view._restore_session(session), "clean PDF history restores without any live attachment authority")
	return true


func _test_other_transports(canonical: Array, tools: Array) -> void:
	var stripped := canonical.duplicate(true)
	for message in stripped: message.erase(Manager.PAGE_FIELD)
	_check(Budget.estimate_tokens(canonical, tools) >= Budget.estimate_tokens(stripped, tools) + Images.image_token_reserve({"width": 1200, "height": 800}), "context budget charges for the projected visual evidence")
	var probe := CaptureClient.new()
	add_child(probe)
	var errors := []
	probe.request_failed.connect(func(_id, error): errors.append(error))
	var anthropic := {"provider": "anthropic", "model": "claude-sonnet-4-6", "base_url": "https://api.anthropic.com/v1", "api_key": "synthetic"}
	anthropic["image_input_override"] = {"binding": Vision.binding(anthropic), "enabled": true}
	probe.send_chat_completion(canonical, tools, anthropic)
	if not probe.bodies.is_empty():
		var blocks: Array = probe.bodies.back().messages.back().content
		_check(blocks.size() == 4 and blocks[0].type == "tool_result" and blocks[1].type == "tool_result" and blocks[3].type == "image", "Anthropic preserves batch pairing then adds page evidence")
	else:
		_check(false, "Anthropic should accept the projected continuation: " + str(errors))
	var responses := {"provider": "azure", "model": "gpt-4o", "base_url": "http://127.0.0.1:18473/openai/v1", "api_key": "synthetic", "api_mode": "responses"}
	responses["image_input_override"] = {"binding": Vision.binding(responses), "enabled": true}
	probe.send_chat_completion(canonical, [], responses)
	if probe.bodies.size() == 2:
		var input: Array = probe.bodies.back().input
		_check(input[-2].type == "function_call_output" and input[-1].content[1].type == "input_image" and not probe.bodies.back().has("tools"), "Responses no-tools finalization retains the function output and page image")
	else:
		_check(false, "Responses should accept the projected continuation: " + str(errors))
	var zhipu := {"provider": "zhipu", "model": "glm-5.4", "base_url": Zhipu.BASE_URL, "api_key": "synthetic", ChatContinuation.TURN_FIELD: "a".repeat(32)}
	zhipu["image_input_override"] = {"binding": Vision.binding(zhipu), "enabled": true}
	var signed := canonical.duplicate(true)
	for index in range(signed.size() - 1, -1, -1):
		if not signed[index].get("tool_calls") is Array: continue
		Zhipu.seal_reasoning(signed[index], "private fixture reasoning", zhipu)
		ChatContinuation.bind_message(signed[index], zhipu)
		break
	probe.send_chat_completion(signed, tools, zhipu)
	_check(probe.bodies.size() == 3 and JSON.stringify(probe.bodies.back()).contains("private fixture reasoning") and not JSON.stringify(probe.bodies.back()).contains(Zhipu.PRIVATE_FIELD), "rendered evidence cannot displace the actual active Chat reasoning boundary: " + str(errors))
	errors.clear()
	var incomplete := canonical.slice(0, canonical.size() - 1)
	probe.send_chat_completion(incomplete, tools, anthropic)
	probe.send_chat_completion(canonical, tools, anthropic, {"_orca_include_history_images": false})
	_check(probe.bodies.size() == 3 and errors.size() == 2, "missing result or text-only policy blocks rendered evidence before dispatch")
	probe.queue_free()


func _click(point: Vector2) -> void:
	_check(root.get_visible_rect().has_point(point), "PDF click target inside the editor viewport")
	root.warp_mouse(point)
	await process_frame
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		click.pressed = pressed
		root.push_input(click, true)


func _test_pdf_draft_close(path: String) -> void:
	_select([path])
	_check(_view._draft_files.size() == 1, "selected a PDF with a long filename")
	if _view._draft_files.size() != 1: return
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.CORNFLOWER_BLUE)
	_view._draft_images = [Images.prepare_image(image)["image"]]
	_view._refresh_attachment_tray()
	var old_size := _view.size
	var old_position := _view.position
	_view.size = Vector2(UiMetrics.scaled(235), old_size.y)
	_view.position = UiMetrics.scaled_vector(Vector2(24, 0))
	for frame in 5: await process_frame
	var chip := _view._script_reference_tray._grid.get_child(0).get_child(0) as Button
	var close := chip.get_node_or_null("RemoveAttachment") as Button
	_check(close != null, "the PDF chip has its own corner close button")
	if close != null:
		var image_close := _view._attachment_tray._row.get_child(0).get_child(1) as Button
		var route := chip.get_node("AttachmentRoute") as Label
		var close_rect := close.get_global_rect()
		_check(chip.get_global_rect().encloses(close_rect) and not close_rect.intersects(route.get_global_rect()) \
			and close_rect.size.is_equal_approx(UiMetrics.scaled_vector(Vector2(24, 24))) \
			and chip.text == DENSE_PDF and chip.clip_text, "a compact corner close fits the narrow chip without covering its captions")
		_check(close.text.is_empty() and close.icon != null and close.accessibility_name == Localization.message("Remove file") \
			and close.get_theme_stylebox("hover").bg_color == image_close.get_theme_stylebox("hover").bg_color,
			"the icon-only PDF close matches the image control and has an accessible name")
		var preview_point := chip.get_global_rect().get_center()
		await _click(preview_point)
		for frame in 3: await process_frame
		_check(_view._image_preview.visible and _view._image_preview.title == DENSE_PDF,
			"clicking the PDF chip still opens the preview: point %s, hovered %s, title %s, visible %s" % [
				preview_point, root.gui_get_hovered_control(), _view._image_preview.title, _view._image_preview.visible])
		_view._image_preview.hide()
		await process_frame
		await _click(close.get_global_rect().get_center())
		await process_frame
		_check(_view._draft_files.is_empty() and _view._draft_images.size() == 1 and not _view._image_preview.visible,
			"clicking the PDF close removes only the PDF without opening the preview")
	if not _view._draft_files.is_empty(): _view._remove_script_reference(0)
	_view._remove_draft_image(0)
	_view.size = old_size
	_view.position = old_position


func _test_dense_handover(path: String) -> void:
	_select([path])
	_view.prompt_input.text = "What is this PDF about?"
	_view._on_send_button_pressed()
	var body := await _invoke([_call("handover_list", {"action": "list"})])
	if body.is_empty(): return
	var listed: Array = _report(body.messages.back()).get("files", [])
	_check(listed.size() == 1 and listed[0].get("name") == DENSE_PDF, "the overview uses the selected PDF")
	if listed.is_empty(): return
	var attachment: String = listed[0]["id"]
	body = await _invoke([
		_call("guessed_range", {"action": "read", "id": attachment, "end_page": 5}),
		_call("cached_range", {"action": "render", "id": attachment, "start_page": 6}),
	])
	if body.is_empty(): return
	_check(body.messages[-2].tool_call_id == "guessed_range" and body.messages[-1].tool_call_id == "cached_range" \
		and str(body.messages[-2].content).contains(PdfWorker.PAGE_RANGE_ERROR % 4) \
		and str(body.messages[-1].content).contains(PdfWorker.PAGE_RANGE_ERROR % 4) \
		and _controller.attachments._pdf_attempts == 1,
		"first range error reports the true page count; another invalid request returns a paired result without launching the worker")
	var info_args := {"action": "info", "id": attachment}
	body = await _invoke([_call("handover_info", info_args)])
	if body.is_empty(): return
	var info := _report(body.messages.back())
	_check(info.get("page_count") == 4 and info.get("operations_remaining") == Manager.MAX_PDF_OPERATIONS - 2,
		"the overview gets the real page count and remaining native attempts")
	var repeated := {"name": Manager.NAME, "arguments": info_args, "outcome": "completed", "result": JSON.stringify(info)}
	var fingerprint := _controller._tool_loop_view(repeated)
	info["operations_remaining"] = 1
	repeated["result"] = JSON.stringify(info)
	_check(_controller._tool_loop_view(repeated) == fingerprint, "a changing operation count does not count as new evidence for the tool-loop guard")
	var pages: Array[String] = ["", "", "", ""]
	var args := {"action": "read", "id": attachment, "start_page": 1, "end_page": 4}
	var report := {}
	for index in 4:
		body = await _invoke([_call("handover_read_%d" % index, args)])
		if body.is_empty(): return
		report = _report(body.messages.back())
		for row in report.get("rows", []):
			var page := int(row["page"]) - 1
			_check(row["offset"] == 1 + pages[page].length(), "overview continuation stays at the next character")
			pages[page] += row["text"]
		if not report.has("next_page"): break
		args["start_page"] = int(report["next_page"])
		args["offset"] = int(report.get("next_offset", 1))
	_check(report.get("through_page") == 4 and report.get("incomplete") == false and not report.has("next_page"),
		"the original question can read through page four in at most four read calls")
	for page in pages.size():
		_check(pages[page].begins_with("Handover page %d." % (page + 1)) and pages[page].ends_with("End of page %d." % (page + 1)),
			"the overview receives both ends of page %d" % (page + 1))
	_client.answer({"content": "The attached handover covers platformer design (pages 1–4)."})


func _test_pdf_inspection_limit() -> void:
	if not _view._attach_files([PROJECT_PDF]):
		_check(false, "attach a dense project PDF to exercise the final operation")
		return
	_view.prompt_input.text = "Read the dense page of this PDF."
	_view._on_send_button_pressed()
	var body := await _invoke([_call("limit_list", {"action": "list"})])
	if body.is_empty(): return
	var id: String = _report(body.messages.back()).get("files", [{}])[0].get("id", "")
	_controller.attachments._pdf_attempts = Manager.MAX_PDF_OPERATIONS - 1
	body = await _invoke([
		_call("last_pdf_read", {"action": "read", "id": id, "start_page": 4, "end_page": 5}),
		_call("past_pdf_limit", {"action": "read", "id": id, "start_page": 5}),
	])
	if body.is_empty(): return
	var report := _report(body.messages[-2])
	_check(body.messages[-2].tool_call_id == "last_pdf_read" and report.get("next_page") == 4 \
		and report.get("operations_remaining") == 0 and body.messages[-1].tool_call_id == "past_pdf_limit" \
		and str(body.messages[-1].content).contains(Manager.PDF_LIMIT_ERROR),
		"the batch preserves partial evidence and pairs a distinct limit result with the queued read")
	_check(_controller.attachments._pdf_attempts == Manager.MAX_PDF_OPERATIONS \
		and not body.get("tools", []).any(func(tool): return tool.function.name == Manager.NAME),
		"exhausted PDF operations are rejected at runtime and removed from the next PDF-only schema")
	var events: Array = _view._session["events"]
	var partial = _view._tool_cards.get(events[-2]["id"])
	var limited = _view._tool_cards.get(events[-1]["id"])
	_check(is_instance_valid(partial) and partial._status_label.text == "Partial PDF read" \
		and partial._validation_note.text.contains("PDF pages 4."), "partial coverage appears on the PDF activity card")
	_check(is_instance_valid(limited) and events[-1]["outcome"] == "limited" \
		and limited._status_label.text == "Limit reached", "the queued read uses a limit badge instead of a failure")
	_client.answer({"content": "I received some text from page 4 of the PDF; the rest of pages 4–5 remains unread."})


func _test_text_and_stop(settings: EditorSettings) -> void:
	_controller.set_mode(Controller.AgentMode.BUILD)
	var model_setting := "orca/providers/%s/model" % Config.get_provider()
	settings.set_setting(model_setting, "gpt-3.5-turbo")
	_view._sync_model_ui()
	if not _view._attach_files([PROJECT_PDF]):
		_check(false, "text-only Work can attach PDF")
		return
	var count := _client.bodies.size()
	_view._on_send_button_pressed()
	if _client.bodies.size() != count + 1:
		_check(false, "text-only Agent profile may send a PDF without vision")
		return
	var tools: Array = _client.bodies.back().get("tools", [])
	var schema: Dictionary = tools.filter(func(tool): return tool.function.name == Manager.NAME).front()
	_check("render" not in schema.function.parameters.properties.action.enum and JSON.stringify(tools).contains("apply_patch"), "Work preserves project tools and hides PDF rendering on text-only profiles")
	var body := await _invoke([_call("list_work", {"action": "list"})])
	if body.is_empty(): return
	var attachment: String = _report(body.messages.back()).get("files", [{}])[0].get("id", "")
	settings.set_setting(model_setting, "gpt-4o")
	body = await _invoke([_call("no_vision", {"action": "render", "id": attachment, "start_page": 2})])
	_check(not body.is_empty() and body.model == "gpt-3.5-turbo" and body.messages.back().content.contains("requires confirmed vision"), "a mid-turn model setting change cannot bypass the fixed vision policy")
	count = _client.bodies.size()
	var turn := _controller._active_turn_id
	_client.answer({"tool_calls": [_call("stop_read", {"action": "read", "id": attachment}), _call("stop_next", {"action": "info", "id": attachment})]})
	var pid: int = _controller.attachments._pdf_worker._process.get("pid", 0)
	_check(pid > 0, "fixture stopped a real in-flight native PDF operation")
	_controller.cancel_current_request()
	var deadline := Time.get_ticks_msec() + 4000
	while _controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_check(not _controller.is_busy() and _client.bodies.size() == count and not _controller.attachments.available(turn), "Stop retires IDs without sending or replaying an unfinished batch")
	_check(pid > 0 and not DirAccess.dir_exists_absolute("/proc/%d" % pid), "Stop reaps the exact worker")

	_check(_controller.start_new_session(), "retry from a fresh session after Stop")
	var draft: Dictionary = Files.prepare_file(PROJECT_PDF, _controller.attachments).get("file", {})
	if draft.is_empty() or not _controller.send_user_message("Unloading fixture", [], [], [draft]):
		_check(false, "start a second real PDF operation for unload")
		return
	body = await _invoke([_call("list_unload", {"action": "list"})])
	if body.is_empty(): return
	attachment = _report(body.messages.back()).get("files", [{}])[0].get("id", "")
	_client.answer({"tool_calls": [_call("unload_render", {"action": "render", "id": attachment, "start_page": 2})]})
	pid = _controller.attachments._pdf_worker._process.get("pid", 0)
	_view.queue_free()
	for frame in 4: await process_frame
	_check(pid > 0 and not DirAccess.dir_exists_absolute("/proc/%d" % pid), "dock unload stops and reaps its PDF render worker")
