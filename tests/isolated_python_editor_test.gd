@tool
extends "res://tests/file_reference_editor_test.gd"

## Installed addon and live Python sandbox. Only the provider is simulated.
const Jobs = preload("res://addons/orca/scripts/isolated_job_proposal.gd")
const Capability = preload("res://addons/orca/scripts/image_capability.gd")
const ToolsPanel = preload("res://addons/orca/scripts/isolated_tools_panel.gd")
const FileCard = preload("res://addons/orca/scripts/project_file_card.gd")
const READ_PROGRAM := """import json, struct, sys
with open('/inputs/0', 'rb') as stream:
    magic, *samples = struct.unpack('<4s4H', stream.read())
assert sys.argv[1:] == ['two words', '$HOME']
with open('/work/summary.json', 'w') as summary:
    json.dump({'coverage': 'complete', 'data': {'format': magic.decode(), 'samples': samples}}, summary)
"""
const PREVIEW_PROGRAM := """import json, struct, zlib
def chunk(tag, data):
    return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data))
with open('/inputs/0', 'rb') as stream:
    offset = stream.read(1)[0]
pixels = b''.join(b'\\0' + bytes((i + y * 17 + offset) % 251 for i in range(192)) for y in range(64))
with open('/work/preview.png', 'wb') as dest:
    dest.write(b'\\x89PNG\\r\\n\\x1a\\n')
    dest.write(chunk(b'IHDR', struct.pack('>IIBBBBB', 64, 64, 8, 2, 0, 0, 0)))
    dest.write(chunk(b'IDAT', zlib.compress(pixels, 0)))
    dest.write(chunk(b'IEND', b''))
with open('/work/summary.json', 'w') as summary:
    json.dump({'coverage': 'partial', 'data': 'One sample visualized'}, summary)
"""
const COMPARE_PROGRAM := """import json
with open('/inputs/0', 'rb') as left, open('/inputs/1', 'rb') as right:
    result = {'left': left.read(4).hex(), 'right': right.read(4).hex()}
with open('/work/summary.json', 'w') as summary:
    json.dump({'coverage': 'partial', 'data': result}, summary)
"""
var _import_id := ""
var _portable_pin := OS.get_environment("ORCA_TEST_ANALYSIS_WORKER")
var _released := false


class ManagedAccount extends "res://addons/orca/scripts/account_service.gd":
	func _ready() -> void: pass
	func connected() -> bool: return true
	func identity() -> String: return "analysis-fixture-session".sha256_text()
	func authorization(_expected: String = "") -> Dictionary: return {"success": true, "token": "fixture-token"}
	func refresh_account() -> void: pass


