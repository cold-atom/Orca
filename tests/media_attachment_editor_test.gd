@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Manager = preload("res://addons/orca/scripts/attachment_manager.gd")
const Files = preload("res://addons/orca/scripts/text_attachments.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Media = preload("res://addons/orca/scripts/media_attachment_worker.gd")
const Vision = preload("res://addons/orca/scripts/image_capability.gd")
const PROJECT_CLIP := "res://tests/arena.mp4"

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
var _settings: EditorSettings
var _fixtures := OS.get_environment("ORCA_TEST_MEDIA_FIXTURES")


func _init() -> void:
	call_deferred("_run")


func _check(value: bool, description: String) -> void:
	if not value: _failures.append(description)


func _run() -> void:
	for frame in 60: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	_settings = EditorInterface.get_editor_settings()
	_settings.set_setting(Config.SETTING_PROVIDER, "openai")
	_settings.set_setting("orca/providers/openai/api_key", "synthetic-offline-only")
	_set_model("gpt-4o")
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
	var before := FileAccess.get_sha256(PROJECT_CLIP)
	if await _test_gameplay():
		await _test_long_gameplay()
		await _test_audio()
		await _test_text_and_stop()
	_check(not before.is_empty() and FileAccess.get_sha256(PROJECT_CLIP) == before, "project clip is unchanged")
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	for failure in _failures: printerr("media_attachment_editor_test: ", failure)
	if _failures.is_empty(): print("media_attachment_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _set_model(model: String) -> void:
	_settings.set_setting("orca/providers/%s/model" % Config.get_provider(), model)
	if is_instance_valid(_view): _view._sync_model_ui()


func _select(paths: Array[String]) -> void:
	_view.image_button.pressed.emit()
	var picker := _view._image_picker
	_check(is_instance_valid(picker), "the paperclip opens the normal file picker")
	if not is_instance_valid(picker): return
	_check(Array(picker.filters).any(func(filter): return filter.begins_with("*.mp4,*.MP4")), "picker has video filters")
	_check(Array(picker.filters).any(func(filter): return filter.begins_with("*.wav,*.WAV")), "picker has audio filters")
	picker.files_selected.emit(PackedStringArray(paths))


func _call(id: String, args: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": Manager.NAME, "arguments": JSON.stringify(args)}}


func _report(message: Dictionary) -> Dictionary:
	var parsed = JSON.parse_string(str(message.get("content", "")))
	return parsed if parsed is Dictionary else {}


func _invoke(calls: Array) -> Array:
	var count := _client.bodies.size()
	_client.answer({"tool_calls": calls})
	var deadline := Time.get_ticks_msec() + 14000
	while _client.bodies.size() == count and _controller.is_busy() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(_client.bodies.size() == count + 1, "one outgoing request after all matching results")
	return _client.bodies.back().get("messages", []) if _client.bodies.size() > count else []


func _attachment_properties(body: Dictionary) -> Dictionary:
	for tool in body.get("tools", []):
		if tool.function.name == Manager.NAME: return tool.function.parameters.properties
	return {}


func _action_schema(body: Dictionary) -> Array:
	return _attachment_properties(body).get("action", {}).get("enum", [])


func _test_gameplay() -> bool:
	var path := _fixtures.path_join("Arena replay.mp4")
	var malformed := _fixtures.path_join("Broken.mp4")
	_check(not _view._attach_files([path]), "an arbitrary absolute drag cannot attach media")
	_select([path, malformed])
	if _view._draft_files.size() != 2:
		_check(false, "normal picker attached two media snapshots")
		return false
	var draft: Dictionary = _view._draft_files[0]
	var receipt := {"name": "Arena replay.mp4", "bytes": Files.byte_count(draft), "kind": "video"}
	_check(Manager.receipts([draft]) == [receipt], "draft has a name/size-only receipt")
	_check(not Files.validate([receipt.merged({"stream_index": 0})]).is_empty() and not Manager.new().draft_error([draft]).is_empty(),
		"forged receipts cannot preserve evidence or authorize access")
	_check(_controller._submission_error([], [], [draft], {"provider": "orca_cloud", "hosted_text_attachments": true}) == Manager.MEDIA_PROFILE_ERROR,
		"legacy Cloud attachment flag does not authorize media")
	_check(_controller._submission_error([], [], [draft], {"provider": "local_openai"}) == Manager.MEDIA_PROFILE_ERROR, "Chat-only profiles retain the draft")
	_view._show_text_preview(draft)
	_check(_view._preview_text.visible and _view._preview_text.text.contains("The original file is never uploaded"), "draft preview explains local inspection")
	_view._image_preview.hide()
	_check(FileAccess.open(path, FileAccess.WRITE).store_buffer(FileAccess.get_file_as_bytes(malformed)), "replace source after selecting")
	_view.prompt_input.text = "Inspect this gameplay clip and refine around the target colour change."
	_view._on_send_button_pressed()
	if _client.bodies.is_empty():
		_check(false, "vision Agent sent media: " + _view.intake_error)
		return false
	var initial: Dictionary = _client.bodies.back()
	if OS.get_environment("ORCA_TEST_MANAGED_ATTACHMENTS") == "1":
		_check(_client._configured_provider == "orca_cloud", "the dock uses the managed transport for media")
	var wire := JSON.stringify(initial)
	_check("frame" in _action_schema(initial) and wire.contains(receipt.name) and not wire.contains(_fixtures)
		and not wire.contains("image_url") and not wire.contains("duration_us\":") and not wire.contains("apply_patch"),
		"initial Plan body advertises sampling and contains only attachment receipts")
	var messages := await _invoke([_call("list", {"action": "list"})])
	if messages.is_empty(): return false
	var listed: Array = _report(messages.back()).get("files", [])
	if listed.size() != 2:
		_check(false, "list returns the two current handles")
		return false
	var attachment: String = listed[0].id
	messages = await _invoke([_call(attachment, {"action": "info", "id": attachment}),
		_call("malformed", {"action": "info", "id": listed[1].id})])
	if messages.is_empty(): return false
	var info := _report(messages[-2])
	var streams: Array = info.get("streams", [])
	_check(info.get("duration_us") == 3000000 and streams.size() == 2 and streams[0].codec == "h264" and streams[1].codec == "aac",
		"inspect real 3-second H.264/AAC metadata from replaced source")
	_check(messages[-2].tool_call_id == attachment and messages[-1].tool_call_id == "malformed" \
		and messages[-1].content.contains("damaged or unsupported") and not JSON.stringify(messages).contains("image_url"),
		"paired metadata and malformed result carry no pixels")
	_check(DirAccess.remove_absolute(path) == OK, "delete original before sampling")
	messages = await _sample(attachment, [250, 1300, 2000], [200000, 1200000, 2000000], [false, false, true])
	if messages.is_empty(): return false
	messages = await _sample(attachment, [1474, 1475, 2999], [1400000, 1475000, 2800000], [false, true, true])
	if messages.is_empty(): return false
	_check(JSON.stringify(messages).count("image_url") == 12, "the refinement request retains only the six selected images (type + key per image)")
	_test_transport(_controller.message_history, messages.back().content)
	_client.answer({"content": "The target is green at the decoded timestamp of 1.475 seconds."})
	var history: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved := JSON.stringify(history)
	_check(not history.get("truncated", true) and saved.contains(receipt.name) and not saved.contains(attachment)
		and not saved.contains(Manager.FRAME_FIELD) and not saved.contains("actual_us") and not saved.contains("data:image"),
		"reloaded History keeps the media receipt and ordinary reply only")
	var live := JSON.stringify(_controller.message_history)
	_check(not live.contains(attachment) and not live.contains(Manager.FRAME_FIELD) and not live.contains("actual_us"), "settled continuation retires frames, metadata and handles")
	_check(not _controller.send_user_message("Again", [], [], [receipt]) and _view._restore_session(history), "History cannot reactivate the snapshot")
	return true


func _test_long_gameplay() -> void:
	var paths: Array[String] = [_fixtures.path_join("Arena run.mp4"), _fixtures.path_join("Arena run.webm")]
	var movement := _fixtures.path_join("movement.gd")
	_select([paths[0], paths[1], movement])
	if _view._draft_files.size() != paths.size() + 1:
		_check(false, "the normal picker attaches both 150-second recordings and an external script")
		return
	_check(DirAccess.remove_absolute(movement) == OK, "remove the selected script before Send")
	var receipts := Manager.receipts(_view._draft_files)
	for index in paths.size():
		var receipt: Dictionary = receipts[index]
		_check(receipt.get("name") == paths[index].get_file() and receipt.get("kind") == "video"
			and receipt.get("bytes", 0) > 0 and receipt["bytes"] <= Media.MAX_SOURCE, "indexed video remains within the snapshot cap")
		_check(DirAccess.remove_absolute(paths[index]) == OK, "remove the original indexed recording after selection")
	var count := _client.bodies.size()
	_view.prompt_input.text = "Compare both recordings around 02:15 and report the configured jump velocity."
	_view._on_send_button_pressed()
	if _client.bodies.size() != count + 1:
		_check(false, "the indexed video turn was sent")
		return
	var initial: Dictionary = _client.bodies.back()
	var schema := _attachment_properties(initial)
	var wire := JSON.stringify(initial)
	_check(schema.get("time_ms", {}).get("maximum") == 299999 and schema.get("start_ms", {}).get("maximum") == 119999
		and schema.get("end_ms", {}).get("maximum") == 120000, "wire schema extends frame timestamps and preserves the audio timeline")
	_check(wire.contains("Arena run.mp4") and wire.contains("Arena run.webm") and not wire.contains(_fixtures)
		and not wire.contains("image_url") and not wire.contains("duration_us\":"), "long recordings enter the turn as receipts only")
	_check(wire.contains("movement.gd") and wire.contains("velocity.y = -247.0"), "the script accompanies the videos as inline text")
	var messages := await _invoke([_call("list_indexed", {"action": "list"})])
	if messages.is_empty(): return
	var listed: Array = _report(messages.back()).get("files", [])
	if listed.size() != paths.size():
		_check(false, "both deleted sources retain one current handle")
		return
	for index in listed.size():
		var attachment: String = listed[index].id
		var info_call := _call("info_indexed_%d" % index, {"action": "info", "id": attachment})
		messages = await _invoke([info_call])
		if messages.is_empty(): return
		var info := _report(messages.back())
		var streams: Array = info.get("streams", [])
		_check(messages.back().get("tool_call_id") == info_call.id and info.get("duration_us") == 150000000
			and not streams.is_empty() and streams[0].get("codec") == ["h264", "vp9"][index],
			"indexed gameplay reports exact duration and codec")
		print("indexed gameplay %s: %d bytes, %d µs" % [receipts[index]["name"], int(receipts[index]["bytes"]), int(info.get("duration_us", -1))])
		messages = await _sample(attachment, [134999, 135000, 135037], [134900000, 135000000, 135000000],
			[false, true, true], 150000)
		if messages.is_empty(): return
	_check(JSON.stringify(messages).count("image_url") == 12 and JSON.stringify(messages).contains("velocity.y = -247.0"),
		"the continuation carries the script and only the six requested samples")
	_client.answer({"content": "The target is red just before 02:15 and green at the exact 02:15 sample in both recordings."})
	var history: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved := JSON.stringify(history)
	_check(not history.get("truncated", true) and saved.contains("Arena run.mp4") and saved.contains("Arena run.webm")
		and saved.contains("velocity.y = -247.0") and not saved.contains(_fixtures)
		and not saved.contains(listed[0].id) and not saved.contains(listed[1].id)
		and not saved.contains("actual_us") and not saved.contains("data:image"), "long video evidence stays out of saved History")


func _sample(attachment: String, requested: Array, actual: Array, green: Array, end_ms: int = 3000) -> Array:
	var calls := []
	for time in requested:
		calls.append(_call("time-%d" % time, {"action": "frame", "id": attachment, "stream_index": 0, "time_ms": time}))
	calls.append(_call("range-error", {"action": "frame", "id": attachment, "stream_index": 0, "time_ms": end_ms}))
	var messages := await _invoke(calls)
	if messages.size() < calls.size() + 2: return []
	var parts = messages.back().content
	_check(parts is Array and parts.size() == requested.size() + 1, "exactly one image per successful requested timestamp")
	if not parts is Array or parts.size() != requested.size() + 1: return []
	var assistant: Dictionary = messages[-calls.size() - 2]
	_check(assistant.get("tool_calls", []) == calls, "assistant wire calls and arguments stay exact")
	for i in requested.size():
		var result: Dictionary = messages[i - calls.size() - 1]
		var report := _report(result)
		_check(result.tool_call_id == calls[i].id and report.get("actual_us") == actual[i] and report.get("requested_ms") == requested[i],
			"matching tool result with truthful decoded timestamp")
		_check(parts[0].text.contains("requested %d ms, actual %d µs" % [requested[i], actual[i]]), "timestamp label matches the image order")
		var picture := Image.new()
		var data: String = parts[i + 1]["image_url"]["url"]
		var pixels := Marshalls.base64_to_raw(data.trim_prefix(Images.PNG_PREFIX))
		if picture.load_png_from_buffer(pixels) != OK or picture.get_size() != Vector2i(192, 108):
			_check(false, "the sole selected frame is a 192×108 PNG")
			continue
		var target := picture.get_pixel(96, 42)
		_check((target.g > target.r) == green[i], "PNG pixels identify the programmed red/green transition")
		print("gameplay: %d ms requested -> %d µs decoded (%s)" % [requested[i], int(report.get("actual_us", -1)), "green" if green[i] else "red"])
	_check(messages[-2].tool_call_id == "range-error" and messages[-2].content.contains("within the reported media duration"),
		"rejected end timestamp is paired before evidence with no image")
	return messages


func _test_transport(canonical: Array, chat_parts: Array) -> void:
	var probe := CaptureClient.new()
	add_child(probe)
	var errors := []
	probe.request_failed.connect(func(_id, error): errors.append(error))
	var anthropic := {"provider": "anthropic", "model": "claude-sonnet-4-6", "base_url": "https://api.anthropic.com/v1", "api_key": "synthetic"}
	anthropic["image_input_override"] = {"binding": Vision.binding(anthropic), "enabled": true}
	probe.send_chat_completion(canonical, [], anthropic)
	if probe.bodies.size() == 1:
		var blocks: Array = probe.bodies[0].messages.back().content
		_check(blocks.size() == 8 and blocks[0].type == "tool_result" and blocks[3].tool_use_id == "range-error" \
			and blocks[4].text == chat_parts[0].text and blocks[7].source.data == chat_parts[3].image_url.url.trim_prefix(Images.PNG_PREFIX),
			"Anthropic pairs the entire tool batch before the exact frame evidence")
	else: _check(false, "Anthropic frame request failed: " + str(errors))
	var responses := {"provider": "azure", "model": "gpt-4o", "base_url": "http://127.0.0.1:18473/openai/v1", "api_key": "synthetic", "api_mode": "responses"}
	responses["image_input_override"] = {"binding": Vision.binding(responses), "enabled": true}
	probe.send_chat_completion(canonical, [], responses)
	if probe.bodies.size() == 2:
		var body := probe.bodies[1]
		var input: Array = body.input
		_check(input[-2].type == "function_call_output" and input[-2].call_id == "range-error" and input[-1].content.size() == 4 \
			and input[-1].content[1].image_url == chat_parts[1].image_url.url and not body.has("tools") and body.store == false,
			"Responses no-tools finalization includes the exact images after complete results")
	else: _check(false, "Responses frame request failed: " + str(errors))
	var forged := canonical.duplicate(true)
	forged[-2][Manager.FRAME_FIELD]["actual_us"] = 1
	probe.send_chat_completion(forged, [], responses)
	probe.send_chat_completion(canonical.slice(0, canonical.size() - 1), [], responses)
	probe.send_chat_completion(canonical, [], responses, {"_orca_include_history_images": false})
	_check(probe.bodies.size() == 2 and errors.size() == 3, "forged timestamp, incomplete batch and no-vision projection fail before dispatch")
	probe.queue_free()


func _test_text_and_stop() -> void:
	_controller.set_mode(Controller.AgentMode.BUILD)
	_set_model("gpt-3.5-turbo")
	var drop := {"type": "files", "files": [PROJECT_CLIP]}
	_check(_view._can_drop_image_data(Vector2.ZERO, drop, _view.prompt_input), "project media hover uses normal drop target")
	_view._drop_image_data(Vector2.ZERO, drop, _view.prompt_input)
	var count := _client.bodies.size()
	_view._on_send_button_pressed()
	if _client.bodies.size() != count + 1:
		_check(false, "text-only Work uploads the media receipt")
		return
	var initial: Dictionary = _client.bodies.back()
	_check(_action_schema(initial) == ["list", "info", "levels"] and JSON.stringify(initial).contains("apply_patch")
		and not JSON.stringify(initial).contains("actual_us"), "text-only Work keeps its normal tools and omits frame delivery")
	var messages := await _invoke([_call("list_work", {"action": "list"})])
	if messages.is_empty(): return
	var listed: Array = _report(messages.back()).get("files", [{}])
	var attachment: String = listed[0].get("id", "")
	_set_model("gpt-4o")
	messages = await _invoke([_call("no_vision", {"action": "frame", "id": attachment, "stream_index": 0, "time_ms": 0}),
		_call("info", {"action": "info", "id": attachment})])
	if messages.is_empty(): return
	_check(_client.bodies.back().model == "gpt-3.5-turbo" and messages[-2].content.contains("require confirmed vision") \
		and _report(messages[-1]).get("duration_us") == 3000000 and not JSON.stringify(messages).contains("image_url"),
		"frozen text-only policy denies forged frame calls and returns metadata: " +
		str([_client.bodies.back().model, messages[-2].content, messages[-1].content, JSON.stringify(messages).contains("image_url")]))
	count = _client.bodies.size()
	var turn := _controller._active_turn_id
	_client.answer({"tool_calls": [_call("stop", {"action": "info", "id": attachment}), _call("pending", {"action": "info", "id": attachment})]})
	var pid: int = _controller.attachments._media_worker._process.get("pid", 0)
	_controller.cancel_current_request()
	var deadline := Time.get_ticks_msec() + 4000
	while _controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_check(not _controller.is_busy() and _client.bodies.size() == count and not _controller.attachments.available(turn), "Stop retires handles without sending an unfinished batch")
	_check(pid > 0 and not DirAccess.dir_exists_absolute("/proc/%d" % pid), "Stop reaps the exact media worker")
	var checkpoint: Dictionary = _controller.message_history.back()
	# The controller only emits this checkpoint after verifying the full batch.
	_check(checkpoint.get("role") == "assistant" and str(checkpoint.get("content", "")).count("- inspect_attachment: cancelled") == 2 \
		and not JSON.stringify(checkpoint).contains(attachment), "Stop checkpoints both paired cancellations without retaining evidence")
	_check(_controller.start_new_session(), "start fresh after Stop")
	var draft: Dictionary = Files.prepare_file(PROJECT_CLIP, _controller.attachments).get("file", {})
	if draft.is_empty() or not _controller.send_user_message("Unloading fixture", [], [], [draft]):
		_check(false, "start real decoding during unload")
		return
	messages = await _invoke([_call("list_unload", {"action": "list"})])
	if messages.is_empty(): return
	listed = _report(messages.back()).get("files", [{}])
	attachment = listed[0].get("id", "")
	_client.answer({"tool_calls": [_call("unload_frame", {"action": "frame", "id": attachment, "stream_index": 0, "time_ms": 1475})]})
	pid = _controller.attachments._media_worker._process.get("pid", 0)
	_view.queue_free()
	for frame in 4: await process_frame
	_check(pid > 0 and not DirAccess.dir_exists_absolute("/proc/%d" % pid), "dock unload reaps the exact worker")


func _test_audio() -> void:
	_controller.set_mode(Controller.AgentMode.BUILD)
	_set_model("gpt-3.5-turbo")
	var path := _fixtures.path_join("Engine tone.wav")
	_select([path])
	var count := _client.bodies.size()
	_view.prompt_input.text = "Compare levels from 125–375 ms and 750–1250 ms."
	_view._on_send_button_pressed()
	if _client.bodies.size() != count + 1:
		_check(false, "audio submits on a text-only Agent")
		return
	_check(_action_schema(_client.bodies.back()) == ["list", "info", "levels"], "audio-only attachment exposes metadata and levels")
	_check(not JSON.stringify(_client.bodies.back()).contains("peak_ppm") and not JSON.stringify(_client.bodies.back()).contains(_fixtures),
		"initial audio request carries a receipt only")
	var messages := await _invoke([_call("list_audio", {"action": "list"})])
	if messages.is_empty(): return
	var files: Array = _report(messages.back()).get("files", [])
	if files.size() != 1 or files[0].get("kind") != "audio":
		_check(false, "audio snapshot is listed with its kind")
		return
	var attachment: String = files[0].id
	_check(DirAccess.remove_absolute(path) == OK, "audio snapshot survives source deletion")
	var calls := [
		_call("audio_info", {"action": "info", "id": attachment}),
		_call("quiet", {"action": "levels", "id": attachment, "stream_index": 0, "start_ms": 125, "end_ms": 375}),
		_call("tone", {"action": "levels", "id": attachment, "stream_index": 0, "start_ms": 750, "end_ms": 1250}),
		_call("invalid_range", {"action": "levels", "id": attachment, "stream_index": 0, "start_ms": 1, "end_ms": 10002}),
	]
	messages = await _invoke(calls)
	if messages.is_empty(): return
	var info := _report(messages[-4])
	var streams: Array = info.get("streams", [{}])
	var quiet := _report(messages[-3])
	var tone := _report(messages[-2])
	_check(info.get("duration_us") == 2000000 and streams[0].get("channels") == 2 and streams[0].get("sample_rate") == 48000,
		"actual stereo WAV metadata arrives after the info call")
	_check(quiet.get("sample_count") == 12000 and quiet.get("channels") == [
		{"index": 0.0, "peak_ppm": 0.0, "rms_ppm": 0.0}, {"index": 1.0, "peak_ppm": 0.0, "rms_ppm": 0.0}],
		"only the selected silent range is measured")
	var channels: Array = tone.get("channels", [])
	_check(tone.get("first_us") == 750000 and tone.get("end_us") == 1250000 and tone.get("complete") == true \
		and tone.get("sample_count") == 24000 and channels.size() == 2 and channels[0].peak_ppm == 500000 \
		and channels[1].peak_ppm == 125000 and absi(int(channels[0].rms_ppm) - 353553) < 20,
		"per-channel peaks, RMS and coverage match the requested stereo tone")
	if channels.size() == 2:
		print("audio: 750–1250 ms, %d samples/channel; peak %d/%d ppm, RMS %d/%d ppm" % [
			int(tone["sample_count"]), int(channels[0].peak_ppm), int(channels[1].peak_ppm),
			int(channels[0].rms_ppm), int(channels[1].rms_ppm)])
	_check(messages[-5].get("tool_calls") == calls and messages[-4].tool_call_id == "audio_info" \
		and messages[-3].tool_call_id == "quiet" and messages[-2].tool_call_id == "tone" and messages[-1].tool_call_id == "invalid_range" \
		and messages[-1].content.contains("at most 10 seconds") and not JSON.stringify(messages).contains("data:"),
		"audio follow-up pairs all calls and serializes only textual evidence")
	_client.answer({"content": "The first range is silent; the second has a louder first channel."})
	var history: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved := JSON.stringify(history)
	_check(saved.contains("Engine tone.wav") and not saved.contains("peak_ppm") and not saved.contains(attachment),
		"History keeps no audio level values, ranges or handles")
