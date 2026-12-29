extends SceneTree

const Tools = preload("res://addons/orca/scripts/tools.gd")
const TaskUtils = preload("res://addons/orca/scripts/task_utils.gd")
const DIAGNOSTIC_SCRIPT_PATH := "res://tests/fixtures/game_process_child.gd"
const FUNCTION_FIXTURE := "res://tests/fixtures/gdscript_function_reader_fixture.gd"
const DEPENDENCY_FIXTURE := "res://tests/fixtures/dependency_inspector_root.tres"

class FakeGameProcessService:
	extends RefCounted
	var last_verification: Dictionary = {}

	func start_current_scene(verification: Dictionary = {}) -> Dictionary:
		last_verification = verification.duplicate(true)
		return {"success": true, "content": "started", "outcome": "completed", "data": {"run_id": 4, "sequence": 1, "criteria_id": "criteria"}}

	func start_main_scene(verification: Dictionary = {}) -> Dictionary:
		return start_current_scene(verification)

	func get_snapshot() -> Dictionary:
		return {"run_id": 4, "sequence": 3, "state": "exited", "scene_path": "res://main.tscn", "exit_code": 3, "stdout": "runtime stdout", "stderr": "runtime stderr", "diagnostics": [{"origin": "game", "severity": "error", "file": "res://tests/fixtures/game_process_child.gd", "line": 2, "message": "failure"}], "output_truncated": true, "diagnostics_truncated": false, "dropped_bytes": 4, "verification_status": "failed"}

	func observe_run(run_id: int, after_sequence: int = -1) -> Dictionary:
		return {"success": run_id == 4, "error": "unknown run", "snapshot": get_snapshot(), "changed_since": after_sequence < 3}

	func verify_run(run_id: int) -> Dictionary:
		return {"success": run_id == 4, "error": "unknown run", "verification": {"run_id": 4, "status": "failed", "claim": "fixture", "scope": "process_exit", "checks": [{"name": "expected_exit_code", "status": "failed", "expected": 0, "observed": 3}], "message": "failed"}}

var _failures := PackedStringArray()
var _fixture_path := ""


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
	_fixture_path = "res://.orca_tools_test_%d" % Time.get_ticks_usec()
	var fixture_absolute := ProjectSettings.globalize_path(_fixture_path)
	_expect(DirAccess.make_dir_recursive_absolute(fixture_absolute) == OK, "fixture directory should be created")
	_test_tool_permissions()
	_test_read_only_intelligence_tools()
	_test_bounded_directory()
	_test_context_safe_saved_reads()
	_test_task_tool()
	_test_path_boundaries()
	_test_symlink_boundary(fixture_absolute)
	_test_patch_lifecycle()
	_test_patch_validation()
	_test_patch_bom()
	_test_competing_patch_saves()
	_test_oversized_competing_save()
	_test_safe_replacement_faults()
	_test_gdscript_patch_lifecycle()
	_test_raw_scene_script_guard()
	_expect(not _has_replacement_artifacts(fixture_absolute), "tool tests should leave no temporary or backup artifacts")
	_remove_tree(fixture_absolute)
	Tools._clear_replacement_test_faults()
	OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
	_finish()


