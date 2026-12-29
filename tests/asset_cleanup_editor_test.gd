@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Removal = preload("res://addons/orca/scripts/editor_instance_removal.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")
const LEVEL := "res://scenes/game.tscn"
# The harness itself lives under res://. Keep its fixture paths out of the
# production literal-reference index rather than excluding the tests folder.
const PREFAB := "res://scenes/" + "blender_logo.tscn"
const IMAGE := "res://assets/sprites/" + "blender_logo.png"
const TARGET := "./BlenderLogo"

var failures := PackedStringArray()
var view
var controller: Harness.Controller
var api := Harness.TestApi.new()
var service := Harness.HeadlessService.new()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _settle()
	if not FileAccess.file_exists(LEVEL):
		_make_fixture()
		await _settle()
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	view.game_process_service = service
	view.add_child(service)
	root.add_child(view)
	controller = view.agent_controller
	controller.set_api_client_for_testing(api)
	var plugin := get_parent() as EditorPlugin
	plugin.scene_saved.connect(controller.record_editor_scene_save)
	plugin.scene_closed.connect(func(_path): controller.queue_editor_scene_refresh())
	view._on_new_session_pressed()
	EditorInterface.open_scene_from_path(LEVEL)
	await _settle()
	var level := EditorInterface.get_edited_scene_root()
	if level == null or not level.has_node(TARGET) or LEVEL in EditorInterface.get_unsaved_scenes():
		failures.append("Need a clean level with the linked logo.")
	else:
		await _exercise(level)
	if controller.is_busy(): controller.cancel_current_request()
	view.queue_free()
	await _settle()
	for failure in failures: printerr("asset_cleanup_editor_test: ", failure)
	if failures.is_empty(): print("asset_cleanup_editor_test: PASS")
	quit(0 if failures.is_empty() else 1)


