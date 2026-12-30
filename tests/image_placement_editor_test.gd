@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Cloud = preload("res://addons/orca/scripts/providers/orca_cloud_provider.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")
const LEVEL := "res://scenes/game.tscn"
const PREFAB := "res://scenes/blender_logo.tscn"
const IMAGE := "res://assets/sprites/blender_logo.png"
const DIRECT_IMAGE := "res://standalone_logo.png"
const POSITION := {"type": "Vector2", "x": 120, "y": 80}
const SCALE := {"type": "Vector2", "x": 0.04, "y": 0.04}

var failures := PackedStringArray()
var view
var controller: Harness.Controller
var api := Harness.TestApi.new()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _settle()
	if not FileAccess.file_exists(LEVEL): _make_fixture()
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.CYAN)
	_expect(image.save_png(DIRECT_IMAGE) == OK, "write the unreferenced image")
	EditorInterface.get_resource_filesystem().scan()
	await _settle()
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	root.add_child(view)
	controller = view.agent_controller
	controller.set_api_client_for_testing(api)
	(get_parent() as EditorPlugin).scene_saved.connect(controller.record_editor_scene_save)
	view._on_new_session_pressed()
	EditorInterface.open_scene_from_path(LEVEL)
	await _settle()
	var scene := EditorInterface.get_edited_scene_root() as Node2D
	_expect(scene != null and scene.scene_file_path == LEVEL, "open the resource-bearing level")
	if scene != null and scene.scene_file_path == LEVEL:
		await _test_linked_image(scene)
		await _test_blocker_and_history(scene)
		await _test_direct_image(scene, image)
	if controller.is_busy(): controller.cancel_current_request()
	view.queue_free()
	await _settle()
	for failure in failures: printerr("image_placement_editor_test: ", failure)
	if failures.is_empty(): print("image_placement_editor_test: PASS")
	quit(0 if failures.is_empty() else 1)


func _test_linked_image(scene: Node2D) -> void:
	var original := FileAccess.get_sha256(LEVEL)
	var prefab_hash := FileAccess.get_sha256(PREFAB)
	var external := "user://blender_logo.png"
	var original_image := FileAccess.get_file_as_bytes(IMAGE)
	_write(external, original_image)
	_expect(view._attach_files(PackedStringArray([ProjectSettings.globalize_path(external)]), true), "attach an external copy of the existing project image using the picker path")
	_send("Can you add this logo to the scene? Do not run the game.")
	var wire := JSON.stringify(api.requests[-1]["messages"])
	_expect(wire.contains(IMAGE) and wire.contains("discover_dependencies") and not wire.contains(ProjectSettings.globalize_path(external)),
		"the provider receives the exact project match and placement guidance without the external path")
	_call("bad_shape", "propose_scene_changes", _arguments({"operation": "add_node", "parent_path": ".", "node_name": "Logo", "node_type": "Sprite2D", "texture_path": IMAGE}))
	_expect(_result("bad_shape").contains("Unknown add_node") and _result("bad_shape").contains("instantiate_child_scene"),
		"reject a mismatched schema and offer the correct tool")
	_call("find_logo", "discover_dependencies", {"filepath": IMAGE, "direction": "reverse", "max_results": 16})
	var lookup = JSON.parse_string(_result("find_logo"))
	_expect(lookup is Dictionary and PREFAB in lookup.get("reusable_image_scenes", []), "find the existing simple logo scene: " + _result("find_logo").left(600))
	_call("read_host", "read_file", {"filepath": LEVEL, "start_line": 1, "end_line": 2})
	_call("read_logo", "read_file", {"filepath": PREFAB})
	_expect(_result("read_host").contains(original) and _result("read_logo").contains(prefab_hash), "bind both saved sources through normal reads")
	var linked_arguments := _arguments({"operation": "instantiate_child_scene", "parent_path": ".",
		"node_name": "TestBlenderLogo", "child_scene_path": PREFAB, "child_hash": prefab_hash, "position": POSITION})
	_write(IMAGE, FileAccess.get_file_as_bytes(DIRECT_IMAGE))
	_call("stale_attachment", "propose_scene_changes", linked_arguments)
	_expect(not view._change_cards.has("stale_attachment") and _result("stale_attachment").contains("attached image changed"),
		"a discovered project copy must still match the exact attachment at review")
	_write(IMAGE, original_image)
	_call("linked", "propose_scene_changes", linked_arguments)
	var review = view._change_cards.get("linked")
	_expect(is_instance_valid(review) and not scene.has_node("TestBlenderLogo"), "linked placement awaits Apply with the game open")
	if is_instance_valid(review):
		review._apply_button.pressed.emit()
		var placed := scene.get_node_or_null("TestBlenderLogo") as Node2D
		_expect(placed != null and placed.position == Vector2(120, 80) and placed.owner == scene and placed.scene_file_path == PREFAB,
			"place the reusable scene in the current game: " + _result("linked"))
		_expect(_result("linked").begins_with("Applied in editor:") and FileAccess.get_sha256(LEVEL) == original
			and FileAccess.get_sha256(PREFAB) == prefab_hash and EditorInterface.get_edited_scene_root() == scene, "linked Apply leaves the tab open and files untouched")
		await _history_shortcut(false)
		_expect(not scene.has_node("TestBlenderLogo"), "a single Undo removes the linked placement")
	await _finish_turn()
	DirAccess.remove_absolute(external)