func _test_tool_permissions() -> void:
	var plan_names := _tool_names(Tools.get_tool_definitions(false))
	var plan_request_names := _tool_names(Tools.get_tool_definitions(false, true))
	_expect(not plan_names.has("apply_patch"), "read-only tool definitions must omit apply_patch")
	_expect(not plan_names.has("request_work_mode") and plan_request_names.has("request_work_mode"), "the Work-mode request schema should appear only when explicitly enabled for Plan")
	var mode_request_parameters: Dictionary = _tool_definition(Tools.get_tool_definitions(false, true), "request_work_mode").get("function", {}).get("parameters", {})
	_expect(mode_request_parameters.get("required", []) == ["reason"] and mode_request_parameters.get("additionalProperties") == false, "Work-mode requests should require only one bounded reason")
	_expect(not plan_names.has("propose_input_map_changes"), "read-only tool definitions must omit Input Map mutation proposals")
	_expect(not plan_names.has("propose_main_scene_change"), "read-only tool definitions must omit main scene mutation proposals")
	_expect(not plan_names.has("propose_project_settings_changes"), "read-only tool definitions must omit ProjectSettings mutation proposals")
	_expect(not plan_names.has("propose_scene_changes"), "read-only tool definitions must omit structured scene proposals")
	for operation_name in ["run_current_scene", "run_main_scene", "stop_game"]:
		_expect(not plan_names.has(operation_name), "Plan tool definitions must omit external process operation " + operation_name)
	_expect(plan_names.count("update_tasks") == 1, "Plan tool definitions should include update_tasks exactly once")
	_expect(plan_names.count("inspect_scene") == 1, "Plan tool definitions should include inspect_scene exactly once")
	_expect(plan_names.count("inspect_editor_scene") == 1, "Plan should expose live editor inspection exactly once")
	var live_parameters: Dictionary = _tool_definition(Tools.get_tool_definitions(false), "inspect_editor_scene").get("function", {}).get("parameters", {})
	_expect(live_parameters.get("additionalProperties") == false and live_parameters.get("properties", {}).get("scope", {}).get("enum") == ["selection", "scene", "subtree"], "live inspection schema must mirror strict read-only scope validation")
	_expect(not live_parameters.get("properties", {}).has("base_hash"), "live state must never be advertised as a patch base")
	_expect(plan_names.count("inspect_project_settings") == 1, "Plan tool definitions should include inspect_project_settings exactly once")
	for tool_name in ["read_project_skill", "inspect_godot_api", "read_gdscript_function", "discover_dependencies", "find_project_symbols", "find_symbol_references"]:
		_expect(plan_names.count(tool_name) == 1, "Plan tool definitions should include read-only intelligence tool " + tool_name + " exactly once")
	_expect(plan_names.count("observe_game_run") == 1 and plan_names.count("verify_game_run") == 1, "Plan should expose read-only run observation and verification")
	var work_names := _tool_names(Tools.get_tool_definitions(true))
	_expect(work_names.count("apply_patch") == 1, "Work tool definitions should include apply_patch exactly once")
	_expect(work_names.count("propose_input_map_changes") == 1, "Work tool definitions should include propose_input_map_changes exactly once")
	_expect(work_names.count("propose_main_scene_change") == 1, "Work tool definitions should include propose_main_scene_change exactly once")
	_expect(work_names.count("propose_project_settings_changes") == 1, "Work tool definitions should include propose_project_settings_changes exactly once")
	_expect(work_names.count("propose_scene_changes") == 1, "Work tool definitions should include propose_scene_changes exactly once")
	for operation_name in ["run_current_scene", "run_main_scene", "stop_game"]:
		_expect(work_names.count(operation_name) == 1, "Work tool definitions should include " + operation_name + " exactly once")
		var operation_definition := _tool_definition(Tools.get_tool_definitions(true), operation_name)
		var parameters: Dictionary = operation_definition.get("function", {}).get("parameters", {})
		if operation_name == "stop_game":
			_expect(parameters.get("additionalProperties") == false and parameters.get("properties", {}).is_empty(), "stop_game should accept no model-controlled process arguments")
		else:
			_expect(parameters.get("additionalProperties") == false and parameters.get("properties", {}).keys() == ["verification"], operation_name + " should accept only bounded declarative verification criteria")
	var scene_definition := _tool_definition(Tools.get_tool_definitions(true), "propose_scene_changes")
	var operation_enum: Array = scene_definition.get("function", {}).get("parameters", {}).get("properties", {}).get("operations", {}).get("items", {}).get("properties", {}).get("operation", {}).get("enum", [])
	for operation_name in ["create_scene", "add_node", "set_property", "rename_node", "remove_node", "reparent_node", "attach_script", "detach_script", "instantiate_child_scene", "connect_signal", "disconnect_signal"]:
		_expect(operation_name in operation_enum, "structured scene schema should expose " + operation_name)
	var operation_properties: Dictionary = scene_definition.get("function", {}).get("parameters", {}).get("properties", {}).get("operations", {}).get("items", {}).get("properties", {})
	_expect(operation_properties.has("script_path") and operation_properties.has("script_hash"), "script scene operations should expose exact path and hash inputs")
	_expect(work_names.count("update_tasks") == 1, "Work tool definitions should include update_tasks exactly once")
	_expect(work_names.count("inspect_scene") == 1, "Work tool definitions should include inspect_scene exactly once")
	_expect(work_names.count("inspect_editor_scene") == 1, "Work should expose the same live read-only inspector")
	_expect(work_names.count("inspect_project_settings") == 1, "Work tool definitions should include inspect_project_settings exactly once")
	for tool_name in ["read_project_skill", "inspect_godot_api", "read_gdscript_function", "discover_dependencies", "find_project_symbols", "find_symbol_references"]:
		_expect(work_names.count(tool_name) == 1, "Work tool definitions should include read-only intelligence tool " + tool_name + " exactly once")
		var parameters: Dictionary = _tool_definition(Tools.get_tool_definitions(true), tool_name).get("function", {}).get("parameters", {})
		_expect(parameters.get("additionalProperties") == false, tool_name + " should reject unknown schema fields")
	_expect(work_names.count("observe_game_run") == 1 and work_names.count("verify_game_run") == 1, "Work should expose read-only run observation and verification")
	var dependency_parameters: Dictionary = _tool_definition(Tools.get_tool_definitions(false), "discover_dependencies").get("function", {}).get("parameters", {})
	_expect(dependency_parameters.get("required", []) == ["filepath", "direction"], "dependency limits should be optional in the schema")
	var api_properties: Dictionary = _tool_definition(Tools.get_tool_definitions(false), "inspect_godot_api").get("function", {}).get("parameters", {}).get("properties", {})
	_expect(api_properties.keys() == ["class_name", "member_name", "member_kind", "include_inherited"], "Godot API schema should mirror the service arguments")
	var direct: Dictionary = Tools.execute_tool("apply_patch", {})
	_expect(not direct.get("success", true), "apply_patch must not execute through the generic dispatcher")
	_expect(str(direct.get("content", "")).contains("reviewed"), "direct apply_patch denial should explain the review requirement")
	var direct_scene: Dictionary = Tools.execute_tool("propose_scene_changes", {})
	_expect(not direct_scene.get("success", true) and str(direct_scene.get("content", "")).contains("reviewed"), "structured scene mutations must not execute through the generic dispatcher")
	for operation_name in ["run_current_scene", "run_main_scene", "stop_game"]:
		var unavailable: Dictionary = Tools.execute_tool(operation_name, {})
		_expect(not unavailable.get("success", true) and str(unavailable.get("content", "")).contains("unavailable"), operation_name + " should fail safely without the owned process service")
	var diagnostics := Tools.execute_tool("get_diagnostics", {}, FakeGameProcessService.new())
	_expect(diagnostics.get("success", false) and str(diagnostics.get("content", "")).contains("Orca run 4: exited res://main.tscn") and str(diagnostics.get("content", "")).contains("runtime stderr"), "diagnostics should include bounded Orca-owned process state and output")
	_expect(diagnostics.get("data", {}).get("open_path") == DIAGNOSTIC_SCRIPT_PATH and diagnostics.get("data", {}).get("open_line") == 2, "game diagnostics should expose safe project navigation metadata")
	var observation := Tools.execute_tool("observe_game_run", {"run_id": 4, "after_sequence": 2}, FakeGameProcessService.new())
	_expect(observation.get("success", false) and str(observation.get("content", "")).contains("Run 4 snapshot 3") and observation.get("data", {}).get("changed_since"), "observe_game_run should return bounded exact-run evidence")
	_expect(observation.get("data", {}).has("recommended_next_action") and str(observation.get("content", "")).contains("Recommended next action"), "observations should provide one bounded next-action recommendation")
	var verification := Tools.execute_tool("verify_game_run", {"run_id": 4}, FakeGameProcessService.new())
	_expect(verification.get("success", false) and verification.get("data", {}).get("status") == "failed", "verify_game_run should preserve objective verdict states")
	var fake_run := FakeGameProcessService.new()
	var criteria := {"kind": "clean_startup", "minimum_runtime_ms": 500}
	var run_result := Tools.execute_tool("run_current_scene", {"verification": criteria}, fake_run)
	_expect(run_result.get("success", false) and fake_run.last_verification == criteria, "run tools should pass only declarative verification metadata to the process service")
	_expect(not Tools.execute_tool("run_current_scene", {"executable": "/bin/sh"}, fake_run).get("success", true), "run tools must reject arbitrary process arguments")
	_expect(not Tools.execute_tool("observe_game_run", {"run_id": 4, "timeout": 10}, fake_run).get("success", true), "observation tools must reject waiting or timeout arguments")