func _exercise() -> void:
	Metadata.set_endpoint_context("local_openai", LOCAL_URL, LOCAL_MODEL, 65536)
	Config.set_image_input_override("local_openai", Capability.binding(Config.get_active_provider_config()), true)
	_check(_controller.set_mode(Controller.AgentMode.PLAN), "Plan setup")
	_open_system()
	var panel: ToolsPanel = _view.settings_view.isolated_tools_panel
	_check(panel._toggle.disabled and not _controller.can_check_isolated_runtime()
		and _view._reference_snapshots._pipes.is_empty(), "opening Plan settings does not launch a probe")
	await process_frame
	_check(panel.get_combined_minimum_size().x <= _view.settings_view.system_scroll.size.x,
		"experimental controls fit the System viewport")
	_view._on_settings_done()
	_check(_controller.set_mode(Controller.AgentMode.BUILD), "Work setup")
	_open_system()
	if not _check(not panel._toggle.disabled and _controller.isolated_tools_status().is_empty(), "Work starts disabled"):
		return
	if not _portable_pin.is_empty():
		var missing := "--missing-runtime" in OS.get_cmdline_user_args()
		_check(_view._reference_snapshots.portable_available() and panel._download_notice.visible == missing,
			"the download decision matches the installed worker")
	panel._toggle.pressed.emit()
	await _wait_until(func(): return not panel._checking)
	if "--missing-runtime" in OS.get_cmdline_user_args():
		if _portable_pin.is_empty():
			await _missing_runtime(panel)
		else:
			_check(_controller.isolated_tools_status().is_empty() and _view._reference_snapshots._pipes.is_empty() \
				and _view._reference_snapshots.runtime_issue() == "download",
				"suppressed download cannot enable analysis or fall back to system Python")
		return
	if not _check(not _controller.isolated_tools_status().is_empty(), "runtime proof required: " + panel._status.text):
		return
	_check(panel._documentation.visible and not panel._documentation.button_pressed, "documentation starts off")
	panel._documentation.button_pressed = true
	_view._on_settings_done()
	var input_id := await _begin("initial Run")
	if input_id.is_empty():
		return
	var jobs := _tools()
	_check(Jobs.Resources.DOCUMENTATION in jobs and Jobs.Resources.PREPARE in jobs, "approved catalog routes offered")
	_answer_calls([_call("tools", Jobs.LIST)])
	var environment: Dictionary = JSON.parse_string(_tool_result("tools"))
	if not _portable_pin.is_empty():
		_check(environment.get("platform") == "wasm32-wasi" \
			and _controller._isolated_job_runner_binding().get("sha256") == _portable_pin,
			"the installed companion proves its catalog identity and advertises WASI")
	_check(environment["runtime_id"] == "python3" and "struct" in environment["utilities"]
		and environment["input"] == "/inputs/0" and "sqlite3" in environment["utilities"] \
		and environment.get("sqlite3_usage", "").contains("mode=ro&immutable=1"),
		"model sees the guest inventory and verified standalone SQLite route")
	var resources: Dictionary = environment.get("reviewed_resources", {})
	_check(resources.get("dependency", {}).get("id") == "kaitaistruct" \
		and resources.get("dependency", {}).get("acquisition") == "review_required" \
		and "struct" in resources.get("documentation_topics", []), "discover the fixed resource catalog without guessing an ID")
	_answer_calls([_call("package", Jobs.LIST, {"utility": "kaitaistruct", "version": "0.11"})])
	_check(_tool_result("package").contains("review_required"), "exact optional dependency discovery")
	if "--live-resources" in OS.get_cmdline_user_args():
		await _live_resources(input_id)
		return
	await _decide("docs", Jobs.Resources.DOCUMENTATION, {"topic": "struct"}, false)
	await _decide("library", Jobs.Resources.PREPARE, {"dependency_id": "kaitaistruct", "version": "0.11"}, false)
	_check(_tool_result("docs").contains("rejected") and _tool_result("library").contains("rejected"),
		"declining both network routes leaves local work available")
	var replace := FileAccess.open(_source, FileAccess.WRITE)
	replace.store_string("replacement")
	replace.close()
	await _decide("try", Jobs.NAME, _job(input_id, "raise ValueError('local error')"), true)
	_check(_tool_result("try").contains("failed") and Jobs.NAME in _tools(), "a failed attempt permits a fresh review")
	var long_program := "# " + "Padding exercises the bounded private pipe. ".repeat(148) + "\n" + READ_PROGRAM
	await _decide("read", Jobs.NAME, _job(input_id, long_program), true)
	var report := _status("read")
	if report.is_empty():
		return
	_check(not _client.requests.back().contains("SHIP") and not _client.requests.back().contains(_source)
		and not _client.requests.back().contains("Traceback"), "no output, logs or paths before Share")
	await _decide("share", Jobs.INSPECT, {"job_id": report["job_id"], "action": "share"}, true)
	var shared: Variant = JSON.parse_string(_tool_result("share"))
	if not _check(shared is Dictionary and shared.get("excerpt") is String, "approved Share returned its exact excerpt"):
		return
	var summary: Dictionary = JSON.parse_string(shared["excerpt"])
	_check(summary["coverage"] == "complete" and summary["data"] == {"format": "SHIP", "samples": [908.0, 47.0, 683.0, 155.0]},
		"approved JSON came from the frozen revision")
	var refinement := READ_PROGRAM.replace("'samples': samples", "'highest': max(samples)")
	await _decide("refine", Jobs.NAME, _job(input_id, refinement), true)
	report = _status("refine")
	if report.is_empty():
		return
	_check(Jobs.NAME not in _tools() and Jobs.INSPECT in _tools(), "three decisions exhaust the run budget but keep result review")
	await _decide("withheld", Jobs.INSPECT, {"job_id": report["job_id"], "action": "share"}, false)
	_check(_tool_result("withheld") == Jobs.SHARE_DECLINED_MODEL_CONTENT,
		"declined Share reports unknown measurements to the model without an excerpt")
	_check(not _client.requests.back().contains('\\"highest\\"') and _client.requests.back().contains("SHIP"),
		"later calls repeat approved evidence only")
	_client.answer({"content": "Inspection finished."})
	await _wait_until(func(): return _snapshot_fds().is_empty())
	var history := _read_history()
	_check(not JSON.stringify(history).contains("SHIP") and not JSON.stringify(history).contains("/inputs/0"),
		"no program or evidence in History")
	input_id = await _begin("PNG preview")
	if input_id.is_empty():
		return
	_check(not _client.requests.back().contains("SHIP"), "no output in next turn")
	var preview_program := PREVIEW_PROGRAM
	if not _portable_pin.is_empty():
		# Exercise a near-96 KiB image through the real nonblocking pipe.
		preview_program = preview_program.replace("range(192)", "range(540)").replace("range(64)", "range(180)") \
			.replace("64, 64, 8, 2", "180, 180, 8, 2")
	await _decide("image", Jobs.NAME, _job(input_id, preview_program, "png"), true)
	report = _status("image")
	if report.is_empty():
		return
	if not _portable_pin.is_empty():
		var preview: Dictionary = _controller._turn_job_results[report["job_id"]]["report"]["preview"]
		_check(Marshalls.base64_to_raw(preview["data"]).size() > 95 * 1024, "the maximum-sized preview path was exercised")
	_check(not _client.requests.back().contains("data:image/png"), "unshared preview stays local")
	await _decide("pixels", Jobs.INSPECT, {"job_id": report["job_id"], "action": "share"}, true)
	_check(_client.requests.back().contains("data:image/png;base64,") and _client.requests.back().contains("One sample visualized"),
		"approved preview crosses the private pipe and vision projection")
	await _import_preview(report["job_id"])
	_client.answer({"content": "Partial sample."})
	var filesystem := EditorInterface.get_resource_filesystem()
	if not await _wait_until(func(): return not _controller.is_busy() and not _view._request_active \
			and _view._submitted_draft.is_empty() and _view._active_file_references.is_empty() \
			and _snapshot_fds().is_empty() and not _view._reference_snapshots.busy() \
			and not filesystem.is_scanning() and not filesystem.is_importing(),
			"PNG Revert: the preview turn and editor import settled"):
		return
	if not _import_id.is_empty():
		var revert: Button = _view._change_cards[_import_id]._revert
		if not _check(revert.is_visible_in_tree() and not revert.disabled, "PNG Revert: the reviewed action is available"):
			return
		revert.pressed.emit()
		if not _check(not FileAccess.file_exists(_preview_path()) and not FileAccess.file_exists(_preview_path() + ".import"),
				"PNG Revert: guarded Revert removes the exact copied preview and sidecar"):
			return
		# Disk removal is synchronous; the editor's index and reimport work settle later.
		if not await _wait_until(func(): return not filesystem.is_scanning() and not filesystem.is_importing() \
				and filesystem.get_file_type(_preview_path()).is_empty(),
				"PNG Revert: the editor index no longer contains the removed preview"):
			return
	input_id = await _begin("Stop after PNG Revert")
	if input_id.is_empty():
		return
	_answer_calls([_call("wait", Jobs.NAME, _job(input_id, "while True: pass"))])
	if not _portable_pin.is_empty():
		_check(_view._turn_isolated_cards.back()._details.text.contains("WebAssembly"),
			"portable review discloses the guest resource limits")
		_controller.isolated_job_progress.connect(_on_progress)
	_view._turn_isolated_cards.back()._run.pressed.emit()
	var domain := ""
	var release_deadline := Time.get_ticks_msec() + Snapshots.REVIEW_TIMEOUT_MS
	while not _released and _controller.is_busy() and Time.get_ticks_msec() < release_deadline:
		if _portable_pin.is_empty():
			domain = _running_guest_cgroup()
			_released = not domain.is_empty()
		if not _released:
			await process_frame
	_check(_released, "Stop is exercised after the reviewed Python job is released")
	var stop_at := Time.get_ticks_msec()
	_controller.cancel_current_request()
	await _wait_until(func(): return not _controller.is_busy() and _snapshot_fds().is_empty())
	_check(_controller.isolated_tools_status().is_empty() and _controller._turn_job_results.is_empty(),
		"Stop discards the session grant and jobs")
	_check(_released and (not _portable_pin.is_empty() or not DirAccess.dir_exists_absolute(domain)) \
		and not _controller.isolated_runtime_needs_restart() and Time.get_ticks_msec() - stop_at < 2500,
		"Stop reaps the observed guest without waiting for the wall limit")
	_check(_view._restore_session(history) and _controller.isolated_tools_status().is_empty(), "History never re-enables jobs")
	_open_system()
	panel._toggle.pressed.emit()
	if not await _wait_until(func(): return not panel._checking, "History restore: runtime check settled") \
			or not _check(not _controller.isolated_tools_status().is_empty(),
				"History restore: fresh opt-in requires a runtime proof (" + _view._reference_snapshots.runtime_issue() + ")"):
		return
	_view._on_settings_done()
	input_id = await _begin("Run after History restore")
	if input_id.is_empty():
		return
	await _decide("declined", Jobs.NAME, _job(input_id, READ_PROGRAM), false)
	var cards := _view._turn_isolated_cards.size()
	_answer_calls([_call("repeated", Jobs.NAME, _job(input_id, PREVIEW_PROGRAM, "png"))])
	_check(Jobs.NAME not in _tools() and _view._turn_isolated_cards.size() == cards
		and _tool_result("repeated").contains("unavailable"), "a declined Run cannot prompt again in the same turn")
	_client.answer({"content": "Inspection declined."})
	await _wait_until(func(): return _snapshot_fds().is_empty())
	await _compare_two_inputs()
	await _managed_analysis()


