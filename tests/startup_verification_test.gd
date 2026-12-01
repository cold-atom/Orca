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


func _test_binding() -> void:
	var state := Verification.new()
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
	state.record_change({"filepath": scene_path, "new_content": FileAccess.get_file_as_string(scene_path)}, "applied")
	_expect(not state.capture(wrong_scene, Tools._validate_path).get("success", false), "an unrelated launch scene must not cover a changed scene")
	DirAccess.remove_absolute(wrong_scene)
	_expect(Verification.explicitly_skips_run("Implement this. Do not run the game."), "explicit user opt-out must be respected")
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
	controller._complete_edit_resolution("change", _proposal(), "applied", "Applied", true)
	var denied: Dictionary = await controller._execute_tool_call({"id": "forbidden_run", "function": {"name": "run_main_scene", "arguments": "{}"}}, controller._active_turn_id)
	_expect(denied["outcome"] == "failed" and controller.game_process_service.starts == 0, "explicit no-run intent must also deny model-requested launches")
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 0 and controller._startup_check.status == "skipped", "explicit no-run completion must not launch")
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
	var fixed := SOURCE + "# reviewed fix\n"
	_write(script_path, fixed)
	controller._complete_edit_resolution("fix", _proposal(fixed), "applied", "Applied", true)
	await _finish_response(controller)
	_expect(controller.game_process_service.starts == 2 and controller._startup_check.status == "passed", "a newly applied fixed version should receive a same-criteria rerun")
	_expect(controller.game_process_service.start_verifications[0] == controller.game_process_service.start_verifications[1], "reruns must retain exact criteria")
	controller.free()
	_write(script_path, SOURCE)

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
	var later := SOURCE + "# later approved edit\n"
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