func _test_context_safe_saved_reads() -> void:
	var path := _fixture_path.path_join("packed_level.tscn")
	var packed := "layer_0/tile_data = PackedInt32Array(" + "123456, 0, 15, ".repeat(3000) + "0)"
	var source := "[gd_scene format=3]\n[node name=\"Game\" type=\"Node2D\"]\n" + packed + "\n[node name=\"Coins\" type=\"Node\" parent=\".\"]\n"
	_write(path, source)
	var result := Tools.execute_tool("read_file", {"filepath": path})
	var model := str(result.get("model_content", ""))
	_expect(result.get("success", false) and result["data"]["sha256"] == source.sha256_text(), "context-safe reads must retain the complete saved-file hash")
	_expect(str(result["content"]).contains(packed) and model.contains("packed serialized array omitted") and not model.contains(packed), "readable source evidence must remain exact while model-facing packed data omission is explicit")
	_expect(model.contains("Coins") and result["data"]["model_omitted_lines"] == [3], "packed lines must not hide subsequent node declarations or their original line numbers")
	_expect(model.to_utf8_buffer().size() <= Tools.MAX_MODEL_READ_OUTPUT_BYTES and FileAccess.get_file_as_string(path) == source, "model output must remain bounded without changing source bytes")
	var exact_arguments: Dictionary = JSON.parse_string('{"filepath":"%s","start_line":3,"end_line":3}' % path)
	var exact_line := Tools.execute_tool("read_file", exact_arguments)
	_expect(str(exact_line["model_content"]).contains(packed) and exact_line["data"]["model_omitted_lines"].is_empty() and exact_line["data"]["sha256"] == source.sha256_text(), "explicit JSON single-line reads must retain exact packed data and a fresh hash instead of removing the capability to inspect terrain")
	for field in ["start_line", "end_line"]:
		for value in [true, "3", null, [], {}, 3.5, NAN, INF, -INF, 1e30, 9007199254740992]:
			var rejected := Tools.execute_tool("read_file", {"filepath": path, field: value})
			_expect(rejected.get("outcome") == "failed" and rejected.get("content", "").begins_with("Error: " + field),
				"read_file should return a range error for invalid %s: %s" % [field, str(value)])
	var short_read := Tools.execute_tool("read_file", {"filepath": path, "start_line": 1, "end_line": 1})
	_expect(short_read["data"]["sha256"] == result["data"]["sha256"] and short_read["data"]["model_omitted_lines"].is_empty(), "a focused hash read must not require serializing the whole level")
	var text_path := _fixture_path.path_join("large.txt")
	_write(text_path, ("readable exact line\n").repeat(300) + "long source " + "x".repeat(40000) + "\nfinal line\n")
	var bounded := Tools.execute_tool("read_file", {"filepath": text_path})
	_expect(bounded["data"]["model_next_start_line"] == 301 and str(bounded["model_content"]).contains("32 KiB bound"), "large ordinary reads must disclose the exact model continuation line")
	_expect(str(bounded["content"]).contains("final line") and str(bounded["model_content"]).to_utf8_buffer().size() <= Tools.MAX_MODEL_READ_OUTPUT_BYTES, "the UI may retain bounded exact source while model coverage is independently limited")
	var exact_text := Tools.execute_tool("read_file", {"filepath": text_path, "start_line": 301, "end_line": 301})
	_expect(str(exact_text["model_content"]).contains("x".repeat(40000)) and not exact_text["data"]["model_truncated"], "a narrower single-line request must recover complete long source without an unproductive repeat-read loop")


func _test_read_only_intelligence_tools() -> void:
	var skills_root := "res://skills"
	var skill_directory := skills_root.path_join("orca-tools-test")
	var created_skills_root := not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(skills_root))
	_expect(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(skill_directory)) == OK, "tool skill fixture directory should be created")
	_write(skill_directory.path_join("SKILL.md"), "---\nname: Tools Fixture\ndescription: Tool integration fixture\n---\nUse bounded reads.\n")
	_write(skill_directory.path_join("reference.md"), "First line.\nSecond line.\n")
	var skill := Tools.execute_tool("read_project_skill", {"name": "Tools Fixture"})
	_expect(skill.get("success", false) and skill.get("outcome") == "completed", "read_project_skill should execute as a read-only tool")
	_expect(str(skill.get("content", "")).contains("BEGIN PROJECT SKILL BODY"), "project skill content should retain its safety wrapper")
	_expect(skill.get("data", {}).get("open_path") == skill_directory.path_join("SKILL.md"), "project skill results should include bounded navigation")
	_expect(not Tools.execute_tool("read_project_skill", {"name": "tools fixture"}).get("success", true), "project skill names should match exactly")
	_expect(not Tools.execute_tool("read_project_skill", {"name": "Tools Fixture", "extra": true}).get("success", true), "project skill execution should reject unknown fields")
	var support_arguments: Dictionary = JSON.parse_string('{"name":"Tools Fixture","relative_path":"reference.md","start_line":2,"end_line":2}')
	support_arguments["expected_skill_hash"] = skill.get("data", {}).get("sha256", "")
	var support := Tools.execute_tool("read_project_skill_file", support_arguments)
	_expect(support.get("success", false) and support.get("data", {}).get("start_line") == 2 and support.get("data", {}).get("end_line") == 2, "supporting-file reads should accept JSON-decoded line ranges")
	support_arguments["end_line"] = JSON.parse_string("9007199254740992")
	_expect(not Tools.execute_tool("read_project_skill_file", support_arguments).get("success", true), "supporting-file reads should reject unsafe integer line numbers")
	_remove_tree(ProjectSettings.globalize_path(skill_directory))
	if created_skills_root:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(skills_root))

	var api := Tools.execute_tool("inspect_godot_api", {"class_name": "Node", "member_name": "add_child", "member_kind": "method"})
	_expect(api.get("success", false) and api.get("outcome") == "completed", "inspect_godot_api should execute in the generic read-only dispatcher")
	_expect(api.get("data", {}).get("help_topic") == "class_method:Node:add_child", "exact API inspection should expose bounded member help navigation")
	_expect(not Tools.execute_tool("inspect_godot_api", {"class_name": "Node", "extra": true}).get("success", true), "Godot API execution should reject unknown fields")

	var function_result := Tools.execute_tool("read_gdscript_function", {"filepath": FUNCTION_FIXTURE, "function_name": "documented"})
	_expect(function_result.get("success", false) and function_result.get("data", {}).get("source_kind") == "disk", "function reads should use saved disk source when no unsaved open snapshot is available")
	_expect(str(function_result.get("data", {}).get("disk_sha256", "")).length() == 64, "saved function reads should retain a disk hash")
	_expect(function_result.get("data", {}).get("open_path") == FUNCTION_FIXTURE and int(function_result.get("data", {}).get("open_line", 0)) > 0, "function reads should include bounded source navigation")
	_expect(not Tools.execute_tool("read_gdscript_function", {"filepath": FUNCTION_FIXTURE, "function_name": "documented", "extra": true}).get("success", true), "function execution should reject unknown fields")

	var dependencies := Tools.execute_tool("discover_dependencies", {"filepath": DEPENDENCY_FIXTURE, "direction": "forward"})
	_expect(dependencies.get("success", false) and dependencies.get("data", {}).get("max_depth") == 1 and dependencies.get("data", {}).get("max_results") == 100, "dependency execution should apply optional defaults")
	_expect(dependencies.get("data", {}).get("open_path") == DEPENDENCY_FIXTURE, "dependency results should include bounded target navigation")
	var dependency_arguments: Dictionary = JSON.parse_string(
		'{"filepath":"%s","direction":"forward","max_depth":2,"max_results":2}' % DEPENDENCY_FIXTURE
	)
	var limited_dependencies := Tools.execute_tool("discover_dependencies", dependency_arguments)
	_expect(limited_dependencies.get("success", false) and limited_dependencies.get("data", {}).get("returned_node_count") == 2, "dependency dispatch should respect JSON-decoded limits")
	_expect(not Tools.execute_tool("discover_dependencies", {"filepath": DEPENDENCY_FIXTURE, "direction": "forward", "extra": true}).get("success", true), "dependency execution should reject unknown fields")
	var symbols := Tools.execute_tool("find_project_symbols", {"path": FUNCTION_FIXTURE, "query": "documented", "kind": "function"})
	_expect(symbols.get("success", false) and symbols.get("outcome") == "completed" and symbols.get("data", {}).get("open_path") == FUNCTION_FIXTURE, "symbol lookup should dispatch as a read-only navigable tool")
	var references := Tools.execute_tool("find_symbol_references", {"path": FUNCTION_FIXTURE, "symbol": "documented", "include_declarations": true})
	_expect(references.get("success", false) and references.get("data", {}).get("matches", []).size() == 1, "reference lookup must dispatch and retain labeled locations")
	_expect(not Tools.execute_tool("find_project_symbols", {"path": FUNCTION_FIXTURE, "source": "untrusted"}).get("success", true), "code navigation must reject supplied source")
	var wire_arguments: Dictionary = JSON.parse_string(JSON.stringify({"path": FUNCTION_FIXTURE, "query": "documented", "max_results": 1}))
	_expect(Tools.execute_tool("find_project_symbols", wire_arguments).get("success", false), "code navigation must accept integer limits decoded from provider JSON")


