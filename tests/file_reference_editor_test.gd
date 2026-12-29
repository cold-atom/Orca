@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const References = preload("res://addons/orca/scripts/file_references.gd")
const Snapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")
const Metadata = preload("res://addons/orca/scripts/model_metadata.gd")
const SIZE := 100 * 1024 * 1024
const LOCAL_MODEL := "ga2-fixture-agent"
const LOCAL_URL := "http://127.0.0.1:18532/v1"

class FixtureSnapshots extends "res://addons/orca/scripts/file_reference_snapshots.gd":
	var fault := ""
	func _storage_directory() -> String:
		var volume := OS.get_environment("ORCA_REFERENCE_LOW_SPACE_DIR")
		return volume if fault == "space" and not volume.is_empty() else super._storage_directory()
	func _launch(code: String) -> Dictionary:
		# Delay only the cancellation/crash controls so they hit inside a
		# real copy. The benchmark and replacement control run the shipped bytes.
		if fault == "slow":
			code = code.replace("digest.update(chunk)", "time.sleep(0.015)\n                        digest.update(chunk)")
		elif fault == "die":
			code = code.replace("digest.update(chunk)", "os._exit(1)")
		elif fault == "space" and OS.get_environment("ORCA_REFERENCE_LOW_SPACE_DIR").is_empty():
			code = "import resource\nresource.setrlimit(resource.RLIMIT_FSIZE, (67108864, 67108864))\n" + code
		return super._launch(code)

class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	var progress: Array[int] = []
	var batch_progress: Array[String] = []
	var progress_was_visible := false
	var last_intake_error := ""
	func _refresh_model_metadata() -> void:
		pass
	func _new_reference_snapshots() -> Snapshots:
		return FixtureSnapshots.new()
	func _show_reference_progress(copied: int, count: int) -> void:
		progress.append(copied)
		progress_was_visible = progress_was_visible or (_reference_freeze_dialog.visible and not _reference_freeze_dialog.get_ok_button().visible)
		super._show_reference_progress(copied, count)
		if _reference_freeze_dialog.visible and _reference_freeze_dialog.title == "Freezing selected files":
			batch_progress.append(_reference_freeze_dialog.body.text)
	func _show_image_intake_error(message: String) -> void:
		last_intake_error = message

class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var requests: Array[String] = []
	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		requests.append(JSON.stringify(body))
		_is_requesting = false
	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices": [{"message": message}]})
	func fail_http(echo: String) -> void:
		_is_requesting = true
		_response_code = 503
		_fail_request(_request_serial, _format_http_error(503, JSON.stringify({"error": {"message": echo}})), "http", false)

var _failures := PackedStringArray()
var _view: FixtureChat
var _controller: Controller
var _client: CaptureClient
var _settings: EditorSettings
var _metrics := {}
var _ids := {}
var _unload_fds: Array = []
var _directory := OS.get_environment("ORCA_REFERENCE_FIXTURE")
var _source := _directory.path_join("events.orcarec")
var _replacement := _directory.path_join("replacement.orcarec")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for frame in 60:
		await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 850)
	_settings = EditorInterface.get_editor_settings()
	_settings.set_setting(Config.SETTING_PROVIDER, "local_openai")
	_settings.set_setting("orca/providers/local_openai/base_url", LOCAL_URL)
	_settings.set_setting("orca/providers/local_openai/model", LOCAL_MODEL)
	_settings.set_setting("orca/providers/openai/api_key", "ga2-capture-only")
	_settings.set_setting("orca/providers/openai/model", "gpt-4o")
	var profile := Config.get_active_provider_config()
	var binding := Probe.create_binding(profile)
	_check(binding.get("success", false) and Config.record_agent_probe_pass(binding.get("binding", {})) \
		and Config.set_agent_enabled("local_openai", profile, true), "set exact synthetic local Agent binding")
	Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, 32768)
	var view := ChatScene.instantiate()
	view.set_script(FixtureChat)
	_view = view
	root.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = Vector2(300, 680)
	_controller = _view.agent_controller
	_client = CaptureClient.new()
	_controller.set_api_client_for_testing(_client)
	await process_frame
	await _exercise()
	_view.queue_free()
	await process_frame
	if not _unload_fds.is_empty():
		await _wait(func(): return not _unload_fds.any(FileAccess.file_exists))
	var case_name: String = get_script().resource_path.get_file().get_basename()
	for failure in _failures:
		printerr(case_name, ": ", failure)
	if _failures.is_empty():
		print(case_name, ": PASS")
	quit(int(not _failures.is_empty()))


func _exercise() -> void:
	match OS.get_environment("ORCA_REFERENCE_PHASE"):
		"crash":
			await _crash()
		"restart":
			await _restart()
		_:
			await _replacement_probe()
			if _failures.is_empty():
				await _freeze_and_list()
				await _staggered_draft_expiry()
				await _staggered_active_expiry()
				await _shared_source_watches()
				await _freeze_batch()
				await _stop_freeze_batch("space")
				await _stop_freeze_batch("slow")
				await _stale_freeze_batch()
				await _faults_and_permissions()
				_write_evidence()


func _replacement_probe() -> void:
	var before := _storage_entries()
	_view.prompt_input.text = "Keep this draft"
	_check(_controller.set_mode(Controller.AgentMode.PLAN), "enter Plan")
	await _pick([_source])
	_check(_selected(_source, SIZE) and not _open_freeze(_source) and _view._reference_snapshots._pipes.is_empty(),
		"Plan selects 100 MiB as metadata without a Freeze confirmation or broker")
	_view._image_preview.hide()
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "enter Work")
	_check(not _open_freeze(_source), "an earlier Plan selection cannot be frozen without reselection")
	_view._image_preview.hide()
	_view._remove_script_reference(0)
	await _pick([_source])
	_check(_selected(_source, SIZE), "Work selects the original 100 MiB revision")
	var ready := _open_freeze(_source)
	_check(ready, "Work reference offers an explicit Freeze confirmation")
	if ready:
		_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	_check(DirAccess.rename_absolute(_replacement, _source) == OK and FileAccess.get_size(_source) == SIZE,
		"replace the selected source with a different same-size inode after Confirm and before the copy")
	await _wait(func(): return not _view._reference_copying)
	_check(_selected(_source, SIZE) and _view.prompt_input.text == "Keep this draft", "rejection preserves the chip and prompt")
	_check(_view._reference_freeze_error == References.CHANGED_ERROR and _state(_source) == "metadata_only" \
		and _snapshot_fds().is_empty() and _view.progress.is_empty() and _storage_entries() == before,
		"reject before copying, with no admitted snapshot, anonymous inode, or named staging residue")


