extends SceneTree

const Verification = preload("res://addons/orca/scripts/startup_verification.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Harness = preload("res://tests/agent_controller_test.gd")
const CheckCard = preload("res://addons/orca/scripts/startup_check_card.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")

class TestController extends "res://addons/orca/scripts/agent_controller.gd":
	var target := ""
	func _capture_provider_config() -> Dictionary:
		return {"provider": "openai", "api_key": "synthetic", "model": "gpt-4o", "base_url": "https://api.openai.com/v1"}
	func _startup_target(_operation: String = "") -> Dictionary:
		return {"operation": "run_main_scene", "scene_path": target}

class TestService extends Harness.FakeGameProcessService:
	var target := ""
	func start_current_scene(verification: Dictionary = {}) -> Dictionary:
		var result := super.start_current_scene(verification)
		snapshot["scene_path"] = target
		result["data"] = snapshot.duplicate(true)
		return result
	func verify_run(id: int) -> Dictionary:
		var result := super.verify_run(id)
		if result.get("success", false): result["verification"]["scene_path"] = target
		return result

var failures := PackedStringArray()
var directory := ""
var script_path := ""
var scene_path := ""
const SOURCE := "extends Node\nfunc _ready() -> void:\n\tpass\n"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	directory = "res://tests/startup_fixture_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(directory)
	script_path = directory.path_join("game.gd")
	scene_path = directory.path_join("game.tscn")
	_write(script_path, SOURCE)
	_write(scene_path, '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="%s" id="1"]\n[node name="Game" type="Node"]\nscript = ExtResource("1")\n' % script_path)
	_test_binding()
	_test_comment_only_changes()
	await _test_completion()
	_test_history_card()
	DirAccess.remove_absolute(script_path)
	DirAccess.remove_absolute(scene_path)
	DirAccess.remove_absolute(directory)
	for failure in failures: printerr("startup_verification_test: ", failure)
	print("startup_verification_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _proposal(content: String = SOURCE) -> Dictionary:
	return {"id": "change", "filepath": script_path, "new_content": content, "kind": "file_patch"}


func _script_proposal(old: String, candidate: String) -> Dictionary:
	return {"id": "change", "filepath": script_path, "old_content": old, "new_content": candidate, "old_hash": old.sha256_text(), "new_hash": candidate.sha256_text(), "kind": "file_patch", "tool_name": "apply_patch", "existed": true, "validation": {"valid": true}}


func _test_comment_only_changes() -> void:
	var cases := [
		[SOURCE, "# Explanation\n\n" + SOURCE.replace("pass", "pass # Nothing to do"), false, "standalone and inline comments/blank lines"],
		[SOURCE, SOURCE.replace("\n", "\r\n") + "# CRLF\r\n", false, "CRLF outside strings"],
		["extends Node\nconst TEXT = \"# not a comment\"\n", "extends Node\nconst TEXT = \"# changed string\"\n", true, "hash characters in strings"],
		["extends Node\nconst TEXT = 'escaped \\' # text'\n", "# heading\nextends Node\nconst TEXT = 'escaped \\' # text' # comment\n", false, "escaped quotes keep hash characters inside the string"],
		[SOURCE, SOURCE.replace("\tpass", "\t\tpass"), true, "executable indentation"],
		[SOURCE, SOURCE.replace("pass", "print(\"ready\")"), true, "a small runtime change"],
		["extends Node\nconst TEXT = \"\"\"first\n# text\n\"\"\"\n", "extends Node\nconst TEXT = \"\"\"first\n# changed\n\"\"\"\n", true, "multiline string contents"],
		["extends Node\nconst TEXT = \"\"\"text\"\"\"\n", "# comment\nextends Node\nconst TEXT = \"\"\"text\"\"\"\n", true, "uncertain multiline syntax falls back to testing"],
		["extends Node\nconst N = 1 + \\\n\t2\n", "# comment\nextends Node\nconst N = 1 + \\\n\t2\n", true, "explicit continuations fall back to testing"],
		["extends Node\nconst TEXT = \"unterminated\n", "# comment\nextends Node\nconst TEXT = \"unterminated\n", true, "incomplete lexical source"],
		[SOURCE + "#".repeat(Verification.HARMLESS_SOURCE_CHARS), SOURCE + "#".repeat(Verification.HARMLESS_SOURCE_CHARS) + "x", true, "bounded classifier falls back on large source"]
	]
	for item in cases:
		var state := Verification.new()
		_expect(state.record_change(_script_proposal(item[0], item[1]), "applied") == item[2], "comment classification: " + item[3])
	var state := Verification.new()
	var proposal := _script_proposal(SOURCE, SOURCE + "# explanation\n")
	proposal["existed"] = false
	_expect(state.record_change(proposal, "applied"), "new script files must not receive a comment-only exemption")
	state.reset()
	proposal = _script_proposal(SOURCE, SOURCE + "# explanation\n")
	proposal["old_hash"] = "tampered"
	_expect(state.record_change(proposal, "applied"), "mismatched reviewed source must not receive an exemption")
	state.reset()
	proposal = _script_proposal(SOURCE, SOURCE + "# explanation\n")
	proposal["validation"] = true
	_expect(state.record_change(proposal, "applied"), "malformed validation provenance must not receive an exemption")
	_expect(not Verification._script_code_lines(SOURCE, Time.get_ticks_msec() - 1).get("success", false), "expired classification budget must fail conservatively")
	state.reset()
	_expect(state.record_change(_script_proposal(SOURCE, SOURCE + "# explanation\n"), "applied_recovery"), "recovery uncertainty must not receive an exemption")
	state.reset()
	state.record_change(_proposal(), "applied")
	var binding := state.capture(scene_path, Tools._validate_path)
	var verdict := {"status": "passed", "scene_path": scene_path, "run_id": 1, "criteria": Verification.DEFAULT_CRITERIA}
	state.accept(binding, verdict, Tools._validate_path)
	var commented := SOURCE + "# reviewed explanation\n"
	_write(script_path, commented)
	_expect(not state.record_change(_script_proposal(SOURCE, commented), "applied") and state.has_changes() and state.revision == 1, "comments preserve the existing runtime obligation without adding a revision")
	_expect(state.has_fresh_result(Tools._validate_path), "a comment-only edit rebinds the exact source without launching an already-passed version twice")
	state.set_disposition("failed")
	var more_comments := commented + "# more explanation\n"
	_write(script_path, more_comments)
	_expect(not state.record_change(_script_proposal(commented, more_comments), "applied") and state.revision == 1 and state.status == "failed", "comments cannot turn an unchanged runtime failure into a new test/fix revision")
	var external := more_comments.replace("pass", "print(\"external runtime change\")")
	_write(script_path, external + "# explanation\n")
	_expect(state.record_change(_script_proposal(external, external + "# explanation\n"), "applied") and not state.has_fresh_result(Tools._validate_path), "comments over a drifted runtime base must not rebind older evidence")
	_write(script_path, SOURCE)


func _test_binding() -> void:
	var state := Verification.new()
	var removed := directory.path_join("old.gd")
	var files := {removed: "", script_path: SOURCE.sha256_text(), scene_path: FileAccess.get_sha256(scene_path)}
	_expect(state.record_change({"kind": "project_files", "file_evidence": files}, "applied"), "file moves trigger a startup check")
	var moved := state.capture(scene_path, Tools._validate_path)
	_expect(moved.get("success", false) and moved.hashes.get(removed) == "absent", "bind both the absent source and moved file")
	_write(removed, SOURCE)
	_expect(not state.is_fresh(moved, Tools._validate_path), "recreating a removed source invalidates startup evidence")
	DirAccess.remove_absolute(removed)
	var empty := directory.path_join("empty.txt")
	_write(empty, "")
	files[empty] = "".sha256_text()
	state.reset()
	state.record_change({"kind": "project_files", "file_evidence": files}, "applied")
	var with_empty := state.capture(scene_path, Tools._validate_path)
	_expect(with_empty.get("success", false) and with_empty.hashes.get(empty) == "".sha256_text(), "an empty file moved with a scene has a real hash")
	DirAccess.remove_absolute(empty)
	_expect(not state.is_fresh(with_empty, Tools._validate_path), "an empty file and a missing path provide different startup evidence")
	files.erase(empty)
	var sidecar := directory.path_join("sprite.png.import")
	var committed := "reviewed remap before Godot import"
	var reimported := "expected remap after Godot import"
	_write(sidecar, committed)
	files[sidecar] = committed.sha256_text()
	state.reset()
	state.record_change({"kind": "project_files", "file_evidence": files,
		"expected_reimports": {sidecar: reimported.sha256_text()}}, "applied")
	_expect(str(state.capture(scene_path, Tools._validate_path).get("error", "")).contains("expected import metadata"),
		"anticipated import metadata never qualifies as startup evidence")
	_write(sidecar, reimported)
	var after_import := state.capture(scene_path, Tools._validate_path)
	_expect(after_import.get("success", false) and after_import.hashes.get(sidecar) == reimported.sha256_text(),
		"the exact observed rewrite can be bound for startup")
	DirAccess.remove_absolute(sidecar)
	state.reset()
	_expect(not state.record_change({"filepath": "res://README.md", "new_content": "docs"}, "applied"), "documentation must not require execution")
	_expect(not state.record_change(_proposal(), "rejected"), "rejection must not require execution")
	state.record_change(_proposal(), "applied")
	var binding := state.capture(scene_path, Tools._validate_path)
	_expect(binding.get("success", false), "saved literal scene/script sources should be bound")
	var verdict := {"status": "passed", "scene_path": scene_path, "run_id": 1, "criteria": Verification.DEFAULT_CRITERIA}
	_expect(state.accept(binding, verdict, Tools._validate_path), "fresh same-scene no-error startup evidence should be accepted")
	_expect(state.has_fresh_result(Tools._validate_path), "unchanged source should reuse evidence")
	_write(script_path, SOURCE + "# external change\n")
	_expect(not state.has_fresh_result(Tools._validate_path), "external source changes must invalidate evidence")
	_write(script_path, SOURCE)
	state.record_change(_proposal(), "applied")
	_expect(not state.is_fresh(binding, Tools._validate_path), "a later mutation revision must invalidate even identical bytes")
	binding = state.capture(scene_path, Tools._validate_path)
	verdict["scene_path"] = "res://unrelated.tscn"
	_expect(not state.accept(binding, verdict, Tools._validate_path), "unrelated scenes must not cover a feature")
	verdict["scene_path"] = scene_path
	verdict["criteria"] = {"kind": "clean_startup", "require_no_runtime_errors": false}
	_expect(not state.accept(binding, verdict, Tools._validate_path), "weak criteria must not satisfy no-error testing")
	var wrong_scene := directory.path_join("other.tscn")
	_write(wrong_scene, '[gd_scene format=3]\n[node name="Other" type="Node"]\n')
	_expect(state.capture(wrong_scene, Tools._validate_path).get("uncovered", false), "binding the script bytes must not credit an unrelated scene startup")
	_write(wrong_scene, '[gd_scene format=3]\n[ext_resource type="PackedScene" path="%s" id="level"]\n[node name="Menu" type="Node"]\nmetadata/later = ExtResource("level")\n' % scene_path)
	_expect(state.capture(wrong_scene, Tools._validate_path).get("uncovered", false), "an unused scene resource is not a running player level")
	_write(wrong_scene, FileAccess.get_file_as_string(wrong_scene) + '[node name="Level" parent="." instance=ExtResource("level")]\n')
	_expect(state.capture(wrong_scene, Tools._validate_path).get("success", false), "a saved instance with the attached script is in startup scope")
	_write(wrong_scene, FileAccess.get_file_as_string(wrong_scene) + 'script = null\n')
	_expect(state.capture(wrong_scene, Tools._validate_path).get("uncovered", false), "an instance that overrides its script cannot verify its base scene's original attachment")
	_write(wrong_scene, '[gd_scene format=3]\n[node name="Other" type="Node"]\n')
	state.record_change({"filepath": scene_path, "new_content": FileAccess.get_file_as_string(scene_path)}, "applied")
	_expect(not state.capture(wrong_scene, Tools._validate_path).get("success", false), "an unrelated launch scene must not cover a changed scene")
	state.reset()
	state.record_change({"kind": "project_files", "file_evidence": {removed: ""},
		"cleanup_level": scene_path, "cleanup_level_hash": FileAccess.get_file_as_string(scene_path).sha256_text()}, "applied")
	_expect(state.capture(wrong_scene, Tools._validate_path).get("uncovered", false)
		and state.capture(scene_path, Tools._validate_path).get("success", false),
		"a later grouped Delete must verify the affected level, not simply any scene with those files absent")
	DirAccess.remove_absolute(wrong_scene)
	_expect(Verification.explicitly_skips_run("Implement this. Do not run the game."), "explicit user opt-out must be respected")
	_expect(Verification.explicitly_skips_run("Fix movement without running the game."), "natural no-run wording must block execution")
	_expect(not Verification.explicitly_skips_run("> without running the game\nRun it now.") and not Verification.explicitly_skips_run("Fix it without running out of memory."), "quoted instructions and unrelated uses of running are not opt-outs")
	_expect(Verification.explicitly_skips_run("Implement this; don't run.") and Verification.explicitly_skips_run("Do not run anything."), "brief explicit no-run instructions must also be honored")
	_expect(not Verification.explicitly_skips_run("```\nDo not run the game\n```\nImplement it."), "code examples must not be treated as execution intent")
	state.reset("Do not run the game.")
	state.record_change(_proposal(), "applied")
	_expect(not state.enabled() and state.status == "skipped", "the opt-out must be fixed for the turn")
	state.reset()
	state.record_change(_proposal(), "apply_recovery_required")
	_expect(not state.capture(scene_path, Tools._validate_path).get("success", false), "uncertain mutations must block startup")


func _controller(results: Array[Dictionary]) -> TestController:
	var controller := TestController.new()
	root.add_child(controller)
	controller.target = scene_path
	controller.set_api_client_for_testing(Harness.FakeApiClient.new())
	var service := TestService.new()
	service.target = scene_path
	service.scripted_run_results = results
	controller.game_process_service = service
	return controller


func _finish_response(controller: TestController) -> void:
	controller.api_client.complete({"choices": [{"message": {"content": "Implemented feature."}}]})
	await process_frame


func _wait_requests(controller: TestController, count: int) -> bool:
	var deadline := Time.get_ticks_msec() + 6000
	while controller.api_client.requests.size() < count and Time.get_ticks_msec() < deadline: await process_frame
	return controller.api_client.requests.size() >= count


func _test_completion() -> void:
	var pass_result: Dictionary = {"snapshot": {"verification_status": "passed", "elapsed_ms": 1600}, "verification": {"status": "passed"}}
	var fail_result: Dictionary = {"snapshot": {"verification_status": "failed", "diagnostics": [{"severity": "error", "message": "fixture runtime error"}]}, "verification": {"status": "failed"}}
	var controller := _controller([pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 1 and controller.game_process_service.stops == 1, "a no-run completion must perform exactly one owned startup/cleanup")
	_expect(not controller.is_busy() and str(controller.message_history[-1]["content"]).contains("Startup smoke passed"), "final response must include the actual startup outcome")
	_expect(controller._run_attempts == 1 and controller._tool_calls_admitted == 3, "local testing must count toward existing run/action limits")
	controller.free()

	controller = _controller([pass_result])
	controller.send_user_message("Implement feature. Do not run the game.")
	_expect(not controller.api_client.requests[-1]["tools"].any(func(item): return item["function"]["name"] in ["run_main_scene", "run_current_scene"]), "explicit conversation intent must omit both launch tools")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	var denied: Dictionary = await controller._execute_tool_call({"id": "forbidden_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
	_expect(denied["outcome"] == "failed" and controller.game_process_service.starts == 0, "explicit no-run intent must also deny model-requested launches")
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and controller._startup_check.status == "skipped", "explicit no-run completion must not launch")
	controller.send_user_message("Now check my fix")
	controller._complete_edit_resolution("second", _proposal(), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 1 and controller._startup_check.status == "passed", "a subsequent turn must not inherit explicit no-run intent")
	controller.free()

	controller = _controller([])
	controller.send_user_message("Explain my script with comments")
	var comments := SOURCE + "# Helpful explanation\n"
	controller._complete_edit_resolution("comments", _script_proposal(SOURCE, comments), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and not controller._startup_check.has_changes(), "a validated comment-only completion needs no automatic game launch")
	controller.free()

	controller = _controller([pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	controller._run_attempts = controller.MAX_RUN_ATTEMPTS_PER_TURN
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and controller._startup_check.status == "blocked", "run-budget exhaustion must block rather than exceed limits")
	controller.free()

	controller = _controller([fail_result, pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.is_busy() and controller.api_client.requests.size() == 2, "runtime failure should provide one fresh agent assessment request")
	_expect(str(controller.api_client.requests[-1]["messages"]).contains("fixture runtime error"), "assessment must contain actual bounded runtime evidence")
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 1 and not controller.is_busy(), "unchanged failed source must not be repeatedly tested")
	controller.free()

	controller = _controller([fail_result, pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await _finish_response(controller)
	var fixed := SOURCE.replace("pass", "print(\"fixed\")")
	_write(script_path, fixed)
	controller._complete_edit_resolution("fix", _proposal(fixed), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 2 and controller._startup_check.status == "passed", "a newly applied fixed version should receive a same-criteria rerun")
	_expect(controller.game_process_service.start_verifications[0] == controller.game_process_service.start_verifications[1], "reruns must retain exact criteria")
	controller.free()
	_write(script_path, SOURCE)

	# A model-requested failed run cannot bypass the completion repair gate.
	for should_fix in [false, true]:
		controller = _controller([fail_result, pass_result])
		controller.send_user_message("Implement and test the feature")
		controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
		controller.api_client.complete({"choices": [{"message": {"content": "", "tool_calls": [{"id": "agent_run", "type": "function", "function": {"name": "run_main_scene", "arguments": "{}"}}]}}]})
		_expect(await _wait_requests(controller, 2) and controller._startup_check.status == "failed", "the normal tool continuation must observe an agent-requested startup failure")
		await _finish_response(controller)
		_expect(controller.is_busy() and controller.api_client.requests.size() == 3 and controller.game_process_service.starts == 1, "reused failed evidence must request one repair assessment without relaunch")
		_expect(str(controller.api_client.requests[-1]["messages"]).contains("fixture runtime error"), "agent-requested failure assessment includes real diagnostics")
		controller.game_process_service.stop_game()
		if should_fix:
			var corrected := SOURCE.replace("pass", "print(\"corrected\")")
			_write(script_path, corrected)
			controller._complete_edit_resolution("fix", _script_proposal(SOURCE, corrected), "applied", "Applied", true)
		await _finish_response(controller)
		_expect(not controller.is_busy() and controller.game_process_service.starts == (2 if should_fix else 1) and controller._startup_check.status == ("passed" if should_fix else "failed"), "agent-requested failure must retest a real fix or settle unchanged source without an assessment loop")
		var calls := 0
		var receipts := 0
		for message in controller.message_history:
			for call in message.get("tool_calls", []):
				if call.get("id") == "agent_run": calls += 1
			if message.get("role") == "tool" and message.get("tool_call_id") == "agent_run": receipts += 1
		_expect(calls == 1 and receipts == 1, "completion repair preserves exactly one original tool call/result without replay")
		controller.free()
		_write(script_path, SOURCE)

	controller = _controller([pass_result])
	controller.send_user_message("Implement and check feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await controller._execute_tool_call({"id": "late_error_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
	controller.game_process_service.observe_run(1)
	controller._accept_startup_snapshot(controller.game_process_service.get_snapshot())
	controller.game_process_service.snapshot["diagnostics"] = [{"severity": "error", "message": "late runtime error"}]
	await _finish_response(controller)
	_expect(controller.is_busy() and controller.api_client.requests.size() == 2 and controller._startup_check.status == "failed" and str(controller.api_client.requests[-1]["messages"]).contains("late runtime error"), "late errors invalidate an earlier pass and enter the same repair gate")
	await _finish_response(controller)
	_expect(not controller.is_busy() and controller.game_process_service.starts == 1, "late failures also get only one assessment for unchanged code")
	controller.game_process_service.stop_game()
	controller.free()

	for limit in ["rounds", "calls", "runs", "finalization", "cancel"]:
		controller = _controller([fail_result])
		controller.send_user_message("Implement and check feature")
		controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
		await controller._execute_tool_call({"id": "limited_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
		controller.game_process_service.observe_run(1)
		controller._accept_startup_snapshot(controller.game_process_service.get_snapshot())
		match limit:
			"rounds": controller._tool_rounds = controller.MAX_TOOL_ROUNDS
			"calls": controller._tool_calls_admitted = controller.MAX_TOOL_CALLS_PER_TURN
			"runs": controller._run_attempts = controller.MAX_RUN_ATTEMPTS_PER_TURN
			"finalization": controller._loop_final_request = true
			"cancel": controller.startup_check_updated.connect(func(_turn, check):
				if check.get("assessment_pending", false): controller.cancel_current_request())
		await _finish_response(controller)
		_expect(not controller.is_busy() and controller.api_client.requests.size() == 1 and controller.game_process_service.starts == 1, "shared failure assessment must honor " + limit)
		controller.game_process_service.stop_game()
		controller.free()

	controller = _controller([pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await controller._execute_tool_call({"id": "manual_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
	controller.game_process_service.observe_run(1)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 1 and controller._startup_check.status == "passed", "a fresh already-observed applicable run must be reused without relaunch")
	_expect(controller.game_process_service.start_verifications[0] == Verification.DEFAULT_CRITERIA, "omitted criteria after runtime edits must default before the first launch")
	controller.game_process_service.stop_game()
	controller.free()

	controller = _controller([pass_result, pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await controller._execute_tool_call({"id": "early_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
	controller.game_process_service.observe_run(1)
	controller.game_process_service.stop_game()
	var later := SOURCE.replace("pass", "print(\"later\")")
	_write(script_path, later)
	controller._complete_edit_resolution("later", _proposal(later), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 2 and controller._startup_check.status == "passed", "a pass before a later edit must not cover that new saved version")
	controller.free()
	_write(script_path, SOURCE)

	controller = _controller([])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	await controller._execute_tool_call({"id": "unverified_run", "function": {"name": "run_main_scene", "arguments": "{\"verification\":{}}"}}, controller._active_turn_id)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 1 and controller._startup_check.status == "blocked", "explicit empty criteria must stay fixed and cannot be replaced by an easier final check")
	controller.game_process_service.stop_game()
	controller.free()

	controller = _controller([pass_result])
	controller.set_mode(controller.AgentMode.PLAN)
	controller.send_user_message("Plan feature")
	controller._startup_check.record_change(_proposal(), "applied")
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and controller._startup_check.status == "blocked", "Plan must deny controller-owned testing even with a forged change record")
	controller.free()

	controller = _controller([pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	controller._tool_calls_admitted = controller.MAX_TOOL_CALLS_PER_TURN - 2
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and controller._startup_check.status == "blocked", "testing must reserve cleanup within the total action cap")
	controller.free()

	controller = _controller([pass_result])
	controller.send_user_message("Implement feature")
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	controller.startup_check_updated.connect(func(_turn, check):
		if check["status"] == "running": controller.cancel_current_request())
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and not controller.is_busy(), "cancellation before dispatch must launch nothing and settle once")
	controller.free()


func _test_history_card() -> void:
	var store := Store.new()
	var event: Dictionary = store._sanitize_event({"type": "startup_check", "status": "passed", "run_id": 1, "hashes": {script_path: "secret"}, "criteria": {"kind": "clean_startup"}, "reason": "Startup only", "scene_path": scene_path})
	_expect(not event.has("run_id") and not event.has("hashes") and not event.has("criteria"), "history must persist display only, never runtime authority")
	var card := CheckCard.new()
	root.add_child(card)
	card.configure(event, true)
	_expect(card._details.text.contains("current saved version is not verified"), "restored evidence must be explicitly historical")
	card.free()
	store = null


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()
	else: failures.append("Could not write disposable fixture")


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
