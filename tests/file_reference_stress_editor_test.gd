@tool
extends "res://tests/file_reference_editor_test.gd"

const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Vision = preload("res://addons/orca/scripts/image_capability.gd")
const Jobs = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const MiB := 1024 * 1024
const TURNS := 4
const OPTIONAL_SCHEMAS := ["run_configured_command", "find_reference_assets", "inspect_mcp",
	"blender_workspace", "blender_session"]

var _started := 0
var _last_frame := 0
var _largest_gap := 0
var _editor_peak := 0
var _broker_peak := 0
var _ready_rss := 0
var _stages: Array[Dictionary] = []
var _request_audit: Array[Dictionary] = []
var _history_sizes: Array[int] = []
var _disk: Array[Dictionary] = []
var _turn := 0


func _exercise() -> void:
	var profile := Config.get_active_provider_config()
	Config.set_image_input_override("local_openai", Vision.binding(profile), true)
	_view._sync_model_ui()
	_view._start_new_session()
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "enter Work")
	_ready_rss = _rss_kib(OS.get_process_id())
	_editor_peak = _ready_rss
	process_frame.connect(_sample_frame)
	_begin_measurement()
	for frame in 30:
		await process_frame
	await _end_measurement("idle")
	var mixed_started := Time.get_ticks_usec()
	var completed := await _mixed_turns()
	var mixed_us := Time.get_ticks_usec() - mixed_started
	if completed:
		await _check_disabled()
		await _check_history_pressure()
	process_frame.disconnect(_sample_frame)
	_metrics.merge({"mixed_us": mixed_us, "editor_ready_kib": _ready_rss, "editor_sampled_peak_kib": _editor_peak,
		"broker_sampled_peak_kib": _broker_peak, "stages": _stages, "history_bytes": _history_sizes,
		"disk": _disk, "request_audit": _request_audit})
	_write_evidence()
	print("file_reference_stress_editor_test: measured ", _request_audit.size(), " bodies; ",
		_history_sizes, " History bytes; ", _disk, " snapshot bytes")


func _mixed_turns() -> bool:
	if not await _prepare_draft(0): return false
	var starting_fds := _snapshot_fds()
	var starting_events: Array = _view._session.get("events", []).duplicate(true)
	# Four images are legal to select, but image reserve and Work schemas
	# together may exceed the safe input budget even with a small wire body.
	_begin_measurement()
	_view._on_send_button_pressed()
	await _end_measurement("32k-rejected")
	_metrics["blocked_budget"] = _controller._last_request_budget.duplicate(true)
	if not _check(_client.requests.is_empty() and _controller._last_request_budget.get("status") == "blocked"
			and _ready_draft(0, 4) and _snapshot_fds() == starting_fds and _view._session.get("events", []) == starting_events,
			"32K rejects over-budget Send before transport/History and preserves the complete draft"):
		return false
	_keep_one_image()

	for index in TURNS:
		_turn = index
		var context := 32768 if index % 2 == 0 else 65536
		Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, context)
		var active_fds := _snapshot_fds()
		if not await _send(context, "initial"): return false
		var tools := _tools()
		if not _check(tools.has(References.TOOL) and tools.has("inspect_attachment"), "both inspection routes are advertised"):
			return false
		if not await _prepare_draft(index + 1): return false
		_observe_disk("active+draft", 4, 2 * _sealed_bytes())
		var ids := await _inspect_draft(index, context)
		if ids.is_empty(): return false
		var outgoing: String = _client.requests.back()
		_check(not outgoing.contains(_prompt(index + 1))
			and not outgoing.contains("run-%d-large.orcarec" % (index + 1)), "mixed results retain current evidence only")

		_begin_measurement()
		_client.answer({"content": "Inspection settled for %d; reference %s." % [index, ids[0]]})
		await _wait(func(): return not _controller.is_busy() and not active_fds.any(FileAccess.file_exists))
		await _end_measurement("settle")
		_check(_ready_draft(index + 1, 4), "settlement retires only the active bytes and keeps every next-draft chip")
		_observe_disk("next draft", 2, _sealed_bytes())
		_check_history(index, ids)
		if index % 2 == 1:
			_keep_one_image()

	# The last next draft is deliberately never sent. Remove it through
	# the normal session lifecycle and verify all held allocations disappear.
	var draft_fds := _snapshot_fds()
	_begin_measurement()
	_view._start_new_session()
	await _wait(func(): return not draft_fds.any(FileAccess.file_exists))
	await _end_measurement("new-session-cleanup")
	_observe_disk("released", 0, 0)
	_check(_view._draft_file_references.is_empty() and _view._draft_images.is_empty()
		and _view._draft_script_paths.is_empty() and _view._draft_files.is_empty(), "New Session clears unsent attachments")
	return _failures.is_empty()


