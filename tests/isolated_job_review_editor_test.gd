@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Metadata = preload("res://addons/orca/scripts/model_metadata.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const UiMetrics = preload("res://addons/orca/scripts/ui_metrics.gd")
const Job = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const ReviewCard = preload("res://addons/orca/scripts/isolated_job_review_card.gd")
const FileCard = preload("res://addons/orca/scripts/project_file_card.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const MODEL := "ga4-fixture-agent"
const BASE_URL := "http://127.0.0.1:18532/v1"
const TOOL := Job.NAME
const RUNTIME := "ga3-recording-fixture"
const PROGRAM := "# Review the fixed recording job, including [b]literal markup[/b].\nsummarize('/inputs/0', '/work/summary.json')\n"
const REVISED_PROGRAM := PROGRAM + "# Keep this literal \\ and this code point: \u202e\n"
const ARGUMENTS := ["two words", "", "literal \"quotes\""]
const RECORDING := "4f52434103000c0000000400110000000900150000000300"
const ARTIFACT_IMPORT := "propose_isolated_artifact_import"
const ARTIFACT_TARGET := "res://artifact-review.png"
const PREVIEW_PNG := "89504e470d0a1a0a0000000d4948445200000002000000020802000000fdd49a7300000019494441547801010e00f1ff007fffd47fffd4007fffd47fffd43fb20949585bdb210000000049454e44ae426082"
const REPLACEMENT_PNG := "89504e470d0a1a0a0000000d4948445200000002000000020802000000fdd49a7300000019494441547801010e00f1ff00fa8072fa807200fa8072fa807237fe07b1a32a30a10000000049454e44ae426082"


class FixtureController extends "res://addons/orca/scripts/agent_controller.gd":
	var runner_version := "1"
	var starts: Array[Dictionary] = []
	var start_inputs_were_live: Array[bool] = []
	var artifact_report := {}
	var after_dispatch := Callable()

	func _isolated_job_runner_binding() -> Dictionary:
		return {"runtime_id": RUNTIME, "version": runner_version,
			"sha256": FileAccess.get_sha256("res://tests/fixtures/isolated_recording_job.c")}

	func _isolated_job_tools() -> Array:
		return ["awk"] if not artifact_report.is_empty() else []

	func _isolated_job_tool_versions() -> Dictionary:
		return {"awk": "1.36.1"} if not artifact_report.is_empty() else {}

	func _isolated_job_preview_supported() -> bool:
		return not artifact_report.is_empty()

	func _dispatch_isolated_job(job: Dictionary, _authorized: Callable, _progress: Callable) -> Dictionary:
		# This stands at the start boundary for GA-3's fixed job. A stray
		# dispatch is counted, but no guest or host process is started.
		start_inputs_were_live.append(job["input_broker"].has_frozen_revision(job["input_revision"]))
		starts.append(job.duplicate(true))
		if after_dispatch.is_valid():
			after_dispatch.call()
		if not artifact_report.is_empty():
			return artifact_report
		return {"status": "captured"}


class FixtureChat extends "res://addons/orca/scripts/chat_window.gd":
	func _new_agent_controller() -> Controller:
		return FixtureController.new()

	func _refresh_model_metadata() -> void:
		pass


class CaptureClient extends "res://addons/orca/scripts/api_client.gd":
	var requests: Array[Dictionary] = []

	func _perform_request(_id: int, _endpoint: Dictionary, _headers: PackedStringArray, body: Dictionary, _retry: bool, _retries: int) -> void:
		requests.append(JSON.parse_string(JSON.stringify(body)))
		_is_requesting = false

	func answer(message: Dictionary) -> void:
		request_completed.emit(_lifecycle_request_id, {"choices": [{"message": message}]})


class FixtureAccount extends "res://addons/orca/scripts/account_service.gd":
	func _ready() -> void: pass
	func connected() -> bool: return true
	func identity() -> String: return "ga4-test-account"
	func authorization(_expected: String = "") -> Dictionary: return {"success": true, "token": "synthetic-token"}
	func refresh_account() -> void: pass


class LostProbe extends "res://addons/orca/scripts/file_reference_snapshots.gd":
	var bytes_pending := -1
	var reenter := Callable()
	var reentered := false

	func _exchange(_command: Dictionary, _timeout: int, _report_progress := Callable()) -> String:
		_probe_bytes_pending = bytes_pending
		if reenter.is_valid():
			close()
			reentered = await reenter.call()
		return "unavailable"


var _failures := PackedStringArray()
var _view: FixtureChat
var _controller: FixtureController
var _client: CaptureClient
var _settings: EditorSettings
var _source := ProjectSettings.globalize_path("user://events.orcarec")
var _private_values := PackedStringArray()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 850)
	_settings = EditorInterface.get_editor_settings()
	_settings.set_setting(Config.SETTING_PROVIDER, "local_openai")
	_settings.set_setting("orca/providers/local_openai/base_url", BASE_URL)
	_settings.set_setting("orca/providers/local_openai/model", MODEL)
	var profile := Config.get_active_provider_config()
	var binding := Probe.create_binding(profile)
	_check(binding.get("success", false) and Config.record_agent_probe_pass(binding.get("binding", {})) \
		and Config.set_agent_enabled("local_openai", profile, true), "set exact synthetic local Agent binding")
	Metadata.set_endpoint_context("local_openai", BASE_URL, MODEL, 65536)
	var file := FileAccess.open(_source, FileAccess.WRITE)
	file.store_buffer(RECORDING.hex_decode())
	file.close()
	var project_hash := FileAccess.get_sha256("res://project.godot")
	var view := ChatScene.instantiate()
	view.set_script(FixtureChat)
	_view = view
	root.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = UiMetrics.scaled_vector(Vector2(300, 680))
	_controller = _view.agent_controller
	_client = CaptureClient.new()
	_controller.set_api_client_for_testing(_client)
	_private_values.append_array([_source, RECORDING, Marshalls.raw_to_base64(RECORDING.hex_decode())])
	_controller.isolated_job_review_requested.connect(_record_review_evidence)
	await process_frame
	await _stale_runner()
	await _stale_bindings()
	await _cancelled_review()
	await _denied_calls()
	await _no_inherited_permission()
	await _fresh_approval()
	await _unavailable_routes()
	await _artifact_review()
	var captured_runs := _controller.starts.size()
	var captured_requests := _client.requests
	await _unload_review()
	await _lost_probe()
	_check(captured_requests.all(_excludes_review_evidence),
		"all captured requests exclude private source paths, revisions, approvals, pins, digests and input data")
	_check(FileAccess.get_file_as_bytes(_source) == RECORDING.hex_decode() \
		and FileAccess.get_sha256("res://project.godot") == project_hash, "recording and project bytes stayed unchanged")
	if is_instance_valid(_view):
		_view.queue_free()
		await process_frame
	for failure in _failures:
		printerr("isolated_job_review_editor_test: ", failure)
	if _failures.is_empty():
		print("isolated_job_review_editor_test: %d request bodies, %d exact Run handoffs, zero job processes" \
			% [captured_requests.size(), captured_runs])
		print("isolated_job_review_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _stale_runner() -> void:
	var input_id := await _begin_work()
	var card := _propose("stale-runner", input_id)
	if is_instance_valid(card):
		card._run.pressed.emit()
		_controller.runner_version = "2"
		await _wait(func(): return not _result("stale-runner").is_empty(), "stale review has a matched result")
		_check(_result("stale-runner") == Job.MESSAGES["stale"], "stale Run explains the non-launch")
		_controller.runner_version = "1"
	_check(_starts() == 0, "a changed runner invalidates a single-use Run approval and starts zero jobs")
	_finish_turn()


func _stale_bindings() -> void:
	for changed in ["revision", "profile", "project", "opt-in"]:
		var input_id := await _begin_work()
		var call_id: String = "drift-" + changed
		var card := _propose(call_id, input_id)
		if is_instance_valid(card):
			card._run.pressed.emit()
			match changed:
				"revision":
					# Lose the actual broker token without updating the cached inventory.
					var selection: String = _view._active_file_references[_source]["selection"]
					_view._reference_snapshots.forget([selection])
				"profile": _settings.set_setting("orca/providers/local_openai/api_key", "a-different-synthetic-key")
				"project": _controller._turn_file_project = "/different-fixture-project/"
				"opt-in": _controller.set_isolated_job_review_enabled(false)
			await _wait(func(): return not _result(call_id).is_empty(), "settle drift of " + changed)
			_check(_result(call_id) == Job.MESSAGES["stale"] and _controller.starts.is_empty(),
				"the dispatch boundary rechecks %s after Run; zero starts" % changed)
		_finish_turn()


func _cancelled_review() -> void:
	for after_run in [false, true]:
		var input_id := await _begin_work()
		var call_id := "stop-after-run" if after_run else "stop-while-reviewing"
		var card := _propose(call_id, input_id)
		var requests_before := _client.requests.size()
		if is_instance_valid(card) and after_run:
			card._run.pressed.emit()
		_view.send_button.pressed.emit()
		if is_instance_valid(card):
			card._run.pressed.emit() # Late button callback or duplicate click.
		await _wait(func(): return not _controller.is_busy(), "Stop settles the review")
		_check(_controller.starts.is_empty() and _client.requests.size() == requests_before,
			"a cancelled single-use Run approval starts zero jobs and sends no continuation: " + call_id)
		var continuation: Array = _controller.snapshot_session_state()["continuation"]
		_check(str(continuation.back()["content"]).contains("- " + TOOL + ": cancelled"),
			"Stop settles one matching result before keeping a sanitized checkpoint")


func _denied_calls() -> void:
	var input_id := await _begin_work()
	var args := _arguments(input_id)
	var direct: Dictionary = await _controller._execute_tool_call(_call("direct", TOOL, args),
		_controller._active_turn_id, Controller.AgentMode.BUILD)
	_check(direct["result"] == Job.MESSAGES["unavailable"] and _pending_card() == null,
		"a forged direct call in an otherwise eligible Work turn cannot open review")

	var requests_before := _client.requests.size()
	_reply([_call("mixed-job", TOOL, args), _call("mixed-edit", "apply_patch", {
		"filepath": "res://unexpected.gd", "expected_hash": "", "edits": [{"start_line": 1, "end_line": 0, "replacement": "extends Node\n"}]})])
	_check(_client.requests.size() == requests_before + 1 and _pending_card() == null \
		and _result("mixed-job").is_empty() and _result("mixed-edit").is_empty() \
		and JSON.stringify(_client.requests.back()).contains("must be the only tool call") \
		and not FileAccess.file_exists("res://unexpected.gd"), "a mixed mutation batch is rejected before dispatch")

	var invalid := [
		{"input_id": "orca_ref_" + "a".repeat(32)}, {"input_id": "/synthetic/outside.orcarec"}, {"runtime_id": "host"},
		{"output_kind": "stdout"}, {"program": "é".repeat(4097)}, {"program": ""}, {"program": "x\uFFFDy"},
		{"arguments": ["é".repeat(129)]}, {"arguments": [1]}, {"executable": "/host/tool"},
		{"working_directory": "/host"}, {"approval_id": "forged"},
	]
	for index in invalid.size():
		var id := "invalid-%d" % index
		_reply([_call(id, TOOL, args.merged(invalid[index], true))])
		_check(_result(id) == Job.MESSAGES["invalid"] and _pending_card() == null,
			"reject forged ID, launch field, or malformed details: " + id)
	_check(_controller.starts.is_empty(), "none of the forged or mixed calls reached the boundary")
	_finish_turn()


func _no_inherited_permission() -> void:
	var shipped := Controller.new()
	add_child(shipped)
	_check(not shipped.set_isolated_job_review_enabled(true), "the shipped controller has no runner to enable")
	_check(not shipped.set_isolated_documentation_enabled(true) and shipped._isolated_resource_catalog().is_empty(),
		"the shipped controller has no acquisition or documentation route")
	shipped.queue_free()
	_controller.set_isolated_job_review_enabled(false)
	_check(_controller.set_project_auto_apply_enabled(true), "enable independent Project Auto apply")
	var input_id := await _begin_work(false)
	_reply([_call("no-opt-in", TOOL, _arguments(input_id))])
	_check(_result("no-opt-in") == Job.MESSAGES["unavailable"] and _controller.starts.is_empty() and _pending_card() == null,
		"project Auto apply and a real frozen revision cannot opt in to isolated job review")
	_check_resource_denials("no-opt-in")
	_finish_turn()


func _fresh_approval() -> void:
	var input_id := await _begin_work()
	var runtime := _controller._isolated_job_runner_binding()
	var call_id := "reused-ga4-call"
	var card := _propose(call_id, input_id)
	var old_authority := ""
	if is_instance_valid(card):
		_check(_controller.starts.is_empty() and _controller.project_auto_apply_enabled(), "Auto apply does not run an isolated proposal")
		await _check_card(card, runtime)
		old_authority = card._approval_id
		card._cancel.pressed.emit()
		_check(_result(call_id) == Job.MESSAGES["rejected"] and _controller.starts.is_empty(),
			"Cancel on the card declines Run and keeps a matched result")
	card = _propose(call_id, input_id, REVISED_PROGRAM)
	if is_instance_valid(card):
		var approval: String = card._approval_id
		var turn := _controller._active_turn_id
		_check(approval != old_authority and card._program.text.contains("\\u{202E}") \
			and card._program.text.contains("literal \\\\") and card._escape_note.visible,
			"changed code has a distinct approval and a lossless safe preview")
		_controller.resolve_isolated_job_review(old_authority, turn, true)
		_controller.resolve_isolated_job_review(approval, turn - 1, true)
		_controller.resolve_isolated_job_review(call_id, turn, true)
		_check(_controller.starts.is_empty() and not card._run.disabled, "old, wrong-turn and provider-supplied IDs cannot resolve the new card")
		var revision: String = _view._active_file_references[_source]["selection"]
		card._run.pressed.emit()
		card._run.pressed.emit()
		_controller.resolve_isolated_job_review(approval, turn, true)
		await _wait(func(): return _result(call_id) == Job.MESSAGES["completed"], "valid Run has a matched result")
		_check(_controller.starts.size() == 1 and _controller.start_inputs_were_live == [true],
			"a matching Run decision reaches the live input boundary exactly once")
		if not _controller.starts.is_empty():
			_check_dispatch(_controller.starts[0], input_id, revision, runtime, turn)
		_check(_matching_group(call_id) and card._details.text.is_empty() and card._program.text.is_empty()
			and not card._run.is_visible_in_tree(), "a settled review drops authority and keeps exact provider pairing")
		var second := _propose("attempt-two", input_id)
		if is_instance_valid(second):
			second._run.pressed.emit()
			await _wait(func(): return _result("attempt-two") == Job.MESSAGES["completed"], "second independent Run settles")
		_reply([_call("attempt-three", TOOL, _arguments(input_id))])
		_check(_controller.starts.size() == 2 and _controller.start_inputs_were_live == [true, true] \
			and _result("attempt-three") == Job.MESSAGES["unavailable"] and _schema().is_empty(),
			"another exact Run is allowed once; the turn cap denies a third attempt")
	_finish_turn()
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved_file := FileAccess.get_file_as_string(_view.session_store._session_path(saved.get("id", "")))
	_check(not saved_file.contains("literal markup") and not saved_file.contains(call_id) and not saved_file.contains(input_id) \
		and not saved_file.contains(_source) and not saved_file.contains(old_authority) and not saved_file.contains(runtime["sha256"]) \
		and saved_file.contains(Job.HISTORY_SUMMARY), "saved History retains only non-actionable review status")
	_check(_view._restore_session(saved) and _pending_card() == null and _controller._isolated_job_opt_in.is_empty(), "History cannot restore Run or opt-in authority")
	_send("Follow up without reattaching the recording.")
	_check(_schema().is_empty() and not JSON.stringify(_client.requests.back()).contains(call_id) \
		and not JSON.stringify(_client.requests.back()).contains("literal markup"), "later request cannot replay the settled proposal or code")
	_finish_turn()


func _check_card(card: ReviewCard, runtime: Dictionary) -> void:
	var details: String = card._details.text
	for value in [RUNTIME, "Runner version: 1", runtime["sha256"], _source, "24 bytes", Job.INPUT_PATH,
		JSON.stringify(ARGUMENTS), PROGRAM.sha256_text(), Job.WORK_DIRECTORY, Job.OUTPUT_PATH, "json, up to 64 KiB",
		"Network: off", "10 s", "100 ms per 100 ms (burst: 0 ms)", "256 MiB (swap: 0 MiB)", "Tasks: 8",
		"32 MiB / 128 inodes", "1024 KiB total, 48 KiB retained", "Cleanup target: 2 s", "Concurrent jobs: 1",
		"Approved attempts per turn: 2", MODEL, BASE_URL + "/chat/completions"]:
		_check(details.contains(value), "the exact review displays " + value)
	var approval: String = card._approval_id
	var font_size: int = card._details.get_theme_font_size("font_size")
	for node: Control in [card._details, card._program, card._run, card._cancel]:
		node.add_theme_font_size_override("font_size", font_size * 2)
	for locale in ["es", "ja", "ko", "zh_CN"]:
		_check(Localization.select_language(locale), "switch to " + locale + " while Run is pending")
		for frame in 4:
			await process_frame
		_check(card._run.atr(card._run.text) != "Run once" and card._details.text != details \
			and card._details.text.contains(runtime["sha256"]) and card._program.text == PROGRAM \
			and card._approval_id == approval and not card._program.editable and not card._details.editable,
			"locale refresh changes labels while preserving raw evidence and the decision: " + locale)
		var right := card.get_global_rect().end.x + 1.0
		_check(is_equal_approx(_view.size.x, UiMetrics.scaled(300)) and right <= _view.get_global_rect().end.x + 2.0 \
			and card._run.get_global_rect().end.x <= right and card._cancel.get_global_rect().end.x <= right,
			"localized review and actions stay inside the 300-unit dock with larger fonts: " + locale)
	Localization.select_language("en")


func _check_dispatch(start: Dictionary, input_id: String, revision: String, runtime: Dictionary, turn: int) -> void:
	var accepted: Dictionary = start["job"]
	_check(start["runner"] == runtime and start["turn_id"] == turn and start["input_revision"] == revision \
		and start["input_path"] == Job.INPUT_PATH and start["working_directory"] == Job.WORK_DIRECTORY \
		and start["output_path"] == Job.OUTPUT_PATH and start["limits"] == Job.LIMITS and not start.has("local_path"),
		"the handoff uses the reviewed runner, turn, frozen revision, virtual paths and immutable limits")
	_check(accepted["program"] == REVISED_PROGRAM and accepted["program_sha256"] == REVISED_PROGRAM.sha256_text() \
		and accepted["runtime_id"] == RUNTIME and accepted["input_id"] == input_id and accepted["arguments"] == ARGUMENTS,
		"the exact approved revision crosses the boundary, including its literal arguments and original Unicode")


func _record_review_evidence(_turn_id: int, review: Dictionary) -> void:
	_private_values.append_array([review["approval_id"], review["input_revision"], review["runner"]["sha256"], review["job"]["program_sha256"]])


func _excludes_review_evidence(request: Dictionary) -> bool:
	var body := JSON.stringify(request)
	for value in _private_values:
		if body.contains(value):
			return false
	return true


func _unavailable_routes() -> void:
	var total := _controller.starts.size()
	_check(_controller.set_mode(Controller.AgentMode.PLAN) and not _controller.set_isolated_job_review_enabled(true), "Plan cannot opt in")
	_send("Plan the recording workflow.")
	_check_denied("plan")
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "return to Work")
	var profile := Config.get_active_provider_config()
	_check(Config.set_agent_enabled("local_openai", profile, false) \
		and not _controller.set_isolated_job_review_enabled(true), "Chat-only cannot opt in")
	_send("Chat-only route.")
	_check_denied("chat-only")
	_check(Config.set_agent_enabled("local_openai", profile, true), "restore the synthetic Agent")

	var account := FixtureAccount.new()
	root.add_child(account)
	account.models = [{"id": "ga4-managed-test", "context_window": 65536, "max_output_tokens": 4096,
		"availability": "available", "allowed": true, "tools": true, "agent_ready": true,
		"capability_version": "fixture-v1", "verified_capability": "fixture-v1",
		"text_attachments": true, "configured_commands": true,
		"context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3}}]
	_settings.set_setting("orca/providers/orca_cloud/model", "ga4-managed-test")
	_settings.set_setting(Config.SETTING_PROVIDER, "orca_cloud")
	_controller.account_service = account
	var managed: Dictionary = _controller._capture_provider_config()
	_check(_controller._profile_allows_tools(managed) and not _controller.set_isolated_job_review_enabled(true),
		"even a managed Agent with attachment and command capability cannot opt in")
	_send("Synthetic managed Agent.")
	_check_denied("cloud")
	_controller.account_service = _view.account_service
	_settings.set_setting(Config.SETTING_PROVIDER, "local_openai")
	account.queue_free()

	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	saved["resumable"] = false
	_check(_view._restore_session(saved) and not _controller.set_isolated_job_review_enabled(true) \
		and not _controller.set_isolated_documentation_enabled(true), "view-only History cannot opt in")
	_view.prompt_input.text = "Try to run from restored History."
	_view._on_send_button_pressed()
	_check(not _controller.is_busy() and _pending_card() == null and _controller.starts.size() == total,
		"out-of-mode requests and view-only History cannot open Run or cross the boundary")
	_view._start_new_session()


func _check_denied(id: String) -> void:
	_check(_controller.is_busy() and _schema().is_empty(), id + " route receives no isolated job schema")
	_reply([_call(id, TOOL, _arguments("orca_ref_" + "a".repeat(32)))])
	_check(_result(id) == Job.MESSAGES["unavailable"] and _pending_card() == null,
		id + " rejects an injected singleton even though it was not advertised")
	_check_resource_denials(id)
	_finish_turn()


func _check_resource_denials(label: String) -> void:
	var tools: Array = _client.requests.back().get("tools", [])
	for name in [Job.Resources.PREPARE, Job.Resources.DOCUMENTATION]:
		_check(not tools.any(func(tool): return tool["function"]["name"] == name), label + " has no " + name + " schema")
		var id := label + "-" + str(name)
		_reply([_call(id, name, {"url": "http://127.0.0.1:12345/private", "approved": true})])
		_check(_result(id).contains("unavailable") and _pending_card() == null,
			label + " rejects forged review authority for " + name)


func _artifact_review() -> void:
	var bytes := PREVIEW_PNG.hex_decode()
	var digest := Tools._disk_bytes_hash(bytes)
	var original := {"status": "completed", "started": true, "seen": 0, "log_tail": "", "exit_code": 0,
		"summary": {"kind": "layers", "layers": 2, "source_width": 2, "source_height": 2},
		"preview_png": Marshalls.raw_to_base64(bytes), "preview_sha256": digest}
	_controller.artifact_report = original
	_check(_controller.set_project_auto_apply_enabled(true), "enable independent Project Auto apply for the artifact test")
	var input_id := await _begin_work()
	var job_id := await _capture_artifact("fresh-preview", input_id)
	_check(not job_id.is_empty(), "a validated PNG report becomes a live isolated job artifact")
	var fields := {"job_id": job_id, "destination": ARTIFACT_TARGET}
	var direct: Dictionary = await _controller._execute_tool_call(_call("direct-artifact", ARTIFACT_IMPORT, fields),
		_controller._active_turn_id, Controller.AgentMode.BUILD)
	_check(not direct["execution"]["success"] and _controller._pending_change_id.is_empty(), "direct call cannot open artifact import")
	_reply([_call("forged-artifact", ARTIFACT_IMPORT, fields.merged({"approved": true, "bytes": original["preview_png"]}))])
	_check(_controller._pending_change_id.is_empty(), "a model cannot supply its own approval or artifact bytes")
	_reply([_call("fresh-artifact", ARTIFACT_IMPORT, fields)])
	var card = _view._change_cards.get(_controller._pending_change_id)
	if _check(card is FileCard and card._apply.visible, "a fresh validated artifact opens exact-byte review for one new destination"):
		_check(card._paths.text.contains(ARTIFACT_TARGET) and card._paths.text.contains(digest),
			"the review identifies the exact destination and source bytes")
		_check(_controller.project_auto_apply_enabled() and not FileAccess.file_exists(ARTIFACT_TARGET),
			"Auto apply cannot bypass the explicit artifact review")
		var approval := _controller._pending_change_id
		for label: Control in [card._paths, card._note, card._apply, card._reject]:
			label.add_theme_font_size_override("font_size", label.get_theme_font_size("font_size") * 2)
		for locale in ["es", "ja", "ko", "zh_CN"]:
			Localization.select_language(locale)
			for frame in 4: await process_frame
			_check(card._title.atr(card._title.text) != card._title.text and card._paths.text.contains(digest) \
				and _controller._pending_change_id == approval and card._apply.visible \
				and card.get_global_rect().end.x <= _view.get_global_rect().end.x + 2,
				"localized import review preserves exact bytes and fits the narrow dock")
		Localization.select_language("en")
		card._reject.pressed.emit()
		_check(_result("fresh-artifact").contains("rejected"), "Reject returns one matched result")
	_finish_turn()
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	var history := JSON.stringify(saved)
	_check(not history.contains(digest) and not history.contains(original["preview_png"]) and not history.contains("orca_job_"),
		"History saves no publication evidence or authority")
	_check(_view._restore_session(saved) and _controller._turn_job_results.is_empty(), "History cannot restore an artifact")
	_check(_controller.set_project_auto_apply_enabled(true) and _controller._isolated_job_opt_in.is_empty(), "History plus Auto apply alone gains no artifact authority")
	_send("Can the earlier generated preview be imported?")
	_reply([_call("historical-artifact", ARTIFACT_IMPORT, fields)])
	_check(_controller._pending_change_id.is_empty(), "the restored job ID opens no review")
	_finish_turn()

	input_id = await _begin_work()
	job_id = await _capture_artifact("expiring-preview", input_id)
	_reply([_call("invalid-name", "echo_" + job_id, {})])
	_check(_result("invalid-name").contains("invalid tool name"), "invalid name gets a matched result during the active turn")
	_view._reference_snapshots.forget([_view._active_file_references[_source]["selection"]])
	_reply([_call("expired-artifact", ARTIFACT_IMPORT, {"job_id": job_id, "destination": ARTIFACT_TARGET})])
	_check(_controller._pending_change_id.is_empty(), "an expired revision opens no review")
	_finish_turn()
	_check(not JSON.stringify(_view.session_store.load_session(_view._session["id"])).contains(job_id),
		"the retired ID is not saved as an activity name")
	_send("Continue with no attachment.")
	_check(not JSON.stringify(_client.requests.back()).contains(job_id), "the invalid function name and result retire together")
	_finish_turn()

	input_id = await _begin_work()
	_controller.after_dispatch = func(): _controller.file_reference_snapshots_lost(0)
	job_id = await _capture_artifact("late-preview", input_id)
	_check(job_id.is_empty() and _result("late-preview").contains("output was discarded") \
		and _controller._turn_job_results.is_empty(), "late reply after input retirement does not recreate a handle")
	_controller.after_dispatch = Callable()
	_finish_turn()

	_controller.artifact_report = original.merged({"preview_png": Marshalls.raw_to_base64(REPLACEMENT_PNG.hex_decode())}, true)
	input_id = await _begin_work()
	job_id = await _capture_artifact("replaced-preview", input_id)
	_reply([_call("replaced-artifact", ARTIFACT_IMPORT, {"job_id": job_id, "destination": ARTIFACT_TARGET})])
	_check(_controller._pending_change_id.is_empty(), "replaced bytes without their approved revision open no review")
	_finish_turn()
	_check(not FileAccess.file_exists(ARTIFACT_TARGET) and not FileAccess.file_exists(ARTIFACT_TARGET + ".import"),
		"rejected, replaced, expired, forged, Auto apply and History attempts write nothing")
	_controller.artifact_report = {}
	_controller.set_isolated_job_review_enabled(false)
	_controller.set_auto_apply_enabled(false)


func _capture_artifact(id: String, input_id: String) -> String:
	_reply([_call(id, TOOL, _arguments(input_id).merged({"output_kind": "png"}, true))])
	var card := _pending_card()
	if is_instance_valid(card):
		card._run.pressed.emit()
		await _wait(func(): return not _result(id).is_empty(), "the preview Run settles")
	var receipt: Variant = JSON.parse_string(_result(id)) if _result(id).begins_with("{") else null
	return str(receipt.get("job_id", "")) if receipt is Dictionary else ""


func _unload_review() -> void:
	var input_id := await _begin_work()
	var card := _propose("unload", input_id)
	if is_instance_valid(card):
		card._run.pressed.emit()
	var total := _controller.starts.size()
	var starts := _controller.starts
	_view.queue_free()
	await process_frame
	_check(starts.size() == total, "unload between Run and dispatch starts zero jobs")


func _lost_probe() -> void:
	var controller := Controller.new()
	var broker := LostProbe.new()
	add_child(controller)
	add_child(broker)
	controller.set_mode(Controller.AgentMode.BUILD)
	var requested := func(): return true
	broker.bytes_pending = 1
	var enabled := await controller.check_and_enable_isolated_runtime(broker, requested)
	_check(not enabled and not controller.isolated_runtime_needs_restart() and broker.runtime_issue() == "self_test",
		"failure before complete probe dispatch does not imply cleanup uncertainty")
	broker.bytes_pending = 0
	broker.reenter = controller.check_and_enable_isolated_runtime.bind(broker, requested)
	enabled = await controller.check_and_enable_isolated_runtime(broker, requested)
	_check(not enabled and not broker.reentered and broker.runtime_issue() == "cleanup" \
		and controller.isolated_runtime_needs_restart() and not controller.can_check_isolated_runtime(),
		"probe reply loss after dispatch blocks another check in this controller")
	controller.free()
	broker.free()


func _begin_work(opt_in: bool = true) -> String:
	if opt_in:
		_check(_controller.set_isolated_job_review_enabled(true), "explicit local Work review opt-in")
	_view.image_button.pressed.emit()
	if not _check(is_instance_valid(_view._image_picker), "open real paperclip for synthetic recording"):
		return ""
	_view._image_picker.files_selected.emit(PackedStringArray([_source]))
	await _wait(func(): return _view._draft_file_references.has(_source), "picker observes the 24-byte recording")
	if not _view._draft_file_references.has(_source):
		return ""
	var chip: Button = _view._script_reference_tray._grid.get_child(0).get_child(0)
	chip.pressed.emit()
	if not _check(is_instance_valid(_view._reference_freeze_dialog) and _view._reference_freeze_dialog.visible, "explicit Work Freeze"):
		return ""
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	await _wait(func(): return not _view._reference_copying, "the private snapshot settles")
	_check(_view._draft_file_references[_source].get("state") == "ready", "Freeze holds the exact revision")
	_send("Review an isolated summary of this recording.")
	if not _check(_controller.is_busy(), "admit the Work turn"):
		return ""
	_reply([_call("inventory", "list_file_references", {})])
	var listing: Variant = JSON.parse_string(_result("inventory"))
	if not _check(listing is Dictionary and listing.get("entries", []).size() == 1, "list the selected revision"):
		return ""
	var schema := _schema()
	if opt_in:
		var properties: Dictionary = schema.get("properties", {})
		_check(schema.get("additionalProperties", true) == false and properties.get("runtime_id", {}).get("enum") == [RUNTIME] \
			and "json" in properties.get("output_kind", {}).get("enum", []), "Work exposes only the pinned proposal schema")
	else:
		_check(schema.is_empty(), "frozen input alone does not expose the proposal schema")
	return listing["entries"][0]["id"]


func _propose(id: String, input_id: String, program: String = PROGRAM) -> ReviewCard:
	_reply([_call(id, TOOL, _arguments(input_id, program))])
	var card := _pending_card()
	_check(is_instance_valid(card), "Work singleton proposal opens a dedicated Run review: " + id)
	return card


func _pending_card() -> ReviewCard:
	for item in _view._tool_cards.values():
		if is_instance_valid(item) and item is ReviewCard and not item._approval_id.is_empty():
			return item
	return null


func _starts() -> int:
	return _controller.starts.size()


func _arguments(input_id: String, program: String = PROGRAM) -> Dictionary:
	return {"runtime_id": RUNTIME, "program": program, "arguments": ARGUMENTS, "input_id": input_id, "output_kind": "json"}


func _send(text: String) -> void:
	_view.prompt_input.text = text
	_view._on_send_button_pressed()


func _reply(calls: Array) -> void:
	_client.answer({"tool_calls": calls})


func _call(id: String, tool: String, arguments: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": tool, "arguments": JSON.stringify(arguments)}}


func _result(id: String) -> String:
	if not _client.requests.is_empty():
		var messages: Array = _client.requests.back()["messages"]
		for index in range(messages.size() - 1, -1, -1):
			var message: Dictionary = messages[index]
			if message.get("role") == "tool" and message.get("tool_call_id") == id:
				return message["content"]
	return ""


func _matching_group(id: String) -> bool:
	var messages: Array = _client.requests.back()["messages"]
	var calls: Array = messages[-2].get("tool_calls", [])
	return calls.size() == 1 and calls[0]["id"] == id and messages[-1].get("role") == "tool" and messages[-1].get("tool_call_id") == id


func _schema() -> Dictionary:
	for tool: Dictionary in _client.requests.back().get("tools", []):
		if tool.get("function", {}).get("name") == TOOL:
			return tool["function"]["parameters"]
	return {}


func _finish_turn() -> void:
	if _controller.is_busy():
		_client.answer({"content": "Finished the synthetic review."})
	_check(not _controller.is_busy(), "settle the capture turn")


func _wait(check: Callable, message: String) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while not check.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(check.call(), message)


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures.append(message)
	return condition
