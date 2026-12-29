@tool
extends "res://tests/isolated_workflow_editor_test.gd"

const Images = preload("res://addons/orca/scripts/image_capability.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const FileCard = preload("res://addons/orca/scripts/project_file_card.gd")
const ChangeCard = preload("res://addons/orca/scripts/change_card.gd")
const MOVEMENT := "res://movement.gd"
# Keep the fixture's own saved source out of the dependency being tested.
const ASSET := "res://" + "preview.png"
const SIDECAR := ASSET + ".import"
const UNINDEXED := "res://unindexed/preview.png"

class MeasuredClient extends WorkflowClient:
	var transport_prepared: Callable

	func _perform_request(id: int, endpoint: Dictionary, headers: PackedStringArray, body: Dictionary, retry: bool, remaining: int) -> void:
		if transport_prepared.is_valid():
			transport_prepared.call()
		await super._perform_request(id, endpoint, headers, body, retry, remaining)


var _inputs: Dictionary
var _fixture: Dictionary
var _measured := {}
var _reviews := {}
var _resolutions := {}
var _run_timing := {}
var _send_started := 0
var _png := PackedByteArray()
var _layer := "user://level layers.orcalay"


func _exercise() -> void:
	var client := MeasuredClient.new()
	client.transport_prepared = _record_transport
	await _open_view(client)
	_fixture = _controller.proof
	_inputs = _fixture["inputs"]
	_layer = ProjectSettings.globalize_path(_layer)
	_store(_layer, FileAccess.get_file_as_bytes(_inputs["layered"]))
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "enter Work")
	Config.set_final_startup_check_enabled(false)
	_set_vision(true)
	_controller.edit_proposed.connect(_review_edit)
	_controller.edit_resolved.connect(func(id, status, message): _resolutions[id] = {"status": status, "message": message})
	await _selected_case("gameplay", _inputs["gameplay"], PackedStringArray([MOVEMENT]))
	await _verify_project_changes()

	await _selected_case("layered", _layer)
	await _selected_case("grid", _inputs["grid"])
	_set_vision(false)
	await _selected_case("text-only", _inputs["grid"])
	_check(_shares == 4, "unsupported vision could preview locally but opened no Share")
	_set_vision(true)
	await _selected_case("decline-preview", _inputs["grid"])
	await _selected_case("revoke-preview", _inputs["grid"])
	_check(_client.revoke_before_post.is_null(), "replacement exercised the transport guard after serialization")
	await _selected_case("invalid-preview", _inputs["grid"])
	_check(not _snapshots.reports.is_empty() and _snapshots.reports.back().get("status") == "rejected", "the broker refused malformed PNG bytes")

	for name in ["reject", "exists", "occupied", "dirty", "stale", "stop", "copy-only", "stop-after-copy"]:
		await _import_control(name)
	await _reuse()
	await _turn("no-run", "\nDo not run the project.")
	_check(_view.game_process_service.get_snapshot().get("run_id", 0) == 0, "no project process was started")

	_check(_controller.set_mode(Controller.AgentMode.PLAN), "enter Plan for existing read-only coverage")
	for case in ["dense-read", "dense-search", "csv", "late-log"]:
		var key: String = "pdf" if case.begins_with("dense-") else "log" if case == "late-log" else case
		await _pick(PackedStringArray([_inputs[key]]))
		_check(_view._draft_files.size() == 1, "selected the existing bounded route: " + case)
		if key == "pdf":
			await _wait(func(): return not _controller._pdf_executable.call().is_empty(), 5000, "existing PDF worker is verified")
		await _turn(case)
		_check(_view._draft_files.is_empty(), "the selected inspection snapshot was consumed: " + case)

	_check(_runs == 17 and _shares == 7 and _releases == 17, "expected independent reviews and releases")
	_check(_controller._turn_job_results.is_empty() and _controller._turn_job_shares.is_empty() \
		and _view._turn_isolated_cards.is_empty() and _snapshots._frozen.is_empty(), "settlement retired all private state")
	_check(FileAccess.get_file_as_string(MOVEMENT) == _fixture["movement"] and not FileAccess.file_exists(ASSET) \
		and not FileAccess.file_exists(SIDECAR) and not FileAccess.file_exists(UNINDEXED), "original project bytes restored")
	_measured["guest_releases"] = _releases
	_measured["share_reviews"] = _shares
	_measured["editor_live_hwm_kib"] = _rss(OS.get_process_id(), "VmHWM:")
	_write_text(_fixture["metrics"], JSON.stringify(_measured))
	_view.queue_free()
	await process_frame
	for failure in _failures:
		printerr("isolated_project_results_editor_test: ", failure)
	if _failures.is_empty():
		print("isolated_project_results_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _selected_case(name: String, path: String, extra := PackedStringArray()) -> void:
	_case = name
	_check(_controller.set_isolated_job_review_enabled(true), "explicit Work opt-in for " + name)
	var token := await _freeze_path(path, extra)
	if token.is_empty():
		return
	await _turn(name)
	_check(not _snapshots.has_frozen_revision(token), "the finished turn lost the exact frozen revision")


func _pick(paths: PackedStringArray) -> void:
	_view.image_button.pressed.emit()
	if _check(is_instance_valid(_view._image_picker), "open the current paperclip"):
		_view._image_picker.files_selected.emit(paths)


func _freeze_path(path: String, extra := PackedStringArray()) -> String:
	var editor_rss := _rss(OS.get_process_id())
	var started := Time.get_ticks_usec()
	await _pick(PackedStringArray([path]) + extra)
	await _wait(func(): return _view._draft_file_references.has(path), 5000, "selected the exact reference")
	if not _view._draft_file_references.has(path):
		return ""
	var selected_us := Time.get_ticks_usec() - started
	var row: HBoxContainer = _view._script_reference_tray._grid.get_child(extra.size())
	row.get_child(0).pressed.emit()
	if not _check(is_instance_valid(_view._reference_freeze_dialog) and _view._reference_freeze_dialog.visible, "fresh Work Freeze decision"):
		return ""
	started = Time.get_ticks_usec()
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	var max_gap := 0
	var broker_peak := 0
	var editor_peak := editor_rss
	var previous := started
	while _view._reference_copying and Time.get_ticks_usec() - started < 10_000_000:
		await process_frame
		var now := Time.get_ticks_usec()
		max_gap = maxi(max_gap, now - previous)
		previous = now
		if _case == "gameplay":
			broker_peak = maxi(broker_peak, _rss(_snapshots._pipes.get("pid", 0)))
			editor_peak = maxi(editor_peak, _rss(OS.get_process_id()))
	var record: Dictionary = _view._draft_file_references.get(path, {})
	if not _check(record.get("state") == "ready", "an independently approved exact revision is ready"):
		return ""
	if _case == "gameplay":
		_measured["freeze"] = {"select_us": selected_us, "freeze_us": Time.get_ticks_usec() - started, "frame_gap_us": max_gap,
			"editor_ready_kib": editor_rss, "editor_sampled_peak_kib": editor_peak, "broker_sampled_peak_kib": broker_peak}
	return record["selection"]


func _turn(name: String, suffix: String = "") -> void:
	_case = name
	_view.prompt_input.text = "workflow: " + name + suffix
	var started := Time.get_ticks_usec()
	_send_started = started
	_view._on_send_button_pressed()
	_check(_controller.is_busy(), "admit " + name)
	await _wait(func(): return not _controller.is_busy(), 25000, "settle " + name)
	if name == "gameplay":
		_measured["gameplay_turn_us"] = Time.get_ticks_usec() - started


func _record_transport() -> void:
	if _case == "gameplay" and not _measured.has("send_to_transport_us"):
		_measured["send_to_transport_us"] = Time.get_ticks_usec() - _send_started


func _set_vision(enabled: bool) -> void:
	var profile := Config.get_active_provider_config()
	Config.set_image_input_override("local_openai", Images.binding(profile), enabled)
	_check((Images.resolve(Config.get_active_provider_config()) == "supported") == enabled, "exact synthetic vision profile")


func _run_review(turn_id: int, review: Dictionary) -> void:
	var card: Card = _view._tool_cards.get(review["activity_id"])
	_check(is_instance_valid(card) and card._details.text.contains(Job.Preview.PATH), "Run names the fixed preview output")
	if _case == "gameplay":
		_run_timing[review["activity_id"]] = Time.get_ticks_usec()
	super._run_review(turn_id, review)


func _share_review(_turn_id: int, review: Dictionary) -> void:
	_shares += 1
	var card: Card = _view._tool_cards.get(review["activity_id"])
	if _check(is_instance_valid(card) and card._preview_image.texture != null, "Share shows exact preview pixels"):
		_check(card._program.text == review["excerpt"] and card._details.text.contains(OS.get_environment("ORCA_ISOLATED_PEER")) \
			and not _approvals.has(review["approval_id"]), "Share binds exact evidence and the recipient")
		_approvals[review["approval_id"]] = true
		if _case == "decline-preview":
			card._cancel.pressed.emit()
			return
		if _case == "revoke-preview":
			_client.revoke_before_post = func(): _controller._turn_job_results.clear()
		card._run.pressed.emit()


func _inspect_local_preview(_turn_id: int, id: String, name: String, execution: Dictionary, _duration: int) -> void:
	if name != Job.NAME or not execution.has("local_job"):
		return
	var report: Dictionary = execution["local_job"]
	var card: Card = _view._tool_cards[id]
	if report.has("preview"):
		_check(card._preview_image.visible and card._local_preview.text.contains(report["excerpt"]), "local preview before Share or Apply")
	if _case == "gameplay" and report.has("preview"):
		var native: Dictionary = _snapshots.reports.back()
		if not _measured.has("gameplay_runs"): _measured["gameplay_runs"] = []
		_measured["gameplay_runs"].append({
			"run_to_local_us": Time.get_ticks_usec() - int(_run_timing[id]), "sandbox_elapsed_ms": native["elapsed_ms"],
			"scope_peak_bytes": native["memory_peak_bytes"], "cpu_us": native["usage_usec"], "summary": native["summary"],
		})


func _review_edit(turn_id: int, proposal: Dictionary) -> void:
	var card = _view._change_cards.get(proposal["id"])
	if proposal["kind"] == "file_patch":
		if _check(_case == "gameplay" and card is ChangeCard and card._apply_button.visible and proposal["validation"]["valid"] \
				and proposal["old_content"] == _fixture["movement"] and proposal["new_content"] == _fixture["patched"], "fresh exact movement diff validated"):
			_reviews["movement"] = proposal["id"]
			card._apply_button.pressed.emit()
		return
	if not _check(proposal.get("tool_name") == Job.IMPORT and card is FileCard and card._apply.visible \
			and card._preview.texture != null, "the exact PNG opens the existing project-file review"):
		return
	if not _check(not _reviews.has(_case), "only one eligible import opens in " + _case):
		card._reject.pressed.emit()
		return
	_reviews[_case] = proposal["id"]
	var path: String = proposal["filepath"]
	var preview: Dictionary = proposal["artifact_preview"]
	var bytes := Marshalls.base64_to_raw(preview["data"])
	_check(card._paths.text.contains(path) and card._paths.text.contains(preview["id"]) and not FileAccess.file_exists(path),
		"the single new destination and the exact digest precede writing")
	match _case:
		"gameplay":
			_png = bytes
			_check(preview["id"] == _fixture["refined_sha256"], "the import uses the exact refined preview, not the coarse image")
		"reject":
			_check(_controller.project_auto_apply_enabled(), "an independent Auto apply grant did not skip review")
			card._reject.pressed.emit()
			return
		"occupied":
			_store(path, _other_png())
		"dirty":
			await _dirty_script()
		"stale":
			var result: Dictionary = _controller._turn_job_results.values()[0]
			result["report"] = result["report"].duplicate() # Even equal bytes under a new receipt are not the reviewed revision.
		"stop":
			_view.send_button.pressed.emit()
			_controller.resolve_edit(proposal["id"], turn_id, true)
			return
	card._apply.pressed.emit()
	if _case == "stop-after-copy":
		_check(FileAccess.get_file_as_bytes(path) == bytes, "Stop after the verified copy boundary")
		_view.send_button.pressed.emit()


func _verify_project_changes() -> void:
	if not _check(_reviews.has("movement") and _reviews.has("gameplay"), "both independent Apply decisions reached the editor"):
		return
	var movement_id: String = _reviews["movement"]
	var import_id: String = _reviews["gameplay"]
	var movement: ChangeCard = _view._change_cards[movement_id]
	var card: FileCard = _view._change_cards[import_id]
	var metadata := FileAccess.get_file_as_bytes(SIDECAR)
	_check(FileAccess.get_file_as_string(MOVEMENT) == _fixture["patched"], "reviewed movement bytes were saved")
	_check(not _png.is_empty() and FileAccess.get_file_as_bytes(ASSET) == _png and not metadata.is_empty() \
		and _resolutions.get(import_id, {}).get("status") == "applied" and card._note.text.contains("Godot import verified"), "copy bytes and Godot import observed separately")
	var imported := ResourceLoader.load(ASSET, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	_check(imported != null and imported.get_size() == Vector2(16, 8), "Godot can load the imported texture")
	_check(card._preview.texture == null, "settled import review drops preview pixels")
	await _settle_filesystem()
	var altered: String = _fixture["patched"] + "# independent saved edit\n"
	_write_text(MOVEMENT, altered)
	movement._revert_button.pressed.emit()
	_check(FileAccess.get_file_as_string(MOVEMENT) == altered and _resolutions[movement_id]["status"] == "revert_failed",
		"Revert preserved a newer movement edit")
	_write_text(MOVEMENT, _fixture["patched"])
	movement._revert_button.pressed.emit()
	_check(FileAccess.get_file_as_string(MOVEMENT) == _fixture["movement"] and _resolutions[movement_id]["status"] == "reverted",
		"Revert restored the exact original script after the conflict cleared")
	await _settle_filesystem()

	var other := _other_png()
	_store(ASSET, other)
	card._revert.pressed.emit()
	_check(FileAccess.get_file_as_bytes(ASSET) == other and _resolutions[import_id]["status"] == "revert_failed", "Revert preserved a replacement PNG")
	_store(ASSET, _png)
	var changed_metadata := metadata + "\n; another import setting revision\n".to_utf8_buffer()
	_store(SIDECAR, changed_metadata)
	card._revert.pressed.emit()
	_check(FileAccess.get_file_as_bytes(SIDECAR) == changed_metadata and FileAccess.file_exists(ASSET) \
		and _resolutions[import_id]["status"] == "revert_failed", "Revert preserved independently changed import settings")
	_store(SIDECAR, metadata)
	var consumer := "res://dependent.tres"
	_write_text(consumer, '[gd_resource type="AtlasTexture" load_steps=2 format=3]\n\n[ext_resource type="Texture2D" path="%s" id="1"]\n\n[resource]\natlas = ExtResource("1")\n' % ASSET)
	card._revert.pressed.emit()
	_check(FileAccess.file_exists(ASSET) and _resolutions[import_id]["message"].contains(consumer), "Revert refused a new saved resource dependency")
	DirAccess.remove_absolute(consumer)
	card._revert.pressed.emit()
	_check(not FileAccess.file_exists(ASSET) and not FileAccess.file_exists(SIDECAR) \
		and _resolutions[import_id]["status"] == "reverted", "Revert removed only the exact imported bytes and observed sidecar: " + _resolutions[import_id]["message"])
	await _settle_filesystem()
	_measured["reviewed_project_change"] = {"movement_before": str(_fixture["movement"]).sha256_text(),
		"movement_applied": str(_fixture["patched"]).sha256_text(), "exact_preview_bytes": _png.size(),
		"preview_sha256": Tools._disk_bytes_hash(_png), "sidecar_sha256": Tools._disk_bytes_hash(metadata),
		"import_observed": true, "script_reverted": true, "import_reverted": true}


func _import_control(name: String) -> void:
	if name == "reject":
		_check(_controller.set_project_auto_apply_enabled(true), "enable the independent project grant")
	if name == "exists":
		_check(DirAccess.make_dir_absolute(SIDECAR) == OK, "seed occupied import sidecar")
	await _selected_case(name, _inputs["grid"])
	if name == "reject":
		_controller.set_auto_apply_enabled(false)
	if name == "exists":
		_check(not _reviews.has(name) and DirAccess.dir_exists_absolute(SIDECAR), "an occupied sidecar opens no review and is untouched")
		DirAccess.remove_absolute(SIDECAR)
	if name == "occupied":
		_check(FileAccess.get_file_as_bytes(ASSET) == _other_png(), "a competing save after review is preserved")
		DirAccess.remove_absolute(ASSET)
	if name == "dirty":
		_check(MOVEMENT in EditorInterface.get_script_editor().get_unsaved_files() \
			and FileAccess.get_file_as_string(MOVEMENT) == _fixture["movement"], "Apply leaves editor-dirty and saved source untouched")
		EditorInterface.get_script_editor().close_file(MOVEMENT)
		await _wait(func(): return EditorInterface.get_script_editor().get_unsaved_files().is_empty(), 5000, "close fixture dirty source")
	if name in ["copy-only", "stop-after-copy"]:
		var id: String = _reviews.get(name, "")
		var card: FileCard = _view._change_cards.get(id)
		_check(FileAccess.file_exists(UNINDEXED) and not FileAccess.file_exists(UNINDEXED + ".import") \
			and _resolutions.get(id, {}).get("status") == "asset_copied" and not card._revert.visible, "copy is not mislabeled as verified import")
		DirAccess.remove_absolute(UNINDEXED)
	_check(not FileAccess.file_exists(ASSET) and not FileAccess.file_exists(SIDECAR), "no unexpected asset wrote in " + name)
	await _settle_filesystem()


func _dirty_script() -> void:
	var script := ResourceLoader.load(MOVEMENT, "Script", ResourceLoader.CACHE_MODE_REPLACE) as Script
	EditorInterface.edit_script(script, 1, 1, true)
	var editor := EditorInterface.get_script_editor()
	await _wait(func(): return editor.get_current_script() == script and editor.get_current_editor() != null, 5000, "open the real editor buffer")
	var current := editor.get_current_editor()
	var code := current.get_base_editor() as CodeEdit if current != null else null
	if _check(is_instance_valid(code), "see the live CodeEdit"):
		code.text += "\n# pending unsaved source\n"
		await _wait(func(): return MOVEMENT in editor.get_unsaved_files(), 5000, "script is editor-dirty")


func _reuse() -> void:
	var session_id: String = _view._session["id"]
	var history_path: String = _view.session_store._session_path(session_id)
	var text := FileAccess.get_file_as_string(history_path)
	_check(not _png.is_empty() and not text.contains("orca_ref_") and not text.contains("orca_job_") and not text.contains("preview_sha256") \
		and not text.contains(Marshalls.raw_to_base64(_png)) and not text.contains(_fixture["refined_sha256"]) \
		and not text.contains(_inputs["gameplay"]), "persisted History has outcome-only evidence")
	_check(_view._restore_session(_view.session_store.load_session(session_id)) and _controller._isolated_job_opt_in.is_empty(),
		"restore gives neither import authority nor an automatic Run")
	await _turn("restored")
	_view._on_history_delete_requested(session_id)
	_check(not FileAccess.file_exists(history_path) and _controller._turn_job_results.is_empty(), "History deletion removes the local transcript")
	await _turn("deleted")

	_check(_controller.set_isolated_job_review_enabled(true), "a new turn starts without old approvals")
	var token := await _freeze_path(_layer)
	if not token.is_empty():
		var chip: Button = _view._script_reference_tray._grid.get_child(0).get_child(1)
		chip.pressed.emit()
		_check(not _snapshots.has_frozen_revision(token) and _view._draft_file_references.is_empty(), "remove explicitly discards the prepared revision")
	_store(_layer, FileAccess.get_file_as_bytes(_inputs["new_layers"]))
	await _selected_case("layered-again", _layer)
	_check(FileAccess.get_file_as_bytes(_layer) == FileAccess.get_file_as_bytes(_inputs["new_layers"]), "the original remains under the user's control")
	DirAccess.remove_absolute(_layer)


func _settle_filesystem() -> void:
	await process_frame
	var filesystem := EditorInterface.get_resource_filesystem()
	await _wait(func(): return not filesystem.is_scanning() and not filesystem.is_importing(), 6000, "editor filesystem settled")


func _other_png() -> PackedByteArray:
	var image := Image.create_empty(3, 2, false, Image.FORMAT_RGB8)
	image.fill(Color.PURPLE)
	return image.save_png_to_buffer()


func _store(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if _check(file != null, "write the owned synthetic control"):
		file.store_buffer(bytes)
		file.close()


func _write_text(path: String, text: String) -> void:
	_store(path, text.to_utf8_buffer())


func _rss(pid: int, field: String = "VmRSS:") -> int:
	if pid <= 0:
		return 0
	var file := FileAccess.open("/proc/%d/status" % pid, FileAccess.READ)
	if file == null:
		return 0
	for index in 80:
		var line := file.get_line()
		if line.begins_with(field):
			return line.trim_prefix(field).strip_edges().get_slice(" ", 0).to_int()
		if file.eof_reached():
			break
	return 0
