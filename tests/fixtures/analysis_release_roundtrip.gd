@tool
extends EditorPlugin

const Package = preload("res://addons/orca/scripts/update_package.gd")
const PROJECT_CONTENT := "Unrelated project data for analysis release acceptance.\n"
const QUESTION := "Inspect this synthetic release history."
const ANSWER := "The synthetic conversation is saved."


class LoopbackUpdater extends "res://addons/orca/scripts/update_service.gd":
	var fixture := {}

	func _transport_url(url: String) -> String:
		var candidate: String = fixture["candidate"]
		if url == RELEASE_API:
			return fixture["origin"] + "/latest"
		if url == DOWNLOAD_ROOT + "v%s/orca-v%s.zip" % [candidate, candidate]:
			return fixture["origin"] + "/download"
		if url == fixture["cdn"]:
			return fixture["origin"] + "/cdn"
		return ""

	func launch_installer(prepared: Dictionary, operation: String = "install") -> Dictionary:
		var launched := await super.launch_installer(prepared, operation)
		if launched.get("success", false):
			# Keep the owner alive beyond the READY frame. An early installer
			# cannot pass by racing the fixture's byte/ownership checks.
			await get_tree().create_timer(1.0).timeout
		return launched


class DiagnosticLog extends Logger:
	var path := ""
	var guard := Mutex.new()
	var recorded := false

	func _log_error(function, file, line, code, rationale, _notify, error_type, _backtraces) -> void:
		# Detached editors do not share the first editor's redirected output.
		guard.lock()
		if not recorded:
			recorded = true
			var log := FileAccess.open(path, FileAccess.WRITE)
			if log != null:
				log.store_line("%s %s %s:%s %s %s" % [error_type, function, file, line, code, rationale])
				log.close()
		guard.unlock()


var _directory := ""
var _fixture := {}
var _logger: DiagnosticLog
var _failed := false
var _finished := false


func _enter_tree() -> void:
	_directory = OS.get_environment("ORCA_ANALYSIS_ROUNDTRIP")
	if _directory.is_empty():
		return
	# This fixture loads first. Keep the real dock signed out and avoid public
	# model metadata requests; the Python harness suppresses background tasks.
	EditorInterface.get_editor_settings().set_setting("orca/providers/selected", "orca_cloud")
	_logger = DiagnosticLog.new()
	_logger.path = _directory.path_join("diagnostics-%d.log" % OS.get_process_id())
	OS.add_logger(_logger)
	call_deferred("_run")


func _exit_tree() -> void:
	if _finished:
		Package.write_json(_directory.path_join("closed-%d.json" % OS.get_process_id()), {"closed": true})
	if _logger != null:
		OS.remove_logger(_logger)


func _require(condition: bool, message: String) -> bool:
	if not condition and not _failed:
		_failed = true
		var file := FileAccess.open(_directory.path_join("failure.txt"), FileAccess.WRITE)
		if file != null:
			file.store_line(message)
			file.close()
		push_error(message)
		get_tree().quit(1)
	return condition


func _record(stage: String, details: Dictionary) -> bool:
	var path := _directory.path_join(stage + ".json")
	# Each phase has an immutable receipt so the verifier can read it without
	# racing an editor replacing an open file on Windows.
	return _require(not FileAccess.file_exists(path) and Package.write_json(path,
		{"stage": stage, "pid": OS.get_process_id(), "detail": details}), "Could not write round-trip evidence: " + stage)


func _find_orca(node: Node) -> EditorPlugin:
	if node is EditorPlugin and node.get_script() != null and node.get_script().resource_path == "res://addons/orca/orca.gd":
		return node
	for child in node.get_children():
		var found := _find_orca(child)
		if found != null:
			return found
	return null


func _loopback(plugin, panel) -> LoopbackUpdater:
	var original = plugin.update_service
	var service := LoopbackUpdater.new()
	service.fixture = _fixture
	plugin.add_child(service)
	original.install_requested.disconnect(plugin._on_install_requested)
	service.install_requested.connect(plugin._on_install_requested)
	plugin.update_service = service
	original.changed.disconnect(panel.refresh)
	panel.service = service
	service.changed.connect(panel.refresh)
	panel.refresh()
	return service