func _test_task_tool() -> void:
	var valid_tasks := [
		{"content": "Inspect project", "status": "completed", "ignored": "discard"},
		{"content": "Implement feature", "status": "in_progress"},
		{"content": "Run tests", "status": "pending"}
	]
	var valid: Dictionary = Tools.execute_tool("update_tasks", {"tasks": valid_tasks})
	_expect(valid.get("success", false), "a valid task checklist should be accepted")
	_expect(valid.get("data", {}).get("tasks", []).size() == 3, "valid task order should be retained")
	_expect(not valid.get("data", {}).get("tasks", [])[0].has("ignored"), "unknown task fields should not survive normalization")
	for invalid_tasks in [
		null,
		["invalid"],
		[{"content": "", "status": "pending"}],
		[{"content": "Task", "status": "unknown"}],
		[{"content": "One", "status": "in_progress"}, {"content": "Two", "status": "in_progress"}],
		[{"content": "x".repeat(TaskUtils.MAX_CONTENT_CHARS + 1), "status": "pending"}]
	]:
		_expect(not Tools.execute_tool("update_tasks", {"tasks": invalid_tasks}).get("success", true), "invalid task checklists should be rejected atomically")
	var too_many := []
	for index in range(TaskUtils.MAX_TASKS + 1):
		too_many.append({"content": "Task %d" % index, "status": "pending"})
	_expect(not Tools.execute_tool("update_tasks", {"tasks": too_many}).get("success", true), "task count should be bounded")
	var cleared: Dictionary = Tools.execute_tool("update_tasks", {"tasks": []})
	_expect(cleared.get("success", false) and cleared.get("data", {}).get("tasks", []).is_empty(), "an empty task list should clear the checklist")


func _test_bounded_directory() -> void:
	var path := _fixture_path.path_join("listing")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))
	for name in ["z.gd", "z.gd.uid", "a.png", "a.png.import", "orphan.gd.uid"]: _write(path.path_join(name), "fixture\n")
	var result := Tools.execute_tool("list_directory", {"path": path})
	_expect(result.get("success", false) and result["data"]["sidecars_omitted"] == 2, "companion files fold only when their owner is enumerated")
	_expect(result["content"].contains("orphan.gd.uid") and not result["content"].contains("- z.gd.uid"), "orphan sidecars remain visible")
	_expect(result["content"].find("- a.png") < result["content"].find("- z.gd"), "directory result entries are sorted")
	var full := Tools.execute_tool("list_directory", {"path": path, "include_sidecars": true})
	_expect(full["content"].contains("- z.gd.uid") and full["data"]["sidecars_omitted"] == 0, "explicit include_sidecars restores companion listing")
	for args in [{"path": 4}, {"path": path, "include_sidecars": "yes"}, {"path": path, "source": "unknown"}]:
		_expect(not Tools.execute_tool("list_directory", args).get("success", true), "directory validation rejects malformed and unknown fields")
	for index in range(Tools.MAX_DIRECTORY_ENTRIES + 10): _write(path.path_join("entry_%04d.txt" % index), "x")
	var large := Tools.execute_tool("list_directory", {"path": path})
	_expect(large["data"]["truncated"] and large["data"]["entries_scanned"] <= Tools.MAX_DIRECTORY_ENTRIES, "wide directory scans obey entry/time bounds and disclose incomplete coverage")
	_expect(large["content"].to_utf8_buffer().size() <= Tools.MAX_DIRECTORY_OUTPUT_BYTES, "directory output obeys its independent byte cap")


func _test_path_boundaries() -> void:
	for invalid_path in ["/tmp/file.txt", "user://file.txt", "res://../outside.txt", "res://foo/../../outside.txt"]:
		_expect(not Tools._validate_path(invalid_path, false).is_empty(), "path should be rejected: " + invalid_path)
	for protected_path in ["res://addons/orca", "res://addons/orca/", "res://addons/orca/scripts/tools.gd", "res://.orca-update", "res://.orca-update/backup/orca.gd", "res://.orca-update/staged/orca.gd"]:
		_expect(Tools._validate_path(protected_path, false).contains("Orca"), "Orca plugin path should be protected: " + protected_path)
	_expect(Tools._validate_path("res://", false).is_empty(), "project root should be readable")
	_expect(not Tools._validate_path("res://", true).is_empty(), "project root must not be writable as a file")
	_expect(Tools._validate_path("res://addons/orca_example/file.txt", true).is_empty(), "similarly named directories should not be blocked")
	_expect(Tools._validate_path("res://tests/../project.godot", false).is_empty(), "normalized in-project paths should be allowed")
	_expect(Tools._canonical_project_path("res://tests/../project.godot") == "res://project.godot", "accepted in-project aliases should canonicalize before safety checks")
	var protected_read: Dictionary = Tools.execute_tool("read_file", {"filepath": "res://addons/orca/scripts/tools.gd"})
	_expect(not protected_read.get("success", true), "public read_file should enforce plugin protection")
	var protected_list: Dictionary = Tools.execute_tool("list_directory", {"path": "res://addons/orca"})
	_expect(not protected_list.get("success", true), "public list_directory should enforce plugin protection")
	var protected_patch: Dictionary = Tools.prepare_file_patch("protected", "res://addons/orca/blocked.txt", "", [{"start_line": 1, "end_line": 0, "replacement": "blocked"}])
	_expect(not protected_patch.get("success", true), "patch preparation should enforce plugin protection")


func _test_symlink_boundary(fixture_absolute: String) -> void:
	if OS.get_name() not in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "macOS"]:
		print("tools_test: symlink boundary skipped on ", OS.get_name())
		return
	var target_absolute := fixture_absolute.path_join("target")
	_expect(DirAccess.make_dir_recursive_absolute(target_absolute) == OK, "symlink target should be created")
	var link_absolute := fixture_absolute.path_join("link")
	var exit_code := OS.execute("ln", PackedStringArray(["-s", target_absolute, link_absolute]))
	_expect(exit_code == 0, "symlink fixture should be created")
	if exit_code == 0:
		var error := Tools._validate_path(_fixture_path.path_join("link/file.txt"), true)
		_expect(error.contains("symbolic"), "paths traversing a symlink should be rejected")