func _freeze_and_list() -> void:
	_view._remove_script_reference(0)
	var small: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var inline: Array = []
	for index in 4:
		inline.append(_directory.path_join("note-%d.md" % index))
	# The failed replacement left this new revision selected only when the user
	# selects it again. Attach it plus 20 small references and four inline files.
	var ready_rss := _rss_kib(OS.get_process_id())
	var selected_at := Time.get_ticks_usec()
	await _pick([_source] + small.slice(0, 20) + inline)
	var selected_us := Time.get_ticks_usec() - selected_at
	_check(_view._draft_file_references.size() == 21 and _view._draft_files.size() == 4 \
		and _view._script_reference_tray._scroll != null, "21 reference chips fit a bounded, scrollable narrow tray alongside four direct attachments")
	_check(_inotify_instances() == 1, "21 unfrozen references share one broker inotify instance")
	await _pick([small[0], _source])
	_check(_view._draft_file_references.size() == 21, "repeating the same selected paths does not consume slots")
	var reject_started := Time.get_ticks_usec()
	await _pick([_directory.path_join("heavy.orcarec")])
	var draft_quota_us := Time.get_ticks_usec() - reject_started
	_check(_view.last_intake_error == References.QUOTA_ERROR and _view._draft_file_references.size() == 21,
		"160 MiB draft quota rejects a second large selection atomically")
	reject_started = Time.get_ticks_usec()
	await _pick([_directory.path_join("oversize.orcarec")])
	var file_quota_us := Time.get_ticks_usec() - reject_started
	_check(_view.last_intake_error == References.QUOTA_ERROR and _view._draft_file_references.size() == 21,
		"128 MiB per-file quota is separate from the draft quota")
	await _pick(small.slice(20, 24))
	_check(_view.last_intake_error == References.QUOTA_ERROR and _view._draft_file_references.size() == 21,
		"24-entry cap rejects the entire overflowing batch")
	var extras := [_directory.path_join("hard-link.orcarec"), small[20]]
	await _pick(extras)
	_check(_view.last_intake_error == References.FILE_ERROR and not _view._draft_file_references.has(small[20]),
		"an anchored hard-link denial commits none of a mixed reference batch")
	await _pick([small[20], _directory.path_join("broken.zip")])
	_check(not _view._draft_file_references.has(small[20]) and _view._draft_files.size() == 4,
		"a malformed known format does not become a reference or commit a mixed selection")
	var before := _storage_entries()
	_check(_open_freeze(_source), "reselected large source offers Freeze")
	if not is_instance_valid(_view._reference_freeze_dialog): return
	var tick := Time.get_ticks_usec()
	var started := tick
	var max_gap := 0
	var peak_rss := ready_rss
	var broker_peak := 0
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	while _view._reference_copying and Time.get_ticks_usec() - started < 35 * 1000000:
		await process_frame
		var now := Time.get_ticks_usec()
		max_gap = maxi(max_gap, now - tick)
		tick = now
		peak_rss = maxi(peak_rss, _rss_kib(OS.get_process_id()))
		broker_peak = maxi(broker_peak, _rss_kib(_broker_pid()))
	_metrics = {"selection_us": selected_us, "freeze_us": Time.get_ticks_usec() - started, "max_frame_gap_us": max_gap,
		"editor_ready_rss_kib": ready_rss, "editor_sampled_peak_kib": peak_rss, "editor_vm_hwm_kib": _rss_kib(OS.get_process_id(), "VmHWM:"),
		"broker_sampled_peak_kib": broker_peak, "progress_events": _view.progress.size(),
		"draft_quota_rejection_us": draft_quota_us, "file_quota_rejection_us": file_quota_us}
	print("file_reference_editor_test metrics: ", JSON.stringify(_metrics))
	var snapshots := _snapshot_fds()
	_check(_state(_source) == "ready" and snapshots.size() == 1 and _view.progress_was_visible and _view.progress.size() >= 2 \
		and _view.progress[0] == 0 and _view.progress.back() == SIZE and _storage_entries() == before,
		"progress completes with one private unnamed snapshot and no named staging entries")
	_check(peak_rss - ready_rss < 64 * 1024 and broker_peak > 0 and broker_peak < 48 * 1024,
		"a 100 MiB payload must not be resident in the editor or broker")
	if snapshots.size() != 1: return
	var snapshot: String = snapshots[0]
	var source_digest := FileAccess.get_sha256(_source)
	_check(not source_digest.is_empty() and FileAccess.get_sha256(snapshot) == source_digest \
		and FileAccess.get_unix_permissions(snapshot) == FileAccess.UNIX_READ_OWNER, "freeze preserves exact bytes in a read-only inode")
	_check(DirAccess.remove_absolute(_source) == OK and FileAccess.get_sha256(snapshot) == source_digest,
		"the snapshot retains the selected revision after source deletion")
	Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, 1024)
	_view._on_send_button_pressed()
	_check(_client.requests.is_empty() and _state(_source) == "ready" and _view.prompt_input.text == "Keep this draft" \
		and _view._session.get("events", []).is_empty() and FileAccess.file_exists(snapshot),
		"unfit local preflight preserves the entire draft and snapshot without admission")
	Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, 32768)
	_view._on_send_button_pressed()
	if not _check(_client.requests.size() == 1 and _tools().has(References.TOOL), "eligible Work sends one conditional inventory schema"): return
	_check(not _client.requests[0].contains("events.orcarec") and not _client.requests[0].contains("same.orcarec") \
		and _client.requests[0].contains("21 file references") and _client.requests[0].contains("inline-fixture-3"), "initial body signals count without listing and preserves direct input")

	# Mixed read/mutation must be denied before anything runs.
	_answer_calls([_call("reject-list", References.TOOL), _call("reject-work", "apply_patch", {"filepath": "res://unexpected.gd"})])
	_check(not _client.requests.back().contains("reject-list") and _last_tools().is_empty()
		and not FileAccess.file_exists("res://unexpected.gd"), "mixed inventory/mutation batch is rejected atomically")
	# Fetch every page, also forging a read field and an expired-ID echo on a
	# separate read. Call IDs must be exact until the turn settles.
	var rows: Array = []
	var next: Variant = 0
	while next != null and rows.size() < 21:
		var id := "page-%d" % int(next)
		_answer_calls([_call(id, References.TOOL, {"start_index": next})])
		var result := _tool_result(id)
		var page: Variant = JSON.parse_string(result) if result.begins_with("{") else null
		if not _check(page is Dictionary and page.get("version") == 1 and page.get("total") == 21 \
				and page.get("untrusted") == true and page.get("entries") is Array and page["entries"].size() in range(1, 5) \
				and result.to_utf8_buffer().size() <= 1024, "page has exact paired ID and bounded versioned JSON"):
			return
		for entry in page["entries"]:
			_check(entry.keys().size() == 7 and entry.id.begins_with("orca_ref_") and entry.id.length() == 41 \
				and entry.name.to_utf8_buffer().size() <= 80 and entry.coverage == "uninspected" and entry.ops == ["list"] \
				and entry.route == "reference" and not _ids.has(entry.id), "bounded row has fresh ID, supported ops and honest coverage")
			_ids[entry.id] = true
			rows.append(entry)
		next = page.get("next_index")
	_check(rows.size() == 21 and rows[0].state == "ready" and rows[0].bytes == SIZE and rows[1].name == rows[2].name \
		and rows[1].id != rows[2].id and rows[1].state == "metadata_only", "paged inventory separates same basenames and distinguishes uninspected readiness")
	var handle: String = rows[0].id
	_answer_calls([_call("forged", References.TOOL, {"id": handle}), _call(handle, "list_directory", {"path": "res://tests", "include_sidecars": false})])
	_check(_tool_result("forged").begins_with("Error:") and not _tool_result(handle).is_empty(), "reject forged reference argument; keep separate read paired")
	await _pick([small[22]])
	_check(_view._draft_file_references.size() == 1 and not _client.requests.back().contains("small-22.orcarec"),
		"busy-turn draft is separate from active inventory")
	await _freeze(small[22])
	_check(_state(small[22]) == "ready" and _snapshot_fds().size() == 2, "one active snapshot and one busy-turn draft stay independent")
	# A repeated, no-progress listing reaches the existing no-tools finalization
	# path with the complete active tool results still in the actual body.
	for index in 6:
		if _tools().is_empty(): break
		_answer_calls([_call("repeat-%d" % index, References.TOOL)])
	_check(_tools().is_empty() and _client.requests.back().contains(handle) and _controller._last_request_budget.get("input_budget", 0) <= 32768,
		"32K tool-loop finalization preserves exact active results with no schemas")
	_client.answer({"content": "Listing completed; echoed handle " + handle})
	await _wait(func(): return not _controller.is_busy() and _snapshot_fds().size() == 1)
	_check(_state(small[22]) == "ready" and not FileAccess.file_exists(snapshot), "settlement retires the active bytes and keeps the separate frozen draft")
	var saved := _read_history()
	var saved_wire := JSON.stringify(saved)
	var disk_json := FileAccess.get_file_as_string(_view.session_store._session_path(saved.get("id", "")))
	_check(saved_wire.contains("events.orcarec") and not saved_wire.contains(handle) and not saved_wire.contains("ready") \
		and not JSON.stringify(saved.get("continuation", [])).contains(References.FIELD), "History has non-actionable reference labels only")
	_check(disk_json.contains("events.orcarec") and not disk_json.contains(handle) and not disk_json.contains(_directory) \
		and not disk_json.contains("GA2_NO_UPLOAD") and not disk_json.contains(source_digest), "the actual session file excludes private reference data")
	_check(saved.get("events", []).any(func(event): return event.get("name") == References.TOOL and event.get("arguments") == {} \
		and event.get("summary") == References.EXPIRED_ACTIVITY), "saved tool activity contains a coarse receipt")
	var file := FileAccess.open(_directory.path_join("history-id"), FileAccess.WRITE)
	file.store_string(saved["id"])
	file.close()
	_metrics["history"] = saved
	_metrics["history_disk_json"] = disk_json

	Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, 65536)
	_view._remove_script_reference(0)
	await _wait(func(): return _snapshot_fds().is_empty())
	_view.prompt_input.text = "64K live follow-up"
	_view._on_send_button_pressed()
	_check(_controller._last_request_budget.get("context_limit") == 65536 and not _client.requests.back().contains(References.TOOL) \
		and not _client.requests.back().contains(handle) and _client.requests.back().contains("list_directory"),
		"64K live follow-up retires inventory pairs and echoed IDs but keeps the unrelated paired read")
	_client.answer({"content": "64K follow-up complete."})
	await _wait(func(): return not _controller.is_busy())
	await _pick([small[22]])
	await _freeze(small[22])
	_check(_view._restore_session(saved) and _view._draft_file_references.is_empty() and _snapshot_fds().is_empty(),
		"History restoration retires a fresh ready draft and leaves display-only labels")
	_settings.set_setting(Config.SETTING_PROVIDER, "openai")
	_view._sync_model_ui()
	_view.prompt_input.text = "After changing providers"
	_view._on_send_button_pressed()
	_check(not _tools().has(References.TOOL) and not _client.requests.back().contains(handle), "changed provider receives neither inventory schema nor old handles")
	_answer_calls([_call("expired", References.TOOL, {"start_index": 0})])
	_check(_tool_result("expired").contains("no file reference listing"), "a forged direct call after restore and provider switch is denied")
	_client.answer({"content": "Done."})
	await _wait(func(): return not _controller.is_busy())
	_check(_controller.set_mode(Controller.AgentMode.PLAN), "enter Plan again")
	await _pick([small[0]])
	_view._on_send_button_pressed()
	_check(_tools().has(References.TOOL) and _view._reference_snapshots._pipes.is_empty(), "BYOK Agent admits independent Plan metadata with no broker")
	_answer_calls([_call("fresh", References.TOOL)])
	var result := _tool_result("fresh")
	var page: Variant = JSON.parse_string(result) if result.begins_with("{") else null
	_check(page is Dictionary and page.entries[0].state == "metadata_only" and not _ids.has(page.entries[0].id),
		"another turn mints a fresh reference ID for the same file")
	_view._on_send_button_pressed()
	_check(not _controller.is_busy() and _snapshot_fds().is_empty(), "Stop settles the new turn with no retained bytes")
	var view_only := saved.duplicate(true)
	view_only["id"] = _view.session_store.create_session(Controller.AgentMode.PLAN, "openai", "gpt-4o")["id"]
	view_only["resumable"] = false
	_check(_view.session_store.save_session(view_only).get("success", false) and _view._restore_session(view_only) \
		and not _view._attach_files([small[0]], true) \
		and not _controller.send_user_message("Ignored", [], [], [], {}, [{"kind": "reference", "name": "fake.orcarec",
			"bytes": 1, "state": "metadata_only"}]), "view-only History denies intake and direct inventory submission")
	for raw in _client.requests:
		_check(not raw.contains(_directory) and not raw.contains("GA2_NO_UPLOAD") and not raw.contains("R0EyX05PX1VQTE9BRA") \
			and not raw.contains("\"selection\":") and not raw.contains("\"file_references\":"), \
			"exact request excludes host paths, raw or base64 file markers, and private fields")