func _test_blocker_and_history(scene: Node2D) -> void:
	var hash := FileAccess.get_sha256(LEVEL)
	_send("Add the logo. Do not run.")
	for attempt in range(2):
		var id := "blocked_%d" % attempt
		_call(id, "propose_scene_changes", _arguments({"operation": "add_node", "parent_path": ".", "node_name": "Attempt%d" % attempt, "node_type": "Sprite2D"}))
		var card = view._tool_cards.get(id)
		_expect(is_instance_valid(card) and card._display_outcome == "unsupported_operation" and card._validation_note.visible
			and _result(id).contains("add_sprite_2d"), "the open-scene blocker is visible with an alternative")
		if attempt == 0:
			_expect(not api.requests[-1]["tools"].is_empty(), "the first blocker allows recovery with a different tool or operation")
	_expect(api.requests[-1]["tools"].is_empty() and controller._loop_final_trigger_reason == "repeated_blocker",
		"renaming the proposed node cannot keep the loop alive")
	var api_calls := api.requests.size()
	_call("denied", "propose_scene_changes", _arguments({"operation": "add_node", "parent_path": ".", "node_name": "Third", "node_type": "Sprite2D"}))
	_expect(not controller.is_busy() and api_calls == api.requests.size() and _result("denied").contains("denied"), "a call during no-tools finalization is settled and denied")
	_expect(FileAccess.get_sha256(LEVEL) == hash and not scene.has_node("Third"), "blocked calls never edit the scene")
	var history: Dictionary = view.session_store.load_session(view._session.id)
	var receipts: Array = history.get("events", []).filter(func(event): return event.get("id") == "blocked_1")
	_expect(receipts.size() == 1 and receipts[0].get("scene_operation") == "add_node"
		and receipts[0].get("scene_failure") == "open_scene_unsupported" and not JSON.stringify(receipts[0]).contains(hash),
		"History stores the reason and operation without retaining approval inputs")
	if receipts.size() == 1:
		view._render_session_event(receipts[0])
		var restored = view.chat_feed.get_child(-1)
		_expect(restored._scene_operation == "add_node" and restored._validation_note.visible and restored._display_outcome == "unsupported_operation",
			"the restored activity names the blocker")