func _test_patch_lifecycle() -> void:
	var existing_path := _fixture_path.path_join("existing.txt")
	_write(existing_path, "one\ntwo\n")
	var original := _read(existing_path)
	var proposal: Dictionary = Tools.prepare_file_patch("existing", existing_path, original.sha256_text(), [{"start_line": 2, "end_line": 2, "replacement": "TWO"}])
	_expect(proposal.get("success", false), "existing-file proposal should succeed")
	_expect(_read(existing_path) == original, "preparing a proposal must not modify the file")
	_expect(proposal.get("old_content") == original, "proposal should retain reviewed old content")
	_expect(proposal.get("new_content") == "one\nTWO\n", "proposal should retain materialized new content")
	_expect(proposal.get("status") == "pending", "proposal should start pending")
	_expect(proposal.get("old_hash") == original.sha256_text(), "proposal should retain the old hash")
	_expect(proposal.get("new_hash") == str(proposal.get("new_content", "")).sha256_text(), "proposal should retain the new hash")
	var alias_proposal: Dictionary = Tools.prepare_file_patch("alias", _fixture_path.path_join("nested/../existing.txt"), original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "ONE"}])
	_expect(alias_proposal.get("success", false) and alias_proposal.get("filepath") == existing_path, "patch proposals should retain the canonical path used by editor-state and write checks")
	var stale := Tools.prepare_file_patch("stale", existing_path, "wrong-hash", [{"start_line": 1, "end_line": 1, "replacement": "ONE"}])
	_expect(not stale.get("success", true), "stale base hashes should be rejected")

	_write(existing_path, "independent\n")
	var conflict_result: String = Tools.apply_file_edit(proposal)
	_expect(conflict_result.begins_with("Error:"), "application should reject independently changed content")
	_expect(_read(existing_path) == "independent\n", "failed application must preserve independent content")

	_write(existing_path, original)
	var fresh: Dictionary = Tools.prepare_file_patch("fresh", existing_path, original.sha256_text(), [{"start_line": 2, "end_line": 2, "replacement": "TWO"}])
	_expect(Tools.apply_file_edit(fresh).begins_with("Applied"), "fresh proposal should apply")
	_expect(_read(existing_path) == "one\nTWO\n", "application should write reviewed content")
	_expect(Tools.revert_file_edit(fresh).begins_with("Reverted"), "unchanged applied content should revert")
	_expect(_read(existing_path) == original, "revert should restore original content")

	var conflict_revert: Dictionary = Tools.prepare_file_patch("revert_conflict", existing_path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "ONE"}])
	_expect(Tools.apply_file_edit(conflict_revert).begins_with("Applied"), "revert conflict fixture should apply")
	_write(existing_path, "newer user content\n")
	_expect(Tools.revert_file_edit(conflict_revert).begins_with("Error:"), "revert should reject independently changed content")
	_expect(_read(existing_path) == "newer user content\n", "blocked revert must preserve independent content")

	var new_path := _fixture_path.path_join("created.txt")
	var bad_new: Dictionary = Tools.prepare_file_patch("bad_new", new_path, "not-empty", [{"start_line": 1, "end_line": 0, "replacement": "created"}])
	_expect(not bad_new.get("success", true), "new files should reject non-empty base hashes")
	var new_proposal: Dictionary = Tools.prepare_file_patch("new", new_path, "", [{"start_line": 1, "end_line": 0, "replacement": "created"}])
	_expect(new_proposal.get("success", false), "new-file proposal should accept an empty base hash")
	_expect(not FileAccess.file_exists(new_path), "preparing a new-file proposal must not create it")
	_expect(Tools.apply_file_edit(new_proposal).begins_with("Applied"), "new-file proposal should apply")
	_expect(_read(new_path) == "created", "new-file application should write reviewed content")
	_expect(Tools.revert_file_edit(new_proposal).begins_with("Reverted"), "new-file proposal should revert")
	_expect(not FileAccess.file_exists(new_path), "reverting a created file should remove it")


func _test_patch_validation() -> void:
	var existing_path := _fixture_path.path_join("validation.txt")
	_write(existing_path, "one\ntwo\nthree\n")
	var original_bytes := _read(existing_path)

	# Malformed edit: missing fields
	var result = Tools.prepare_reviewed_change("apply_patch", "missing_field", {"filepath": existing_path, "base_hash": original_bytes.sha256_text(), "edits": [{"start_line": 1}]})
	_expect(not result.get("success", true), "prepare_reviewed_change should reject edit without required fields")
	_expect(not result.has("status") or result["status"] != "pending", "missing-field edit must not produce an actionable proposal")
	_expect(not result.has("kind") or result["kind"] != "file_patch", "missing-field edit must not create a file_patch proposal")
	_expect(_read(existing_path) == original_bytes, "disk bytes must be unchanged after rejected missing-field edit")

	# Malformed edit: string line number
	result = Tools.prepare_reviewed_change("apply_patch", "string_line", {"filepath": existing_path, "base_hash": original_bytes.sha256_text(), "edits": [{"start_line": "1", "end_line": 1, "replacement": "x"}]})
	_expect(not result.get("success", true), "prepare_reviewed_change should reject string start_line")
	_expect(not result.has("status") or result["status"] != "pending", "string-type edit must not produce an actionable proposal")
	_expect(not result.has("kind") or result["kind"] != "file_patch", "string-type edit must not create a file_patch proposal")
	_expect(_read(existing_path) == original_bytes, "disk bytes must be unchanged after rejected string type")

	# Malformed trailing edit in a batch
	result = Tools.prepare_reviewed_change("apply_patch", "bad_batch", {"filepath": existing_path, "base_hash": original_bytes.sha256_text(), "edits": [
		{"start_line": 1, "end_line": 1, "replacement": "ONE"},
		{"start_line": 2, "end_line": 2, "replacement": 42}
	]})
	_expect(not result.get("success", true), "prepare_reviewed_change should reject batch where second edit has non-string replacement")
	_expect(not result.has("status") or result["status"] != "pending", "bad-batch edit must not produce an actionable proposal")
	_expect(not result.has("kind") or result["kind"] != "file_patch", "bad-batch edit must not create a file_patch proposal")
	_expect(_read(existing_path) == original_bytes, "disk bytes must be unchanged after rejected batch")

	# Accepted integral-number case parsed from JSON
	var json_string := '{"start_line": 2.0, "end_line": 2.0, "replacement": "TWO"}'
	var parsed_edit = JSON.parse_string(json_string)
	result = Tools.prepare_reviewed_change("apply_patch", "json_integral", {"filepath": existing_path, "base_hash": original_bytes.sha256_text(), "edits": [parsed_edit]})
	_expect(result.get("success", false), "prepare_reviewed_change should accept integral float 2.0 parsed from JSON")
	_expect(result.get("new_content") == "one\nTWO\nthree\n", "integral float from JSON should produce correct content")
	_expect(result.get("status") == "pending", "accepted integral float edit should produce a pending actionable proposal")
	_expect(_read(existing_path) == original_bytes, "preparing a valid proposal must leave disk bytes unchanged")