func _prepare_draft(index: int) -> bool:
	var paths: Array = [_large_path(index, "large"), _large_path(index, "part")]
	for item in 22:
		paths.append(_directory.path_join("run-%d-small-%02d.orcarec" % [index, item]))
	paths.append_array(["res://stress_movement.gd", _directory.path_join("run-%d.log" % index),
		_directory.path_join("run-%d.md" % index), _directory.path_join("run-%d.csv" % index)])
	for image in 4:
		paths.append(_directory.path_join("run-%d-%d.png" % [index, image]))
	_view.prompt_input.text = _prompt(index)
	_begin_measurement()
	await _pick(paths)
	await _end_measurement("select-%d" % index)
	_check(_view._draft_file_references.size() == References.MAX_FILES and _view._draft_files.size() == 3
		and _view._draft_script_paths.size() == 1 and _view._draft_images.size() == 4, "mixed picker admits all independent slot ceilings")
	for suffix in ["large", "part"]:
		var path := _large_path(index, suffix)
		_view.progress.clear()
		_begin_measurement()
		await _freeze(path)
		await _end_measurement("freeze-%d-%s" % [index, suffix])
		if _state(path) != "ready":
			var record: Dictionary = _view._draft_file_references.get(path, {})
			var reason: String = _view._reference_freeze_reason(path, record, _view._current_reference_profile())
			return _check(false, "Freeze did not complete for %s: %s (last intake result: %s)"
				% [path.get_file(), reason, _view.last_intake_error])
		var copied := FileAccess.get_size(path)
		_check(_view.progress.size() >= 2 and _view.progress[0] == 0
			and _view.progress.back() <= copied and copied - _view.progress.back() < 4 * MiB,
			"confirmed Freeze reports bounded progress through the last complete reporting interval")
	return _check(_ready_draft(index, 4), "two explicit Freeze copies are ready in the complete draft")


