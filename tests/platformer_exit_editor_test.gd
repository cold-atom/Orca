@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const GAME := "res://scenes/game.tscn"
const DOOR := "res://scenes/level1_paid_exit.tscn"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	while EditorInterface.get_resource_filesystem().is_scanning(): await process_frame
	EditorInterface.open_scene_from_path(GAME)
	await get_tree().create_timer(0.6).timeout
	var scene := EditorInterface.get_edited_scene_root()
	if scene == null or scene.has_node("ExitDoor") or GAME in EditorInterface.get_unsaved_scenes():
		_fail("Fixture needs an initially clean Level 1 without the door.")
		return
	var saved_level := FileAccess.get_file_as_string(GAME)
	var tiles: PackedInt32Array = scene.get_node("TileMap").get("layer_0/tile_data")
	var controller := Harness.TestController.new()
	root.add_child(controller)
	var api := Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	var service := Harness.HeadlessService.new()
	root.add_child(service)
	controller.game_process_service = service
	var store := Store.new("user://platformer_exit_benchmark")
	var session: Dictionary = store.create_session(1, "openai", "synthetic")
	controller.project_change_writer = func(record: Dictionary) -> bool:
		session["project_changes"] = [record]
		return store.save_session(session).get("success", false)
	controller.script_change_writer = func(_record: Dictionary) -> bool: return false
	if not controller.set_project_auto_apply_enabled(true):
		_fail("Could not set the isolated fixture's project grant.")
		return
	controller.send_user_message("Finish the Level 1 paid exit and check that it starts.")
	var op := {"operation": "instantiate_child_scene", "parent_path": ".", "node_name": "ExitDoor", "child_scene_path": DOOR, "child_hash": FileAccess.get_file_as_string(DOOR).sha256_text(), "position": {"type": "Vector2", "x": 272, "y": 218}}
	api.complete({"role": "assistant", "tool_calls": [{"id": "door", "type": "function", "function": {"name": "propose_scene_changes", "arguments": JSON.stringify({"scene_path": GAME, "base_hash": saved_level.sha256_text(), "operations": [op]})}}]})
	await get_tree().create_timer(0.6).timeout
	var matches := controller.message_history.filter(func(message): return message.get("tool_call_id") == "door")
	if matches.size() != 1 or controller._proposals.get("door", {}).get("status") != "saved_editor" or GAME in EditorInterface.get_unsaved_scenes() or not scene.has_node("ExitDoor") or not FileAccess.get_file_as_string(GAME).contains(DOOR) or scene.get_node("TileMap").get("layer_0/tile_data") != tiles:
		_fail("Door placement was not saved with intact terrain: " + str(matches))
		return
	api.complete({"role": "assistant", "content": "Placed the paid exit."})
	var deadline := Time.get_ticks_msec() + 12000
	while controller.is_busy() and Time.get_ticks_msec() < deadline: await process_frame
	if controller.is_busy() or controller._startup_check.status != "passed" or service.launches != 1:
		_fail(controller._startup_check.summary())
		return
	var output := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/platformer_exit_runtime_test.gd", "--quit-after", "900"], output, true)
	var evidence := "\n".join(output)
	if code != 0 or not evidence.contains("platformer_exit_runtime_test: PASS") or evidence.contains("ERROR:") or evidence.contains("WARNING:"):
		_fail(evidence)
		return
	controller.queue_free()
	service.queue_free()
	await process_frame
	print("platformer_exit_editor_test: PASS")
	quit(0)


func _fail(message: String) -> void:
	printerr("platformer_exit_editor_test: ", message)
	quit(1)