func _exercise(level: Node) -> void:
	var original := FileAccess.get_file_as_string(LEVEL)
	var terrain := level.get_node_or_null("TileMap") as TileMap
	var tiles: PackedInt32Array = terrain.get("layer_0/tile_data") if terrain != null else PackedInt32Array()
	_expect(controller.set_project_auto_apply_enabled(true), "grant project Auto apply")
	_expect(view._attach_files(PackedStringArray([IMAGE])), "attach the original project image")
	_send("Remove the logo from the game and delete the now unused image and scene.")
	_expect(controller._turn_image_sources.size() == 1, "the user attachment identifies its project asset")
	_call("invalid", "discover_dependencies", {"filepath": IMAGE, "direction": "reverse", "max_depth": 1.5})
	_expect(_result("invalid").begins_with("Error:"), "fractions remain invalid")
	_call("dependencies", "discover_dependencies", {"filepath": IMAGE, "direction": "reverse", "max_depth": 2, "max_results": 10})
	_expect(_result("dependencies").contains(PREFAB) and _result("dependencies").contains(LEVEL),
		"provider JSON resolves the saved image → wrapper → level chain: " + _result("dependencies").left(400))
	_expect(view._tool_cards.dependencies._display_outcome == "successful_retry", "show the successful retry")
	_call("unsupported", "propose_scene_changes", {"scene_path": PREFAB, "base_hash": FileAccess.get_sha256(PREFAB),
		"operations": [{"operation": "remove_node", "node_path": "./Sprite2D"}]})
	_expect(view._tool_cards.unsupported._display_outcome == "unsupported_operation" and not view._change_cards.has("unsupported"),
		"the unsupported prefab operation retains diagnostics and does not edit the prefab")
	_call("remove", "propose_scene_changes", {"scene_path": LEVEL, "base_hash": original.sha256_text(),
		"operations": [{"operation": "remove_node", "node_path": TARGET}]})
	await _settle()
	var saved := FileAccess.get_file_as_string(LEVEL)
	_expect(not level.has_node(TARGET) and LEVEL not in EditorInterface.get_unsaved_scenes()
		and not saved.contains(PREFAB) and not saved.contains("BlenderLogo"), "save removal: " + _result("remove"))
	_expect(terrain == null or terrain.get("layer_0/tile_data") == tiles, "preserve unrelated terrain")
	_expect(FileAccess.file_exists(IMAGE) and FileAccess.file_exists(PREFAB), "scene removal never deletes assets")
	_expect(PREFAB in Removal.retained_scene_paths(), "Undo holds the original prefab")
	if not failures.is_empty(): return
	await _finish_turn()
	_expect(controller._startup_check.status == "passed" and service.launches == 1,
		"the removed prefab no longer needs to be reached by startup: " + controller._startup_check.summary())
	var card = view._change_cards.remove
	_expect(card._cleanup_button.visible and card._cleanup_button.disabled and card._cleanup_note.text.contains("Undo"),
		"explain why saving alone cannot release the retained image")
	for locale in Localization.LOCALES:
		Localization.select_language(locale)
		card.size.x = 220
		await process_frame
		_expect(card.get_combined_minimum_size().x <= 221, "cleanup controls fit the narrow dock in " + locale)
	Localization.select_language("en")
	var checkpoint: Dictionary = controller._project_change_records[controller._proposals.remove._checkpoint_id]
	_expect(checkpoint.status == "applied" and checkpoint.observed_hash == saved.sha256_text() and checkpoint.old_content == original,
		"the checkpoint binds the actual native save")
	_send("Is the logo gone? Do not run.")
	_call("absent", "inspect_editor_scene", {"scene_path": LEVEL, "scope": "subtree", "node_path": "BlenderLogo"})
	_expect(_result("absent").begins_with("Confirmed absent") and view._tool_cards.absent._display_outcome == "confirmed_absent",
		"follow-up checks of the exact removal recognize expected absence: " + _result("absent"))
	_call("wrong", "inspect_editor_scene", {"scene_path": LEVEL, "scope": "subtree", "node_path": "BlenderLgo"})
	_expect(_result("wrong").begins_with("Error:") and view._tool_cards.wrong._display_outcome == "failed",
		"unrelated missing nodes are still errors")
	await _finish_turn()
	var history: Dictionary = view.session_store.load_session(view._session.id)
	var details := {}
	var historical_tools: Array = []
	for event in history.events:
		if event.has("activity_detail"):
			details[event.id] = event.activity_detail
			historical_tools.append(event)
	_expect(details == {"absent": "confirmed_absent", "unsupported": "unsupported_operation", "dependencies": "successful_retry"},
		"History preserves only scoped display annotations: " + str(details))
	for event in historical_tools:
		view._close_active_tool_group()
		view._render_session_event(event)
		var restored_card = view.chat_feed.get_child(-1)
		if view._active_tool_group != null:
			restored_card = view._active_tool_group.get_card(event.id)
		_expect(restored_card._display_outcome == event.activity_detail, "restore the " + event.activity_detail + " badge")
	# Only the user closes a saved level, ending its native Undo history.
	EditorInterface.close_scene()
	await _settle()
	_expect(PREFAB not in Removal.retained_scene_paths(), "closing the saved tab releases the detached instance")
	_expect(card._cleanup_button.visible and not card._cleanup_button.disabled and not card._revert_button.visible,
		"the live card now offers cleanup instead of an unusable Undo: " + card._validation_label.text)
	view.prompt_input.text = "Unrelated draft"
	card._cleanup_button.pressed.emit()
	_expect(not api.busy and view.prompt_input.text == "Unrelated draft", "cleanup preserves a draft")
	view.prompt_input.clear()
	card._cleanup_button.pressed.emit()
	_expect(api.busy and controller.message_history.any(func(msg): return msg.role == "user" and str(msg.content).contains(PREFAB) and str(msg.content).contains(IMAGE)),
		"Continue cleanup is a fresh explicit request for the pair")
	if not api.busy: return
	await _delete_and_restore(checkpoint)
	if failures.is_empty(): await _manual_save()