func _confirm(panel, service, operation: String) -> void:
	var button: Button = panel.install_button if operation == "install" else panel.recovery_button
	if not _require(button.is_visible_in_tree() and not button.disabled, "Settings action must be available: " + operation):
		return
	button.pressed.emit()
	if _require(panel._confirm.visible and panel._confirm.get_meta("operation", "") == operation and not service.busy(),
			"Opening Settings confirmation must not start " + operation):
		panel._confirm.confirmed.emit()
		panel._confirm.hide()


func _watch_handoff(service: LoopbackUpdater, project: String, expected_hash: String, stage: String) -> void:
	if service.state == "error":
		_require(false, service.status)
	elif service.state == "restarting":
		var workspace := project.path_join(Package.WORKSPACE)
		var worker := Package.read_json(workspace.path_join("worker.json"), 4096)
		var owner := Package.read_json(workspace.path_join("lock/owner.json"), 4096)
		if _require(worker.get("state") == "waiting" and worker.get("pid", 0) > 0 and owner.get("pid") == worker.get("pid")
				and Package.inspect_tree(project.path_join("addons/orca"), expected_hash).get("success", false),
				"The independent installer must own the lock and leave addon bytes untouched while the editor is alive"):
			_finished = _record(stage, {"installer_pid": int(worker["pid"])})


func _run() -> void:
	_fixture = Package.read_json(_directory.path_join("fixture.json"), 4096)
	if not _require(not _fixture.is_empty() and DisplayServer.get_name() == "headless",
			"The round-trip fixture must start in a normal headless editor"):
		return
	var data_dir := OS.get_data_dir().replace("\\", "/").trim_suffix("/")
	if not _require(data_dir == _fixture["data_directory"], "Godot did not use the disposable companion cache: " + data_dir):
		return
	get_tree().create_timer(85).timeout.connect(func(): _require(false, "Editor phase timed out"))
	var plugin
	var chat
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		plugin = _find_orca(get_tree().root)
		chat = plugin.get("chat_window") if is_instance_valid(plugin) else null
		if is_instance_valid(chat) and chat.startup_complete and not chat._session.is_empty():
			break
		await get_tree().process_frame
	if not _require(is_instance_valid(chat) and chat.startup_complete and not chat._session.is_empty(),
			"The installed Orca dock and History must initialize automatically"):
		return
	var phase := ""
	for stage in ["baseline", "install-handoff", "rollback-handoff"]:
		if FileAccess.file_exists(_directory.path_join(stage + ".json")):
			phase = stage
	if not _require(phase != "baseline", "Editor reopened without an updater handoff"):
		return
	var standalone: String = _fixture.get("standalone", "")
	var updated := phase == "install-handoff"
	var version: String = _fixture["candidate"] if not standalone.is_empty() or updated else _fixture["prior"]
	var expected_hash: String = _fixture["candidate_manifest"] if not standalone.is_empty() or updated else _fixture["prior_manifest"]
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var installed := Package.inspect_tree(project.path_join("addons/orca"), expected_hash)
	if not _require(installed.get("success", false) and plugin.update_service.installed_version == version
			and chat.settings_view.about_version_label.text == "Version " + version, "Installed addon does not match the approved " + version + " bytes"):
		return
	if not _require(FileAccess.get_file_as_string("res://user-game.txt") == PROJECT_CONTENT, "Updater changed unrelated project content"):
		return
	var panel = chat.settings_view.update_panel
	if phase.is_empty() or updated:
		plugin._set_chat_window_open(true)
		chat.settings_button.pressed.emit()
		chat.settings_view.system_tab_button.pressed.emit()
		if not _require(panel.is_visible_in_tree(), "The installed editor must expose the actual System update panel"):
			return
	if not standalone.is_empty():
		await _run_standalone(chat, project, standalone, version)
		return
	if phase.is_empty():
		_seed_history(chat)
		if not _record("baseline", {"version": version, "session": chat._session["id"]}):
			return
		var service := _loopback(plugin, panel)
		panel.check_button.pressed.emit()
		while service.state == "checking" and not _failed:
			await get_tree().process_frame
		if _require(service.state == "available" and service.release.get("version") == _fixture["candidate"], "Expected the exact newer loopback release: " + service.status):
			service.changed.connect(_watch_handoff.bind(service, project, expected_hash, "install-handoff"))
			_confirm(panel, service, "install")
		return
	if not _require(_history_matches(chat), "The exact saved conversation must survive relaunch"):
		return
	var workspace := project.path_join(Package.WORKSPACE)
	var receipt := Package.read_json(workspace.path_join("result.json"), 4096)
	if updated:
		if not _require(receipt.get("success", false) and not receipt.get("rolled_back", false)
				and Package.inspect_tree(workspace.path_join("backup"), _fixture["prior_manifest"]).get("success", false),
				"Upgrade must retain the verified prior addon for rollback"):
			return
		if not await _probe_candidate(chat):
			return
		if not _record("upgraded", {"version": version, "worker_sha256": _fixture["worker_hash"]}):
			return
		var service := _loopback(plugin, panel)
		service.changed.connect(_watch_handoff.bind(service, project, expected_hash, "rollback-handoff"))
		_confirm(panel, service, "recover")
		return
	if _require(phase == "rollback-handoff" and receipt.get("success", false) and receipt.get("rolled_back", false)
			and Package.inspect_tree(workspace.path_join("staged"), _fixture["candidate_manifest"]).get("success", false)
			and not DirAccess.dir_exists_absolute(workspace.path_join("lock")),
			"Rollback must restore the prior addon, preserve candidate bytes, and remove the owned lock"):
		_finished = _record("restored", {"version": version, "history_preserved": true, "lock_removed": true})
		get_tree().quit(0 if _finished else 1)


