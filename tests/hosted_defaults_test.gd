extends SceneTree

const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Instructions = preload("res://addons/orca/scripts/project_instructions.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const LiveScene = preload("res://addons/orca/scripts/editor_scene_inspector.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")

class ReadyHostedController extends Controller:
	# Simulate the already-authenticated snapshot and ready helper; the
	# actual prompt and schema list come from the controller's normal path.
	func _profile_allows_tools(_profile: Dictionary) -> bool: return true
	func _turn_allows_external_save() -> bool: return _turn_provider_config.get("hosted_external_text_save") == true
	func _asset_helper_executable() -> String: return "verified-helper-fixture"
	var sent := {}
	func _send_hosted_request(_turn: int, request_id: int, definitions: Array) -> void:
		_on_api_request_prepared(request_id)
		sent = {"messages": message_history.duplicate(true), "tools": definitions.duplicate(true)}

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var guidance := Instructions.load_project_instructions()
	if not guidance.get("success", false) or not guidance.get("found", false):
		push_error("Hosted budget fixture requires the root AGENTS.md: " + str(guidance.get("error", "file not found")))
		quit(1)
		return
	var controller := ReadyHostedController.new()
	root.add_child(controller)
	controller._turn_provider_config = {
		"provider": "orca_cloud", "base_url": Cloud.BASE_URL, "model": "fixture",
		"hosted_identity": "catalog-fixture", "capability_version": "fixture-v1", "hosted_verified_capability": "fixture-v1",
		"hosted_agent_ready": true, "hosted_tools": true, "hosted_allowed": true, "hosted_available": true,
		"hosted_context_policy": {"version": "utf8-conservative-v2"},
		"hosted_code_navigation": true, "hosted_focused_inspection": true,
		"hosted_project_exploration": true, "hosted_scene_authoring": true, "hosted_scene_instances": true,
		"hosted_instance_removal": true, "hosted_local_asset_import": true, "hosted_project_files": true, "hosted_grouped_deletion": true,
		"hosted_live_sprite_texture": true, "hosted_external_text_save": true,
	}
	var profile := controller._turn_provider_config.duplicate()
	var primary := controller._get_system_prompt()
	var wrapped: String = Localization.response_instruction("en") + "\n\n" + guidance["wrapped_content"] \
		+ "\n\nCURRENT GODOT EDITOR CONTEXT FOR THIS TURN:\nActive scene: res://main.tscn\nSelected nodes: none"
	var tools := controller._get_tool_definitions()
	var messages := [{"role": "system", "content": primary}, {"role": "system", "content": wrapped}, {"role": "user", "content": "hi"}]
	var result := Budget.prepare(messages, tools, 32768, false, 8192, {}, profile)
	print("Hosted production-request sizes: prompt=%d guidance=%d schemas=%d estimate=%d input_budget=%d" % [primary.to_utf8_buffer().size(), wrapped.to_utf8_buffer().size(), JSON.stringify(tools).to_utf8_buffer().size(), result["estimated_tokens"], result["input_budget"]])
	var optional_fits := _optional_work_greetings(controller, messages, tools, profile)
	controller._loop_final_request = true
	var final_primary := controller._get_system_prompt()
	controller.free()
	if not result.get("success", false) or not ["import_local_asset", "propose_file_operation", "save_external_text"].all(
		func(name): return tools.any(func(tool): return tool["function"]["name"] == name)
	):
		push_error("A fresh hosted greeting must fit with real instructions and Work tools")
		quit(1)
		return
	if not optional_fits:
		push_error("Fresh hosted Work greetings must fit with reference folders and configured commands")
		quit(1)
		return
	var opaque := "opaque".repeat(6000)
	var private_estimate := Budget.estimate_tokens([{"role": "assistant", "content": "", "reasoning_content": opaque}], [], false, true, {"opaque_reasoning_bytes": true})
	if private_estimate < opaque.to_utf8_buffer().size():
		push_error("Opaque continuation must keep its full byte pressure")
		quit(1)
		return
	var scene := Node2D.new()
	scene.name = "SceneBudgetFixture"
	for index in 40:
		var control := Control.new()
		control.name = "Panel%d" % index
		scene.add_child(control)
	var snapshot := LiveScene.snapshot(scene, [], {"scope": "scene", "max_nodes": 100, "max_depth": 8}, true, func(_path, _allow_root): return "")
	if not snapshot.get("success", false):
		scene.free()
		push_error("Live budget fixture must produce a bounded native scene snapshot")
		quit(1)
		return
	var report: Dictionary = snapshot["report"]
	var pretty := str(snapshot["content"])
	var compact := JSON.stringify(report)
	var followup := messages.duplicate(true)
	followup.append({"role": "assistant", "content": "", "tool_calls": [{"id": "live_scene", "type": "function", "function": {"name": "inspect_editor_scene", "arguments": "{\"scope\":\"scene\"}"}}]})
	followup.append({"role": "tool", "tool_call_id": "live_scene", "content": pretty})
	var pretty_budget := Budget.prepare(followup, tools, 32768, false, 8192)
	var final_followup := followup.duplicate(true)
	final_followup[0]["content"] = final_primary
	var pretty_final_budget := Budget.prepare(final_followup, [], 32768, false, 8192)
	followup[-1]["content"] = compact
	var compact_budget := Budget.prepare(followup, tools, 32768, false, 8192)
	final_followup[-1]["content"] = compact
	var compact_final_budget := Budget.prepare(final_followup, [], 32768, false, 8192)
	var current_budget := Budget.prepare(followup, tools, 65536, false, 8192)
	print("Hosted scene follow-up: readable=%d compact=%d tokens; input_budget=%d" % [pretty_budget["estimated_tokens"], compact_budget["estimated_tokens"], compact_budget["input_budget"]])
	print("Hosted scene finalization: compact=%d/%d; 64k continuation=%d/%d" % [compact_final_budget["estimated_tokens"], compact_final_budget["input_budget"], current_budget["estimated_tokens"], current_budget["input_budget"]])
	scene.free()
	if pretty_final_budget.get("success", false) or not compact_final_budget.get("success", false) or not current_budget.get("success", false) or JSON.parse_string(pretty) != JSON.parse_string(compact):
		push_error("Compact complete scene results must permit old 32k safe finalization and full 64k continuation without dropping properties, tool protocol or response reserves")
		quit(1)
		return
	if not _actual_pressure_finalization(profile, followup, final_primary):
		quit(1)
		return
	print("Hosted defaults: PASS")
	quit()


func _optional_work_greetings(controller: ReadyHostedController, messages: Array, tools: Array, profile: Dictionary) -> bool:
	var passed := true
	for scenario in ["references", "command", "both"]:
		var references: bool = scenario != "command"
		var commands: bool = scenario != "references"
		controller._turn_provider_config = profile.duplicate()
		controller._turn_provider_config["hosted_asset_references"] = references
		controller._turn_provider_config["hosted_configured_commands"] = commands
		controller._turn_asset_references = {"library": {"path": "/fixture/reference-library", "grant": "a".repeat(32)}} if references else {}
		controller._turn_commands = {}
		var command_ids: Array = []
		if commands:
			for index in (8 if scenario == "both" else 1):
				var id := "development-command-fixture-%04d" % index
				command_ids.append(id)
				controller._turn_commands[id] = {"executable": "/fixture/private-command", "directory": "/fixture/private-working-dir",
					"arguments": ["private-argument"], "timeout": 5, "revision": "b".repeat(32)}
		var outgoing := messages.duplicate(true)
		outgoing[0]["content"] = controller._get_system_prompt()
		if scenario == "both":
			outgoing[1]["content"] = str(outgoing[1]["content"]).replace("Selected nodes: none",
				"Selected nodes: Main/World/Player, Main/HUD/Score\nActive script: res://scripts/player.gd\nCaret: line 27, column 10")
		var active_tools := controller._get_tool_definitions()
		var active_names := active_tools.map(func(tool): return tool["function"]["name"])
		var expected := tools.map(func(tool): return tool["function"]["name"])
		if references: expected.append("find_reference_assets")
		if commands:
			expected.append("run_configured_command")
			var matching := active_tools.filter(func(tool): return tool["function"]["name"] == "run_configured_command")
			passed = passed and matching.size() == 1 and matching[0]["function"]["parameters"]["properties"]["command_id"]["enum"] == command_ids
		var result := Budget.prepare(outgoing, active_tools, 32768, false, 8192, {}, controller._turn_provider_config)
		print("Hosted Work with %s: %d/%d" % [scenario, result["estimated_tokens"], result["input_budget"]])
		active_names.sort()
		expected.sort()
		passed = passed and result.get("success", false) and active_names == expected
		if scenario == "both":
			var draft: Dictionary = controller.attachments.capture("trace.log", "normal line\n".repeat(6000), 72000)["file"]
			controller._turn_provider_config["hosted_text_attachments"] = true
			controller._is_running = true
			controller._active_turn_id = 1
			controller.attachments.begin(1, [draft])
			outgoing[0]["content"] = controller._get_system_prompt()
			outgoing[-1] = {"role": "user", "content": "Find the error.", "text_attachments": [draft["snapshot"].metadata]}
			var with_files := controller._get_tool_definitions()
			result = Budget.prepare(outgoing, with_files, 32768, false, 8192, {}, controller._turn_provider_config)
			print("Hosted Work with both and large text: %d/%d" % [result["estimated_tokens"], result["input_budget"]])
			passed = passed and result.get("success", false) and with_files.size() == active_tools.size() + 1 and with_files.any(func(tool): return tool.function.name == "inspect_attachment")
			var listed: Dictionary = JSON.parse_string(controller.attachments.inspect(1, {"action":"list"}).content)
			var args := {"action":"read","id":listed.files[0].id,"limit":64}
			outgoing.append({"role":"assistant", "content":"", "tool_calls":[{"id":"page","type":"function","function":{"name":"inspect_attachment","arguments":JSON.stringify(args)}}]})
			outgoing.append({"role":"tool","tool_call_id":"page","content":controller.attachments.inspect(1, args).content})
			var continuation := Budget.prepare(outgoing, with_files, 65536, false, 8192, {}, controller._turn_provider_config)
			controller._loop_final_request = true
			outgoing[0]["content"] = controller._get_system_prompt()
			var final_page := Budget.prepare(outgoing, [], 32768, false, 8192, {}, controller._turn_provider_config)
			passed = passed and continuation.success and final_page.success and final_page.messages[-1] == outgoing[-1] and not controller._attachments_allowed(1)
			controller._loop_final_request = false
			controller.attachments.clear()
			controller._is_running = false
			controller._active_turn_id = 0
	return passed


func _actual_pressure_finalization(profile: Dictionary, history: Array, compact_prompt: String) -> bool:
	var controller := ReadyHostedController.new()
	root.add_child(controller)
	controller._turn_provider_config = profile.merged({"hosted_context_window": 32768, "hosted_output_tokens": 8192})
	controller.message_history = history.duplicate(true)
	controller.message_history[-1]["content"] += "e".repeat(900)
	var pressured_history := controller.message_history.duplicate(true)
	controller._context_message_index = 1
	controller._is_running = true
	controller._active_turn_id = 1
	controller._tool_rounds = 1
	controller._turn_has_tool_history = true
	controller._turn_tool_receipts.append({"name": "inspect_editor_scene", "outcome": "completed"})
	controller._edit_permission_prompt_dirty = false
	var sent := controller._send_current_request()
	var request := controller.sent
	var passed: bool = sent and request.get("tools") == [] and request["messages"][0]["content"] == compact_prompt \
		and request["messages"].slice(2, 5) == pressured_history.slice(2, 5) and controller._last_request_budget.has("context_pressure")
	print("Actual no-tools finalization: ", controller._last_request_budget)
	controller.free()
	if not passed: push_error("A compact final reply must dispatch through the real context-pressure path with the complete tool exchange")
	return passed