func _delete_and_restore(checkpoint: Dictionary) -> void:
	var originals := {}
	for path in [IMAGE, IMAGE + ".import", PREFAB]:
		originals[path] = FileAccess.get_sha256(path)
	_call("recheck", "discover_dependencies", {"filepath": PREFAB, "direction": "reverse", "max_depth": 1})
	_expect(not _result("recheck").contains(LEVEL), "saved removal released the wrapper")
	_call("wrong_mutation", "apply_patch", {"filepath": "res://out_of_scope.txt", "base_hash": "",
		"edits": [{"start_line": 1, "end_line": 0, "replacement": "This file must not be created."}]})
	_expect(_result("wrong_mutation").contains("only allows project inspection") and not FileAccess.file_exists("res://out_of_scope.txt"),
		"the cleanup turn cannot use the existing Auto apply grant on an unrelated file")
	_call("wrong_members", "propose_file_operation", {"operation": "delete", "path": IMAGE})
	_expect(_result("wrong_members").contains("exact scene and image"), "deny a cleanup proposal that omits the reviewed wrapper")
	var wrapper_bytes := FileAccess.get_file_as_string(PREFAB)
	_write(PREFAB, wrapper_bytes + "\n; changed after continuing\n")
	_call("stale_members", "propose_file_operation", {"operation": "delete", "path": IMAGE, "related_paths": [PREFAB]})
	_expect(_result("stale_members").begins_with("Error:") and not view._change_cards.has("stale_members"),
		"the deletion review rejects a file replaced after the user continued")
	_write(PREFAB, wrapper_bytes)
	_call("delete", "propose_file_operation", {"operation": "delete", "path": IMAGE, "related_paths": [PREFAB]})
	var card = view._change_cards.get("delete")
	_expect(is_instance_valid(card) and card._apply.visible and card._apply.text == "Delete",
		"explicit grouped Delete review under Auto apply: " + _result("delete"))
	if not is_instance_valid(card): return
	for path in originals:
		_expect(card._paths.text.contains(path) and FileAccess.get_sha256(path) == originals[path], "review exact file: " + path)
	card._apply.pressed.emit()
	await _settle()
	for path in originals:
		_expect(not FileAccess.file_exists(path) and _result("delete").contains(path), "delete " + path + ": " + _result("delete"))
	await _finish_turn()
	_expect(controller._startup_check.status == "passed" and service.launches == 2, "check startup after deletion: " + controller._startup_check.summary())
	_expect(not view._change_cards.remove._cleanup_button.visible and view._session.changed_file_count == 3, "retire cleanup and count level, image and prefab")
	var denied := Tools.revert_project_checkpoint(checkpoint, func(): return true)
	_expect(denied.begins_with("Conflict:") and not FileAccess.get_file_as_string(LEVEL).contains(PREFAB),
		"the earlier checkpoint cannot reintroduce an absent dependency: " + denied)
	_write(PREFAB, wrapper_bytes)
	denied = Tools.revert_project_checkpoint(checkpoint, func(): return true)
	_expect(denied.begins_with("Conflict:") and denied.contains(IMAGE),
		"recovering only a wrapper still leaves the old level unsafe: " + denied)
	DirAccess.remove_absolute(PREFAB)
	card._revert.pressed.emit()
	await _settle()
	for path in originals:
		_expect(FileAccess.get_sha256(path) == originals[path], "restore exact original bytes for " + path)
	var restored := Tools.revert_project_checkpoint(checkpoint, func(): return true)
	await _settle()
	_expect(FileAccess.get_file_as_string(LEVEL) == checkpoint.old_content, "restore the saved level after its dependencies: " + restored)


