@tool
extends "res://tests/editor_test_case.gd"

const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Account = preload("res://addons/orca/scripts/account_service.gd")
const Cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
const Probe = preload("res://addons/orca/scripts/agent_compatibility_probe.gd")
const Endpoint = preload("res://addons/orca/scripts/endpoint_policy.gd")
const Protocol = preload("res://addons/orca/scripts/responses_protocol.gd")
const Images = preload("res://addons/orca/scripts/image_attachments.gd")
const Capability = preload("res://addons/orca/scripts/image_capability.gd")
const Budget = preload("res://addons/orca/scripts/context_budget.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const Journal = preload("res://addons/orca/scripts/project_change_journal.gd")
const Config = preload("res://addons/orca/scripts/config.gd")
const ApiClient = preload("res://addons/orca/scripts/api_client.gd")
const Placement = preload("res://tests/scene_instance_editor_test.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const References = preload("res://addons/orca/scripts/asset_reference_folders.gd")
const Commands = preload("res://addons/orca/scripts/configured_commands.gd")
const NativeHelper = preload("res://addons/orca/scripts/native_helper_service.gd")
const COIN := "res://instance_coin.tscn"

class MemoryAccount extends Account:
	func _ready() -> void: pass
	func connected() -> bool: return true
	func identity() -> String: return "cloud-parity-account".sha256_text()
	func authorization(_expected: String = "") -> Dictionary: return {"success": true, "token": "synthetic-parity-token"}
	func refresh_account() -> void: pass

class ProfileController extends Controller:
	var profile := {}
	func _capture_provider_config() -> Dictionary: return profile.duplicate(true)

class BudgetController extends ProfileController:
	func _asset_helper_executable() -> String: return NativeHelper.installed_executable()

class SnapshotMcp extends Node:
	func snapshot() -> Dictionary:
		return {"servers": {"fixture-reader": {"name": "Connected fixture library", "profile": "generic",
			"operations": ["catalog"], "inspection_tools": []}}}

class ReplyApi extends Harness.TestApi:
	var profile := {}
	func reply(content: String, calls: Array = []) -> void:
		var items := [{"id": "rs_%d" % requests.size(), "type": "reasoning", "summary": [], "encrypted_content": "private-parity-state"}]
		if not content.is_empty():
			items.append({"id": "msg_%d" % requests.size(), "type": "message", "role": "assistant", "content": [{"type": "output_text", "text": content}]})
		for call in calls:
			items.append({"id": "fc_" + call["id"], "type": "function_call", "call_id": call["id"], "name": call["function"]["name"], "arguments": call["function"]["arguments"]})
		var response: Dictionary
		if profile["provider"] == "orca_cloud":
			var message := {"role": "assistant", "content": content, "reasoning_content": JSON.stringify({"items": items})}
			if not calls.is_empty(): message["tool_calls"] = calls
			response = {"model": profile["model"], "choices": [{"message": message}], "usage": {"prompt_tokens": 20, "completion_tokens": 2}}
		else:
			response = Protocol.completion({"status": "completed", "model": profile["model"], "output": items, "usage": {"input_tokens": 20, "output_tokens": 2}}, profile)["response"]
		response["requested_model"] = profile["model"]
		response["requested_api_url"] = profile["base_url"]
		busy = false
		request_completed.emit(requests[-1]["id"], response)

var failures := PackedStringArray()
var controller: ProfileController
var api: ReplyApi
var store
var session := {}
var service: Harness.HeadlessService
var activity: Array[Dictionary] = []
var call_serial := 0
var reference_names: Array = []
var reference_scene_parameters := {}


func _init() -> void: call_deferred("_run")


func _run() -> void:
	await _settle()
	_write(COIN, Placement.COIN_SOURCE)
	_write("res://instance_platform.tscn", '[gd_scene format=3]\n[node name="Platform" type="AnimatableBody2D"]\n[node name="Visual" type="Node2D" parent="."]\n')
	_write("res://instance_manager.gd", "extends Node\nvar score := 0\nfunc add_point() -> void:\n\tscore += 1\n")
	_write("res://instance_coin.gd", "extends Area2D\n@onready var game_manager: Node = %GameManager\n@onready var animation_player: AnimationPlayer = $AnimationPlayer\nfunc _on_body_entered(_body) -> void:\n\tgame_manager.add_point()\n\tanimation_player.play(\"pickup\")\n")
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.GOLD)
	_expect(image.save_png("res://instance_coin.png") == OK, "owned native image fixture saves")
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_8_BITS
	sound.mix_rate = 22050
	var samples := PackedByteArray()
	samples.resize(128)
	samples.fill(128)
	sound.data = samples
	_expect(sound.save_to_wav("res://instance_coin.wav") == OK, "owned native audio fixture saves")
	EditorInterface.get_resource_filesystem().scan()
	await _settle()
	# Both routes must see the same local integrations used by the budget fixture.
	var directory := OS.get_data_dir().path_join("budget fixture")
	DirAccess.make_dir_recursive_absolute(directory)
	_expect(References.add("budget-fixture", directory).is_empty(), "the fixture has an approved reference folder")
	_expect(Commands.save("budget-fixture", OS.get_executable_path(), directory, PackedStringArray(["--version"]), 5).is_empty(),
		"the fixture has a configured command")
	for route in ["azure", "orca_cloud"]:
		await _route(route)
	Config.set_project_edit_default(false)
	for failure in failures: printerr("cloud_context_editor_test: ", failure)
	print("cloud_context_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _route(route: String) -> void:
	var game := "res://parity_" + route + ".tscn"
	_write(game, Placement.GAME_SOURCE)
	EditorInterface.get_resource_filesystem().scan()
	await _settle()
	EditorInterface.open_scene_from_path(game)
	await _settle()
	var scene := EditorInterface.get_edited_scene_root() as Node2D
	var layer := scene.get_node("Tiles") as TileMapLayer
	var atlas := TileSetAtlasSource.new()
	atlas.texture = load("res://instance_coin.png")
	atlas.texture_region_size = Vector2i(16, 16)
	atlas.create_tile(Vector2i.ZERO)
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(16, 16)
	tiles.add_source(atlas, 0)
	layer.tile_set = tiles
	for y in 20:
		for x in 120: layer.set_cell(Vector2i(x, y), 0, Vector2i.ZERO)
	EditorInterface.save_scene_as(game, false)
	await _settle()
	var saved := FileAccess.get_file_as_string(game)
	_expect(saved.to_utf8_buffer().size() > 32000, "real packed native level must exercise large-source context")
	controller = ProfileController.new()
	if route == "orca_cloud":
		var account := MemoryAccount.new()
		root.add_child(account)
		account.models = Cloud.normalize_catalog({"data": [{"id": "gpt-6-1-sol", "name": "Sol fixture", "context_window": 1050000, "max_output_tokens": 128000, "input_modalities": ["text", "image"], "effort": {"supported_levels": ["default"]}, "orca": {"protocol": "chat_completions", "upstream_protocol": "responses", "tools": true, "continuation_style": "reasoning_content", "capability_version": "parity-v4", "availability": "available", "access": {"allowed": true}, "agent": {"status": "operator_verified", "capability_version": "parity-v4", "tool_contract": "orca-tools-v1"}, "context_budget": {"version": "utf8-conservative-v2", "text_bytes_per_token": 3, "message_overhead": 32, "tool_overhead": 64, "image_tokens": 16384, "opaque_reasoning_bytes": true, "projection": "responses-v1", "max_input_tokens": 922000, "max_messages": 512}, "project_code_navigation": true, "focused_inspection": true, "project_exploration": true, "scene_authoring": true, "scene_instances": true, "instance_removal": true, "local_asset_import": true, "project_files": true, "asset_references": true, "configured_commands": true}}]})
		account.models[0].merge({"grouped_deletion": true, "live_sprite_addition": true, "text_attachments": true}, true)
		if OS.has_environment("ORCA_TEST_SOL_CATALOG"):
			var catalog = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ORCA_TEST_SOL_CATALOG")))
			account.models = Cloud.normalize_catalog(catalog) if typeof(catalog) == TYPE_DICTIONARY else []
		controller.account_service = account
		controller.profile = account.profile_config("gpt-6-1-sol")
		await _test_32k_editor_budget(controller.profile, account)
	else:
		controller.profile = {"provider": "azure", "base_url": "https://parity-fixture.openai.azure.com/openai/v1", "model": "gpt-6.1-sol", "api_key": "synthetic-foundry-key", "api_mode": "responses", "continuation_style": "standard"}
		controller.profile["confirmed_origin"] = Endpoint.inspect_base_url(controller.profile["base_url"])["origin"]
		var bound := Probe.create_binding(controller.profile)
		if not bound.get("success", false):
			_expect(false, "synthetic Foundry binding failed: " + str(bound.get("error", "")))
			controller.free()
			return
		var binding: Dictionary = bound["binding"]
		binding["enabled"] = true
		controller.profile["agent_compatibility"] = binding
		controller.profile["image_input_override"] = {"binding": Capability.binding(controller.profile), "enabled": true}
	root.add_child(controller)
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	api = ReplyApi.new()
	api.profile = controller.profile.duplicate(true)
	controller.set_api_client_for_testing(api)
	store = Store.new("user://cloud_parity_" + route)
	session = store.create_session(1, route, controller.profile["model"])
	controller.script_change_writer = _checkpoint
	controller.project_change_writer = _checkpoint
	activity.clear()
	controller.tool_execution_completed.connect(func(_turn, _id, _name, result, _duration): activity.append(result.duplicate(true)))
	service = Harness.HeadlessService.new()
	root.add_child(service)
	controller.game_process_service = service
	_expect(Config.set_project_edit_default(true), "explicit fixture user choice stores the exact project grant")
	controller.apply_project_edit_default()
	_expect(controller.project_auto_apply_enabled(), "both routes acquire the same exact-project grant")
	var screenshot := Image.create(640, 360, false, Image.FORMAT_RGBA8)
	screenshot.fill(Color.DARK_BLUE)
	screenshot.fill_rect(Rect2i(280, 192, 200, 16), Color.SADDLE_BROWN)
	screenshot.fill_rect(Rect2i(276, 164, 208, 2), Color.RED)
	screenshot.fill_rect(Rect2i(276, 214, 208, 2), Color.RED)
	var attachment: Dictionary = Images.prepare_image(screenshot)["image"]
	_expect(controller.send_user_message("Place five coins over the circled bridge and record the placement in parity notes", [attachment]), "image Work turn starts through " + route)
	await _settle()
	var names: Array = api.requests[-1]["tools"].map(func(tool): return tool["function"]["name"])
	if reference_names.is_empty():
		reference_names = names
	else:
		var cloud_only := names.filter(func(name): return name not in reference_names)
		var foundry_only := reference_names.filter(func(name): return name not in names)
		_expect(names == reference_names,
			"Cloud and direct Foundry expose the same project tool vocabulary (Cloud only: %s; Foundry only: %s)" % [str(cloud_only), str(foundry_only)])
	await _call("find_project_files", {"pattern": "*coin*"})
	await _call("read_file", {"filepath": game})
	_expect(activity[-1].get("data", {}).get("model_truncated", false), "bulk packed scene data is explicitly bounded for " + route)
	await _call("read_file", {"filepath": COIN})
	await _call("inspect_editor_scene", {"scope": "scene", "scene_path": game, "max_depth": 2, "include_properties": false})
	for index in 5:
		await _call("read_file", {"filepath": game, "start_line": 1, "end_line": 1})
		var hash := str(activity[-1].get("data", {}).get("sha256", ""))
		await _call("propose_scene_changes", {"scene_path": game, "base_hash": hash, "operations": [{"operation": "instantiate_child_scene", "parent_path": "./Coins", "node_name": "BridgeCoin%d" % index, "child_scene_path": COIN, "child_hash": _hash(COIN), "position": {"type": "Vector2", "x": 300 + index * 32, "y": 174}}]})
		var coin := scene.get_node_or_null("Coins/BridgeCoin%d" % index) as Area2D
		_expect(coin != null and coin.position == Vector2(300 + index * 32, 174) and coin.owner == scene, "real linked coin %d applies through %s" % [index, route])
		_expect(not controller._loop_final_request and not api.requests[-1]["tools"].is_empty(), "ordinary placement continues with tools instead of premature finalization")
		_expect(controller._last_request_budget["context_limit"] == 1050000 and controller._last_request_budget["input_budget"] == 913808, "both routes honor verified total/input capacities")
	var notes := "res://parity_notes_" + route + ".md"
	await _call("apply_patch", {"filepath": notes, "base_hash": "", "edits": [{"start_line": 1, "end_line": 0, "replacement": "Five linked coins placed over the bridge."}]})
	_expect(FileAccess.get_file_as_string(notes).contains("Five linked coins") and store.load_session(session["id"]).get("project_changes", []).size() >= 1, "automatic disk writes retain actual durable source checkpoints")
	await _scene_history_shortcut(false)
	_expect(not scene.has_node("Coins/BridgeCoin4") and scene.has_node("Coins/BridgeCoin3"), "native Undo removes only the final coin")
	_expect(game in EditorInterface.get_unsaved_scenes(), "Undo from the saved placement marks the scene dirty")
	await _scene_history_shortcut(true)
	_expect(scene.has_node("Coins/BridgeCoin4"), "native Redo restores the same linked placement")
	_expect(game not in EditorInterface.get_unsaved_scenes(), "Redo back to the saved placement marks the scene clean")
	EditorInterface.save_scene_as(game, false)
	await _settle()
	api.reply("Added five coins over the bridge.")
	await _idle()
	_expect(service.launches == 1 and controller._startup_check.status == "passed", "saved coin placement receives a real startup check through " + route + ": " + controller._startup_check.summary())
	_expect(not JSON.stringify(controller.snapshot_session_state()).contains("private-parity-state"), "private continuation never enters persisted conversation data")
	_expect(controller.send_user_message("What did you do?"), "same-conversation follow-up starts")
	await _settle()
	_expect(JSON.stringify(api.requests[-1]["messages"]).contains("Added five coins"), "follow-up retains the preceding task outcome")
	api.reply("Five coins were placed; the startup check passed.")
	await _idle()
	await _remove_group(game, scene)
	if route == "orca_cloud":
		await _inspect_large_text()
		await _legacy_pressure_and_restore(game, attachment)
	controller.set_auto_apply_enabled(false)
	if route == "orca_cloud": controller.account_service.queue_free()
	controller.queue_free()
	service.queue_free()
	await _settle()
	store.delete_all_sessions()


func _inspect_large_text() -> void:
	var log := "Private unrequested prelude.\n".repeat(3000) + "E347: checkpoint reached\n"
	var draft: Dictionary = controller.attachments.capture("trace.log", log, log.to_utf8_buffer().size())["file"]
	controller.set_mode(Controller.AgentMode.PLAN)
	var count := api.requests.size()
	_expect(controller.send_user_message("Find E347 in the attached log.", [], [], [draft]), "managed Plan accepts a large text attachment")
	await _settle()
	if api.requests.size() != count + 1: return
	var ids := controller.attachments.active_ids(controller._active_turn_id)
	_expect(ids.size() == 1, "managed Plan binds one current snapshot")
	if ids.size() != 1: return
	var id: String = ids[0]
	await _call("inspect_attachment", {"action": "search", "id": id, "query": "E347", "start_line": 3001})
	var request: Dictionary = api.requests.back()
	var history: Array = request["messages"]
	var active_user := Images.latest_user_index(history)
	var outgoing := ApiClient.build_request_body(history, request["tools"], request["config"], true, active_user)
	var wire := JSON.stringify(outgoing.get("body", {}))
	_expect(outgoing.get("success", false) and wire.contains("checkpoint reached") and not wire.contains("Private unrequested prelude.")
		and not request["tools"].any(func(tool): return tool.function.name == "apply_patch"),
		"managed Plan wire includes only the requested line and read-only tools")
	if OS.has_environment("ORCA_TEST_SOL_ATTACHMENT_BODY"):
		_write(OS.get_environment("ORCA_TEST_SOL_ATTACHMENT_BODY"), wire)
	api.reply("E347 is on line 3001.")
	await _idle()
	controller.set_mode(Controller.AgentMode.BUILD)


func _remove_group(game: String, scene: Node2D) -> void:
	var manager := EditorInterface.get_editor_undo_redo()
	var coins := scene.get_node("Coins")
	var original := coins.get_node("Coin") as Node2D
	var before := coins.get_children()
	var paths := []
	for i in 5: paths.append("./Coins/BridgeCoin%d" % i)
	var args := {"scene_path": game, "base_hash": _hash(game), "operations": [{"operation": "remove_node", "node_paths": paths}]}
	var pending := Tools.prepare_reviewed_change("propose_scene_changes", "stale", args)
	_expect(pending.get("success", false), "group removal prepares: " + str(pending.get("error", "")))
	if not pending.get("success", false): return
	_expect(pending._editor_transaction.apply(pending, func(): return false).begins_with("Error:") and coins.get_children() == before, "denied review does not detach any nodes")
	var altered := pending.duplicate(true)
	altered.scene_summary.paths[0] = "./Coins/Coin"
	_expect(pending._editor_transaction.apply(altered, func(): return true).begins_with("Error:"), "mutated removal review is rejected")
	var invalid := args.duplicate(true)
	invalid.operations[0].node_paths.append("./Coins/Coin/CollisionShape2D")
	_expect(not Tools.prepare_reviewed_change("propose_scene_changes", "internal", invalid).success and coins.get_children() == before, "one invalid prefab-internal target rejects the whole group")
	manager.create_action("Move original coin independently", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(original, "position", Vector2(45, 55))
	manager.add_undo_property(original, "position", original.position)
	manager.add_do_property(before.back(), "name", "UnsavedCoin")
	manager.add_undo_property(before.back(), "name", before.back().name)
	manager.commit_action()
	_expect(pending._editor_transaction.apply(pending, func(): return true).begins_with("Conflict:"), "a stale review cannot overwrite a newer action")
	pending._editor_transaction.dispose_pending()
	paths[4] = "./Coins/UnsavedCoin"
	if controller.profile.provider == "orca_cloud": EditorInterface.open_scene_from_path("res://parity_azure.tscn")
	EditorInterface.edit_script(load("res://instance_coin.gd"))
	EditorInterface.set_main_screen_editor("Script")
	_expect(controller.send_user_message("Remove just the five bridge coins. Do not run."), "removal follow-up starts from script view")
	await _settle()
	var schema: Dictionary = api.requests[-1].tools.filter(func(t): return t.function.name == "propose_scene_changes")[0].function.parameters
	_expect(schema.properties.operations.items.properties.has("node_paths"), "the provider receives grouped live removal")
	if controller.profile.provider == "azure":
		reference_scene_parameters = schema.duplicate(true)
		var fields: Dictionary = reference_scene_parameters.properties.operations.items.properties
		_expect("add_sprite_2d" in fields.operation.enum and fields.has("texture_path") and fields.has("scale"),
			"Foundry advertises the native open-scene Sprite2D operation")
	else:
		_expect(schema == reference_scene_parameters, "Cloud and direct Foundry offer the same scene operations")
		var file_tool: Dictionary = api.requests[-1].tools.filter(func(t): return t.function.name == "propose_file_operation")[0]
		_expect(file_tool.function.parameters.properties.has("related_paths"), "managed Work receives grouped project file review")
		if OS.has_environment("ORCA_TEST_SOL_TOOLS"):
			_write(OS.get_environment("ORCA_TEST_SOL_TOOLS"), JSON.stringify(api.requests[-1].tools))
	await _call("propose_scene_changes", args)
	_expect(coins.get_children() == [original] and original.position == Vector2(45, 55), "group removal preserves original and unrelated edit: " + str(controller.message_history[-1]).left(1024))
	_expect(_hash(game) == args.base_hash, "earlier dirty work never gets automatically saved")
	api.reply("Removed the five linked instances. Save pending.")
	await _idle()
	if coins.get_child_count() != 1: return
	await _scene_history_shortcut(false)
	_expect(coins.get_children() == before and original.position == Vector2(45, 55), "one Undo restores exact nodes/order and leaves unrelated edits intact")
	for n in before: _expect(n.owner == scene and n.get_node("CollisionShape2D").owner == n, "native Undo restores level and prefab ownership")
	await _scene_history_shortcut(true)
	_expect(coins.get_children() == [original], "one Redo removes exactly the same group")
	await _scene_history_shortcut(false)
	var fresh := Tools.prepare_reviewed_change("propose_scene_changes", "inverse", args)
	_expect(fresh.get("success", false), "restored placements accept a fresh review")
	if not fresh.get("success", false): return
	var transaction = fresh._editor_transaction
	_expect(transaction.apply(fresh, func(): return true).begins_with("Applied in editor:"), "fresh reviewed group applies atomically")
	EditorInterface.save_scene_as(game, false)
	await _settle()
	var saved := FileAccess.get_file_as_string(game)
	_expect(not saved.contains("BridgeCoin") and not saved.contains("UnsavedCoin") and saved.contains('[node name="Coin"'), "public saving persists just the reviewed placements' absence")
	transaction.record_saved_state(preload("res://addons/orca/scripts/editor_scene_save.gd").capture_receipt(game))
	var result: String = transaction.revert(func(): return true)
	_expect(result.begins_with("Reverted in editor:") and coins.get_children() == before, "guarded card inverse restores saved group: " + result)
	EditorInterface.save_scene_as(game, false)
	await _settle()


func _test_32k_editor_budget(profile: Dictionary, account: MemoryAccount) -> void:
	var script_path := "res://budget_excerpt.gd"
	_write(script_path, "extends Node\n" + ("# Selected budget_excerpt_fixture code with ordinary editor context.\n").repeat(70))
	var script := ResourceLoader.load(script_path, "Script") as Script
	EditorInterface.edit_script(script, 30, 1, true)
	await _settle()
	var active_editor := EditorInterface.get_script_editor().get_current_editor()
	var code := active_editor.get_base_editor() as CodeEdit if active_editor != null else null
	_expect(code != null and EditorInterface.get_script_editor().get_current_script() == script, "open an ordinary real script before Work budgeting")
	if code == null: return
	code.select(10, 0, 35, 0)
	var scene := EditorInterface.get_edited_scene_root()
	EditorInterface.get_selection().add_node(scene.get_node("Coins"))
	_expect(str(EditorContext.capture().get("active_script", {}).get("excerpt", "")).to_utf8_buffer().size() >= 1457,
		"the real capture contains a useful source excerpt")
	for window in [32768, 65536]:
		var work := BudgetController.new()
		var mcp := SnapshotMcp.new()
		work.add_child(mcp)
		work.mcp_service = mcp
		work.account_service = account
		work.profile = profile.duplicate(true)
		work.profile.merge({"hosted_context_window": window, "hosted_output_tokens": 8192, "hosted_asset_references": true,
			"hosted_configured_commands": true, "hosted_mcp_inspection": true, "hosted_external_text_save": true,
			"hosted_live_sprite_texture": true}, true)
		work.profile["hosted_context_policy"]["max_input_tokens"] = window
		root.add_child(work)
		var transport := Harness.TestApi.new()
		work.set_api_client_for_testing(transport)
		_expect(work.send_user_message("hi"), "a synthetic hosted Work turn is admitted to local budgeting")
		print("Selected editor context / %d Work budget: %d/%d" % [window, work._last_request_budget.get("estimated_tokens", 0), work._last_request_budget.get("input_budget", 0)])
		_expect(transport.requests.size() == 1, "real selected source and integrations still permit a %d Work greeting: %s" % [window, str(work._last_request_budget)])
		if transport.requests.size() == 1:
			var request: Dictionary = transport.requests[0]
			var names: Array = request["tools"].map(func(tool): return tool["function"]["name"])
			var messages := JSON.stringify(request["messages"])
			_expect(request["messages"][-1].get("content") == "hi" and messages.contains("Orca Agent Guide")
				and "find_reference_assets" in names and "run_configured_command" in names and "inspect_mcp" in names,
				"budgeting preserves the exact user turn, root guidance and connected tools")
			_expect(messages.contains("automatic context was omitted") if window == 32768 else
				messages.contains("budget_excerpt_fixture") and messages.contains("Connected fixture library"),
				"only the pressured profile omits optional context and reports it")
			transport.complete({"content": "Hello."})
		work.queue_free()
		await _settle()
	EditorInterface.get_selection().clear()
	EditorInterface.get_script_editor().close_file(script_path)
	EditorInterface.set_main_screen_editor("2D")


func _legacy_pressure_and_restore(game: String, attachment: Dictionary) -> void:
	# Exercise the actual legacy 64k interruption path with two exact packed
	# source reads, then a follow-up and a fresh controller restoration. The full
	# capacity workflow above is separately required to finish real placement.
	var account := controller.account_service as MemoryAccount
	account.models[0]["context_window"] = 65536
	account.models[0]["context_budget"]["max_input_tokens"] = 65536
	controller.profile = account.profile_config("gpt-6-1-sol")
	api.profile = controller.profile.duplicate(true)
	var packed_line := 0
	var lines := FileAccess.get_file_as_string(game).split("\n")
	for index in lines.size():
		if Tools._is_packed_serialized_line(lines[index]) and lines[index].to_utf8_buffer().size() > 4096:
			packed_line = index + 1
			break
	_expect(packed_line > 0, "legacy pressure fixture has an exact packed line")
	if packed_line <= 0: return
	var goal := "Add five more coins above the bridge"
	_expect(controller.send_user_message(goal, [attachment]), "legacy image turn starts")
	await _settle()
	await _call("read_file", {"filepath": game, "start_line": packed_line, "end_line": packed_line})
	if not controller._loop_final_request:
		await _call("read_file", {"filepath": game, "start_line": packed_line, "end_line": packed_line})
	_expect(controller._loop_final_request and controller._loop_final_trigger_reason == Controller.LOOP_TRIGGER_CONTEXT_PRESSURE, "completed legacy tool groups enter a distinct context-pressure finalization")
	_expect(api.requests[-1]["tools"].is_empty(), "legacy pressure makes one no-tools request")
	api.reply("Terrain inspected; the extra five coins were not added.")
	await _idle()
	_expect(controller.send_user_message("Why did you stop?"), "follow-up after pressure remains available without a checklist")
	await _settle()
	var outgoing := JSON.stringify(api.requests[-1]["messages"])
	_expect(outgoing.contains(goal) and outgoing.contains("Stopped this turn: context-window pressure"), "follow-up receives the original goal and the actual controller reason")
	_expect(not outgoing.contains(lines[packed_line - 1]), "historical packed source is omitted as a complete turn, not replayed")
	api.reply("The local context budget stopped work before adding extra coins.")
	await _idle()
	var snapshot := controller.snapshot_session_state()
	var candidate := session.duplicate(true)
	candidate["continuation"] = snapshot["continuation"]
	candidate["usage"] = snapshot["usage"]
	var saved: Dictionary = store.save_session(candidate)
	_expect(saved.get("success", false), "compacted goal and report persist normally")
	if not saved.get("success", false): return
	var loaded: Dictionary = store.load_session(session["id"])
	_expect(controller.restore_session_state(1, loaded["continuation"], loaded["usage"], []), "plain bounded summaries restore without historical tool calls")
	var restored := JSON.stringify(controller.snapshot_session_state()["continuation"])
	_expect(restored.contains(goal) and restored.contains("context-window pressure"), "restoration retains goal and interruption memory")
	_expect(controller._proposals.is_empty() and controller._turn_provider_config.is_empty(), "restoration does not reconstruct native transactions or turn authority")


func _call(name: String, arguments: Dictionary) -> void:
	call_serial += 1
	var id := "parity_%d" % call_serial
	var count := api.requests.size()
	api.reply("", [{"id": id, "type": "function", "function": {"name": name, "arguments": JSON.stringify(arguments)}}])
	var deadline := Time.get_ticks_msec() + 10000
	while api.requests.size() == count and controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(api.requests.size() == count + 1, "one tool continuation follows " + name)
	_expect(controller.message_history.filter(func(message): return message.get("role") == "tool" and message.get("tool_call_id") == id).size() == 1, "one matching tool result exists for " + name)
	if controller.profile["provider"] == "azure" and api.requests.size() > count:
		_expect(Protocol.request_body(api.requests[-1]["messages"], api.requests[-1]["tools"], api.requests[-1]["config"]).get("success", false), "actual native continuation projection remains valid")


func _checkpoint(record: Dictionary) -> bool:
	var collection := "project_changes" if Journal.valid_id(record["id"]) else "script_changes"
	var records: Array = session.get(collection, []).duplicate(true)
	var found := false
	for index in records.size():
		if records[index]["id"] == record["id"]:
			records[index] = record
			found = true
			break
	if not found: records.append(record)
	var candidate := session.duplicate(true)
	candidate[collection] = records
	candidate["continuation"] = controller.snapshot_session_state()["continuation"]
	var result: Dictionary = store.save_session(candidate)
	if result.get("success", false): session = result["session"]
	return result.get("success", false)


func _idle() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	_expect(not controller.is_busy(), "bounded model turn completes")
	await _settle()


func _settle() -> void:
	for frame in 4: await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	for frame in 4: await process_frame


func _scene_history_shortcut(redo: bool) -> void:
	# Drive the editor manager so the scene action and saved-version stacks stay
	# in sync. Calling the underlying UndoRedo directly bypasses that bookkeeping.
	EditorInterface.set_main_screen_editor("2D")
	var viewport := EditorInterface.get_base_control().get_viewport()
	var focused := viewport.gui_get_focus_owner()
	if focused != null: focused.release_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_Z
	key.ctrl_pressed = true
	key.shift_pressed = redo
	key.pressed = true
	viewport.push_input(key)
	key = key.duplicate()
	key.pressed = false
	viewport.push_input(key)
	await _settle()


func _hash(path: String) -> String: return FileAccess.get_file_as_string(path).sha256_text()
func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
func _expect(value: bool, label: String) -> void:
	if not value: failures.append(label)