func _test_raw_scene_script_guard() -> void:
	var path := _fixture_path.path_join("raw_scene.tscn")
	var original := "[gd_scene format=3]\n\n[node name=\"Main\" type=\"Node\"]\n"
	var changed := original + "script = ExtResource(\"1\")"
	_write(path, original)
	var denied := Tools.prepare_file_patch("raw_script", path, original.sha256_text(), [{"start_line": 4, "end_line": 3, "replacement": "script = ExtResource(\"1\")"}])
	_expect(not denied.get("success", true) and str(denied.get("error", "")).contains("execution-trust"), "raw scene script changes must be denied during preparation")
	var text_path := _fixture_path.path_join("raw_scene.txt")
	_write(text_path, original)
	var retained := Tools.prepare_file_patch("raw_script", text_path, original.sha256_text(), [{"start_line": 4, "end_line": 3, "replacement": "script = ExtResource(\"1\")"}])
	_expect(retained.get("success", false) and retained.get("new_content") == changed, "plain-text control should prepare the complete ordinary diff")
	retained["filepath"] = path
	_expect(Tools.apply_file_edit(retained).contains("execution-trust"), "runtime Apply must independently deny script-bearing scene patches")
	_expect(_read(path) == original, "raw script denial must leave scene bytes intact")


func _test_gdscript_patch_lifecycle() -> void:
	var script_path := _fixture_path.path_join("mutation_fixture.gd")
	var original := "extends Node\n\nvar value := 1\n\nfunc read_value() -> int:\n\treturn value\n"
	_write(script_path, original)
	var duplicate_class: Dictionary = Tools.prepare_file_patch("duplicate_class", script_path, original.sha256_text(), [{"start_line": 4, "end_line": 3, "replacement": "var value := 2\n"}])
	_expect(not duplicate_class.get("success", true), "a real .gd patch with a duplicate class variable should be rejected before review")
	_expect(not duplicate_class.get("diagnostics", []).is_empty(), "rejected duplicate class variable patches should return diagnostics")
	_expect(_read(script_path) == original, "invalid class-variable candidates must not modify the real .gd file")

	var duplicate_local: Dictionary = Tools.prepare_file_patch("duplicate_local", script_path, original.sha256_text(), [{"start_line": 6, "end_line": 6, "replacement": "\tvar local := value\n\tvar local := value + 1\n\treturn local"}])
	_expect(not duplicate_local.get("success", true), "a real .gd patch with a duplicate local variable should be rejected before review")
	_expect(not duplicate_local.get("diagnostics", []).is_empty(), "rejected duplicate local variable patches should return diagnostics")
	_expect(_read(script_path) == original, "invalid local-variable candidates must not modify the real .gd file")

	var valid: Dictionary = Tools.prepare_file_patch("valid_script", script_path, original.sha256_text(), [{"start_line": 3, "end_line": 3, "replacement": "var value := 2"}])
	_expect(valid.get("success", false), "a valid real .gd candidate should be prepared for review")
	_expect(Tools.apply_file_edit(valid).begins_with("Applied"), "a valid reviewed real .gd candidate should apply")
	_expect(_read(script_path) == str(valid.get("new_content", "")), "the applied real .gd file should equal the reviewed candidate")

	_expect(Tools.revert_file_edit(valid).begins_with("Reverted"), "the valid real .gd patch should revert")
	var tampered_content := valid.duplicate(true)
	tampered_content["new_content"] = str(tampered_content["new_content"]) + "\n"
	_expect(Tools.apply_file_edit(tampered_content).contains("reviewed hashes"), "apply should reject retained candidate content that disagrees with its hash")
	_expect(_read(script_path) == original, "tampered retained candidate content must not be written")
	var remapped_content := valid.duplicate(true)
	remapped_content["new_content"] = str(remapped_content["new_content"]) + "\n"
	remapped_content["new_hash"] = str(remapped_content["new_content"]).sha256_text()
	_expect(Tools.apply_file_edit(remapped_content).contains("canonical edits and review diff"), "apply should reject rehashed content that disagrees with the reviewed edits and diff")
	_expect(_read(script_path) == original, "rehashed unreviewed candidate content must not be written")

	var tampered_canonical := valid.duplicate(true)
	tampered_canonical["filepath"] = _fixture_path.path_join("nested/../mutation_fixture.gd")
	_expect(Tools.apply_file_edit(tampered_canonical).contains("canonical proposal fields"), "apply should reject a noncanonical retained filepath")
	_expect(_read(script_path) == original, "noncanonical retained proposal fields must not be written")


func _test_patch_bom() -> void:
	var path := _fixture_path.path_join("bom_patch.txt")
	var original := "original\n"
	_write(path, original)
	var edits := [{"start_line": 1, "end_line": 1, "replacement": "\uFEFFreplacement"}]
	var proposal := Tools.prepare_file_patch("bom", path, original.sha256_text(), edits)
	_expect(not proposal.get("success", false) and str(proposal.get("error", "")).contains("BOM"),
		"a new leading BOM is rejected before review")
	if proposal.get("success", false):
		var applied := Tools.apply_file_edit(proposal)
		_expect(FileAccess.get_file_as_bytes(path) == original.to_utf8_buffer(), "a rejected BOM candidate never replaces saved bytes: " + applied)
		_write(path, original)
	edits[0]["replacement"] = "ordinary"
	proposal = Tools.prepare_file_patch("nofollow_bom", path, original.sha256_text(), edits)
	var changed := ("\uFEFF" + original).to_utf8_buffer()
	_write(path, "\uFEFF" + original)
	_expect(Tools.apply_file_edit(proposal).begins_with("Error:") and FileAccess.get_file_as_bytes(path) == changed,
		"a competing BOM insertion is not the reviewed raw file even when Godot decodes the same text")
	var existing := Tools.prepare_file_patch("existing_bom", path, original.sha256_text(), edits)
	_expect(not existing.get("success", false), "an existing leading BOM is refused when patch/Revert cannot retain the exact bytes")