func _inspect_draft(index: int, context: int) -> Array:
	var pages := []
	for offset in range(0, References.MAX_FILES, 4):
		pages.append(_call("page-%d-%d" % [index, offset], References.TOOL, {"start_index": offset}))
	var log_call := "logs-%d" % index
	pages.append(_call(log_call, "inspect_attachment", {"action": "list"}))
	if not await _round(pages, context, "inventory"): return []
	var ids := []
	for offset in range(0, References.MAX_FILES, 4):
		var raw := _tool_result("page-%d-%d" % [index, offset])
		var page: Variant = JSON.parse_string(raw)
		if not _check(page is Dictionary and page.get("total") == References.MAX_FILES and page.get("entries", []).size() == 4
				and raw.to_utf8_buffer().size() <= References.MAX_PAGE, "inventory packs all 24 entries in six bounded pages"):
			return []
		for row: Dictionary in page["entries"]:
			var state := "ready" if ids.size() < 2 else "metadata_only"
			_check(row["coverage"] == "uninspected" and row["state"] == state and row["ops"] == ["list"]
				and not _ids.has(row["id"]), "inventory names only the admitted revision; IDs are fresh across turns")
			_ids[row["id"]] = true
			ids.append(row["id"])
	var listing: Variant = JSON.parse_string(_tool_result(log_call))
	if not _check(listing is Dictionary and listing.get("files", []).size() == 1, "large-log handle is current"):
		return []
	var read_call := "row-%d" % index
	if not _check("inspect_attachment" in _tools(), "inventory leaves room for an evidence read even at 32K"):
		return []
	if context == 32768:
		_check(_controller._evidence_only and "apply_patch" not in _tools(), "limited context omits project mutation tools")
		_check(_controller._last_request_budget.get("evidence_tools_only", false), "the context meter can explain the reduced tool set")
		var denied: Dictionary = await _controller._execute_tool_call(_call("unlisted", "apply_patch"), _controller._active_turn_id)
		_check(denied["outcome"] == "failed" and denied["result"].contains("Context is limited"), "unlisted calls are denied at runtime")
	else:
		_check(not _controller._evidence_only and "apply_patch" in _tools(), "64K turns recover the full Work vocabulary")
	var handle: String = listing["files"][0]["id"]
	if not await _round([_call(read_call, "inspect_attachment", {"action": "read", "id": handle,
			"start_line": 5003, "limit": 1})], context, "read"):
		return []
	var read: Variant = JSON.parse_string(_tool_result(read_call))
	_check(read is Dictionary and read.get("rows", []).size() == 1 and read["rows"][0]["line"] == 5003
		and str(read["rows"][0]["text"]).contains("GA7_LOG_ROW_%d" % index), "retrieves only the numbered log row")
	for repeat in 4:
		if _tools().is_empty(): break
		if not await _round([_call("repeat-%d-%d" % [index, repeat], References.TOOL)], context, "repeat"):
			return []
	if not _check(_tools().is_empty() and _controller._loop_final_request and not _tool_result(log_call).is_empty()
			and not _tool_result(read_call).is_empty()
			and not _tool_result("page-%d-0" % index).is_empty(), "one no-tools finalization keeps all completed evidence batches"):
		return []
	_request_audit.back()["finalization"] = _controller._loop_final_trigger_reason
	return ids


func _check_history(index: int, ids: Array) -> void:
	var saved := _read_history()
	var path: String = _view.session_store._session_path(saved.get("id", ""))
	_history_sizes.append(FileAccess.get_size(path))
	var raw := FileAccess.get_file_as_string(path)
	_check(saved.get("clean", false) and not saved.get("truncated", true)
		and raw.contains(_prompt(index)) and not raw.contains(_prompt(index + 1))
		and raw.contains("run-%d-large.orcarec" % index) and not raw.contains("run-%d-large.orcarec" % (index + 1))
		and not raw.contains("GA7_LOG_ROW_") and not raw.contains("GA7_PRIVATE_SNAPSHOT")
		and not raw.contains(_directory) and not ids.any(func(id: String): return raw.contains(id)),
		"physical History keeps only current reference receipts and excludes log excerpts, handles and the unsent draft")


func _check_disabled() -> void:
	_turn = TURNS
	_check(not _controller.set_isolated_job_review_enabled(true) and not _controller.set_isolated_documentation_enabled(true),
		"ordinary addon has no opt-in path to an isolated runner or documentation")
	_view.prompt_input.text = "Ordinary Work without optional tools."
	if not await _send(65536, "ordinary-work"): return
	_check(_tools().has("list_directory") and not _tools().has(References.TOOL) and not _tools().has("inspect_attachment"),
		"project reads still work with no reference or optional tool provisioned")
	for name: String in Jobs.TOOL_NAMES:
		var denied: Dictionary = await _controller._execute_tool_call(_call("disabled-" + name, name),
			_controller._active_turn_id, Controller.AgentMode.BUILD, true)
		_check(denied.get("outcome") == "failed" and denied.get("call_id") == "disabled-" + name,
			"ordinary addon denies direct dispatch of " + name)
	_client.answer({"content": "Ordinary Work still responds."})
	await _wait(func(): return not _controller.is_busy())
	_check(Config.set_agent_enabled("local_openai", Config.get_active_provider_config(), false), "disable local Agent tools")
	_view._sync_model_ui()
	_view.prompt_input.text = "Ordinary Chat-only without any tools."
	if not await _send(65536, "chat-only"): return
	_check(_tools().is_empty() and _snapshot_fds().is_empty(), "Chat-only sends no tool schema and starts no Freeze broker")
	_client.answer({"content": "Ordinary Chat-only still responds."})
	await _wait(func(): return not _controller.is_busy())


