@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Operation = preload("res://addons/orca/scripts/project_file_operation.gd")
const Localization = preload("res://addons/orca/scripts/localization.gd")
const Harness = preload("res://tests/startup_verification_editor_test.gd")

var failures := PackedStringArray()
var view
var api := Harness.TestApi.new()
var folder := "res://organize_" + str(Time.get_ticks_usec())
var fs := EditorInterface.get_resource_filesystem()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _settle()
	var settings := EditorInterface.get_editor_settings()
	settings.set_setting(Config.SETTING_PROVIDER, "openai")
	settings.set_setting("orca/providers/openai/api_key", "synthetic-not-a-real-key")
	settings.set_setting("orca/providers/openai/model", "gpt-4o-mini")
	view = Chat.instantiate()
	root.add_child(view)
	var controller = view.agent_controller
	controller.set_api_client_for_testing(api)
	view._on_new_session_pressed()
	var nested := folder + "/scripts"
	var create := {"operation": "create_folder", "path": nested}
	controller.set_mode(Controller.AgentMode.PLAN)
	_send()
	_expect(not _offered(), "Plan hides the schema")
	_call("plan", create)
	_expect(_result("plan").contains("Plan mode") and not DirAccess.dir_exists_absolute(folder), "Plan rejects direct file operations")
	api.complete({"content": "Done"})
	await _settle()
	controller.set_mode(Controller.AgentMode.BUILD)
	_expect(controller.set_project_auto_apply_enabled(true), "test project grant")
	_send()
	_expect(_offered(), "Work exposes file operations")
	_call("reject", create)
	var card = view._change_cards.get("reject")
	if card == null:
		failures.append("Missing review: " + _result("reject"))
		_finish()
		return
	_expect(not DirAccess.dir_exists_absolute(folder) and not controller.can_authorize_pending_project_edits(), "Auto apply never authorizes file operations")
	card._reject.pressed.emit()
	_expect(_result("reject").contains("rejected") and not DirAccess.dir_exists_absolute(folder), "Reject has no side effects")
	_call("stop", {"operation": "create_folder", "path": folder})
	_expect(controller._proposals.has("stop"), "Stop fixture pending")
	controller.cancel_current_request()
	await _settle()
	_expect(not DirAccess.dir_exists_absolute(folder) and not controller._proposals.has("stop"), "Stop clears pending authority")
	_expect(str(controller.message_history.back().get("content", "")).count("- propose_file_operation: cancelled") == 1, "Stop checkpoints the cancelled file operation once")
	view._start_new_session()
	_send()
	_expect(api.busy, "new turn started after Stop")
	_call("create", create)
	card = view._change_cards.get("create")
	if card == null:
		failures.append("Missing create: " + _result("create"))
		_finish()
		return
	card._apply.pressed.emit()
	_expect(_result("create").begins_with("Applied") and DirAccess.dir_exists_absolute(nested), "nested folders created after review: " + _result("create"))
	api.complete({"content": "Done"})
	await _settle()
	if DirAccess.dir_exists_absolute(nested):
		await _operations(nested)
		card._revert.pressed.emit()
		_expect(DirAccess.dir_exists_absolute(folder), "Revert never removes a folder with new files")
	await _finish()