func _staggered_draft_expiry() -> void:
	_view._start_new_session()
	_controller.set_mode(Controller.AgentMode.BUILD)
	(_view._reference_snapshots as FixtureSnapshots).fault = "slow"
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var older: String = paths[6]
	var later: String = paths[7]
	var copying := _directory.path_join("fault.orcarec")
	_view.prompt_input.text = "Keep the next draft"
	await _pick([older, later, copying])
	await _freeze(older)
	await _freeze(later)
	if not _check(_snapshot_fds().size() == 2 and _open_freeze(copying), "two older snapshots and a newer Freeze offer"):
		return

	_view._draft_file_references[older]["selected_at"] -= References.DRAFT_TTL_MS
	_view._expire_file_references()
	_check(not _view._draft_file_references.has(older) and _state(later) == "ready" \
		and _view._reference_freeze_dialog.visible, "draft expiry leaves a different selection's Freeze confirmation open")
	await _wait(func(): return _snapshot_fds().size() == 1)
	_view.progress.clear()
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	await _wait(func(): return not _view.progress.is_empty())

	_view._draft_file_references[later]["selected_at"] -= References.DRAFT_TTL_MS
	_view._expire_file_references()
	if not _check(not _view._draft_file_references.has(later) and _view._reference_copying \
			and _view._reference_freeze_dialog.visible, "another draft expires without cancelling an unrelated in-flight Freeze"):
		return
	await _wait(func(): return _snapshot_fds().size() == 1 and _view.progress.size() >= 2)

	_view._draft_file_references[copying]["selected_at"] -= References.DRAFT_TTL_MS
	_view._expire_file_references()
	await _wait(func(): return not _view._reference_copying and _snapshot_fds().is_empty())
	_check(_view._draft_file_references.is_empty() and _view.prompt_input.text == "Keep the next draft" \
		and not _view._reference_freeze_dialog.visible, "expiry of the copy's own selection cancels and releases it without changing draft text")

	await _pick([older])
	if not _check(_open_freeze(older), "reselect an expired file before trying Freeze again"): return
	_view._draft_file_references[older]["selected_at"] -= References.DRAFT_TTL_MS
	_view.progress.clear()
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	await _wait(func(): return not _view._reference_copying)
	_check(_view.progress.is_empty() and not _view._draft_file_references.has(older) \
		and _snapshot_fds().is_empty(), "confirmation cannot start a copy after the selection deadline between timer ticks")

	await _pick([older])
	await _freeze(older)
	if _check(_view._attach_files([later], true) and _view._reference_snapshots.busy(), "start observing another picker selection"):
		_view._draft_file_references[older]["selected_at"] -= References.DRAFT_TTL_MS
		_view._expire_file_references()
		await _wait(func(): return not _view._reference_snapshots.busy() and _snapshot_fds().is_empty())
		_check(_view._draft_file_references.keys() == [later] and _view.prompt_input.text == "Keep the next draft",
			"an asynchronous picker batch does not restore a reference that expired while observing it")