func _run_standalone(chat, project: String, stage: String, version: String) -> void:
	if not _require(not DirAccess.dir_exists_absolute(project.path_join(Package.WORKSPACE)),
			"Fresh or manual installation must not start the automatic updater"):
		return
	var details := {"version": version}
	if stage in ["fresh", "manual-prior"]:
		if not _require(chat._session.get("events", []).is_empty(), "Expected empty History at the start of this project"):
			return
		if stage == "manual-prior":
			_seed_history(chat)
			if not _require(chat.save_for_update(), "Save History before manually closing the prior editor"):
				return
			details["session"] = chat._session["id"]
	else:
		if not _require(stage in ["manual-upgraded", "manual-restored"] and _history_matches(chat, "manual-prior"),
				"Manual replacement must preserve the prior project's History"):
			return
		details["history_preserved"] = true
	if stage in ["fresh", "manual-upgraded"]:
		if not await _probe_candidate(chat):
			return
		details["worker_sha256"] = _fixture["worker_hash"]
	_finished = _record(stage, details)
	get_tree().quit(0 if _finished else 1)


func _seed_history(chat) -> void:
	chat._append_session_event(chat._message_event("You", QUESTION, "user", "complete"))
	chat._append_session_event(chat._message_event("Orca", ANSWER, "assistant", "complete"))


func _history_matches(chat, saved_stage: String = "baseline") -> bool:
	var baseline := Package.read_json(_directory.path_join(saved_stage + ".json"), 4096)
	var saved: Dictionary = chat.session_store.load_session(baseline.get("detail", {}).get("session", ""))
	var events: Array = saved.get("events", [])
	return chat._session.get("id") == saved.get("id") and chat._session.get("events") == events and events.size() == 2 \
		and events[0].get("text") == QUESTION and events[1].get("text") == ANSWER


func _probe_candidate(chat) -> bool:
	# The installed broker runs only its built-in offline sample. No provider,
	# Freeze input, resource lookup, or companion download is involved.
	var snapshots = chat.get("_reference_snapshots")
	if not _require(is_instance_valid(snapshots) and snapshots.portable_available() and not snapshots.portable_needs_download(),
			"The candidate must discover its provisioned portable worker"):
		return false
	var passed: bool = await snapshots.check_runtime()
	var proof: Dictionary = snapshots.runtime_manifest().get("runner", {})
	var issue: String = snapshots.runtime_issue()
	snapshots.close()
	return _require(passed and proof.get("runtime_id") == "python3" and proof.get("sha256") == _fixture["worker_hash"],
			"The matching portable worker did not pass the installed broker self-test: " + issue)