func _operations(nested: String) -> void:
	var path := nested + "/notes.txt"
	var target := folder + "/new.txt"
	_write(path, "original\r\n")
	for bad in ["res://", "res://.godot/hidden", "res://addons/orca/scripts", "res://project.godot", "res://.orca-update", "res://../outside", "res://x//z", "user://test"]:
		_expect(not Operation.new().prepare("bad", {"operation": "delete", "path": bad}).get("success", false), "unsafe path " + bad)
	_expect(not Operation.new().prepare("bad", {"operation": "delete", "path": path, "force": true}).get("success", false), "unknown arguments denied")
	var link := folder + "/linked"
	if DirAccess.open(folder).create_link(ProjectSettings.globalize_path(nested), ProjectSettings.globalize_path(link)) == OK:
		_expect(not Operation.new().prepare("bad", {"operation": "create_folder", "path": link + "/new"}).get("success", false), "linked traversal denied")
		DirAccess.remove_absolute(link)
	var args := {"operation": "duplicate", "path": path, "destination": target}
	var collision := Operation.new()
	_expect(collision.prepare("collision", args).get("success", false), "prepare collision check")
	_write(target, "already occupied")
	_expect(collision.apply(_allow).begins_with("Conflict:") and FileAccess.get_file_as_string(target) == "already occupied", "destination created after review must win")
	DirAccess.remove_absolute(target)
	var interrupted := Operation.new()
	_expect(interrupted.prepare("rollback", {"operation": "move", "path": path, "destination": target}).get("success", false), "prepare rollback")
	var calls := [0]
	var revoke := func():
		calls[0] += 1
		return calls[0] < 3
	_expect(interrupted.apply(revoke).contains("rolled back") and FileAccess.file_exists(path) and not FileAccess.file_exists(target), "authority lost after destination publication rolls back the write")
	await _settle()
	var stale := Operation.new()
	_expect(stale.prepare("stale", args).get("success", false), "prepare duplicate")
	_write(path, "newer")
	_expect(stale.apply(_allow).begins_with("Conflict:") and not FileAccess.file_exists(target), "source changed before Apply")
	var copy := await _apply(args)
	if copy != null:
		_expect(FileAccess.get_file_as_string(target) == "newer", "duplicate preserves bytes")
		_write(target, "user work")
		_expect(copy.revert(_allow).begins_with("Error:") and FileAccess.get_file_as_string(target) == "user work", "stale Revert protects new bytes")
		_write(target, "newer")
		await _undo(copy)
	var renamed := nested + "/renamed.txt"
	var rename := await _apply({"operation": "rename", "path": path, "destination": renamed})
	if rename != null: await _undo(rename)
	var script := nested + "/hero.gd"
	var owner := folder + "/hero.tscn"
	_write(script, "extends Node\n")
	fs.scan()
	await _settle()
	var uid := FileAccess.get_file_as_string(script + ".uid").strip_edges()
	var clone := folder + "/copy.gd"
	var script_copy := await _apply({"operation": "duplicate", "path": script, "destination": clone})
	if script_copy != null:
		var copy_uid := FileAccess.get_file_as_string(clone + ".uid").strip_edges()
		_expect(uid != copy_uid and ResourceUID.get_id_path(ResourceUID.text_to_id(copy_uid)) == clone, "duplicate owns a fresh UID")
		await _undo(script_copy)
	var scene_uid := ResourceUID.id_to_text(ResourceUID.create_id())
	var source := '[gd_scene format=3 uid="%s"]\n\n[ext_resource type="Script" uid="%s" path="%s" id="1"]\n\n[node name="Hero" type="Node"]\nscript = ExtResource("1")\n' % [scene_uid, uid, script]
	_write(owner, source)
	var scene_copy_path := folder + "/hero_copy.tscn"
	var scene_copy := await _apply({"operation": "duplicate", "path": owner, "destination": scene_copy_path})
	if scene_copy != null:
		var copied := FileAccess.get_file_as_string(scene_copy_path)
		_expect(not copied.contains(scene_uid) and copied.contains(uid) and copied.contains(script), "scene copy replaces only its own UID")
		await _undo(scene_copy)
	var new_dir := folder + "/code"
	var move_args := {"operation": "move", "path": nested, "destination": new_dir}
	var new_ref := Operation.new()
	_expect(new_ref.prepare("ref", move_args).get("success", false), "prepare before reference change")
	var config := folder + "/example.cfg"
	_write(config, '[test]\nentry="*%s"\n' % script)
	_expect(new_ref.apply(_allow).begins_with("Conflict:") and FileAccess.file_exists(script), "a new unsupported reference blocks Apply")
	DirAccess.remove_absolute(config)
	_expect(not Operation.new().prepare("delete", {"operation": "delete", "path": nested}).get("success", false), "referenced delete denied")
	var moved := await _apply(move_args)
	if moved != null:
		_expect(FileAccess.get_file_as_string(owner) == source.replace(nested, new_dir), "exact serialized reference rewritten")
		_expect(FileAccess.get_file_as_string(new_dir + "/hero.gd.uid").strip_edges() == uid, "moved script keeps its UID")
		_expect(ResourceUID.get_id_path(ResourceUID.text_to_id(uid)) == new_dir + "/hero.gd", "editor resolves moved script UID")
		_write(config, '[test]\nentry="%s/hero.gd"\n' % new_dir)
		_expect(moved.revert(_allow).begins_with("Error:"), "new dependent blocks Revert")
		DirAccess.remove_absolute(config)
		await _undo(moved)
		_expect(FileAccess.get_file_as_string(owner) == source, "reference restored byte for byte")
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var asset := folder + "/texture.png"
	image.save_png(asset)
	fs.scan()
	await _settle()
	var asset_uid := ResourceLoader.get_resource_uid(asset)
	var moved_asset := await _apply({"operation": "move", "path": asset, "destination": nested + "/image.png"})
	if moved_asset != null:
		_expect(FileAccess.file_exists(Operation._cache_prefix(nested + "/image.png") + "ctex"), "the moved texture has a new imported artifact")
		_expect(asset_uid != -1 and ResourceLoader.get_resource_uid(nested + "/image.png") == asset_uid, "image UID retained after reimport")
		await _undo(moved_asset)
	_send()
	_call("delete", {"operation": "delete", "path": folder})
	var delete_card = view._change_cards.get("delete")
	_expect(delete_card != null and DirAccess.dir_exists_absolute(folder), "delete is pending review: " + _result("delete"))
	if delete_card != null:
		_expect(delete_card._apply.text == "Delete" and delete_card._paths.text.contains(script), "explicit Delete action lists the tree")
		Localization.select_language("es")
		await _settle()
		_expect(delete_card._note.text.contains("rutas dinámicas") and delete_card._paths.text.contains(script) and delete_card.get_combined_minimum_size().x <= 280 * EditorInterface.get_editor_scale(), "translated narrow review preserves paths")
		Localization.select_language("en")
		delete_card._apply.pressed.emit()
		_expect(not DirAccess.dir_exists_absolute(folder) and delete_card._note.text.contains("Orca/file-recovery/") and not _result("delete").contains("file-recovery"), "local recovery receipt after explicit delete: " + _result("delete"))
		api.complete({"content": "Done"})
		await _settle()
		delete_card._revert.pressed.emit()
		await _settle()
		_expect(DirAccess.dir_exists_absolute(folder), delete_card._note.text)
		_expect(FileAccess.get_file_as_string(path) == "newer" and FileAccess.get_file_as_string(owner) == source, "directory and exact files recovered")