func _check_history_pressure() -> void:
	var store: Store = _view.session_store
	var session := store.create_session(Controller.AgentMode.BUILD, "local_openai", LOCAL_MODEL)
	var files := []
	for slot in 4:
		files.append({"name": "pressure-%d.txt" % slot, "content": "x".repeat(65536)})
	for index in 33:
		var prompt := "Pressure turn %02d" % index
		var event: Dictionary = _view._message_event("User", prompt, "user", "complete")
		event["text_attachments"] = files
		session["events"].append(event)
		session["events"].append(_view._message_event("Assistant", "Fixture answer.", "assistant", "complete"))
		session["continuation"].append({"role": "user", "content": prompt, "text_attachments": files})
		session["continuation"].append({"role": "assistant", "content": "Fixture answer."})
	_begin_measurement()
	var saved := store.save_session(session)
	await _end_measurement("history-pressure-save")
	var path: String = store._session_path(session["id"])
	var size := FileAccess.get_size(path)
	var loaded := store.load_session(session["id"])
	if _check(saved.get("success", false) and size <= Store.MAX_SESSION_BYTES and size > 15 * MiB
			and loaded.get("truncated", false) and loaded.get("events", []).size() < session["events"].size(),
			"a seeded oversized History record is fitted beneath the independent byte cap"):
		_check(loaded["events"][-2]["text"] == "Pressure turn 32" and _view._restore_session(loaded)
			and not _view._session_resumable, "most recent visible message survives and the fitted record is view-only")
	_view._on_history_delete_all_requested()
	_check(not FileAccess.file_exists(path) and store.list_sessions().is_empty()
		and _view._session.get("id") != session["id"], "deleting History removes the measured fixture session files")
	_metrics["pressure_saved_bytes"] = size
	_metrics["pressure_events_kept"] = loaded.get("events", []).size()


func _send(context: int, stage: String) -> bool:
	var before := _client.requests.size()
	_begin_measurement()
	_view._on_send_button_pressed()
	await _end_measurement(stage)
	return _audit_request(before, context, stage)


func _round(calls: Array, context: int, stage: String) -> bool:
	var before := _client.requests.size()
	_begin_measurement()
	_answer_calls(calls)
	await _wait(func(): return _client.requests.size() > before or not _controller.is_busy())
	await _end_measurement(stage)
	return _audit_request(before, context, stage)