func _staggered_active_expiry() -> void:
	_view._start_new_session()
	_controller.set_mode(Controller.AgentMode.BUILD)
	(_view._reference_snapshots as FixtureSnapshots).fault = ""
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var active_paths := paths.slice(6, 9)
	var next_draft: String = paths[9]
	await _pick(active_paths)
	var selection_times := _view._draft_file_references.values().map(func(record): return record["selected_at"])
	for path in active_paths:
		await _freeze(path)
	_view.prompt_input.text = "List the active file references"
	_view._on_send_button_pressed()
	if not _check(_controller.is_busy() and _view._active_file_references.size() == 3 \
			and _tools().has(References.TOOL), "admit three frozen references for the staggered lifetime check"):
		return

	var rows := _controller._turn_file_inventory
	var ids := rows.map(func(row): return row["id"])
	var active := _view._active_file_references
	var records := active.values()
	_check(records.map(func(record): return record["selected_at"]) == selection_times,
		"neither Freeze nor Send restarts the selection deadline")
	var broker := _view._reference_snapshots
	# Seed only input bindings to verify their retirement. This capture fixture
	# has no opted-in runner, so these cannot authorize any operation.
	for index in ids.size():
		_controller._turn_job_inputs[ids[index]] = {"revision": records[index]["selection"]}
	await _pick([next_draft])
	await _freeze(next_draft)
	_check(_state(next_draft) == "ready" and _snapshot_fds().size() == 4,
		"freeze a separate busy-turn draft before active expiry")

	records[1]["selected_at"] -= References.DRAFT_TTL_MS
	_answer_calls([_call("first-reference-expiry", References.TOOL)])
	var page: Variant = JSON.parse_string(_tool_result("first-reference-expiry"))
	var reported: Array = page.get("entries", []) if page is Dictionary else []
	_check(reported.size() == 3 and reported.map(func(row): return row["id"]) == ids \
		and reported.map(func(row): return row["state"]) == ["ready", "metadata_only", "ready"] \
		and not broker.has_frozen_revision(records[1]["selection"]) \
		and _controller._turn_job_inputs.keys() == [ids[0], ids[2]],
		"listing rechecks the middle deadline and retires only its snapshot and input binding")

	records[2]["selected_at"] -= References.DRAFT_TTL_MS
	_view._expire_file_references()
	_answer_calls([_call("second-reference-expiry", References.TOOL)])
	page = JSON.parse_string(_tool_result("second-reference-expiry"))
	reported = page.get("entries", []) if page is Dictionary else []
	if _check(reported.size() == 3 and reported.map(func(row): return row["id"]) == ids \
			and reported.map(func(row): return row["state"]) == ["ready", "metadata_only", "metadata_only"] \
			and active.keys() == [active_paths[0]] and _controller._turn_job_inputs.keys() == [ids[0]] \
			and broker.has_frozen_revision(records[0]["selection"]) and _state(next_draft) == "ready",
			"later expiry uses the original index and preserves the still-valid active and busy-draft selections"):
		await _wait(func(): return _snapshot_fds().size() == 2)
	_client.answer({"content": "Expiry listing complete."})
	await _wait(func(): return not _controller.is_busy() and _snapshot_fds().size() == 1)
	_check(_state(next_draft) == "ready", "settlement preserves the separate busy draft after staggered expiry")