func _live_resources(input_id: String) -> void:
	# Only the explicit --live-resources fixture permits these two public GETs.
	await _decide("docs", Jobs.Resources.DOCUMENTATION, {"topic": "struct"}, true)
	var docs_text := _tool_result("docs")
	var documentation := _dictionary(docs_text)
	var retrieved := _check(documentation.get("status") == "retrieved" and documentation.get("untrusted") == true \
		and documentation.get("source") == "https://docs.python.org/3.12/_sources/library/struct.rst.txt" \
		and Jobs.Resources.checked_excerpt(documentation.get("excerpt"), 1024),
		"approved Python documentation was retrieved from its catalog URL: " + str(documentation.get("status", "")))
	if retrieved:
		print("Portable resource acceptance: approved Python struct reference retrieved.")
	await _decide("library", Jobs.Resources.PREPARE, {"dependency_id": "kaitaistruct", "version": "0.11"}, true)
	var library_text := _tool_result("library")
	var library := _dictionary(library_text)
	if _check(library.get("status") == "prepared",
			"approved Kaitai Struct matched the catalog pin: " + str(library.get("status", ""))):
		var program := """import json, sys
sys.path.insert(0, '/fixture')
from dependency import KaitaiStream
with open('/inputs/0', 'rb') as data:
    reader = KaitaiStream(data)
    value = reader.read_u2le()
    assert reader.is_eof()
with open('/work/summary.json', 'w') as output:
    json.dump({'coverage': 'complete', 'data': {'value': value}}, output)
"""
		var proposal := _job(input_id, program)
		proposal["dependency_id"] = "kaitaistruct"
		await _decide("read", Jobs.NAME, proposal, true)
		var result := _status("read")
		if not result.is_empty():
			var report: Dictionary = _controller._turn_job_results[result["job_id"]]["report"]
			var measured := _check(JSON.parse_string(report["excerpt"]) == {"coverage": "complete", "data": {"value": 71.0}},
				"the separately approved program used the prepared reader on the frozen file")
			await _decide("decline", Jobs.INSPECT, {"job_id": result["job_id"], "action": "share"}, false)
			_check(_tool_result("decline") == Jobs.SHARE_DECLINED_MODEL_CONTENT, "Run did not authorize Share")
			if measured:
				print("Portable resource acceptance: reviewed Kaitai Run measured 71.")
	_client.answer({"content": "Resource checks finished."})
	await _wait_until(func(): return not _controller.is_busy())
	_check(_controller._turn_dependency.is_empty() and not _controller._turn_document_shared,
		"settlement retires the prepared dependency and the disclosure")


