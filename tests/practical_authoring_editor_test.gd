@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const SceneCard = preload("res://addons/orca/scripts/scene_change_card.gd")
const ActivityCard = preload("res://addons/orca/scripts/tool_activity_card.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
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
	_expect(FileAccess.get_file_as_string(SCENE).contains("Sprite2D"), "Apply must create the reviewed native child")
	var texture := {"scene_path": SCENE, "base_hash": FileAccess.get_file_as_string(SCENE).sha256_text(), "node_path": "./Sprite", "texture_path": TEXTURE}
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
		cards["texture"]._apply_button.pressed.emit()
	_expect(FileAccess.get_file_as_string(SCENE).contains('type="Texture2D"'), "exact texture reference must be saved")
	api.complete({"content": "Authored the sprite."})
	await process_frame
	_expect(not controller.is_busy() and controller._startup_check.status == "skipped", "explicit no-run authoring must visibly remain untested")
	controller.revert_edit("texture")
	_expect(not FileAccess.get_file_as_string(SCENE).contains("Texture2D"), "user-owned Revert must remove only the applied reference change")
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
	await process_frame
	EditorInterface.get_resource_filesystem().scan()
	await _wait_filesystem()
	EditorInterface.open_scene_from_path(SCENE)
	for _frame in 3: await process_frame
	var root_scene := EditorInterface.get_edited_scene_root()
	var sprite := root_scene.get_node_or_null("Sprite") as Sprite2D if root_scene != null else null
	_expect(root_scene != null and root_scene.get_node_or_null("Camera") is Camera2D and FileAccess.get_file_as_string(SCENE).begins_with(textured), "the camera must load beside the sprite with all previous scene bytes preserved")
	_expect(sprite != null and sprite.texture != null and sprite.texture.get_width() == 8 and sprite.texture.get_height() == 8, "Godot must load the authored native Sprite2D image correctly")
	texture["base_hash"] = FileAccess.get_file_as_string(SCENE).sha256_text()
	_expect(not Tools.prepare_reviewed_change("propose_sprite_texture_change", "open", texture).get("success", true), "an open scene must reject disk texture proposals")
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
	for _frame in 3: await process_frame
	var deadline := Time.get_ticks_msec() + 10000
	while EditorInterface.get_resource_filesystem().is_scanning() and Time.get_ticks_msec() < deadline: await process_frame
	for _frame in 3: await process_frame


func _write(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)