func _apply(args: Dictionary) -> Operation:
	var operation := Operation.new()
	var proposal := operation.prepare("fixture", args)
	if not proposal.get("success", false):
		failures.append(str(args) + ": " + proposal.error)
		return null
	var result := operation.apply(_allow)
	await _settle()
	_expect(result.begins_with("Applied"), str(args) + ": " + result)
	return operation if result.begins_with("Applied") else null


func _undo(operation: Operation) -> void:
	var result := operation.revert(_allow)
	_expect(result.begins_with("Reverted"), result)
	await _settle()


func _allow() -> bool: return true


func _settle() -> void:
	# Import progress can pump frames from inside a scan. Require consecutive
	# idle frames after it finishes before driving the next editor action.
	var idle := 0
	while idle < 8:
		await process_frame
		idle = 0 if fs.is_scanning() or fs.is_importing() else idle + 1


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _send() -> void:
	view.prompt_input.text = "Organize files. Do not run the game."
	view._on_send_button_pressed()


func _offered() -> bool:
	return api.requests[-1].tools.any(func(tool): return tool.function.name == Operation.NAME)


func _call(id: String, args: Dictionary) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": Operation.NAME, "arguments": JSON.stringify(args)}}]})


func _result(id: String) -> String:
	var matching: Array = api.requests[-1].messages.filter(func(message): return message.get("tool_call_id") == id)
	return matching[0].content if matching.size() == 1 else ""


func _expect(condition: bool, message: String) -> void:
	if not condition: failures.append(message)


func _finish() -> void:
	if api.busy: api.complete({"content": "Done"})
	view.queue_free()
	await _settle()
	for failure in failures: print("FAIL: ", failure)
	print("project_files_editor_test: " + ("PASS" if failures.is_empty() else "FAIL"))
	quit(0 if failures.is_empty() else 1)