func _audit_request(before: int, context: int, stage: String) -> bool:
	if not _check(_client.requests.size() == before + 1, "exactly one capture at " + stage): return false
	var body: String = _client.requests.back()
	var budget := _controller._last_request_budget.duplicate(true)
	_request_audit.append({"turn": _turn, "stage": stage, "bytes": body.to_utf8_buffer().size(),
		"sha256": body.sha256_text(), "budget": budget})
	_check(budget.get("context_limit") == context and budget.get("estimated_tokens", 0) <= budget.get("input_budget", 0)
		and body.to_utf8_buffer().size() < Images.MAX_REQUEST_BYTES, "capture fits the active context and serialized wire budget")
	var names := _tools()
	_check(not names.any(func(name): return name in Jobs.TOOL_NAMES or name in OPTIONAL_SCHEMAS),
		"no disabled optional capability appears in the body")
	_check(not body.contains(_directory) and not body.contains("GA7_PRIVATE_SNAPSHOT")
		and not body.contains("R0E3X1BSSVZBVEVfU05BUFNIT1Q") and not body.contains("GA7_UNREQUESTED_ROW")
		and not body.contains("\"file_references\":"), "captured body has no host path, private snapshot data or unrequested log row")
	if stage == "initial":
		_check(not body.contains("orca_ref_") and not body.contains("GA7_LOG_ROW_")
			and not body.contains("run-%d-large.orcarec" % _turn) and body.contains("GA7_INLINE_%d" % _turn)
			and body.contains("STRESS_SCRIPT_CONTEXT") and body.count("data:image/png;base64,") >= (1 if context == 32768 else 4),
			"initial body carries inline text, script and images, with no stale evidence or current inventory rows")
	return true


func _observe_disk(stage: String, count: int, expected_bytes: int) -> void:
	var fds := _snapshot_fds()
	var logical := 0
	var allocated := 0
	if not fds.is_empty():
		var outputs := []
		var args := PackedStringArray(["--dereference", "--format=%s %b %B", "--"])
		args.append_array(PackedStringArray(fds))
		var status := OS.execute("/usr/bin/stat", args, outputs)
		if _check(status == 0 and outputs.size() == 1, "stat of only the owned anonymous snapshot descriptors"):
			for line in str(outputs[0]).strip_edges().split("\n", false):
				logical += int(line.get_slice(" ", 0))
				allocated += int(line.get_slice(" ", 1)) * int(line.get_slice(" ", 2))
	_disk.append({"turn": _turn, "stage": stage, "descriptors": fds.size(), "logical_bytes": logical, "allocated_bytes": allocated})
	_check(fds.size() == count and logical == expected_bytes and allocated >= logical, "owned snapshots reserve bounded disk and release on settlement")
	_check(not Array(DirAccess.get_files_at(_view._reference_snapshots._storage_directory())).any(
		func(name): return name.begins_with(".orca") or name.ends_with(".orcarec")), "no named staging or snapshot in user data")


func _begin_measurement() -> void:
	_started = Time.get_ticks_usec()
	_last_frame = _started
	_largest_gap = 0


func _sample_frame() -> void:
	if _started == 0: return
	var now := Time.get_ticks_usec()
	_largest_gap = maxi(_largest_gap, now - _last_frame)
	_last_frame = now
	_editor_peak = maxi(_editor_peak, _rss_kib(OS.get_process_id()))
	_broker_peak = maxi(_broker_peak, _rss_kib(_broker_pid()))


func _end_measurement(stage: String) -> void:
	var elapsed := Time.get_ticks_usec() - _started
	await process_frame
	_stages.append({"turn": _turn, "stage": stage, "elapsed_us": elapsed, "frame_gap_us": _largest_gap})
	_started = 0


func _ready_draft(index: int, image_count: int) -> bool:
	return _view.prompt_input.text == _prompt(index) and _view._draft_file_references.size() == References.MAX_FILES \
		and _state(_large_path(index, "large")) == "ready" and _state(_large_path(index, "part")) == "ready" \
		and _view._draft_files.size() == 3 and _view._draft_script_paths.size() == 1 and _view._draft_images.size() == image_count


func _large_path(index: int, suffix: String) -> String:
	return _directory.path_join("run-%d-%s.orcarec" % [index, suffix])


func _sealed_bytes() -> int:
	return References.MAX_TOTAL - 22 * 32


func _prompt(index: int) -> String:
	return "GA7 stress turn %d: compare the files and use the numbered log row." % index


func _keep_one_image() -> void:
	while _view._draft_images.size() > 1:
		_view._remove_draft_image(_view._draft_images.size() - 1)