func _shared_source_watches() -> void:
	_view._start_new_session()
	_controller.set_mode(Controller.AgentMode.BUILD)
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var repeated: String = paths[10]
	var changed: String = paths[11]
	await _pick([repeated])
	_view.prompt_input.text = "List the selected reference."
	_view._on_send_button_pressed()
	if not _check(_controller.is_busy() and _view._active_file_references.has(repeated), "admit the earlier selection of the same file"):
		return
	await _pick([repeated, changed])
	_check(_inotify_instances() == 1 and _view._draft_file_references.size() == 2,
		"active and draft selections share the same watch queue")
	_client.answer({"content": "Listing complete."})
	await _wait(func(): return not _controller.is_busy())

	# Closing a writable handle emits an event even without changing the bytes.
	var writer := FileAccess.open(changed, FileAccess.READ_WRITE)
	if not _check(writer != null, "open the watched fixture without writing"): return
	writer.close()
	await _freeze(repeated)
	_check(_state(repeated) == "ready", "turn settlement keeps the newer token's watch and ignores unrelated events")
	await _freeze(changed)
	_check(_state(changed) == "metadata_only" and _view.last_intake_error == References.CHANGED_ERROR,
		"a watch event on the other source still rejects its Freeze")
	await _wait(func(): return _inotify_instances() == 0)
	_check(_snapshot_fds().size() == 1, "retiring the last source watch leaves the sealed snapshot intact")


func _freeze_batch() -> void:
	_view._start_new_session()
	_controller.set_mode(Controller.AgentMode.PLAN)
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var copies := [paths[0], paths[1], _directory.path_join("fault.orcarec"), "res://tests/local.orcarec"]
	var plan_only: String = paths[7]
	await _pick([plan_only, paths[6]])
	var action := _view._reference_freeze_multiple_button
	_check(not action.visible and _view._reference_snapshots._pipes.is_empty(), "Plan metadata selections do not offer multiple Freeze")
	_controller.set_mode(Controller.AgentMode.BUILD)
	await _pick([copies[0]])
	_check(not action.visible, "only one eligible Work reference leaves the single Freeze action unchanged")
	await _pick(copies.slice(1) + [paths[2], _directory.path_join("note-0.md")])
	_check(action.visible and action.text == "Freeze multiple files…" and _snapshot_fds().is_empty(),
		"the composer offers a separate batch action without copying on picker selection")
	if not _check(_open_freeze(copies[0]), "the ordinary chip still opens a single-file Freeze confirmation"):
		return
	var dialog := _view._reference_freeze_dialog
	_check(dialog.title == "Freeze selected file?" and dialog.get_ok_button().text == "Freeze" \
		and dialog.body.text.contains(copies[0]) and not dialog.body.text.contains(copies[1]),
		"the existing single-file review and default action remain exact")
	dialog.get_cancel_button().pressed.emit()

	_view.prompt_input.text = "Keep this batch draft"
	var draft: Dictionary = _view._draft_file_references.duplicate(true)
	var before := _storage_entries()
	var requests := _client.requests.size()
	if not await _open_batch_freeze(copies, 5):
		return
	_check(not dialog.body.text.contains(paths[2]) and not dialog.body.text.contains(plan_only) \
		and _snapshot_fds().is_empty() and not _view._reference_copying, "review shows only chosen paths and creates no copy")
	_view.batch_progress.clear()
	var started := Time.get_ticks_usec()
	var tick := started
	var max_gap := 0
	dialog.get_ok_button().pressed.emit()
	while _view._reference_copying and Time.get_ticks_usec() - started < 10_000_000:
		await process_frame
		var now := Time.get_ticks_usec()
		max_gap = maxi(max_gap, now - tick)
		tick = now
	_metrics["batch"] = {"freeze_us": Time.get_ticks_usec() - started, "max_frame_gap_us": max_gap,
		"bytes": SIZE + FileAccess.get_size(copies[0]) + FileAccess.get_size(copies[1]) + FileAccess.get_size(copies[3]),
		"progress_events": _view.batch_progress.size()}
	print("file_reference_editor_test batch metrics: ", JSON.stringify(_metrics["batch"]))
	_check(dialog.visible and dialog.body.text == "Frozen: 4 of 4 requested files." \
		and _view.batch_progress.any(func(message): return message.begins_with("File 1 of 4")) \
		and _view.batch_progress.any(func(message): return message.begins_with("File 4 of 4")) \
		and _snapshot_fds().size() == 4 and _storage_entries() == before and _client.requests.size() == requests,
		"the real broker copies exactly four files, with per-file progress, no named staging, and no provider request")
	_check(_view._draft_file_references.keys() == draft.keys() and _view._draft_files.size() == 1 \
		and _view.prompt_input.text == "Keep this batch draft", "batch Freeze keeps draft order, text and direct attachments")
	for path in draft:
		_check(_state(path) == ("ready" if path in copies else "metadata_only") \
			and _view._draft_file_references[path]["selected_at"] == draft[path]["selected_at"],
			"only reviewed files freeze and every selection keeps its original deadline")
	dialog.get_ok_button().pressed.emit()
	_check(not action.visible, "a ready file does not count toward opening another batch")
	var recorded := _snapshot_fds()
	_view._draft_file_references[copies[1]]["selected_at"] -= References.DRAFT_TTL_MS
	_view._expire_file_references()
	await _wait(func(): return _snapshot_fds().size() == 3)
	_check(not _view._draft_file_references.has(copies[1]) and _state(copies[0]) == "ready" \
		and _state(copies[2]) == "ready" and _state(copies[3]) == "ready" \
		and recorded.filter(FileAccess.file_exists).size() == 3,
		"expiration after a successful batch releases only the expired file")


