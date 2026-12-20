@tool
extends "res://tests/editor_test_case.gd"

const Harness = preload("res://tests/startup_verification_editor_test.gd")
const Helper = preload("res://addons/orca/scripts/native_helper_service.gd")
const PATH := "res://fixture_note.txt"
const ORIGINAL := "original note\n"

var failures := PackedStringArray()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var filesystem := EditorInterface.get_resource_filesystem()
	for _frame in 8: await process_frame
	while filesystem.is_scanning() or filesystem.is_importing(): await process_frame
	var ready := OS.get_environment("ORCA_TEST_DISK_HELPER") == "ready"
	_expect((not Helper.installed_executable().is_empty()) == ready, "verified cache status matches the package fixture")
	var controller := Harness.TestController.new()
	root.add_child(controller)
	var api := Harness.TestApi.new()
	controller.set_api_client_for_testing(api)
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(ORIGINAL)
	file.close()
	controller.send_user_message("Edit the fixture note without running the game.")
	_call(api, "edit", "apply_patch", {"filepath": PATH, "base_hash": ORIGINAL.sha256_text(),
		"edits": [{"start_line": 1, "end_line": 1, "replacement": "new note"}]})
	var has_review := controller._pending_change_id == "edit"
	_expect(has_review == ready, "a packaged installation creates an approval only when its helper is verified")
	if has_review: controller.resolve_edit("edit", controller._active_turn_id, true)
	var result := str(controller.message_history.back().get("content", ""))
	if ready:
		_expect(result.begins_with("Applied") and FileAccess.get_file_as_string(PATH) == "new note\n", "verified helper applies ordinary BYOK disk edits")
	else:
		_expect(result.contains("matching verified Orca native helper") and FileAccess.get_file_as_string(PATH) == ORIGINAL,
			"missing helper guidance leaves the source unchanged")
		_call(api, "folder", "propose_file_operation", {"operation": "create_folder", "path": "res://fixture_folder"})
		_expect(controller._pending_change_id == "folder", "folder-only Work review remains available without a helper")
		if controller._pending_change_id == "folder":
			controller.resolve_edit("folder", controller._active_turn_id, true)
			_expect(DirAccess.dir_exists_absolute("res://fixture_folder"), "approved folder-only operation still applies")
	api.complete({"content": "Done."})
	for _frame in 8: await process_frame
	while filesystem.is_scanning() or filesystem.is_importing(): await process_frame
	if ready:
		controller.revert_edit("edit")
		_expect(FileAccess.get_file_as_string(PATH) == ORIGINAL, "the exact packaged helper also enables Revert")
	controller.queue_free()
	for _frame in 8: await process_frame
	while filesystem.is_scanning() or filesystem.is_importing(): await process_frame
	for failure in failures: printerr("disk_helper_editor_test: ", failure)
	print("disk_helper_editor_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _call(api: Harness.TestApi, id: String, name: String, arguments: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function",
		"function": {"name": name, "arguments": JSON.stringify(arguments)}}]})


func _expect(value: bool, message: String) -> void:
	if not value: failures.append(message)