func _test_direct_image(scene: Node2D, image: Image) -> void:
	var original := FileAccess.get_sha256(LEVEL)
	var player := scene.get_node("Player") as Node2D
	var manager := EditorInterface.get_editor_undo_redo()
	manager.create_action("Earlier unsaved player move", UndoRedo.MERGE_DISABLE, scene)
	manager.add_do_property(player, "position", Vector2(170, 140))
	manager.add_undo_property(player, "position", player.position)
	manager.commit_action()
	await _settle()
	_expect(controller.set_mode(controller.AgentMode.PLAN), "enter Plan")
	_send("Where could I place another image?")
	_call("plan", "propose_scene_changes", _sprite_arguments("PlanSprite"))
	_expect(not view._change_cards.has("plan") and _result("plan").contains("Plan mode"), "Plan denies direct placement at runtime")
	await _finish_turn()
	_expect(controller.set_mode(controller.AgentMode.BUILD), "enter Work")
	_expect(controller.set_project_auto_apply_enabled(true), "enable project Auto apply for the review check")
	_send("Place the standalone logo. Do not run the game.")
	_test_cloud_schema()
	_call("no_prefab", "discover_dependencies", {"filepath": DIRECT_IMAGE, "direction": "reverse"})
	var found = JSON.parse_string(_result("no_prefab"))
	_expect(found is Dictionary and found.get("reusable_image_scenes") == [], "an unreferenced project image has no reusable scene")
	var pending := Tools.prepare_reviewed_change("propose_scene_changes", "undo_branch", _sprite_arguments("StaleUndo"))
	if pending.get("success", false):
		manager.create_action("Change the scene Undo branch", UndoRedo.MERGE_DISABLE, scene)
		manager.add_do_property(player, "position", Vector2(171, 141))
		manager.add_undo_property(player, "position", player.position)
		manager.commit_action()
		await _history_shortcut(false)
		var stale: String = pending["_editor_transaction"].apply(pending, func(): return true)
		_expect(stale.begins_with("Conflict:") and not scene.has_node("StaleUndo"), "replacing the Undo branch invalidates a review even after Undo")
		pending["_editor_transaction"].dispose_pending()
	else:
		_expect(false, "prepare the promised Undo branch conflict case: " + str(pending.get("error", "")))
	var info := _sprite_arguments("StaleHash")
	info["base_hash"] = "0".repeat(64)
	_call("stale_hash", "propose_scene_changes", info)
	_expect(not view._change_cards.has("stale_hash") and _result("stale_hash").contains("base hash"), "an old scene hash fails before review")
	info = _sprite_arguments("InvalidPosition")
	info["operations"][0]["position"]["x"] = 1000001
	_call("bad_position", "propose_scene_changes", info)
	_expect(not view._change_cards.has("bad_position") and _result("bad_position").contains("1000000"), "reject out-of-range position")
	_call("reject", "propose_scene_changes", _sprite_arguments("Rejected"))
	var review = view._change_cards.get("reject")
	_expect(is_instance_valid(review) and review._apply_button.visible and not review._automatic_button.visible and not scene.has_node("Rejected"),
		"even project Auto apply needs explicit approval for direct sprites")
	if is_instance_valid(review): review._reject_button.pressed.emit()
	_expect(_result("reject").contains("rejected") and not scene.has_node("Rejected"), "Reject preserves the live scene")
	_call("stop", "propose_scene_changes", _sprite_arguments("Stopped"))
	controller.cancel_current_request()
	await _settle()
	_expect(not controller.is_busy() and not scene.has_node("Stopped") and FileAccess.get_sha256(LEVEL) == original, "Stop retires the pending placement")
	_send("Add the standalone image again. Do not run the game.")
	_call("stale_image", "propose_scene_changes", _sprite_arguments("StaleImage"))
	review = view._change_cards.get("stale_image")
	var imported_bytes := FileAccess.get_file_as_bytes(DIRECT_IMAGE)
	image.fill(Color.GREEN)
	_expect(image.save_png(DIRECT_IMAGE) == OK, "change source after review")
	if is_instance_valid(review): review._apply_button.pressed.emit()
	_expect(_result("stale_image").contains("import changed") and not scene.has_node("StaleImage"), "Apply detects source drift")
	_write(DIRECT_IMAGE, imported_bytes)
	await _settle()
	_call("direct", "propose_scene_changes", _sprite_arguments("DirectLogo"))
	review = view._change_cards.get("direct")
	_expect(is_instance_valid(review), "the fallback opens a structured review for the standalone image")
	if not is_instance_valid(review):
		await _finish_turn()
		return
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		review.size.x = 220
		await process_frame
		_expect(review.get_combined_minimum_size().x <= 221, "direct review fits a narrow dock in " + locale)
	Localization.select_language("en")
	review._apply_button.pressed.emit()
	var sprite := scene.get_node_or_null("DirectLogo") as Sprite2D
	_expect(sprite != null and sprite.owner == scene and sprite.position == Vector2(120, 80) and sprite.scale == Vector2(0.04, 0.04)
		and sprite.texture != null and sprite.texture.resource_path == DIRECT_IMAGE and sprite.texture.get_size() == Vector2(16, 16),
		"the verified texture, position and scale are installed together: " + _result("direct"))
	_expect(FileAccess.get_sha256(LEVEL) == original and player.position == Vector2(170, 140) and LEVEL in EditorInterface.get_unsaved_scenes(),
		"Apply preserves prior unsaved work and saved bytes")
	if sprite == null:
		await _finish_turn()
		return
	await _history_shortcut(false)
	_expect(not scene.has_node("DirectLogo") and player.position == Vector2(170, 140), "one Godot Undo removes only the new sprite")
	await _history_shortcut(true)
	_expect(scene.get_node_or_null("DirectLogo") == sprite and sprite.owner == scene, "Redo restores the exact sprite and owner")
	EditorInterface.save_scene_as(LEVEL, false)
	await _settle()
	var saved := FileAccess.get_file_as_string(LEVEL)
	var receipt: Dictionary = controller._editor_save_receipts.get(LEVEL, {})
	var proposal: Dictionary = controller._proposals.get("direct", {})
	var transaction = proposal.get("_editor_transaction")
	_expect(transaction != null and transaction.matches_saved_startup(saved, receipt),
		"the actual editor save binds the native Sprite2D and verified import")
	_expect(controller._startup_check.capture(LEVEL, Tools._validate_path).get("success", false), "normal startup binding accepts the saved placement")
	await _finish_turn()
	controller.revert_edit("direct")
	_expect(not scene.has_node("DirectLogo") and player.position == Vector2(170, 140)
		and FileAccess.get_file_as_string(LEVEL) == saved, "guarded inverse is editor-only and leaves earlier work alone")
	await _history_shortcut(false)
	_expect(scene.get_node_or_null("DirectLogo") == sprite, "native Undo can reverse the guarded inverse")
	EditorInterface.save_scene_as(LEVEL, false)
	await _settle()
	EditorInterface.close_scene()
	await _settle()
	EditorInterface.open_scene_from_path(LEVEL)
	await _settle()
	var reopened := EditorInterface.get_edited_scene_root().get_node_or_null("DirectLogo") as Sprite2D
	_expect(reopened != null and reopened.texture != null and reopened.texture.resource_path == DIRECT_IMAGE,
		"save and reopen persist the real native Sprite2D")