func _stop_freeze_batch(fault: String) -> void:
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = fault
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var prior: String = paths[8]
	var first: String = paths[9]
	var copying := _directory.path_join("fault.orcarec")
	var later: String = paths[10]
	await _pick([prior, first, copying, later])
	await _freeze(prior)
	var prior_copies := _snapshot_fds()
	_view.batch_progress.clear()
	if not await _open_batch_freeze([first, copying, later], 3):
		return
	var dialog := _view._reference_freeze_dialog
	dialog.get_ok_button().pressed.emit()
	if fault == "slow":
		await _wait(func(): return _view.batch_progress.any(func(message): return message.begins_with("File 2 of 3")))
		dialog.get_cancel_button().pressed.emit()
	await _wait(func(): return not _view._reference_copying and _snapshot_fds().size() == 2)
	var reason := References.FREEZE_CANCELLED if fault == "slow" else "Not enough space to freeze the file. Your draft has been kept."
	_check(dialog.visible and dialog.body.text.contains("Frozen: 1 of 3 requested files.") \
		and dialog.body.text.contains(copying) and dialog.body.text.contains(reason) \
		and not _view.batch_progress.any(func(message): return message.begins_with("File 3 of 3")),
		"batch %s reports the stopping file and the exact retained count, without advancing" % fault)
	_check(prior_copies.size() == 1 and prior_copies.all(FileAccess.file_exists) and _state(prior) == "ready" \
		and _state(first) == "ready" and _state(copying) == "metadata_only" and _state(later) == "metadata_only" \
		and _view._draft_file_references.keys() == [prior, first, copying, later],
		"batch %s retains earlier authorized copies and untouched draft selections without a partial inode" % fault)
	dialog.get_ok_button().pressed.emit()


func _stale_freeze_batch() -> void:
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = ""
	var paths: Array = JSON.parse_string(FileAccess.get_file_as_string(_directory.path_join("inventory.json")))
	var copies := paths.slice(6, 8)
	await _pick(copies)
	if not await _open_batch_freeze(copies, 2):
		return
	var dialog := _view._reference_freeze_dialog
	_view.batch_progress.clear()
	dialog.get_ok_button().pressed.emit()
	dialog.get_cancel_button().pressed.emit()
	await _wait(func(): return not _view._reference_copying)
	_check(dialog.body.text.contains("Frozen: 0 of 2 requested files.") \
		and _view.batch_progress.is_empty() and _snapshot_fds().is_empty() \
		and _view._draft_file_references.keys() == copies, "Cancel before the first dispatch leaves the reviewed files unmodified")
	dialog.get_ok_button().pressed.emit()
	if not await _open_batch_freeze(copies, 2):
		return
	_view._draft_file_references[copies[1]]["selected_at"] -= References.DRAFT_TTL_MS
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(not dialog.visible and not _view._reference_copying and _snapshot_fds().is_empty() \
		and _view._draft_file_references.keys() == [copies[0]], "one expired review member invalidates the decision before any copy")
	await _pick([copies[1]])
	if not await _open_batch_freeze(copies, 2):
		return
	_controller.set_mode(Controller.AgentMode.PLAN)
	dialog.confirmed.emit()
	await process_frame
	_check(not dialog.visible and not _view._reference_freeze_multiple_button.visible \
		and _view._reference_snapshots._pipes.is_empty() and _view._draft_file_references.keys() == copies,
		"entering Plan retires the pending batch and rejects a stale confirmation without losing draft labels")


func _open_batch_freeze(paths: Array, expected_choices: int) -> bool:
	_view._reference_freeze_multiple_button.pressed.emit()
	await process_frame
	var picker := _view._reference_freeze_picker
	if not _check(is_instance_valid(picker) and picker.visible and picker.get_ok_button().disabled,
			"batch chooser opens without a default selection"):
		return false
	var choices := picker.find_children("*", "CheckBox", true, false)
	var scroll := picker.find_children("*", "ScrollContainer", true, false).front() as ScrollContainer
	_check(scroll.is_visible_in_tree() and scroll.size.x > 0 and scroll.size.y > 0 \
		and scroll.size.x <= picker.size.x and scroll.size.y <= picker.size.y, "checkboxes are inside a bounded, visible scrolling area")
	_check(choices.size() == expected_choices, "batch chooser lists only eligible unfrozen Work references")
	for index in paths.size():
		var path: String = paths[index]
		var detail := "%s\n%d bytes" % [ProjectSettings.globalize_path(path), FileAccess.get_size(path)]
		var match_index := choices.find_custom(func(choice): return choice.text == detail)
		if not _check(match_index >= 0, "chooser distinguishes the full path and size for " + path.get_file()):
			return false
		choices[match_index].button_pressed = true
		_check(picker.get_ok_button().disabled == (index == 0), "Review requires at least two choices")
	if paths.size() == References.MAX_FREEZE_BATCH:
		_check(choices.all(func(choice): return choice.button_pressed != choice.disabled), "choosing four disables only unchecked choices")
	picker.get_ok_button().pressed.emit()
	await process_frame
	var dialog := _view._reference_freeze_dialog
	if not _check(is_instance_valid(dialog) and dialog.visible and dialog.title == "Freeze selected files?" \
			and not _view._reference_copying, "batch requires a distinct, explicit final confirmation"):
		return false
	for path in paths:
		_check(dialog.body.text.contains("%s\n%d bytes" % [ProjectSettings.globalize_path(path), FileAccess.get_size(path)]),
			"review names the exact full path and byte count of every chosen file")
	return true