func _test_competing_patch_saves() -> void:
	var original := "reviewed original\n"
	var independent := "independent save\n"
	for existed in [false, true]:
		var path := _fixture_path.path_join("competing_%s.txt" % existed)
		if existed:
			_write(path, original)
		var proposal := Tools.prepare_file_patch("competing", path, original.sha256_text() if existed else "", [
			{"start_line": 1, "end_line": 1 if existed else 0, "replacement": "candidate"},
		])
		_expect(proposal.get("success", false), "competing-save patch should prepare")
		# The writer's authorization callback runs after the last initial
		# hash/absence check, at the actual publication boundary.
		proposal["_write_authorization"] = func():
			_write(path, independent)
			return true
		var result := Tools.apply_file_edit(proposal)
		_expect(result.begins_with("Error:") and not proposal.get("exact_applied_state", false),
			"a competing save must block Apply (previously existed: %s): %s" % [existed, result])
		_expect(_read(path) == independent, "a competing save must survive Apply (previously existed: %s)" % existed)

	var path := _fixture_path.path_join("competing_during_publish.txt")
	var injected := "independent fault-injected bytes\n"
	Tools._set_replacement_test_faults({"competing_save_before_publish": 1})
	var collision := Tools._write_file_safely(path, "candidate\n", "", false)
	_expect(collision.get("outcome") == Tools.SafeWriteOutcome.CONFLICT and _read(path) == injected,
		"exclusive publication must protect a save on a previously absent path")

	for boundary in ["competing_save_before_publish", "competing_save_before_restore"]:
		_write(path, original)
		Tools._set_replacement_test_faults({"replacement_failure": int(boundary.ends_with("restore")), boundary: 1})
		var result := Tools._write_file_safely(path, "candidate\n", original.sha256_text(), true)
		var backup := str(result["message"]).get_slice("Recovery copy: ", 1)
		_expect(result["outcome"] == Tools.SafeWriteOutcome.RECOVERY_FAILURE and _read(path) == injected,
			"the competing save must survive at " + boundary)
		_expect(not backup.is_empty() and _read(backup) == original, "a blocked replacement retains the exact captured bytes")
		if not backup.is_empty():
			DirAccess.remove_absolute(backup)
	Tools._clear_replacement_test_faults()

	var unavailable := Tools._commit_disk_file(path, "candidate\n".to_utf8_buffer(), injected.sha256_text(), "", 1024)
	_expect(unavailable["outcome"] == Tools.SafeWriteOutcome.NOT_COMMITTED_FAILURE and _read(path) == injected,
		"a missing no-replace helper must leave the existing path untouched")

	var new_path := _fixture_path.path_join(".competing_revert.txt")
	var created := Tools.prepare_file_patch("create_then_revert", new_path, "", [
		{"start_line": 1, "end_line": 0, "replacement": "candidate"},
	])
	_expect(Tools.apply_file_edit(created).begins_with("Applied"), "a new dotfile should support ordinary Apply")
	created["_write_authorization"] = func():
		_write(new_path, independent)
		return true
	_expect(Tools.revert_file_edit(created).begins_with("Error:") and _read(new_path) == independent,
		"Revert of a created file must preserve a competing save at the removal boundary")


func _test_oversized_competing_save() -> void:
	var path := _fixture_path.path_join("oversized_save.txt")
	var original := "reviewed\n"
	var oversized := "a".repeat(Tools.MAX_READ_FILE_BYTES + 1)
	for revert in [false, true]:
		_write(path, original)
		var proposal := Tools.prepare_file_patch("large_save", path, original.sha256_text(),
			[{"start_line": 1, "end_line": 1, "replacement": "reviewed patch"}])
		if revert:
			_expect(Tools.apply_file_edit(proposal).begins_with("Applied"), "prepare the committed version before a Revert race")
		proposal["_write_authorization"] = func():
			_write(path, oversized)
			return true
		var result := Tools.revert_file_edit(proposal) if revert else Tools.apply_file_edit(proposal)
		_expect(result.begins_with("Error:") and FileAccess.file_exists(path) and FileAccess.get_sha256(path) == oversized.sha256_text()
			and not _has_replacement_artifacts(ProjectSettings.globalize_path(_fixture_path)),
			"an oversized competing save remains at its path without recovery during %s: %s" % ["Revert" if revert else "Apply", result])
		var retained := result.get_slice("Recovery copy: ", 1)
		if not retained.is_empty() and FileAccess.file_exists(retained): DirAccess.remove_absolute(retained)