func _test_cloud_schema() -> void:
	var original := controller._turn_provider_config
	var historical := {"name": "propose_scene_changes", "arguments": JSON.stringify(_sprite_arguments("History"))}
	var fields := func() -> Dictionary:
		var defs: Array = controller._get_tool_definitions()
		return defs.filter(func(item): return item["function"]["name"] == "propose_scene_changes")[0]["function"]["parameters"]["properties"]["operations"]["items"]["properties"]
	_expect("add_sprite_2d" in fields.call()["operation"]["enum"], "the direct provider advertises the new operation")
	# Exercise the same filter on a fixed hosted capability snapshot without an account or a network call.
	controller._turn_provider_config = {"provider": "orca_cloud", "hosted_scene_authoring": true, "hosted_live_sprite_addition": "true"}
	_expect(not controller._turn_allows_live_sprite_addition() and not Cloud._supports_history_call(historical, controller._turn_provider_config, false),
		"older or malformed Cloud advertising cannot grant direct placement")
	var unadvertised := {"id": "old_cloud", "function": historical}
	_expect(controller._validate_tool_batch([unadvertised]).get("reason") == "sprite_addition_unavailable",
		"an unavailable operation is rejected before reaching managed continuation")
	controller._turn_provider_config["hosted_live_sprite_addition"] = true
	_expect(Cloud._supports_history_call(historical, controller._turn_provider_config, false),
		"structured placement can be projected to a supporting Cloud catalog")
	controller._turn_provider_config = original