func _faults_and_permissions() -> void:
	_view._start_new_session()
	_controller.set_mode(Controller.AgentMode.BUILD)
	var source := _directory.path_join("fault.orcarec")
	var small := _directory.path_join("ready.orcarec")
	(_view._reference_snapshots as FixtureSnapshots).fault = "space"
	await _pick([source, small])
	await _freeze(small)
	var retained := _snapshot_fds()
	_check(retained.size() == 1 and _state(small) == "ready", "keep a prior small snapshot before low-space failure")
	var before := _storage_entries()
	await _freeze(source)
	_check(_view.last_intake_error == "Not enough space to freeze the file. Your draft has been kept." \
		and _state(source) == "metadata_only" and _state(small) == "ready" and _snapshot_fds() == retained \
		and _storage_entries() == before, "real allocation failure preserves both drafts and only the earlier snapshot")
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = "slow"
	before = _storage_entries()
	_view.progress.clear()
	await _pick([source])
	if _open_freeze(source):
		_view._reference_freeze_dialog.get_ok_button().pressed.emit()
		await _wait(func(): return not _view.progress.is_empty())
		_view._reference_freeze_dialog.get_cancel_button().pressed.emit()
		await _wait(func(): return not _view._reference_copying)
	_check(not _view.progress.is_empty() and _state(source) == "metadata_only" and _snapshot_fds().is_empty() \
		and _selected(source, SIZE) and _storage_entries() == before, "Cancel during copying removes the partial anonymous allocation and keeps the draft")
	_view.progress.clear()
	if _open_freeze(source):
		_view._reference_freeze_dialog.get_ok_button().pressed.emit()
		await _wait(func(): return _view.progress.size() >= 2)
		_check(DirAccess.rename_absolute(_directory.path_join("drift.orcarec"), source) == OK, "replace the anchored source while copy is active")
		await _wait(func(): return not _view._reference_copying)
	_check(_view.last_intake_error == References.CHANGED_ERROR and _state(source) == "metadata_only" \
		and _snapshot_fds().is_empty() and _selected(source, SIZE), "source drift during copying discards the partial copy")
	_view._remove_script_reference(0)
	await _pick([source])
	# Expiry and profile revocation remove byte authority without changing
	# unrelated UI data. The next attempt must be explicit.
	_check(_open_freeze(source), "cancelled preparation can ask for fresh confirmation")
	var old_dialog := _view._reference_freeze_dialog
	_settings.set_setting(Config.SETTING_PROVIDER, "orca_cloud")
	_view._sync_model_ui()
	if is_instance_valid(old_dialog):
		old_dialog.confirmed.emit()
	_view.prompt_input.text = "Kept across provider switches"
	var count := _client.requests.size()
	_view._on_send_button_pressed()
	_check(_client.requests.size() == count and _view.last_intake_error == References.PROFILE_ERROR \
		and _snapshot_fds().is_empty() and _selected(source, SIZE), "Cloud denies Send and stale Work confirmation while keeping the draft")
	_settings.set_setting(Config.SETTING_PROVIDER, "openai")
	_settings.set_setting("orca/providers/openai/model", "gpt-audio-1.5")
	_view._sync_model_ui()
	_view._on_send_button_pressed()
	_check(_client.requests.size() == count and _view.last_intake_error == References.PROFILE_ERROR,
		"Chat-only profile cannot submit inventory or inherit an earlier grant")
	_settings.set_setting("orca/providers/openai/model", "gpt-4o")
	_view._sync_model_ui()
	if _selected(source, SIZE):
		_view._draft_file_references[source]["selected_at"] -= References.DRAFT_TTL_MS
		_view._expire_file_references()
	_check(_view._draft_file_references.is_empty() and _view.prompt_input.text == "Kept across provider switches",
		"unsent references expire without erasing typed text")
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = "die"
	await _pick([source])
	await _freeze(source)
	_check(_view._reference_snapshots._pipes.is_empty() and _state(source) == "metadata_only" and _selected(source, SIZE) \
		and _snapshot_fds().is_empty(), "an unexpected broker exit clears the allocation and keeps the draft label")
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = ""
	var project_source := "res://tests/local.orcarec"
	_view._drop_image_data(Vector2.ZERO, {"type": "files", "files": [project_source]}, _view.prompt_input)
	await _wait(func(): return not _view._reference_snapshots.busy())
	await _freeze(project_source)
	_check(_state(project_source) == "ready" and FileAccess.get_file_as_string(project_source) == "GA2_NO_UPLOAD_PROJECT",
		"internal FileSystem drop can freeze a saved project source without changing it")
	_view._start_new_session()
	await _pick([small])
	await _freeze(small)
	if not _check(_state(small) == "ready", "a new Work selection gets a new snapshot"): return
	_view.prompt_input.text = "Private-provider failure control"
	_view._on_send_button_pressed()
	_client.fail_http("GA2_NO_UPLOAD_PRIVATE_ERROR " + small)
	await _wait(func(): return not _controller.is_busy() and _snapshot_fds().is_empty())
	var saved := _read_history()
	_check(_view._draft_file_references.is_empty() and _snapshot_fds().is_empty() and _view.prompt_input.text == "Private-provider failure control" \
		and not JSON.stringify(saved).contains("GA2_NO_UPLOAD_PRIVATE_ERROR"), "admitted failure retires snapshots, recovers text only and hides provider echoes")
	await _pick([small])
	await _freeze(small)
	_view._on_send_button_pressed()
	_view._on_send_button_pressed()
	await _wait(func(): return not _controller.is_busy() and _snapshot_fds().is_empty())
	_check(_view._draft_file_references.is_empty(), "Stop after admission retires frozen Work bytes without replay")
	await _pick([small])
	await _freeze(small)
	_unload_fds = _snapshot_fds()
	_check(_unload_fds.size() == 1, "have a ready snapshot to check after actual dock unload")