func _dictionary(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text) if text.begins_with("{") else null
	return parsed if parsed is Dictionary else {}


func _managed_analysis() -> void:
	var account := ManagedAccount.new()
	root.add_child(account)
	account.models = [{"id": "analysis-managed", "availability": "available", "allowed": true,
		"tools": true, "agent_ready": true, "image_input": true, "context_window": 65536,
		"max_output_tokens": 4096, "capability_version": "analysis-1", "verified_capability": "analysis-1",
		"context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3}}]
	_controller.account_service = account
	_client.account_service = account
	_settings.set_setting("orca/providers/orca_cloud/model", "analysis-managed")
	_settings.set_setting(Config.SETTING_PROVIDER, "orca_cloud")
	_controller.revoke_changed_file_reference_profile()
	_view._expire_file_references()
	_check(_controller.file_reference_profile_key().is_empty() and _controller.isolated_tools_status().is_empty(),
		"an older managed catalog cannot inherit the local grant")
	account.models[0]["file_references"] = true
	for invalid in [false, 1, "true"]:
		account.models[0]["isolated_analysis"] = invalid
		_check(not _controller.file_reference_profile_key().is_empty() and not _controller.can_check_isolated_runtime() \
			and not _controller.can_freeze_file_references(), "metadata alone cannot enable analysis")
	account.models[0]["isolated_analysis"] = true
	var broker := _view._reference_snapshots
	var enabled := await _controller.check_and_enable_isolated_runtime(broker, func(): return true)
	if _check(enabled, "a supported managed Agent can obtain its own local runtime proof: " + broker.runtime_issue()):
		var input_id := await _begin("managed Run")
		if not input_id.is_empty():
			await _decide("managed-run", Jobs.NAME, _job(input_id, PREVIEW_PROGRAM, "png"), true)
			var report := _status("managed-run")
			_check(Jobs.IMPORT not in _tools(), "managed preview import independently requires project_files")
			if not report.is_empty():
				await _decide("managed-share", Jobs.INSPECT, {"job_id": report["job_id"], "action": "share"}, true)
				_check(_client.requests.back().contains("data:image/png;base64,") and not _client.requests.back().contains(_source),
					"approved isolated preview reaches only the synthetic vision profile")
			_client.answer({"content": "Shared a sample."})
		account.models[0]["isolated_analysis"] = false
		_controller.revoke_changed_file_reference_profile()
		_check(_controller.isolated_tools_status().is_empty(), "removing the catalog capability revokes the session grant")
	_controller.account_service = _view.account_service
	_client.account_service = _view.account_service
	_settings.set_setting(Config.SETTING_PROVIDER, "local_openai")
	account.queue_free()


func _on_progress(_turn_id: int, _id: String, stage: int) -> void:
	if stage == 2:
		_released = true


func _snapshot_fds() -> Array:
	# Portable snapshots are held in memory. The native protocol test checks
	# actual retirement; the editor must also forget the corresponding tokens.
	if not _portable_pin.is_empty():
		return _view._reference_snapshots._frozen.keys()
	return super._snapshot_fds()


func _missing_runtime(panel: ToolsPanel) -> void:
	_check(_view._reference_snapshots.runtime_issue() == "packages" and panel._status.is_visible_in_tree()
		and panel._status.text.contains("matching package files") and not panel._status.text.contains("res://"),
		"missing runtime gives local package guidance without a private path")
	_check(_controller.isolated_tools_status().is_empty() and not panel._documentation.visible
		and not _controller.set_isolated_documentation_enabled(true), "analysis and documentation remain disabled")
	_view._on_settings_done()
	await _pick([_source])
	await _freeze(_source)
	_view.prompt_input.text = "List the selected file."
	_view._on_send_button_pressed()
	var offered := _tools()
	_check(References.TOOL in offered and "read_file" in offered, "ordinary Work reads remain available")
	_answer_calls([_call("list", References.TOOL)])
	var page: Variant = JSON.parse_string(_tool_result("list"))
	if not _check(page is Dictionary and page.get("entries", []).size() == 1, "reference listing works after refusal"):
		return
	var row: Dictionary = page["entries"][0]
	_check(_snapshot_fds().size() == 1 and Jobs.NAME not in row["ops"], "Freeze alone grants no Run")
	var calls := {
		Jobs.NAME: _job(row["id"], READ_PROGRAM), Jobs.LIST: {},
		Jobs.Resources.PREPARE: {"dependency_id": "kaitaistruct", "version": "0.11"},
		Jobs.Resources.DOCUMENTATION: {"topic": "struct"},
	}
	for name in [Jobs.INSPECT, Jobs.IMPORT] + calls.keys():
		_check(name not in offered, "unavailable schema: " + name)
	for name in calls:
		var id := "disabled-" + str(name)
		_answer_calls([_call(id, name, calls[name])])
		_check(_tool_result(id).contains("unavailable") and _view._turn_isolated_cards.is_empty(),
			"unavailable call refused without review: " + name)
	_client.answer({"content": "File listed."})
	await _wait_until(func(): return _snapshot_fds().is_empty())
	_check(_controller._turn_job_results.is_empty(), "no job result after refusal")
	print("Missing analysis component: package guidance, ordinary reads, Freeze and direct denials checked")


func _compare_two_inputs() -> void:
	var second := _directory.path_join("calibration.orcarec")
	var fixture := FileAccess.open(second, FileAccess.WRITE)
	fixture.store_string("CALIBRATION")
	fixture.close()
	await _pick([_source, second])
	await _freeze(_source)
	await _freeze(second)
	_view.prompt_input.text = "Compare both selected binary inputs."
	_view._on_send_button_pressed()
	if not _check(Jobs.NAME in _tools(), "fresh two-input turn offers Run"):
		return
	_answer_calls([_call("compare-list", References.TOOL)])
	var page: Variant = JSON.parse_string(_tool_result("compare-list"))
	if not _check(page is Dictionary and page.get("entries", []).size() == 2, "exactly two selected rows"):
		return
	var rows: Array = page["entries"]
	var ids := {}
	for row in rows:
		ids[row["name"]] = row["id"]
	var first_id: String = ids.get(_source.get_file(), "")
	var second_id: String = ids.get(second.get_file(), "")
	var job := _job(first_id, COMPARE_PROGRAM)
	job.erase("input_id")
	for invalid_inputs in [[first_id, first_id], [first_id, "orca_ref_" + "1".repeat(32)]]:
		var count := _view._turn_isolated_cards.size()
		_answer_calls([_call("invalid-" + str(count) + "-" + invalid_inputs[1], Jobs.NAME, job.merged({"input_ids": invalid_inputs}))])
		_check(_view._turn_isolated_cards.size() == count, "duplicate and foreign inputs cannot open Run review")
	job["input_ids"] = [second_id, first_id]
	_answer_calls([_call("compare", Jobs.NAME, job)])
	if not _check(not _view._turn_isolated_cards.is_empty(), "two frozen inputs reached exact review"):
		return
	var card = _view._turn_isolated_cards.back()
	_check(card._details.text.contains("/inputs/0") and card._details.text.contains("/inputs/1") \
		and card._details.text.find(second) >= 0 and card._details.text.find(second) < card._details.text.find(_source),
		"review shows both full selected paths in proposed mount order")
	card._run.pressed.emit()
	await _wait_until(func(): return not _tool_result("compare").is_empty())
	var report := _status("compare")
	if report.is_empty():
		return
	_check(not _client.requests.back().contains("43414c49") and not _client.requests.back().contains(_directory),
		"status does not include the second source, its path or unshared output")
	await _decide("compare-share", Jobs.INSPECT, {"job_id": report["job_id"], "action": "share"}, true)
	var shared: Variant = JSON.parse_string(_tool_result("compare-share"))
	if not _check(shared is Dictionary and shared.get("excerpt") is String, "Share returned multi-input evidence"):
		return
	var evidence: Dictionary = JSON.parse_string(shared["excerpt"])
	_check(evidence["data"] == {"left": "43414c49", "right": "7265706c"}, "guest used the approved mount order")
	_client.answer({"content": "Compared a sample from each input."})
	await _wait_until(func(): return _snapshot_fds().is_empty())
	_check(not JSON.stringify(_read_history()).contains("43414c49"), "no private evidence in restored History")

	await _pick([_source, second])
	await _freeze(_source)
	await _freeze(second)
	_view.prompt_input.text = "Retire a selected input while reviewing."
	_view._on_send_button_pressed()
	_answer_calls([_call("stale-list", References.TOOL)])
	var fresh: Dictionary = JSON.parse_string(_tool_result("stale-list"))
	var index := 0
	for row in fresh["entries"]:
		ids[row["name"]] = row["id"]
		if row["name"] == second.get_file():
			index = fresh["entries"].find(row)
	job["input_ids"] = [ids[_source.get_file()], ids[second.get_file()]]
	var count := _view._turn_isolated_cards.size()
	_answer_calls([_call("stale-multi", Jobs.NAME, job)])
	if not _check(_view._turn_isolated_cards.size() == count + 1, "new two-input review before expiry"):
		return
	_view._turn_isolated_cards.back()._run.pressed.emit()
	var token: String = _view._active_file_references[second]["selection"]
	# Invalidate only the controller binding; the broker could still run.
	var snapshots := _view._reference_snapshots
	var before_dispatch := snapshots._serial
	_controller.file_reference_snapshots_lost(index)
	await _wait_until(func(): return not _tool_result("stale-multi").is_empty())
	_check(_tool_result("stale-multi") == Jobs.MESSAGES["stale"] and _controller._turn_job_results.is_empty() \
		and snapshots._serial == before_dispatch and snapshots.has_frozen_revision(token),
		"retiring only the second binding denies dispatch before the broker is consulted")
	_client.answer({"content": "One input expired; no comparison made."})
	await _wait_until(func(): return _snapshot_fds().is_empty())


func _running_guest_cgroup() -> String:
	var ancestor := _proc_text("/proc/self/cgroup").strip_edges().trim_prefix("0::").get_base_dir()
	# Find a live Python PID in a temporary job domain owned by our broker.
	while not ancestor.is_empty() and ancestor != "/":
		var path := "/sys/fs/cgroup" + ancestor
		for entry in DirAccess.get_directories_at(path):
			if not entry.begins_with("orca-isolated-"):
				continue
			var domain := path.path_join(entry)
			for pid in _proc_text(domain.path_join("cgroup.procs")).split("\n", false):
				if pid.is_valid_int() and _proc_text("/proc/%s/comm" % pid).strip_edges() == "python3" \
						and _reviewed_guest(int(pid), _broker_pid()):
					return domain
		ancestor = ancestor.get_base_dir()
	return ""


func _reviewed_guest(pid: int, broker: int) -> bool:
	if broker <= 0:
		return false
	var in_guest := false
	for line in _proc_text("/proc/%d/status" % pid).split("\n"):
		if line.begins_with("NSpid:"):
			var namespaces := line.trim_prefix("NSpid:").strip_edges().replace("\t", " ").split(" ", false)
			in_guest = namespaces.size() > 1 and namespaces[-1] == "1"
			break
	if not in_guest:
		return false
	for depth in 5:
		for line in _proc_text("/proc/%d/status" % pid).split("\n"):
			if line.begins_with("PPid:"):
				pid = line.trim_prefix("PPid:").strip_edges().to_int()
				break
		if pid == broker:
			return true
		if pid <= 1:
			break
	return false


func _proc_text(path: String) -> String:
	# Procfs and cgroupfs report a file size of zero for virtual records.
	var file := FileAccess.open(path, FileAccess.READ)
	return "" if file == null else file.get_buffer(4096).get_string_from_ascii()


func _open_system() -> void:
	_view._on_settings_button_pressed()
	_view.settings_view.system_tab_button.pressed.emit()


func _begin(phase: String) -> String:
	var broker := _view._reference_snapshots
	if not await _wait_until(func(): return not _controller.is_busy() and not _view._request_active \
			and not broker.probing() and _view._attachment_input_available(), phase + ": chat ready for a new selection"):
		return ""
	_view.last_intake_error = ""
	await _pick([_source])
	var record: Dictionary = _view._draft_file_references.get(_source, {})
	if record.is_empty() or not _view._reference_freeze_reason(_source, record, _view._current_reference_profile()).is_empty():
		_check(false, _freeze_diagnostic(phase, "fresh selection is eligible for Freeze"))
		return ""
	var token: String = record["selection"]
	if not _open_freeze(_source):
		_check(false, _freeze_diagnostic(phase, "explicit Freeze confirmation"))
		return ""
	var progress_start := _view.progress.size()
	_view._reference_freeze_dialog.get_ok_button().pressed.emit()
	if not await _wait_until(func(): return not _view._reference_copying and not broker.busy(), phase + ": Freeze settled"):
		return ""
	if _state(_source) != "ready" or not broker.has_frozen_revision(token):
		var details := "Freeze retains the exact selected revision (reply=%s, copy_progress=%s)" % [
			broker._status.left(32), _view.progress.slice(progress_start)]
		_check(false, _freeze_diagnostic(phase, details))
		return ""
	_view.prompt_input.text = "Inspect the selected recording."
	var previous := _client.requests.size()
	_view._on_send_button_pressed()
	if _client.requests.size() != previous + 1 or Jobs.NAME not in _tools():
		_check(false, _freeze_diagnostic(phase, "fresh frozen selection can be reviewed"))
		return ""
	_answer_calls([_call("list", References.TOOL)])
	var raw := _tool_result("list")
	var page: Variant = JSON.parse_string(raw) if raw.begins_with("{") else null
	if not _check(page is Dictionary and not page.get("entries", []).is_empty(), phase + ": matching inventory returned a row"):
		return ""
	var row: Dictionary = page["entries"][0]
	_check(Jobs.NAME in row["ops"] and row["coverage"] == "uninspected", "inventory reports available operation without assuming coverage")
	return row["id"]


func _freeze_diagnostic(phase: String, expected: String) -> String:
	var record: Dictionary = _view._draft_file_references.get(_source, {})
	var reason := _view.last_intake_error
	if not record.is_empty() and reason.is_empty():
		reason = _view._reference_freeze_reason(_source, record, _view._current_reference_profile())
	var broker := _view._reference_snapshots
	return "%s: %s (draft=%s, anchored=%s, intake=%s, broker=%s, analysis_enabled=%s, runtime=%s, reason=%s)" % [
		phase, expected, record.get("state", "missing" if record.is_empty() else "metadata_only"), record.has("selection"),
		_view._attachment_input_available(), "closed" if broker._pipes.is_empty() else broker._operation,
		not _controller._isolated_job_opt_in.is_empty(), broker.runtime_issue(), reason.left(160) if not reason.is_empty() else "none"]


func _job(input: String, program: String, kind: String = "json") -> Dictionary:
	return {"runtime_id": "python3", "program": program, "input_id": input, "output_kind": kind,
		"arguments": ["two words", "$HOME"]}


func _decide(id: String, name: String, arguments: Dictionary, accept: bool) -> void:
	var previous := _client.requests.size()
	var cards := _view._turn_isolated_cards.size()
	_answer_calls([_call(id, name, arguments)])
	if not _check(_view._turn_isolated_cards.size() == cards + 1 and _client.requests.size() == previous, "fresh review for " + id):
		return
	var card = _view._turn_isolated_cards.back()
	if accept:
		card._run.pressed.emit()
	else:
		card._cancel.pressed.emit()
	await _wait_until(func(): return _client.requests.size() > previous or not _controller.is_busy())
	_check(_client.requests.size() == previous + 1, "one continuation for " + id)


func _status(id: String) -> Dictionary:
	var raw := _tool_result(id)
	var report: Variant = JSON.parse_string(raw) if raw.begins_with("{") else null
	if not _check(report is Dictionary and report.size() == 2 and report.get("status") == "completed"
			and report.has("job_id"), "status-only Run: " + raw.left(160)):
		return {}
	return report


func _preview_path() -> String:
	# The test source must not itself be a saved reference to this path.
	return "res://" + "isolated.png"


func _import_preview(job_id: String) -> void:
	var result: Dictionary = _controller._turn_job_results[job_id]["report"]["preview"]
	var bytes := Marshalls.base64_to_raw(result["data"])
	var helper: bool = await _view.account_service.native_helper.prepare()
	if not _check(helper, "verified helper available for separate import"):
		return
	await _wait_until(func(): return not _controller._asset_helper_executable().is_empty())
	_answer_calls([_call("copy", Jobs.IMPORT, {"job_id": job_id, "destination": _preview_path()})])
	_import_id = _controller._pending_change_id
	var card: Variant = _view._change_cards.get(_import_id)
	if not _check(card is FileCard and card._apply.visible and card._preview.texture != null, "separate project publication review"):
		_import_id = ""
		return
	_check(not FileAccess.file_exists(_preview_path()) and card._paths.text.contains(result["id"]),
		"review binds the single new path and digest")
	var previous := _client.requests.size()
	card._apply.pressed.emit()
	await _wait_until(func(): return _client.requests.size() > previous or not _controller.is_busy())
	_check(_tool_result("copy").contains("Godot import verified") and FileAccess.get_file_as_bytes(_preview_path()) == bytes,
		"exact generated PNG bytes copied and imported")


func _wait_until(done: Callable, description: String = "bounded probe, review or cleanup") -> bool:
	var deadline := Time.get_ticks_msec() + Snapshots.REVIEW_TIMEOUT_MS + 1000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return _check(done.call(), description)