func _sprite_arguments(name: String) -> Dictionary:
	return _arguments({"operation": "add_sprite_2d", "parent_path": ".", "node_name": name, "texture_path": DIRECT_IMAGE,
		"position": POSITION.duplicate(), "scale": SCALE.duplicate()})


func _arguments(operation: Dictionary) -> Dictionary:
	return {"scene_path": LEVEL, "base_hash": FileAccess.get_sha256(LEVEL), "operations": [operation]}


func _make_fixture() -> void:
	for directory in ["res://scenes", "res://assets/sprites"]:
		_expect(DirAccess.make_dir_recursive_absolute(directory) == OK, "create fixture directory " + directory)
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.ORANGE)
	_expect(image.save_png(IMAGE) == OK, "write project image")
	_write(PREFAB, ("[gd_scene format=3]\n" +
		'[ext_resource type="Texture2D" path="%s" id="image"]\n' +
		'[node name="BlenderLogo" type="Node2D"]\n' +
		'[node name="Sprite2D" type="Sprite2D" parent="."]\n' +
		'texture = ExtResource("image")\nscale = Vector2(0.04, 0.04)\n') % IMAGE)
	_write("res://scenes/player.gd", "extends CharacterBody2D\n")
	_write("res://scenes/player.tscn", '''[gd_scene format=3]
[ext_resource type="Script" path="res://scenes/player.gd" id="script"]
[node name="Player" type="CharacterBody2D"]
script = ExtResource("script")
''')
	_write(LEVEL, '''[gd_scene format=3]
[ext_resource type="PackedScene" path="res://scenes/player.tscn" id="player"]
[sub_resource type="TileSet" id="tiles"]
tile_size = Vector2i(16, 16)
[node name="Game" type="Node2D"]
[node name="TileMap" type="TileMapLayer" parent="."]
tile_set = SubResource("tiles")
[node name="Player" parent="." instance=ExtResource("player")]
position = Vector2(30, 40)
''')


func _history_shortcut(redo: bool) -> void:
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


func _write(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if data is String: file.store_string(data)
	else: file.store_buffer(data)
	file.close()


func _send(message: String) -> void:
	view.prompt_input.text = message
	view._on_send_button_pressed()
	_expect(api.busy, "the simulated provider received the user's turn")


func _call(id: String, tool: String, arguments: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": tool, "arguments": JSON.stringify(arguments)}}]})


func _result(id: String) -> String:
	var matches := controller.message_history.filter(func(message): return message.get("tool_call_id") == id)
	return matches[0]["content"] if matches.size() == 1 else "missing tool receipt"


func _finish_turn() -> void:
	if api.busy: api.complete({"content": "Done."})
	await _settle()
	_expect(not controller.is_busy(), "the provider turn finished")


func _settle() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var consecutive_idle := 0
	var deadline := Time.get_ticks_msec() + 10000
	while consecutive_idle < 8 and Time.get_ticks_msec() < deadline:
		await process_frame
		consecutive_idle = 0 if filesystem.is_scanning() or filesystem.is_importing() else consecutive_idle + 1
	_expect(consecutive_idle == 8, "Godot settled after scanning and importing")


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