func _test_safe_replacement_faults() -> void:
	var path := _fixture_path.path_join("replacement.txt")
	var original := "original\n"
	var candidate := "candidate\n"
	_write(path, original)
	OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
	Tools._set_replacement_test_faults({"backup_cleanup_failure": 1})
	OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
	var ungated := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(ungated.get("outcome") == Tools.SafeWriteOutcome.COMMITTED_SUCCESS, "fault setters must be inert without the dedicated test environment variable")
	_expect(Tools._write_file_safely(path, original, candidate.sha256_text(), true).get("outcome") == Tools.SafeWriteOutcome.COMMITTED_SUCCESS, "ungated fault fixture should reset cleanly")

	Tools._set_replacement_test_faults({"temporary_verification_failure": 1})
	var precommit := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(precommit.get("outcome") == Tools.SafeWriteOutcome.NOT_COMMITTED_FAILURE, "temporary verification failure should be explicitly not committed")
	_expect(_read(path) == original, "a precommit replacement failure must preserve the original destination")

	Tools._set_replacement_test_faults({"temporary_verification_failure": 1, "temporary_cleanup_failure": 1})
	var retained_temporary := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(retained_temporary.get("outcome") == Tools.SafeWriteOutcome.NOT_COMMITTED_FAILURE and str(retained_temporary.get("message", "")).contains("Retained temporary copy:"), "temporary cleanup failure should report the exact retained artifact without claiming a commit")
	var retained_path := str(retained_temporary.get("message", "")).get_slice("Retained temporary copy: ", 1)
	_expect(not retained_path.is_empty() and FileAccess.file_exists(retained_path), "temporary cleanup failure should retain the reported artifact")
	if not retained_path.is_empty():
		DirAccess.remove_absolute(retained_path)

	Tools._set_replacement_test_faults({"replacement_failure": 1})
	var restored := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(restored.get("outcome") == Tools.SafeWriteOutcome.NOT_COMMITTED_FAILURE, "a failed replacement with successful restore should be explicitly not committed")
	_expect(_read(path) == original, "failed replacement should restore the guarded original bytes")
	var committed := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(committed.get("outcome") == Tools.SafeWriteOutcome.COMMITTED_SUCCESS, "a clean replacement should have an explicit committed-success outcome")
	_expect(_read(path) == candidate, "a committed-success outcome should match the destination bytes")
	var reset := Tools._write_file_safely(path, original, candidate.sha256_text(), true)
	_expect(reset.get("outcome") == Tools.SafeWriteOutcome.COMMITTED_SUCCESS, "the successful replacement fixture should reset cleanly")

	Tools._set_replacement_test_faults({"replacement_failure": 1, "restore_failure": 1})
	var recovery := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(recovery.get("outcome") == Tools.SafeWriteOutcome.RECOVERY_FAILURE, "failed replacement and restore should have an explicit recovery-failure outcome")
	_expect(not FileAccess.file_exists(path), "a restore failure must not claim that either destination state was committed")
	var recovery_artifacts := _replacement_artifacts(ProjectSettings.globalize_path(_fixture_path))
	var recovery_backup := ""
	for artifact in recovery_artifacts:
		if artifact.get_file().begins_with(".orca_backup_"):
			recovery_backup = artifact
	_expect(not recovery_backup.is_empty(), "restore failure should retain the guarded recovery copy")
	if not recovery_backup.is_empty():
		_expect(DirAccess.rename_absolute(recovery_backup, ProjectSettings.globalize_path(path)) == OK, "the test should restore the retained recovery copy")

	Tools._set_replacement_test_faults({"backup_cleanup_failure": 1})
	var warning := Tools._write_file_safely(path, candidate, original.sha256_text(), true)
	_expect(warning.get("outcome") == Tools.SafeWriteOutcome.COMMITTED_CLEANUP_WARNING, "backup cleanup failure should be classified as committed with a warning")
	_expect(_read(path) == candidate, "cleanup failure must still expose the committed candidate bytes")
	_remove_replacement_artifacts(ProjectSettings.globalize_path(_fixture_path))
	_write(path, original)

	for fault in ["post_write_reread_failure", "post_write_hash_mismatch", "post_write_validation_failure"]:
		var proposal := Tools.prepare_file_patch("fault_" + fault, path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "candidate"}])
		_expect(proposal.get("success", false), fault + " fixture should prepare")
		Tools._set_replacement_test_faults({fault: 1})
		var result := Tools.apply_file_edit(proposal)
		_expect(result.begins_with("Error:") and result.contains("original disk state was restored"), fault + " should report verified guarded rollback")
		_expect(_read(path) == original, fault + " should restore the exact original bytes")

	var rollback_recovery_proposal := Tools.prepare_file_patch("rollback_recovery", path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "candidate"}])
	Tools._set_replacement_test_faults({"post_write_validation_failure": 1, "replacement_failure_on_write_2": 1, "restore_failure": 1})
	var rollback_recovery_result := Tools.apply_file_edit(rollback_recovery_proposal)
	_expect(rollback_recovery_result.begins_with("Recovery required:") and rollback_recovery_result.contains("Replacement failed and the original could not be restored. Recovery copy:"), "rollback recovery failure should immediately surface its exact recovery-copy message")
	_expect(rollback_recovery_proposal.get("recovery_required", false) and not rollback_recovery_proposal.get("exact_applied_state", true), "rollback recovery failure should retain explicit uncertain proposal state")
	var rollback_backup := rollback_recovery_result.get_slice("Recovery copy: ", 1).get_slice(" ", 0)
	_expect(not rollback_backup.is_empty() and FileAccess.file_exists(rollback_backup), "rollback recovery failure should retain the reported recovery copy")
	if not rollback_backup.is_empty():
		DirAccess.remove_absolute(rollback_backup)
	_write(path, original)

	var accumulated_warning_proposal := Tools.prepare_file_patch("accumulated_warnings", path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "candidate"}])
	Tools._set_replacement_test_faults({"backup_cleanup_failure": 2, "post_write_validation_failure": 1})
	var accumulated_warning_result := Tools.apply_file_edit(accumulated_warning_proposal)
	_expect(accumulated_warning_result.begins_with("Error:") and accumulated_warning_result.count("Replacement succeeded") == 2, "terminal rollback results should surface cleanup warnings from both initial and rollback writes")
	_expect(accumulated_warning_proposal.get("cleanup_required", false) and not accumulated_warning_proposal.get("recovery_required", false), "accumulated cleanup warnings should not become recovery uncertainty")
	_expect(_read(path) == original, "cleanup-warning accumulation should preserve successful guarded rollback")
	_remove_replacement_artifacts(ProjectSettings.globalize_path(_fixture_path))

	var unsafe_proposal := Tools.prepare_file_patch("unsafe_rollback", path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "candidate"}])
	Tools._set_replacement_test_faults({"post_write_independent_change": 1})
	var unsafe_result := Tools.apply_file_edit(unsafe_proposal)
	_expect(unsafe_result.begins_with("Recovery required:") and unsafe_result.contains("preserved"), "an unverifiable destination should block rollback and require recovery")
	_expect(_read(path) == "independent fault-injected bytes\n", "unsafe rollback handling must preserve independently changed destination bytes")
	_expect(unsafe_proposal.get("recovery_required", false), "unsafe rollback preservation should mark the proposal for recovery")
	_write(path, original)

	var warning_proposal := Tools.prepare_file_patch("cleanup_warning", path, original.sha256_text(), [{"start_line": 1, "end_line": 1, "replacement": "candidate"}])
	Tools._set_replacement_test_faults({"backup_cleanup_failure": 1})
	var warning_result := Tools.apply_file_edit(warning_proposal)
	_expect(warning_result.begins_with("Cleanup required:") and warning_result.contains("Applied"), "a committed cleanup warning must not be reported as an ordinary apply failure")
	_expect(_read(path) == candidate, "the public apply result should retain committed bytes after a cleanup warning")
	_expect(warning_proposal.get("cleanup_required", false) and not warning_proposal.get("recovery_required", false), "cleanup warnings must not activate recovery validation bypasses")
	_remove_replacement_artifacts(ProjectSettings.globalize_path(_fixture_path))
	warning_proposal.erase("cleanup_required")
	warning_proposal.erase("cleanup_warnings")
	Tools._clear_replacement_test_faults()
	_expect(Tools.revert_file_edit(warning_proposal).begins_with("Reverted"), "cleanup-warning candidate should remain safely revertible")


func _tool_names(definitions: Array) -> PackedStringArray:
	var names := PackedStringArray()
	for definition in definitions:
		names.append(str(definition.get("function", {}).get("name", "")))
	return names


func _tool_definition(definitions: Array, name: String) -> Dictionary:
	for definition in definitions:
		if str(definition.get("function", {}).get("name", "")) == name:
			return definition
	return {}


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_expect(file != null, "fixture file should open for writing: " + path)
	if file != null:
		file.store_string(content)
		file.close()


func _read(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	_expect(file != null, "fixture file should open for reading: " + path)
	if file == null:
		return ""
	var content := file.get_as_text()
	file.close()
	return content


func _has_replacement_artifacts(path: String) -> bool:
	var directory := DirAccess.open(path)
	if directory == null:
		return false
	directory.include_hidden = true
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		if name.contains(".orca_tmp_") or name.contains(".orca_backup_"):
			directory.list_dir_end()
			return true
		name = directory.get_next()
	directory.list_dir_end()
	return false


func _replacement_artifacts(path: String) -> PackedStringArray:
	var artifacts := PackedStringArray()
	var directory := DirAccess.open(path)
	if directory == null:
		return artifacts
	directory.include_hidden = true
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		if name.contains(".orca_tmp_") or name.contains(".orca_backup_"):
			artifacts.append(path.path_join(name))
		name = directory.get_next()
	directory.list_dir_end()
	return artifacts


func _remove_replacement_artifacts(path: String) -> void:
	for artifact in _replacement_artifacts(path):
		DirAccess.remove_absolute(artifact)


func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	directory.include_hidden = true
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		var child := path.path_join(name)
		if directory.current_is_dir() and not directory.is_link(name):
			_remove_tree(child)
		else:
			DirAccess.remove_absolute(child)
		name = directory.get_next()
	directory.list_dir_end()
	DirAccess.remove_absolute(path)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _finish() -> void:
	if _failures.is_empty():
		print("tools_test: PASS")
		quit(0)
		return
	for failure in _failures:
		printerr("tools_test: ", failure)
	quit(1)