func _crash() -> void:
	_view._start_new_session()
	(_view._reference_snapshots as FixtureSnapshots).fault = "slow"
	_controller.set_mode(Controller.AgentMode.BUILD)
	var source := _directory.path_join("fault.orcarec")
	var small := _directory.path_join("ready.orcarec")
	await _pick([source, small])
	await _freeze(small)
	_view.progress.clear()
	if not _check(_state(small) == "ready" and _open_freeze(source), "ready snapshot plus pending crash copy"): return
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	await _wait(func(): return _view.progress.size() >= 2)
	if not _check(_snapshot_fds().size() >= 2 and _view._reference_copying, "crash during real copy with a partial inode and a sealed one"): return
	var file := FileAccess.open(_directory.path_join("crash-ready"), FileAccess.WRITE)
	file.store_string(str(_broker_pid()))
	file.close()
	print("file_reference_editor_test: crash fixture ready")
	# The owning Python runner kills exactly this disposable editor.
	await create_timer(10.0).timeout
	_check(false, "expected the isolated runner to terminate the editor")


func _restart() -> void:
	var id := FileAccess.get_file_as_string(_directory.path_join("history-id")).strip_edges()
	var saved: Dictionary = _view.session_store.load_session(id)
	_check(not saved.is_empty() and _view._restore_session(saved) and _view._draft_file_references.is_empty()
		and _view._reference_snapshots._pipes.is_empty(), "a fresh editor restores receipts without access to the crashed drafts")
	var wire := JSON.stringify(saved)
	_check(wire.contains("events.orcarec") and not wire.contains("orca_ref_") and not wire.contains(_directory) \
		and not wire.contains("GA2_NO_UPLOAD"), "restored History has the selection receipt but excludes paths, handles and source")
	_view.prompt_input.text = "After editor restart"
	_view._on_send_button_pressed()
	_check(_client.requests.size() == 1 and not _tools().has(References.TOOL) and not _client.requests.back().contains("events.orcarec"),
		"restart cannot replay the inventory or its file labels to a new request")
	_client.answer({"content": "Restart verified."})
	var evidence := OS.get_environment("ORCA_REFERENCE_EVIDENCE")
	if not evidence.is_empty():
		var out := FileAccess.open(evidence + ".restart", FileAccess.WRITE)
		if out != null:
			out.store_string(JSON.stringify({"requests": _client.requests, "restored": saved}, "  "))
			out.close()


func _pick(paths: Array) -> void:
	_view.image_button.pressed.emit()
	if not _check(is_instance_valid(_view._image_picker), "open the active paperclip"): return
	_view._image_picker.files_selected.emit(PackedStringArray(paths))
	await _wait(func(): return not _view._reference_snapshots.busy())
	await process_frame


func _freeze(path: String) -> void:
	if _check(_open_freeze(path), "explicit Freeze confirmation for " + path.get_file()):
		_view._reference_freeze_dialog.get_ok_button().pressed.emit()
		await _wait(func(): return not _view._reference_copying)
		await process_frame


func _open_freeze(path: String) -> bool:
	var index := _view._draft_file_references.keys().find(path)
	if index < 0: return false
	index += _view._draft_files.size() + _view._draft_script_paths.size()
	var chip: Button = _view._script_reference_tray._grid.get_child(index).get_child(0)
	chip.pressed.emit()
	return is_instance_valid(_view._reference_freeze_dialog) and _view._reference_freeze_dialog.visible


func _wait(check: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while not check.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(check.call(), "operation finished within the fixture deadline")


func _selected(path: String, size: int) -> bool:
	return _view._draft_file_references.get(path, {}).get("bytes") == size


func _state(path: String) -> String:
	return _view._draft_file_references.get(path, {}).get("state", "metadata_only")


func _storage_entries() -> Array:
	var path: String = _view._reference_snapshots._storage_directory()
	return [DirAccess.get_directories_at(path), DirAccess.get_files_at(path)]


func _broker_pid() -> int:
	return int(_view._reference_snapshots._pipes.get("pid", 0))


func _inotify_instances() -> int:
	var pid := _broker_pid()
	var directory := DirAccess.open("/proc/%d/fd" % pid) if pid > 0 else null
	if directory == null: return 0
	var count := 0
	for name in directory.get_files():
		if directory.read_link(name) == "anon_inode:inotify":
			count += 1
	return count


func _snapshot_fds() -> Array:
	var pid := _broker_pid()
	var found: Array = []
	if pid <= 0 or not OS.is_process_running(pid): return found
	var directory := DirAccess.open("/proc/%d/fd" % pid)
	if directory == null: return found
	for name in directory.get_files():
		var link := directory.read_link(name)
		if link.get_file().begins_with("#") and link.ends_with(" (deleted)"):
			found.append(directory.get_current_dir().path_join(name))
	return found


func _rss_kib(pid: int, field: String = "VmRSS:") -> int:
	if pid <= 0: return 0
	var file := FileAccess.open("/proc/%d/status" % pid, FileAccess.READ)
	if file == null: return 0
	for index in 80:
		var line := file.get_line()
		if line.begins_with(field):
			return int(line.trim_prefix(field).strip_edges().get_slice(" ", 0))
		if file.eof_reached(): break
	return 0


func _call(id: String, name: String, args: Dictionary = {}) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": name, "arguments": JSON.stringify(args)}}


func _answer_calls(calls: Array) -> void:
	_client.answer({"tool_calls": calls})


func _tools() -> Array:
	if _client.requests.is_empty(): return []
	var body: Dictionary = JSON.parse_string(_client.requests.back())
	return body.get("tools", []).map(func(tool): return tool["function"]["name"])


func _last_tools() -> Array:
	var body: Dictionary = JSON.parse_string(_client.requests.back())
	var result: Array = []
	for message in body["messages"]:
		if message["role"] == "user": result.clear()
		if message["role"] == "tool": result.append(message)
	return result


func _tool_result(id: String) -> String:
	for result in _last_tools():
		if result["tool_call_id"] == id: return result["content"]
	return ""


func _read_history() -> Dictionary:
	return _view.session_store.load_session(_view._session["id"])


func _write_evidence() -> void:
	var path := OS.get_environment("ORCA_REFERENCE_EVIDENCE")
	if path.is_empty(): return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"metrics": _metrics, "requests": _client.requests}, "  "))
		file.close()


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures.append(message)
	return condition
