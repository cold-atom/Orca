@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const SceneCard = preload("res://addons/orca/scripts/scene_change_card.gd")
const ActivityCard = preload("res://addons/orca/scripts/tool_activity_card.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const FileOperation = preload("res://addons/orca/scripts/project_file_operation.gd")
const SCENE := "res://authoring_scene.tscn"
const TEXTURE := "res://authoring_texture.png"
var failures := PackedStringArray()
var cards := {}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	await get_tree().create_timer(0.5).timeout
	_write(SCENE, '[gd_scene format=3]\n[node name="Root" type="Node2D"]\n')
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	image.save_png(TEXTURE)
	var red := FileAccess.get_file_as_bytes(TEXTURE)
	EditorInterface.get_resource_filesystem().scan()
	await _wait_filesystem()
	var controller := Harness.TestController.new()
	root.add_child(controller)
	var api := Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	controller.edit_proposed.connect(func(turn, proposal):
		var card := SceneCard.new()
		root.add_child(card)
		card.position = Vector2(20, 20)
		card.size.x = 300
		card.configure(proposal)
		card.action_requested.connect(func(id, action): controller.resolve_edit(id, turn, action == "apply"))
		cards[proposal["id"]] = card)
	controller.edit_resolved.connect(func(id, status, message):
		if cards.has(id) and is_instance_valid(cards[id]): cards[id].set_status(status, message))

	controller.set_mode(Controller.AgentMode.PLAN)
	controller.send_user_message("Find project images")
	var found: Dictionary = await controller._execute_tool_call({"id": "files", "function": {"name": "find_project_files", "arguments": JSON.stringify({"pattern": "authoring*.png"})}}, controller._active_turn_id)
	_expect(found["execution"].get("data", {}).get("matches", []).size() == 1, "Plan should discover saved image filenames without loading resources")
	var activity := ActivityCard.new()
	root.add_child(activity)
	activity.configure("find_project_files", {"pattern": "authoring*.png"})
	activity.complete(found["execution"], 1)
	var opens := []
	activity.open_requested.connect(func(path, _line, _column): opens.append(path))
	_expect(activity._match_list.get_child_count() == 1, "filename results should provide current checked navigation")
	activity._match_list.get_child(0).pressed.emit()
	_expect(opens == [TEXTURE], "filename navigation should retain exact project identity")
	DirAccess.remove_absolute(TEXTURE)
	activity._match_list.get_child(0).pressed.emit()
	_expect(opens.size() == 1, "navigation must recheck file existence at click time")
	var file := FileAccess.open(TEXTURE, FileAccess.WRITE)
	file.store_buffer(red)
	file.close()
	activity.queue_free()
	api.complete({"content": "Found the project image."})
	_expect(not controller.is_busy(), "read-only turn should finish without a launch")
	controller.set_mode(Controller.AgentMode.BUILD)
	controller.send_user_message("Add a Sprite2D and assign its texture. Do not run the game.")
	var add := {"scene_path": SCENE, "base_hash": FileAccess.get_file_as_string(SCENE).sha256_text(), "operations": [{"operation": "add_node", "parent_path": ".", "node_type": "Sprite2D", "node_name": "Sprite"}]}
	_call(api, "reject", "propose_scene_changes", add)
	_expect(cards.has("reject"), "native child should produce an exact review card")
	if cards.has("reject"): cards["reject"]._reject_button.pressed.emit()
	_expect(not FileAccess.get_file_as_string(SCENE).contains("Sprite2D"), "Reject must preserve saved scene bytes")
	_call(api, "sprite", "propose_scene_changes", add)
	if cards.has("sprite"): cards["sprite"]._apply_button.pressed.emit()
	var untextured_scene := FileAccess.get_file_as_bytes(SCENE)
	_expect(untextured_scene.get_string_from_utf8().contains("Sprite2D"), "Apply must create the reviewed native child")
	var texture := {"scene_path": SCENE, "base_hash": untextured_scene.get_string_from_utf8().sha256_text(), "node_path": "./Sprite", "texture_path": TEXTURE}
	_call(api, "stale", "propose_sprite_texture_change", texture)
	image.fill(Color.BLUE)
	image.save_png(TEXTURE)
	if cards.has("stale"): cards["stale"]._apply_button.pressed.emit()
	_expect(not FileAccess.get_file_as_string(SCENE).contains("Texture2D"), "changed texture bytes must invalidate the original review")
	file = FileAccess.open(TEXTURE, FileAccess.WRITE)
	file.store_buffer(red)
	file.close()
	_call(api, "texture", "propose_sprite_texture_change", texture)
	_expect(cards.has("texture"), "native texture assignment should have a structured Apply/Reject review")
	if cards.has("texture"):
		for locale in Localization.LOCALES:
			Localization.select_language(locale)
			for width in [220, 300, 700]:
				cards["texture"].size.x = width
				await process_frame
				await process_frame
				_expect(cards["texture"].get_combined_minimum_size().x <= width + 1, "localized texture review must fit narrow docks")
		Localization.select_language("en")
		await _wait_filesystem()
		cards["texture"]._apply_button.pressed.emit()
	_expect(FileAccess.get_file_as_string(SCENE).contains('type="Texture2D"'), "exact texture reference must be saved")
	api.complete({"content": "Authored the sprite."})
	await process_frame
	_expect(not controller.is_busy() and controller._startup_check.status == "skipped", "explicit no-run authoring must visibly remain untested")
	# Apply queues a Godot filesystem scan. Revert can replace the saved scene
	# only after that work has settled.
	await _wait_filesystem()
	var reverted := {}
	controller.edit_resolved.connect(func(id: String, status: String, message: String):
		if id == "texture":
			reverted["status"] = status
			reverted["message"] = message, CONNECT_ONE_SHOT)
	controller.revert_edit("texture")
	_expect(reverted.get("status") == "reverted" and FileAccess.get_file_as_bytes(SCENE) == untextured_scene,
		"user-owned Revert must restore the exact pre-assignment scene bytes; result: " + str(reverted))
	controller.send_user_message("Assign the sprite texture again. Do not run the game.")
	texture["base_hash"] = FileAccess.get_file_as_string(SCENE).sha256_text()
	_call(api, "final_texture", "propose_sprite_texture_change", texture)
	if cards.has("final_texture"): cards["final_texture"]._apply_button.pressed.emit()
	var textured := FileAccess.get_file_as_string(SCENE)
	var camera := {"scene_path": SCENE, "base_hash": textured.sha256_text(), "operations": [{"operation": "add_node", "parent_path": ".", "node_type": "Camera2D", "node_name": "Camera"}]}
	_call(api, "camera", "propose_scene_changes", camera)
	_expect(cards.has("camera") and FileAccess.get_file_as_string(SCENE) == textured, "adding a camera after assigning a texture must wait for its own review")
	if cards.has("camera"): cards["camera"]._apply_button.pressed.emit()
	api.complete({"content": "Assigned texture and added camera."})
	# A scan requested while the previous one is active can miss a new image.
	await _wait_filesystem()
	var alternate_texture := "res://alternate_texture.png"
	_expect(image.save_png(alternate_texture) == OK, "alternate texture must be available for a distinct assignment")
	EditorInterface.get_resource_filesystem().scan()
	await _wait_filesystem()
	var saved_scene := FileAccess.get_file_as_string(SCENE)
	texture["base_hash"] = saved_scene.sha256_text()
	texture["texture_path"] = alternate_texture
	var closed_review := Tools.prepare_reviewed_change("propose_sprite_texture_change", "closed", texture)
	_expect(closed_review.get("success", false) and not closed_review.get("no_changes", true)
		and closed_review.get("scene_validation") == "sprite_texture", "a closed scene should prepare a saved-file texture review")
	var alias_path := SCENE.to_upper().replace("RES://", "res://").replace(".TSCN", ".tscn")
	if not FileAccess.file_exists(alias_path):
		# Exercise filesystem identity even on a case-sensitive CI filesystem.
		var link_exit := OS.execute("/usr/bin/python3", ["-c", "import os, sys; os.link(*sys.argv[1:])",
			ProjectSettings.globalize_path(SCENE), ProjectSettings.globalize_path(alias_path)])
		_expect(link_exit == 0, "the equivalent scene filename is available")
	var alias_arguments := texture.duplicate()
	alias_arguments["scene_path"] = alias_path
	var alias_review := Tools.prepare_reviewed_change("propose_sprite_texture_change", "alias", alias_arguments)
	_expect(alias_review.get("success", false) and not alias_review.get("no_changes", true), "the alias is reviewable while the scene is closed")
	await _wait_filesystem()
	var duplicate := FileOperation.new()
	var duplicate_args := {"operation": "duplicate", "path": alias_path, "destination": "res://authoring_copy.tscn"}
	var file_review := duplicate.prepare("alias_copy", duplicate_args)
	_expect(file_review.get("success", false), "a closed scene can be reviewed for duplication: " + str(file_review.get("error", "")))
	EditorInterface.open_scene_from_path(SCENE)
	await _wait_filesystem()
	var root_scene := EditorInterface.get_edited_scene_root()
	var sprite := root_scene.get_node_or_null("Sprite") as Sprite2D if root_scene != null else null
	_expect(root_scene != null and root_scene.get_node_or_null("Camera") is Camera2D and FileAccess.get_file_as_string(SCENE).begins_with(textured), "the camera must load beside the sprite with all previous scene bytes preserved")
	_expect(sprite != null and sprite.texture != null and sprite.texture.get_width() == 8 and sprite.texture.get_height() == 8, "Godot must load the authored native Sprite2D image correctly")
	if closed_review.get("success", false):
		_expect(Tools.apply_reviewed_change(closed_review).begins_with("Error: The scene opened after this saved-file review"),
			"opening the target before Apply must invalidate the saved-file review")
	var live_review := Tools.prepare_reviewed_change("propose_sprite_texture_change", "open", texture)
	_expect(live_review.get("success", false) and not live_review.get("no_changes", true)
		and live_review.get("application_strategy") == "editor_current", "a fresh review must target the current editor scene")
	_expect(EditorContext.is_scene_open(alias_path), "the filesystem alias resolves to the open scene")
	var open_review := FileOperation.new().prepare("open_alias_copy", duplicate_args)
	_expect(str(open_review.get("error", "")).begins_with("Close the open resource first:"), "project file operations also recognize an equivalent open scene path: " + str(open_review.get("error", "")))
	if file_review.get("success", false):
		_expect(duplicate.apply(func(): return true).begins_with("Conflict: Close the open resource first:") and not FileAccess.file_exists(duplicate_args.destination),
			"opening an equivalent scene after review invalidates the project file operation")
	_expect(not Tools.prepare_reviewed_change("propose_sprite_texture_change", "open_alias", alias_arguments).get("success", false),
		"an alias cannot bypass the exact live scene route")
	if alias_review.get("success", false):
		_expect(Tools.apply_reviewed_change(alias_review).begins_with("Error: The scene opened after this saved-file review"),
			"an equivalent filename cannot Apply a saved-file review after opening the scene")
	_expect(FileAccess.get_file_as_string(SCENE) == saved_scene and sprite != null and sprite.texture != null
		and sprite.texture.resource_path == TEXTURE, "neither the stale Apply nor the fresh review may change the saved or live texture")
	for card in cards.values(): card.queue_free()
	cards.clear()
	controller.queue_free()
	for _frame in 3: await process_frame
	for failure in failures: printerr("practical_authoring_editor_test: ", failure)
	print("practical_authoring_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _call(api: Harness.TestApi, id: String, name: String, arguments: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": name, "arguments": JSON.stringify(arguments)}}]})


func _wait_filesystem() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	var deadline := Time.get_ticks_msec() + 10000
	var idle := 0
	while idle < 6 and Time.get_ticks_msec() < deadline:
		await process_frame
		idle = 0 if filesystem.is_scanning() or filesystem.is_importing() else idle + 1
	_expect(idle == 6, "Godot finished scanning and importing the authoring fixtures")


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
