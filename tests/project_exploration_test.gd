extends SceneTree

const Tools = preload("res://addons/orca/scripts/tools.gd")
const Finder = preload("res://addons/orca/scripts/project_file_search.gd")
const Skills = preload("res://addons/orca/scripts/project_skills.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const TransportFixture = preload("res://tests/agent_controller_test.gd")

class CloudGateController extends Controller:
	func _turn_allows_tools() -> bool: return true

var failures := PackedStringArray()
var directory := ""
var skill_slug := ""
var skill_name := ""


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	directory = "res://tests/exploration_fixture_%d" % Time.get_ticks_usec()
	_write(directory.path_join("player.gd"), "extends Node\n# exact_match\n")
	_write(directory.path_join("nested/other.gd"), "extends Node\n# exact_match\n")
	_write(directory.path_join("nested/game.tscn"), "[gd_scene format=3]\n[node name=\"Game\" type=\"Node\"]\n")
	_write(directory.path_join(".godot/cache.gd"), "# exact_match\n")
	_write(directory.path_join(".git/private.gd"), "# exact_match\n")
	_test_filename_search()
	_test_text_search()
	await _test_supporting_files()
	_test_cloud_gate()
	_remove_tree(directory)
	_remove_tree("res://skills/" + skill_slug)
	if DirAccess.dir_exists_absolute("res://skills") and DirAccess.open("res://skills").get_directories().is_empty(): DirAccess.remove_absolute("res://skills")
	for failure in failures: printerr("project_exploration_test: ", failure)
	print("project_exploration_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _test_filename_search() -> void:
	_expect(Finder.matches_pattern("player.gd", "**/*.gd"), "recursive glob must include zero directory components")
	_expect(Finder.matches_pattern("nested/player.gd", "**/player.gd") and not Finder.matches_pattern("nested/player.gd", "scenes/*.gd"), "path components must constrain filename matches")
	var result := Tools.execute_tool("find_project_files", {"path": directory, "pattern": "**/*.gd"})
	var matches: Array = result.get("data", {}).get("matches", [])
	_expect(result.get("success", false) and matches.size() == 2, "filename search must find root/nested scripts and exclude editor/Git caches")
	_expect(not str(result).contains("sha256"), "filename evidence must not contain patch hashes")
	result = Tools.execute_tool("find_project_files", {"path": directory, "pattern": "*.gd", "max_results": 1})
	_expect(result.get("data", {}).get("truncation", {}).get("truncated", false), "result limits must disclose incomplete coverage")
	for pattern in ["../*.gd", "res://*.gd", "[abc].gd", "a/**b.gd"]:
		_expect(not Tools.execute_tool("find_project_files", {"path": directory, "pattern": pattern}).get("success", true), "unsupported/traversing patterns must fail")
	_expect(not Tools.execute_tool("find_project_files", {"path": "res://addons/orca", "pattern": "*.gd"}).get("success", true), "filename search must enforce plugin protection")


func _test_text_search() -> void:
	var exact := directory.path_join("player.gd")
	var result := Tools.execute_tool("search_files", {"path": exact, "query": "exact_match"})
	_expect(result.get("success", false) and result.get("data", {}).get("matches", []).size() == 1 and result["data"]["matches"][0]["filepath"] == exact, "exact-file search must never return matching sibling files")
	_write(directory.path_join("oversized.txt"), "x".repeat(Tools.MAX_SEARCH_FILE_BYTES + 1))
	var binary := FileAccess.open(directory.path_join("binary.dat"), FileAccess.WRITE)
	binary.store_buffer(PackedByteArray([98, 0, 110]))
	binary.close()
	result = Tools.execute_tool("search_files", {"path": directory, "query": "absent"})
	_expect(result.get("data", {}).get("skip_counts", {}).get("oversized") == 1 and result.get("data", {}).get("skip_counts", {}).get("binary") == 1, "skipped source classes must be counted explicitly")
	_expect(result.get("data", {}).get("truncated", false) and str(result.get("content", "")).contains("not proof of absence"), "zero matches in incomplete coverage must be qualified")
	var read := Tools.execute_tool("read_file", {"filepath": exact, "start_line": 1, "end_line": 1})
	_expect(read.get("data", {}).get("next_start_line") == 2 and str(read.get("content", "")).contains("start_line=2"), "focused reads must provide explicit continuation information")
	if OS.get_name() in ["Linux", "macOS"]:
		var link := directory.path_join("linked.gd")
		if OS.execute("ln", PackedStringArray(["-s", ProjectSettings.globalize_path(exact), ProjectSettings.globalize_path(link)])) == 0:
			result = Tools.execute_tool("search_files", {"path": directory, "query": "exact_match"})
			_expect(result.get("data", {}).get("skip_counts", {}).get("symbolic_link") == 1, "text search must disclose and omit symbolic links")
			_expect(not str(result.get("data", {}).get("matches", [])).contains("linked.gd"), "text search must never open a symbolic-link file")


func _test_supporting_files() -> void:
	skill_slug = "exploration-%d" % Time.get_ticks_usec()
	skill_name = "Exploration fixture %d" % Time.get_ticks_usec()
	var skill_root := "res://skills/" + skill_slug
	var body := "---\nname: %s\ndescription: Test supporting references\n---\nRead references/guide.md explicitly.\n" % skill_name
	_write(skill_root.path_join("SKILL.md"), body)
	_write(skill_root.path_join("references/guide.md"), "# Guide\nBounded supporting text.\n")
	_write(skill_root.path_join("references/extra.md"), "# Extra\nSeparate supporting text.\n")
	_write(skill_root.path_join("scripts/helper.py"), "raise RuntimeError('must never execute')\n")
	var loaded := Skills.load_skill(skill_name)
	_expect(loaded.get("success", false) and loaded.get("supporting_files", []).has("references/guide.md"), "selected body must list supporting relative paths")
	var reference := Skills.load_supporting_file(skill_name, "references/guide.md", loaded.get("sha256", ""))
	_expect(reference.get("success", false) and str(reference.get("content", "")).contains("Bounded supporting text"), "supporting files must be explicit bounded text reads")
	_expect(not reference.has("sha256") and not reference.has("base_hash"), "supporting source must not become a patch base")
	for path in ["../SKILL.md", "/tmp/guide.md", "res://project.godot", "references/../../project.godot"]:
		_expect(not Skills.load_supporting_file(skill_name, path, loaded.get("sha256", "")).get("success", true), "supporting paths must remain confined to the selected skill")
	var controller := Controller.new()
	root.add_child(controller)
	controller.set_mode(Controller.AgentMode.PLAN)
	var call := {"id": "support", "function": {"name": "read_project_skill_file", "arguments": JSON.stringify({"name": skill_name, "relative_path": "references/guide.md"})}}
	var result: Dictionary = await controller._execute_tool_call(call)
	_expect(result["outcome"] == "failed", "supporting read must require a body loaded in the current turn")
	await controller._execute_tool_call({"id": "body", "function": {"name": "read_project_skill", "arguments": JSON.stringify({"name": skill_name})}})
	result = await controller._execute_tool_call(call)
	_expect(result["outcome"] == "completed", "Plan may explicitly read support after the selected body")
	_write(skill_root.path_join("SKILL.md"), body + "Changed body.\n")
	result = await controller._execute_tool_call(call)
	_expect(result["outcome"] == "failed", "changed skill bodies must require explicit reloading")
	controller._clear_turn_context()
	_expect(controller._turn_loaded_skills.is_empty(), "loaded skill identities must be request-scoped")
	controller.free()
	await _test_supporting_file_retry()
	if OS.get_name() in ["Linux", "macOS"]:
		var link := skill_root.path_join("references/linked.md")
		if OS.execute("ln", PackedStringArray(["-s", ProjectSettings.globalize_path("res://project.godot"), ProjectSettings.globalize_path(link)])) == 0:
			loaded = Skills.load_skill(skill_name)
			_expect(not Skills.load_supporting_file(skill_name, "references/linked.md", loaded.get("sha256", "")).get("success", true), "supporting symlinks must be rejected")


func _test_supporting_file_retry() -> void:
	var controller := TransportFixture.ProfileController.new()
	controller.profile = {"provider": "openai", "base_url": "https://api.openai.com/v1", "api_key": "synthetic", "model": "gpt-4o"}
	root.add_child(controller)
	controller.set_mode(Controller.AgentMode.PLAN)
	var api := TransportFixture.FakeApiClient.new()
	controller.set_api_client_for_testing(api)
	var started: Array[String] = []
	controller.tool_execution_started.connect(func(_turn: int, id: String, _name: String, _args: Dictionary): started.append(id))
	_expect(controller.send_user_message("Read this fixture's references."), "start a synthetic Plan turn")
	var tools: Array = api.requests.back()["tools"]
	var definitions := tools.filter(func(tool): return tool["function"]["name"] == "read_project_skill_file")
	_expect(definitions.size() == 1 and str(definitions[0]["function"]["description"]).contains("Send alone"),
		"L07: the outgoing supporting-file schema says to send it alone")
	var body_call := _skill_call("load_skill", "read_project_skill", {"name": skill_name})
	api.complete({"choices": [{"message": {"role": "assistant", "tool_calls": [body_call]}}]})
	await process_frame
	_expect(controller._turn_loaded_skills.has(skill_name), "the real skill body loaded under this turn")

	var guide := {"name": skill_name, "relative_path": "references/guide.md"}
	var extra := {"name": skill_name, "relative_path": "references/extra.md"}
	var combined := [_skill_call("batched_guide", "read_project_skill_file", guide),
		_skill_call("batched_extra", "read_project_skill_file", extra)]
	api.complete({"choices": [{"message": {"role": "assistant", "tool_calls": combined}}]})
	await process_frame
	var retry := JSON.stringify(api.requests.back()["messages"])
	_expect(api.requests.size() == 3 and started == ["load_skill"] and not retry.contains("batched_guide")
		and not retry.contains("batched_extra"), "both calls in the unsupported batch are rejected before any read")
	_expect(retry.contains("read_project_skill_file must be the only tool call"),
		"L07: the real correction identifies the singleton supporting-file tool")
	for step in [["guide", guide, "Bounded supporting text"], ["extra", extra, "Separate supporting text"]]:
		var call := _skill_call(step[0], "read_project_skill_file", step[1])
		api.complete({"choices": [{"message": {"role": "assistant", "tool_calls": [call]}}]})
		await process_frame
		var results: Array = api.requests.back()["messages"].filter(func(message): return message.get("tool_call_id") == step[0])
		_expect(results.size() == 1 and results[0]["content"].contains(step[2]), "each standalone retry returns one exact supporting-file result")
	_expect(started == ["load_skill", "guide", "extra"], "only the body and two accepted singleton reads execute")
	api.complete({"choices": [{"message": {"role": "assistant", "content": "Done."}}]})
	await process_frame
	_expect(controller._turn_loaded_skills.is_empty() and not controller.is_busy(), "skill binding and correction expire after the turn")
	controller.free()


func _skill_call(id: String, tool_name: String, arguments: Dictionary) -> Dictionary:
	return {"id": id, "type": "function", "function": {"name": tool_name, "arguments": JSON.stringify(arguments)}}


func _test_cloud_gate() -> void:
	var controller := CloudGateController.new()
	root.add_child(controller)
	controller._turn_provider_config = {"provider": "orca_cloud", "hosted_project_exploration": "true"}
	_expect(not controller._get_tool_definitions().any(func(item): return item["function"]["name"] == "find_project_files"), "malformed capability declarations must not grant exploration tools")
	controller._turn_provider_config["hosted_project_exploration"] = true
	_expect(controller._get_tool_definitions().any(func(item): return item["function"]["name"] == "find_project_files"), "strict authenticated turn capability may expose extended exploration")
	controller.free()


func _write(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(content)
		file.close()
	else: failures.append("Could not write disposable exploration fixture")


func _remove_tree(path: String) -> void:
	var directory_handle := DirAccess.open(path)
	if directory_handle == null: return
	directory_handle.list_dir_begin()
	var name := directory_handle.get_next()
	while not name.is_empty():
		var child := path.path_join(name)
		if directory_handle.current_is_dir() and not directory_handle.is_link(name): _remove_tree(child)
		else: DirAccess.remove_absolute(child)
		name = directory_handle.get_next()
	directory_handle.list_dir_end()
	DirAccess.remove_absolute(path)


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
