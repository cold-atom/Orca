@tool
extends "res://tests/editor_test_case.gd"

const ChatScene = preload("res://addons/orca/scenes/chat_window.tscn")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Client = preload("res://addons/orca/scripts/api_client.gd")
const Snapshots = preload("res://addons/orca/scripts/file_reference_snapshots.gd")
const Card = preload("res://addons/orca/scripts/isolated_job_review_card.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const Metadata = preload("res://addons/orca/scripts/model_metadata.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Job = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const ResourceReview = Job.Resources
const MODEL := "isolated-workflow-fixture"
const RUNTIME := "busybox-sh-fixture"
const RECORDING := "4f52434103000c0000000400110000000900150000000300"
const SUMMARY := '{"count":3,"frame":17,"max_value":9}'


class WorkflowSnapshots extends Snapshots:
	var retire_at_gate := false
	var alter_library := false
	var reports: Array[Dictionary] = []
	var resource_transfers := 0
	var _allowed: Callable
	var _run_progress: Callable
	var _run_token := ""
	var _stop_sent := false

	func _launch(code: String) -> Dictionary:
		var fixture := ProjectSettings.globalize_path("res://tests/fixtures/isolated_workflow_broker.py")
		return OS.execute_with_pipe(PYTHON, ["-I", "-S", "-B", "-u", fixture, str(OS.get_process_id()), code], false)

	func run_job(launch: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
		_allowed = authorized
		_run_progress = progress
		_run_token = launch["input_revision"]
		_stop_sent = false
		var proposal: Dictionary = launch["job"]
		var request := {"op": "workflow_run", "revision": _run_token, "program": proposal["program"],
			"program_sha256": proposal["program_sha256"], "arguments": proposal["arguments"],
			"runner": launch["runner"]["sha256"], "output_kind": proposal["output_kind"]}
		if launch.has("dependency"):
			var library: String = launch["dependency"]["library"]
			request["library"] = ("B" if library.begins_with("A") else "A") + library.substr(1) if alter_library else library
		var status := await _exchange(request, 18000, _advance)
		_allowed = Callable()
		_run_progress = Callable()
		var report: Variant = JSON.parse_string(status) if status.begins_with("{") else null
		if not report is Dictionary:
			report = {"status": "unconfirmed"}
		reports.append(report)
		return report

	func transfer_resource(name: String, record: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
		_allowed = authorized
		_run_progress = progress
		_stop_sent = false
		resource_transfers += 1
		var kind := "dependency" if name == ResourceReview.PREPARE else "documentation"
		var status := await _exchange({"op": "workflow_resource", "kind": kind, "url": record["url"]}, 7000, _advance_resource)
		_allowed = Callable()
		_run_progress = Callable()
		var report: Variant = JSON.parse_string(status) if status.begins_with("{") else null
		return report if report is Dictionary else {"status": "invalid_response"}

	func _advance_resource(stage: int) -> void:
		if _run_progress.is_valid():
			_run_progress.call(stage)
		if not _stop_sent and _allowed.is_valid() and _allowed.call():
			_queue({"op": "resource_continue", "serial": _active})
		else:
			_stop_operation()

	func _advance(stage: int) -> void:
		if stage == 1:
			if _allowed.is_valid() and _allowed.call():
				_queue({"op": "workflow_commit", "serial": _active})
				if retire_at_gate:
					# Both commands reach the broker in order. The editor's
					# final check passed, but this revision is retired
					# before the supervisor is permitted to release.
					_queue({"op": "drop", "serial": 0, "tokens": [_run_token]})
			else:
				_stop_operation()
		if _run_progress.is_valid():
			_run_progress.call(stage)

	func _stop_operation() -> void:
		if not _stop_sent:
			_stop_sent = true
			var command := "workflow_stop" if _operation == "workflow_run" else "resource_stop"
			_queue({"op": command, "serial": _active})

	func _process(delta: float) -> void:
		if _active != 0 and _operation in ["workflow_run", "workflow_resource"] and _status.is_empty() \
				and (not _allowed.is_valid() or not _allowed.call()):
			_stop_operation()
		super._process(delta)

	func forget(tokens: Array) -> void:
		super.forget(tokens)
		if _active != 0 and _operation in ["workflow_run", "workflow_resource"]:
			_flush_drops()


class WorkflowController extends Controller:
	var proof: Dictionary = JSON.parse_string(OS.get_environment("ORCA_ISOLATED_WORKFLOW"))
	var resource_broker: WorkflowSnapshots
	var dependency_source := ""
	var documentation_source := ""
	var requires_version := ""
	func _isolated_job_runner_binding() -> Dictionary:
		var profile := _capture_provider_config()
		if profile.get("provider") != "local_openai" or profile.get("model") != MODEL \
				or profile.get("base_url") != OS.get_environment("ORCA_ISOLATED_PEER"):
			return {}
		return {"runtime_id": RUNTIME, "version": "1", "sha256": proof["runner"]}

	func _isolated_job_tools() -> Array:
		return proof["tools"]

	func _isolated_job_tool_versions() -> Dictionary:
		return proof["versions"]

	func _isolated_job_tool_alternatives() -> Dictionary:
		return {"recording-summary": "awk"}

	func _isolated_job_preview_supported() -> bool:
		return proof.get("previews", false)

	func _isolated_resource_catalog() -> Dictionary:
		var catalog: Dictionary = proof.get("resources", {}).duplicate(true)
		if not dependency_source.is_empty():
			catalog[ResourceReview.PREPARE]["url"] = dependency_source
		if not documentation_source.is_empty():
			catalog[ResourceReview.DOCUMENTATION]["url"] = documentation_source
		if not requires_version.is_empty():
			catalog[ResourceReview.PREPARE]["requires_version"] = requires_version
		return catalog

	func _dispatch_isolated_resource(name: String, record: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
		return await resource_broker.transfer_resource(name, record, authorized, progress)

	func _dispatch_isolated_job(job: Dictionary, authorized: Callable, progress: Callable) -> Dictionary:
		var snapshots: WorkflowSnapshots = job["input_broker"]
		return await snapshots.run_job(job, authorized, progress)


class WorkflowChat extends "res://addons/orca/scripts/chat_window.gd":
	func _new_agent_controller() -> Controller: return WorkflowController.new()
	func _new_reference_snapshots() -> Snapshots: return WorkflowSnapshots.new()
	func _refresh_model_metadata() -> void: pass


class WorkflowClient extends Client:
	var revoke_before_post := Callable()
	func _perform_request(id: int, endpoint: Dictionary, headers: PackedStringArray, body: Dictionary, retry: bool, remaining: int) -> void:
		if revoke_before_post.is_valid() and body["messages"].any(func(row):
			return row.get("role") == "tool" and str(row.get("content", "")).contains('"excerpt"')):
			revoke_before_post.call()
			revoke_before_post = Callable()
		await super._perform_request(id, endpoint, headers, body, retry, remaining)


var _failures := PackedStringArray()
var _view: WorkflowChat
var _controller: WorkflowController
var _snapshots: WorkflowSnapshots
var _client: WorkflowClient
var _case := ""
var _runs := 0
var _shares := 0
var _releases := 0
var _stop_card_settled := false
var _resource_reviews := 0
var _source := ProjectSettings.globalize_path("user://events.orcarec")
var _approvals := {}


func _ready() -> void:
	call_deferred("_exercise")


func _open_view(client: WorkflowClient = null) -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await process_frame
	var endpoint := OS.get_environment("ORCA_ISOLATED_PEER")
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "local_openai")
	settings.set_setting("orca/providers/local_openai/base_url", endpoint)
	settings.set_setting("orca/providers/local_openai/model", MODEL)
	var profile := Config.get_active_provider_config()
	var binding := Probe.create_binding(profile)
	_check(binding.get("success", false) and Config.record_agent_probe_pass(binding.get("binding", {})) \
		and Config.set_agent_enabled("local_openai", profile, true), "exact isolated loopback profile")
	Metadata.set_endpoint_context("local_openai", endpoint, MODEL, 65536)
	var view := ChatScene.instantiate()
	view.set_script(WorkflowChat)
	_view = view
	root.add_child(_view)
	_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_view.size = Vector2(300, 700)
	_controller = _view.agent_controller
	_snapshots = _view._reference_snapshots
	_controller.resource_broker = _snapshots
	_client = WorkflowClient.new() if client == null else client
	_controller.set_api_client_for_testing(_client)
	_controller.isolated_job_review_requested.connect(_run_review)
	_controller.isolated_job_share_requested.connect(_share_review)
	_controller.isolated_resource_review_requested.connect(_resource_review)
	_controller.isolated_job_progress.connect(_progress)
	_controller.tool_execution_completed.connect(_inspect_local_preview)
	await process_frame


func _exercise() -> void:
	_write_recording(RECORDING.hex_decode())
	var project_hash := FileAccess.get_sha256("res://project.godot")
	await _open_view()
	_check(_controller.set_mode(Controller.AgentMode.PLAN), "enter Plan")
	await _send_case("plan", false)
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "enter Work")
	await _send_case("compose")
	_check(_runs == 2 and _shares == 1 and _releases == 2, "two fresh Runs and one exact Share complete compose")
	_check(_snapshots.reports.size() == 2 and _snapshots.reports[0].get("exit_code") == 7 \
		and JSON.stringify(_snapshots.reports[1].get("summary", {})).contains("max_value"), "real failure and revised summary settled")
	_check(_view._turn_isolated_cards.is_empty(), "turn retirement removes local output previews")
	await _send_case("follow-up", false)
	await _send_case("race")
	_check(_releases == 2 and _snapshots.reports.back().get("reason") == "stale" \
		and _snapshots.reports.back().get("started") == false, "actual broker retirement starts zero guests")
	await _send_case("decline-run")
	_check(_releases == 2, "declined Run starts zero guests")
	await _send_case("mixed")
	_check(_releases == 2 and not FileAccess.file_exists("res://unexpected.gd"), "mixed response executes neither call")
	await _send_case("decline-share")
	await _send_case("late-share")
	_check(_client.revoke_before_post.is_null(), "the Share transport guard was exercised after dispatch")
	await _send_case("invalid-artifact")
	_check(_snapshots.reports.back().get("reason") == "artifact" and not _snapshots.reports.back().has("summary"), "symlink output withheld")
	await _send_case("timeout")
	_check(_snapshots.reports.back().get("reason") == "wall" and not _snapshots.reports.back().has("summary"), "wall deadline returns partial status only")
	await _send_case("stop")
	_check(_stop_card_settled, "the released Stop job settled its review card")
	_check(_snapshots.reports.back().get("status") == "cancelled" and _snapshots.reports.back().get("seen", 0) > 0,
		"Stop during real output cancels the owned job")
	await _send_case("network")
	var before_resume := _releases
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved_text := FileAccess.get_file_as_string(_view.session_store._session_path(saved.get("id", "")))
	_check(not saved_text.contains("orca_job_") and not saved_text.contains("GA4_PRIVATE_") \
		and not saved_text.contains("max_value") and not saved_text.contains(_source), "History holds no Run, log, excerpt or input path")
	_check(_view._restore_session(saved) and _view._session_resumable and _controller._isolated_job_opt_in.is_empty(),
		"saved interrupted turn can resume without execution authority")
	_case = "resume"
	_view._on_resume_remaining_work()
	_check(_controller.is_busy(), "Resume submits a new ordinary request")
	await _wait(func(): return not _controller.is_busy(), 6000, "Resume settles without replay")
	_check(_releases == before_resume and _controller._turn_job_results.is_empty(), "no restore, Resume, or network replay")
	_check(_runs == 10 and _shares == 3 and _releases == 8, "the full matrix grants only the expected reviews and guest releases")
	await _exercise_resources()
	_check(FileAccess.get_file_as_bytes(_source) == RECORDING.hex_decode() and FileAccess.get_sha256("res://project.godot") == project_hash,
		"input and project bytes stayed unchanged")
	_view.queue_free()
	await process_frame
	for failure in _failures:
		printerr("isolated_workflow_editor_test: ", failure)
	if _failures.is_empty():
		print("isolated_workflow_editor_test: PASS")
	quit(int(not _failures.is_empty()))


func _send_case(name: String, frozen: bool = true) -> void:
	_case = name
	var catalog: Dictionary = _controller.proof["resources"]
	_controller.dependency_source = _controller.proof["offline_url"] if name == "prepare-offline" else ""
	_controller.requires_version = "99.0.0" if name == "prepare-incompatible" else ""
	_controller.documentation_source = ""
	if name == "docs-blocked":
		_controller.documentation_source = _controller.proof["unapproved_docs_url"]
	elif name == "docs-deny-local":
		_controller.documentation_source = catalog[ResourceReview.PREPARE]["url"]
	var docs_case := name.begins_with("docs-")
	if frozen or docs_case:
		_check(_controller.set_isolated_job_review_enabled(true), "enable independent permission for " + name)
	_controller.set_isolated_documentation_enabled(false)
	if name == "prepare-flow" or docs_case and name != "docs-disabled":
		_check(_controller.set_isolated_documentation_enabled(true) == (name != "docs-deny-local"),
			"enable only a separate bounded documentation policy for " + name)
	if frozen:
		await _freeze()
	var replaced := "X".repeat(24).to_utf8_buffer()
	if name == "compose":
		_write_recording(replaced)
	_view.prompt_input.text = "workflow: " + name
	_view._on_send_button_pressed()
	_check(_controller.is_busy(), "start offline case: " + name)
	if name == "prepare-cancel":
		await _wait(func(): return FileAccess.file_exists(_controller.proof["cancel_marker"]), 4000, "the peer saw the owned GET")
		_view.send_button.pressed.emit()
	await _wait(func(): return not _controller.is_busy(), 18000, "settle offline case: " + name)
	if name == "compose":
		_check(FileAccess.get_file_as_bytes(_source) == replaced, "processing did not touch the replaced source")
		_write_recording(RECORDING.hex_decode())


func _exercise_resources() -> void:
	var previous_releases := _releases
	var previous_runs := _runs
	var previous_shares := _shares
	await _send_case("prepare-flow")
	_check(_resource_reviews == 2 and _runs == previous_runs + 1 and _shares == previous_shares + 1 \
		and _releases == previous_releases + 1, "lookup, acquisition, Run and Share made separate decisions")
	_check(_controller._turn_dependency.is_empty() and _controller._turn_resource_status.is_empty(),
		"the installed bytes and review states expired with the turn")
	for outcome in ["decline", "offline"]:
		await _send_case("prepare-" + outcome)
		_check(_view.prompt_input.text == "workflow: draft-after-" + outcome, "the next draft survived " + outcome)
		_controller.set_isolated_job_review_enabled(false)
		_case = "draft-after-" + outcome
		_view._on_send_button_pressed()
		await _wait(func(): return not _controller.is_busy(), 6000, "the existing draft sends without replay after " + outcome)
	_check(_releases == previous_releases + 3, "decline and actual offline refusal used only the approved alternative")
	for name in ["prepare-tamper", "prepare-stale", "prepare-cancel", "prepare-commit-revoke", "prepare-mount-tamper",
			"prepare-incompatible", "support-mixed"]:
		await _send_case(name)
	for name in ["docs-disabled", "docs-deny-local", "docs-blocked", "docs-decline", "docs-redirect", "docs-oversize",
			"docs-timeout", "docs-guard"]:
		await _send_case(name, false)
	_check(_client.revoke_before_post.is_null(), "documentation revocation happened at the provider POST boundary")
	_check(_releases == previous_releases + 3 and _runs == previous_runs + 4 and _resource_reviews == 15 \
		and _snapshots.resource_transfers == 12, "forged, conflicting, stale or failed actions did not create extra side effects")
	var saved: Dictionary = _view.session_store.load_session(_view._session["id"])
	var saved_text := FileAccess.get_file_as_string(_view.session_store._session_path(saved.get("id", "")))
	var record: Dictionary = _controller.proof["resources"][ResourceReview.PREPARE]
	for private_value in [record["url"], record["sha256"], record["archive_sha256"], "/fixture/recording-summary.awk",
			"GA5_DOC_TEXT", "topic=recording-summary", "orca_job_", _source]:
		_check(not saved_text.contains(private_value), "resource bytes and review identity are absent from saved History")
	_check(_view._restore_session(saved) and _controller._isolated_document_opt_in.is_empty() \
		and _controller._turn_dependency.is_empty(), "restoration cannot reuse a dependency or documentation opt-in")


func _write_recording(bytes: PackedByteArray) -> void:
	var file := FileAccess.open(_source, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func _freeze() -> void:
	_view.image_button.pressed.emit()
	if not _check(is_instance_valid(_view._image_picker), "open paperclip"):
		return
	_view._image_picker.files_selected.emit(PackedStringArray([_source]))
	await _wait(func(): return _view._draft_file_references.has(_source), 4000, "observe the synthetic recording")
	if not _view._draft_file_references.has(_source):
		return
	var chip: Button = _view._script_reference_tray._grid.get_child(0).get_child(0)
	chip.pressed.emit()
	if not _check(is_instance_valid(_view._reference_freeze_dialog) and _view._reference_freeze_dialog.visible, "review Freeze"):
		return
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	await _wait(func(): return not _view._reference_copying, 4000, "freeze completes")
	_check(_view._draft_file_references[_source].get("state") == "ready", "the broker holds a ready revision")


func _run_review(_turn_id: int, review: Dictionary) -> void:
	_runs += 1
	var card: Card = _view._tool_cards.get(review["activity_id"])
	if not _check(is_instance_valid(card), "dedicated Work Run review"):
		return
	_check(card._program.text == review["job"]["program"] and card._details.text.contains(Job.PROGRAM_PATH), "exact script and virtual mount shown")
	_check(not _approvals.has(review["approval_id"]), "Run decision is fresh")
	_approvals[review["approval_id"]] = true
	_snapshots.retire_at_gate = _case == "race"
	_snapshots.alter_library = _case == "prepare-mount-tamper"
	if _case in ["prepare-flow", "prepare-mount-tamper"]:
		var dependency: Dictionary = review.get("dependency", {})
		_check(dependency.get("mount") == "/fixture/recording-summary.awk" and card._details.text.contains(dependency.get("sha256", "INVALID")),
			"Run review pins the read-only library separately from its acquisition")
	if _case == "decline-run":
		card._cancel.pressed.emit()
	else:
		card._run.pressed.emit()


func _share_review(_turn_id: int, review: Dictionary) -> void:
	_shares += 1
	var card: Card = _view._tool_cards.get(review["activity_id"])
	if not _check(is_instance_valid(card), "separate Share review"):
		return
	_check(card._program.text == SUMMARY and card._details.text.contains(OS.get_environment("ORCA_ISOLATED_PEER") + "/chat/completions")
		and card._run.text == "Share for this turn" and not _approvals.has(review["approval_id"]), "exact excerpt, recipient and new decision")
	if _case == "compose":
		_check(Localization.select_language("es") and card._run.atr(card._run.text) == "Compartir en este turno" \
			and card._program.text == SUMMARY and card._approval_id == review["approval_id"], "localized Share preserves exact evidence and approval")
		Localization.select_language("en")
	_approvals[review["approval_id"]] = true
	if _case == "decline-share":
		card._cancel.pressed.emit()
	else:
		if _case == "late-share":
			_client.revoke_before_post = func(): _snapshots.forget([_view._active_file_references[_source]["selection"]])
		card._run.pressed.emit()
		card._run.pressed.emit()


func _resource_review(turn_id: int, review: Dictionary) -> void:
	_resource_reviews += 1
	var card: Card = _view._tool_cards.get(review["activity_id"])
	if not _check(is_instance_valid(card), "dedicated exact resource review"):
		return
	_check(not _approvals.has(review["approval_id"]), "each resource requires a fresh decision")
	_approvals[review["approval_id"]] = true
	var record: Dictionary = review["resource"]
	_check(card._details.text.contains(record["url"]), "the reviewed destination is exact")
	if review["kind"] == ResourceReview.PREPARE:
		_check(card._run.text == "Prepare once" and card._details.text.contains(record["archive_sha256"]) \
			and card._details.text.contains(record["sha256"]) and card._details.text.contains(record["mount"]) \
			and card._details.text.contains("MIT") and card._details.text.contains(record["version"]) \
			and card._details.text.contains(str(int(record["archive_bytes"]))) \
			and card._details.text.contains("Stop or turn completion"), "acquisition review shows pins, size, license and lifetime")
	else:
		_check(card._run.text == "Look up once" and card._details.text.contains("topic=recording-summary") \
			and card._details.text.contains(OS.get_environment("ORCA_ISOLATED_PEER") + "/chat/completions"),
			"lookup review discloses exact query, network destination, and model recipient")
	if _case == "prepare-flow":
		var details := card._details.text
		var caption := card._run.text
		var font_size := card._details.get_theme_font_size("font_size")
		for node: Control in [card._details, card._run, card._cancel]:
			node.add_theme_font_size_override("font_size", font_size * 2)
		for locale in ["es", "ja", "ko", "zh_CN"]:
			_check(Localization.select_language(locale), "refresh the pending resource review in " + locale)
			for frame in 4:
				await process_frame
			var right := card.get_global_rect().end.x + 1.0
			_check(card._run.atr(caption) != caption and card._details.text != details \
				and card._details.text.contains(record["url"]) and card._approval_id == review["approval_id"] \
				and right <= _view.get_global_rect().end.x + 2.0 and card._run.get_global_rect().end.x <= right \
				and card._cancel.get_global_rect().end.x <= right, "the localized resource review preserves exact data in the narrow dock")
		Localization.select_language("en")
	if _case == "prepare-decline":
		_view.prompt_input.text = "workflow: draft-after-decline"
	elif _case == "prepare-offline":
		_view.prompt_input.text = "workflow: draft-after-offline"
	elif _case == "docs-guard":
		_client.revoke_before_post = func(): _controller.set_isolated_documentation_enabled(false)
	if _case in ["prepare-decline", "docs-decline"]:
		card._cancel.pressed.emit()
	else:
		card._run.pressed.emit()
		_controller.resolve_isolated_job_review(review["approval_id"], turn_id, true)
		if _case == "prepare-stale":
			_controller.dependency_source = _controller.proof["offline_url"]


func _progress(_turn_id: int, id: String, stage: int) -> void:
	var card: Card = _view._tool_cards.get(id)
	if card != null and card._resource_review:
		if _case == "prepare-commit-revoke" and stage == 2:
			_controller.set_isolated_job_review_enabled(false)
		return
	if stage == 2:
		_releases += 1
	if _case == "stop" and stage == 3:
		_view.send_button.pressed.emit()


func _inspect_local_preview(_turn_id: int, id: String, name: String, execution: Dictionary, _duration: int) -> void:
	if name == ResourceReview.DOCUMENTATION and execution.has("local_documentation"):
		var doc_card: Card = _view._tool_cards[id]
		_check(doc_card._local_preview.text == execution["local_documentation"] and doc_card._local_preview.text.begins_with("GA5_DOC_TEXT"),
			"only exact untrusted plain text is shown after lookup")
	if name != Job.NAME:
		return
	var card := _view._tool_cards.get(id) as Card
	if _case == "stop" and card != null:
		_check(not execution.has("local_job") and execution["outcome"] == "cancelled" \
			and card._status.visible and card._status.text.contains("output was discarded") \
			and not card._local_preview.visible and not card._preview_image.visible,
			"after guest release Stop retains only the coarse cancellation receipt")
		_stop_card_settled = true
		return
	if not execution.has("local_job"):
		return
	var report: Dictionary = execution["local_job"]
	if report["exit_code"] == 7:
		_check(card._status.text.contains("Exit code: 7") and card._local_preview.text.contains("GA4_PRIVATE_NONZERO"),
			"nonzero status and raw diagnostic are visible only locally")
	if report.has("excerpt") and _case == "prepare-flow":
		_check(card._local_preview.text == SUMMARY and report["seen"] == 0, "the reviewed dependency produced only the local JSON")
	elif report.has("excerpt"):
		_check(card._local_preview.text.begins_with(SUMMARY) and card._status.text.contains("2048 of") and card._status.text.contains("truncated"),
			"validated local preview and truthful log truncation precede Share")
	else:
		_check(card._status.text.contains("No complete result."), "failed, limited and stopped jobs label partial coverage")


func _wait(condition: Callable, timeout_ms: int, message: String) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(condition.call(), message)


func _check(condition: bool, message: String) -> bool:
	if not condition: _failures.append(message)
	return condition