func _manual_save() -> void:
	EditorInterface.open_scene_from_path(LEVEL)
	await _settle()
	_expect(controller.set_auto_apply_enabled(false), "return to manual Work review")
	var original := FileAccess.get_sha256(LEVEL)
	_send("Remove the linked logo and clean up its files. Do not run the game.")
	_call("review", "propose_scene_changes", {"scene_path": LEVEL, "base_hash": original,
		"operations": [{"operation": "remove_node", "node_paths": [TARGET]}]})
	var card = view._change_cards.get("review")
	_expect(is_instance_valid(card) and card._apply_button.visible, "manual removal needs Apply")
	if not is_instance_valid(card): return
	card._apply_button.pressed.emit()
	await _settle()
	_expect(LEVEL in EditorInterface.get_unsaved_scenes() and FileAccess.get_sha256(LEVEL) == original and not card._cleanup_button.visible,
		"manual mode leaves the scene unsaved and cleanup unavailable")
	EditorInterface.save_scene_as(LEVEL, false)
	var did_save := LEVEL not in EditorInterface.get_unsaved_scenes()
	var receipt: Dictionary = controller._editor_save_receipts.get(LEVEL, {})
	var proposal: Dictionary = controller._proposals.get("review", {})
	var transaction = proposal.get("_editor_transaction")
	var held_hash: String = transaction._saved_hash if transaction != null else ""
	EditorInterface.close_scene()
	await _finish_turn()
	_expect(card._cleanup_button.visible and not card._cleanup_button.disabled,
		"record Save and Close while responding: saved=%s captured=%s bound=%s status=%s" % [
			did_save, not receipt.is_empty(), not held_hash.is_empty(), proposal.get("status")])
	var scene := FileAccess.get_file_as_string(PREFAB)
	_write(PREFAB, scene + "\n; changed independently\n")
	card._cleanup_button.pressed.emit()
	_expect(not api.busy, "a changed wrapper invalidates the cleanup shortcut")
	_write(PREFAB, scene)
	card._cleanup_button.pressed.emit()
	_expect(api.busy and controller._startup_check.explicitly_forbids_run(), "cleanup carries the original no-run request")
	if api.busy:
		_call("declined_cleanup", "propose_file_operation", {"operation": "delete", "path": PREFAB, "related_paths": [IMAGE]})
		var cleanup_card = view._change_cards.get("declined_cleanup")
		_expect(is_instance_valid(cleanup_card), "a fresh review accepts the same bound pair in either order")
		if is_instance_valid(cleanup_card):
			cleanup_card._reject.pressed.emit()
			_call("repeated_cleanup", "propose_file_operation", {"operation": "delete", "path": IMAGE, "related_paths": [PREFAB]})
			_expect(not view._change_cards.has("repeated_cleanup") and _result("repeated_cleanup").contains("one exact grouped Delete"),
				"a rejected review cannot be repeated in the same cleanup turn")
	controller.cancel_current_request()
	await _settle()
	view._start_new_session()
	_expect(controller.removal_cleanup("review").is_empty() and FileAccess.file_exists(IMAGE), "new session never inherits a cleanup action")


func _make_fixture() -> void:
	for directory in ["res://scenes", "res://assets/sprites"]:
		_expect(DirAccess.make_dir_recursive_absolute(directory) == OK, "create " + directory)
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color.ORANGE)
	_expect(image.save_png(IMAGE) == OK, "write test image")
	_write(PREFAB, """[gd_scene format=3]
[ext_resource type="Texture2D" path="%s" id="image"]
[node name="BlenderLogo" type="Node2D"]
[node name="Sprite2D" type="Sprite2D" parent="."]
texture = ExtResource("image")
""" % IMAGE)
	_write(LEVEL, """[gd_scene format=3]
[ext_resource type="PackedScene" path="%s" id="logo"]
[node name="Game" type="Node2D"]
[node name="Player" type="CharacterBody2D" parent="."]
[node name="BlenderLogo" parent="." instance=ExtResource("logo")]
[node name="Coins" type="Node2D" parent="."]
""" % PREFAB)
	ProjectSettings.set_setting("application/run/main_scene", LEVEL)
	EditorInterface.get_resource_filesystem().scan()


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _settle() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	var idle := 0
	while idle < 10:
		await process_frame
		idle = 0 if fs.is_scanning() or fs.is_importing() else idle + 1


func _send(message: String) -> void:
	view.prompt_input.text = message
	view._on_send_button_pressed()


func _call(id: String, name: String, args: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function",
		"function": {"name": name, "arguments": JSON.stringify(args)}}]})


func _result(id: String) -> String:
	var matching := controller.message_history.filter(func(message): return message.get("tool_call_id") == id)
	return matching[0].content if matching.size() == 1 else "missing tool receipt"


func _finish_turn() -> void:
	api.complete({"content": "Done."})
	var deadline := Time.get_ticks_msec() + 12000
	while controller.is_busy() and Time.get_ticks_msec() < deadline:
		await process_frame
	await _settle()
	_expect(not controller.is_busy(), "the provider turn should complete")


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
