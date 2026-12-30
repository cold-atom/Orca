@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Operation = preload("res://addons/orca/scripts/project_file_operation.gd")
const FileCard = preload("res://addons/orca/scripts/project_file_card.gd")
const InstanceRemoval = preload("res://addons/orca/scripts/editor_instance_removal.gd")
const LocalAssetImport = preload("res://addons/orca/scripts/local_asset_import.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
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
	_expect(not controller._asset_helper_executable().is_empty(), "the test uses the verified native publication helper")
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
	var cancelled_card = view._change_cards["stop"]
	_send()
	_call("stop", create)
	var retry = view._change_cards.get(controller._pending_change_id)
	_expect(is_instance_valid(retry) and retry != cancelled_card and retry._apply.visible and not cancelled_card._apply.visible, "a provider ID reused after Stop gets an independent review")
	if is_instance_valid(retry): retry._reject.pressed.emit()
	_expect(_result("stop").contains("rejected") and not DirAccess.dir_exists_absolute(folder), "the new card resolves its own turn")
	if not controller._pending_change_id.is_empty(): controller.cancel_current_request()
	elif api.busy: api.complete({"content": "Done"})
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
	_expect(view._session["changed_file_count"] == 0, "creating folders does not count as changing files")
	api.complete({"content": "Done"})
	await _settle()
	if DirAccess.dir_exists_absolute(nested):
		await _test_search_only_ancestor(nested)
		await _settings_on_limited_filesystem()
		await _settings_after_staging_cleanup_failure()
		await _empty_file(nested + "/empty.txt", card)
		await _auto_apply_conflicts(nested)
		await _new_dependency_cases(nested)
		await _spaced_scene_identity(nested)
		await _unrestorable_deletion(nested)
		await _grouped_deletion(nested)
		await _dependent_image_import(nested)
		await _runtime_cleanup_warning(nested)
		await _crlf_move_reimport(nested)
		await _registered_global_class(nested)
		await _removed_destination_parent(nested)
		await _bom_reference_scan(nested)
		_oversized_capture_recovery(nested)
		await _private_recovery_paths(nested)
		await _operations(nested)
		card._revert.pressed.emit()
		_expect(DirAccess.dir_exists_absolute(folder), "Revert never removes a folder with new files")
		await _texture_history(nested)
	await _finish()


func _test_search_only_ancestor(directory: String) -> void:
	var path := directory.path_join("search_only.txt")
	var original := "original\r\n"
	_write(path, original)
	_send()
	var id := "search_only_patch"
	_call(id, {"filepath": path, "base_hash": FileAccess.get_sha256(path),
		"edits": [{"start_line": 1, "end_line": 1, "replacement": "reviewed"}]}, "apply_patch")
	var card = view._change_cards.get(id)
	_expect(is_instance_valid(card), "prepare a reviewed patch inside the writable project")
	if is_instance_valid(card):
		var ancestor := ProjectSettings.globalize_path("res://").simplify_path().get_base_dir()
		var permissions := FileAccess.get_unix_permissions(ancestor)
		var search_only := FileAccess.UNIX_EXECUTE_OWNER | FileAccess.UNIX_EXECUTE_GROUP | FileAccess.UNIX_EXECUTE_OTHER
		var changed := FileAccess.set_unix_permissions(ancestor, search_only)
		_expect(changed == OK and FileAccess.get_unix_permissions(ancestor) == search_only and FileAccess.file_exists(path),
			"the ancestor has search-only mode and the existing file is reachable")
		card._apply_button.pressed.emit()
		_expect(FileAccess.get_file_as_bytes(path) == "reviewed\r\n".to_utf8_buffer(),
			"L06: reviewed Apply can replace a file through a search-only ancestor: " + _result(id))
		await _complete_turn()
		card._revert_button.pressed.emit()
		var restored := FileAccess.set_unix_permissions(ancestor, permissions)
		_expect(restored == OK and FileAccess.get_file_as_bytes(path) == original.to_utf8_buffer()
			and card._proposal["status"] == "reverted", "the reviewed inverse restores the exact bytes through the same ancestor")
		DirAccess.remove_absolute(path)
	else:
		await _complete_turn()


func _settings_on_limited_filesystem() -> void:
	var path := "res://project.godot"
	var original := FileAccess.get_file_as_bytes(path)
	var setting := "display/window/size/viewport_width"
	var original_width = ProjectSettings.get_setting(setting)
	var preload_library := OS.get_environment("LD_PRELOAD")
	for no_rename in [false, true]:
		_send()
		var id := "limited_volume_" + str(no_rename)
		_call(id, {"base_hash": FileAccess.get_sha256(path), "changes": [{"setting_path": setting, "value": 1550}]}, "propose_project_settings_changes")
		var card = view._change_cards.get(id)
		_expect(is_instance_valid(card), "review a typed project setting before injecting unsupported filesystem operations")
		if not is_instance_valid(card):
			await _complete_turn()
			return
		OS.set_environment("LD_PRELOAD", OS.get_environment("ORCA_TEST_FILE_SYSCALL_LIBRARY"))
		if no_rename: OS.set_environment("ORCA_TEST_NO_EXCLUSIVE_RENAME", "1")
		card._apply_button.pressed.emit()
		if preload_library.is_empty(): OS.unset_environment("LD_PRELOAD")
		else: OS.set_environment("LD_PRELOAD", preload_library)
		OS.unset_environment("ORCA_TEST_NO_EXCLUSIVE_RENAME")
		var intact := FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == original
		var directory := DirAccess.open("res://")
		directory.include_hidden = true
		_expect(not Array(directory.get_files()).any(func(name): return name.begins_with(".orca_backup_") or name.begins_with(".orca_tmp_")),
			"a settled filesystem capability failure leaves no replacement artifact")
		_expect(intact and ProjectSettings.get_setting(setting) == original_width and _result(id).begins_with("Error:"),
			"unsupported publication or capture leaves project.godot and live settings intact (rename unsupported: %s)" % no_rename)
		if not intact:
			# Repair the disposable fixture so remaining checks can still run
			# against the baseline with the known missing-project-file failure.
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(original)
			file.close()
		_remove_test_backups("res://")
		await _complete_turn()


func _auto_apply_conflicts(directory: String) -> void:
	var controller = view.agent_controller
	OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
	for scope in ["scripts", "project"]:
		if scope == "project":
			_expect(Config.set_project_edit_default(true) and controller.set_project_auto_apply_enabled(true, true), "remembered project Auto apply")
		else:
			_expect(controller.set_auto_apply_enabled(true), "legacy script Auto apply")
		_expect(controller.set_blender_auto_apply_enabled(true), "independent Blender permission")
		var path := directory.path_join(scope + "_collision.gd")
		_send()
		Tools._set_replacement_test_faults({"competing_save_before_publish": 1})
		_new_script(scope, path)
		_expect(_result(scope).contains("occupies the destination") and FileAccess.file_exists(path), "write-boundary conflict on " + scope)
		_followup_needs_review("after_" + scope, path.get_basename() + "_followup.gd")
		await _complete_turn()
		controller.apply_project_edit_default()
		_expect(not controller.auto_apply_enabled() and controller.blender_auto_apply_enabled(), "pause survives default refresh without revoking Blender: " + scope)
		DirAccess.remove_absolute(path)
		await _settle()

	var note := directory.path_join("paused_delete.txt")
	_write(note, "reviewed original")
	controller.set_project_auto_apply_enabled(true, true)
	_send()
	_call("uncertain_delete", {"operation": "delete", "path": note})
	var card = view._change_cards.get("uncertain_delete")
	_expect(is_instance_valid(card), "Delete still needs review under Auto apply")
	if is_instance_valid(card):
		Tools._set_replacement_test_faults({"competing_save_before_publish": 1})
		card._apply.pressed.emit()
		_expect(_result("uncertain_delete").begins_with("Recovery required:") and FileAccess.get_file_as_string(note).contains("independent"), "Delete preserves an independent save and reports recovery")
		_expect(card._note.text.contains(ProjectSettings.globalize_path("res://")) and not _result("uncertain_delete").contains(".orca_backup_"),
			"a file operation's preserved backup path is available on its local card only")
		_followup_needs_review("after_delete", directory.path_join("after_delete.gd"))
	await _complete_turn()
	_remove_test_backups(directory)

	controller.set_project_auto_apply_enabled(true, true)
	var copy := note.get_basename() + "_copy.txt"
	_send()
	_call("revert_pause", {"operation": "duplicate", "path": note, "destination": copy})
	card = view._change_cards.get("revert_pause")
	_expect(is_instance_valid(card), "prepare duplicate with a usable Revert")
	if is_instance_valid(card): card._apply.pressed.emit()
	await _complete_turn()
	var reviewed_bytes := FileAccess.get_file_as_string(copy)
	_write(copy, "independent save after approval")
	controller.revert_edit("revert_pause")
	_expect(not controller.auto_apply_enabled() and controller.blender_auto_apply_enabled()
		and FileAccess.get_file_as_string(copy) == "independent save after approval", "a stale Revert pauses before writing and keeps Blender enabled")
	_write(copy, reviewed_bytes)
	controller.set_project_auto_apply_enabled(true, true)
	Tools._set_replacement_test_faults({"competing_save_before_publish": 1})
	if is_instance_valid(card):
		card._revert.pressed.emit()
		_expect(controller._proposals.get("revert_pause", {}).get("status") == "revert_recovery_required"
			and FileAccess.get_file_as_string(copy).contains("independent"), "uncertain Revert retains the competing bytes")
	_expect(not controller.auto_apply_enabled() and controller.blender_auto_apply_enabled(), "uncertain Revert pauses only project editing")
	controller.apply_project_edit_default()
	_send()
	_followup_needs_review("after_revert", directory.path_join("after_revert.gd"))
	await _complete_turn()
	Config.set_project_edit_default(false)
	controller.set_auto_apply_enabled(false)
	Tools._clear_replacement_test_faults()
	OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
	_remove_test_backups(directory)


func _settings_after_staging_cleanup_failure() -> void:
	var controller = view.agent_controller
	var path := "res://project.godot"
	var setting := "display/window/size/viewport_width"
	var original := FileAccess.get_file_as_string(path)
	var original_width = ProjectSettings.get_setting(setting)
	var new_width: int = int(original_width) + 100
	var preload_library := OS.get_environment("LD_PRELOAD")
	for reverting in [false, true]:
		_send()
		var id := "staging_cleanup_" + str(reverting)
		_call(id, {"base_hash": FileAccess.get_sha256(path), "changes": [{"setting_path": setting, "value": new_width}]},
			"propose_project_settings_changes")
		var card = view._change_cards.get(id)
		_expect(is_instance_valid(card), "prepare viewport settings for staging cleanup test")
		if not is_instance_valid(card):
			await _complete_turn()
			break
		if reverting:
			card._apply_button.pressed.emit()
			_expect(ProjectSettings.get_setting(setting) == new_width, "ordinary typed Apply establishes the Revert baseline")
			await _complete_turn()
		OS.set_environment("LD_PRELOAD", OS.get_environment("ORCA_TEST_FILE_SYSCALL_LIBRARY"))
		OS.set_environment("ORCA_TEST_STAGING_UNLINK_FAIL", "1")
		if reverting: card._revert_button.pressed.emit()
		else: card._apply_button.pressed.emit()
		OS.unset_environment("ORCA_TEST_STAGING_UNLINK_FAIL")
		if preload_library.is_empty(): OS.unset_environment("LD_PRELOAD")
		else: OS.set_environment("LD_PRELOAD", preload_library)
		var directory := DirAccess.open("res://")
		directory.include_hidden = true
		var staging := Array(directory.get_files()).filter(func(name): return name.begins_with(".orca_tmp_"))
		var on_disk := FileAccess.get_file_as_string(path)
		var label := "Revert" if reverting else "Apply"
		var synced: bool = ProjectSettings.get_setting(setting) == (original_width if reverting else new_width)
		_expect(synced and (on_disk == original if reverting else on_disk.contains("viewport_width=%d" % new_width)),
			"%s synchronizes live settings after verified installation with failed staging unlink" % label)
		_expect(staging.size() == 1 and FileAccess.get_file_as_string("res://" + staging[0]) == on_disk,
			"%s retains the staging file containing the published bytes" % label)
		if not reverting:
			_expect(controller._proposals.get(id, {}).get("status") == "applied_recovery"
				and _result(id).begins_with("Cleanup required:"), "typed Apply reports the cleanup-qualified success")
			await _complete_turn()
			card._revert_button.pressed.emit()
			await _settle()
		else:
			_expect(not controller._proposals.has(id), "cleanup-qualified Revert resolves the typed edit")
		for name in staging: directory.remove(name)
		_remove_test_backups("res://")
		if FileAccess.get_file_as_string(path) != original:
			_write(path, original)
		if ProjectSettings.get_setting(setting) != original_width:
			ProjectSettings.set_setting(setting, original_width)
		await _settle()


func _new_script(id: String, path: String) -> void:
	_call(id, {"filepath": path, "base_hash": "", "edits": [{"start_line": 1, "end_line": 0, "replacement": "extends Node\n"}]}, "apply_patch")


func _followup_needs_review(id: String, path: String) -> void:
	var controller = view.agent_controller
	_new_script(id, path)
	_expect(controller._pending_change_id == id and not controller.auto_apply_enabled() and not FileAccess.file_exists(path), "the next eligible edit must wait for review: " + id)
	if controller._pending_change_id == id:
		controller.resolve_edit(id, controller._active_turn_id, false)
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".uid"): DirAccess.remove_absolute(path + ".uid")


func _complete_turn() -> void:
	if not view.agent_controller._pending_change_id.is_empty():
		view.agent_controller.cancel_current_request()
	elif api.busy:
		api.complete({"content": "Done."})
	await _settle()


func _remove_test_backups(directory: String) -> void:
	var dir := DirAccess.open(directory)
	dir.include_hidden = true
	for name in dir.get_files():
		if name.begins_with(".orca_backup_"): dir.remove(name)


func _new_dependency_cases(directory: String) -> void:
	var target := directory.path_join("dependency.tscn")
	var moved := target.get_basename() + "_moved.tscn"
	var nested := directory.path_join("consumers")
	DirAccess.make_dir_absolute(nested)
	var scene_owner := nested.path_join("built_in.tscn")
	var script_owner := nested.path_join("load_path.gd")
	_write(target, "[gd_scene format=3]\n[node name=\"Item\" type=\"Node\"]\n")
	fs.scan()
	await _settle()
	var rename := {"operation": "rename", "path": target, "destination": moved}
	var delete := {"operation": "delete", "path": target}
	for form in ["built-in", "load", "ResourceLoader.load"]:
		var owner := scene_owner if form == "built-in" else script_owner
		var prepared := Operation.new()
		_expect(prepared.prepare("late_reference", rename).get("success", false), "fresh review before adding " + form)
		_write_dependency(owner, form, target)
		for arguments in [rename, delete]:
			var denied := Operation.new().prepare("literal_dependency", arguments)
			_expect(str(denied.get("error", "")).contains(owner), "%s blocks %s" % [form, arguments["operation"]])
		var denied_apply := prepared.apply(_allow, _helper())
		_expect(denied_apply.begins_with("Conflict:") and FileAccess.file_exists(target) and not FileAccess.file_exists(moved), form + " added during review blocks Apply")
		DirAccess.remove_absolute(owner)
		await _settle()
		if FileAccess.file_exists(moved):
			await _undo(prepared)
		var move := await _apply(rename)
		if move == null: continue
		_write_dependency(owner, form, moved)
		var denied_revert := move.revert(_allow, _helper())
		_expect(denied_revert.contains(owner) and FileAccess.file_exists(moved), form + " added after Apply blocks Revert")
		DirAccess.remove_absolute(owner)
		await _settle()
		if FileAccess.file_exists(moved): await _undo(move)
	var copy := await _apply({"operation": "duplicate", "path": target, "destination": moved})
	if copy != null:
		_expect(ResourceLoader.get_resource_uid(moved) != ResourceUID.INVALID_ID, "duplicate gets a fresh identity even if the source has no UID field")
		_write_dependency(scene_owner, "built-in", moved)
		_expect(copy.revert(_allow, _helper()).contains(scene_owner) and FileAccess.file_exists(moved), "a built-in script blocks removal of a newly referenced duplicate")
		DirAccess.remove_absolute(scene_owner)
		await _settle()
		if FileAccess.file_exists(moved): await _undo(copy)


func _write_dependency(owner: String, form: String, reference: String) -> void:
	if form != "built-in":
		_write(owner, "extends Node\nfunc dep():\n\treturn %s(%s)\n" % [form, var_to_str(reference.trim_prefix("res://"))])
		return
	var script := GDScript.new()
	script.source_code = "extends Node\nconst ITEM = preload(%s)\n" % var_to_str(reference)
	var node := Node.new()
	node.name = "BuiltIn"
	node.set_script(script)
	var scene := PackedScene.new()
	_expect(scene.pack(node) == OK and ResourceSaver.save(scene, owner) == OK, "save real built-in GDScript with ResourceSaver")
	node.free()


func _spaced_scene_identity(directory: String) -> void:
	var original := directory.path_join("a_identity.tscn")
	var copy := directory.path_join("z_identity.tscn")
	var uid := ResourceUID.create_id()
	var text := '[gd_scene format=3 uid = "%s"]\n[node name="Identity" type="Node"]\n' % ResourceUID.id_to_text(uid)
	_write(original, text)
	fs.scan()
	await _settle()
	var duplicate := await _apply({"operation": "duplicate", "path": original, "destination": copy})
	if duplicate != null:
		var copy_uid := ResourceLoader.get_resource_uid(copy)
		_expect(copy_uid != ResourceUID.INVALID_ID and copy_uid != uid and ResourceUID.get_id_path(uid) == original
			and ResourceUID.get_id_path(copy_uid) == copy, "a spaced scene UID is replaced exactly and cannot redirect the original")
		_check_uid_in_fresh_process(uid, original)
		await _undo(duplicate)
		_expect(FileAccess.get_file_as_string(original) == text and ResourceUID.get_id_path(uid) == original and not FileAccess.file_exists(copy), "Revert keeps the original spaced header and UID")
		_check_uid_in_fresh_process(uid, original)
	var owner := directory.path_join("uid_owner.gd")
	_write(owner, 'extends Node\nconst SCENE = preload("%s")\n' % ResourceUID.id_to_text(uid))
	_expect(str(Operation.new().prepare("delete_uid", {"operation": "delete", "path": original}).get("error", "")).contains(owner), "a saved UID reference blocks deletion of a spaced resource header")
	DirAccess.remove_absolute(owner)
	var ambiguous := directory.path_join("ambiguous.tscn")
	_write(ambiguous, '[gd_scene format=3 uid="%s" uid = "%s"]\n[node name="Ambiguous" type="Node"]\n' %
		[ResourceUID.id_to_text(uid), ResourceUID.id_to_text(ResourceUID.create_id())])
	_expect(str(Operation.new().prepare("ambiguous_uid", {"operation": "delete", "path": ambiguous}).get("error", "")).contains("Ambiguous"), "duplicate UID fields fail closed before mutation")
	DirAccess.remove_absolute(ambiguous)
	var ref_owner := directory.path_join("uid_scene.tscn")
	_write(ref_owner, '[gd_scene format=3]\n[ext_resource type="PackedScene" uid = "%s" path = "%s" id="1"]\n[node name="Instanced" instance=ExtResource("1")]\n' % [ResourceUID.id_to_text(uid), original])
	var move := await _apply({"operation": "rename", "path": original, "destination": copy})
	if move != null:
		_expect(FileAccess.get_file_as_string(ref_owner).contains('path = "' + copy + '"'), "spaced ext_resource fields rewrite without changing identity")
		await _undo(move)
	DirAccess.remove_absolute(ref_owner)
	await _settle()


func _check_uid_in_fresh_process(uid: int, path: String) -> void:
	var output := []
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/fixtures/project_file_uid_probe.gd", "--", ResourceUID.id_to_text(uid), path])
	var code := OS.execute(OS.get_executable_path(), args, output, true)
	var transcript := "\n".join(output)
	_expect(code == 0 and transcript.contains("UID cache: PASS") and not transcript.contains("ERROR:"), "fresh Godot process sees the original UID: " + transcript)


func _unrestorable_deletion(directory: String) -> void:
	var dependent_folder := directory.path_join("dependencies")
	DirAccess.make_dir_absolute(dependent_folder)
	var script := dependent_folder.path_join("spawner.gd")
	var sibling_scene := dependent_folder.path_join("item.tscn")
	var sibling_script := dependent_folder.path_join("item.gd")
	_write(sibling_scene, "[gd_scene format=3]\n[node name=\"Item\" type=\"Node\"]\n")
	_write(sibling_script, "extends Node\n")
	for dependency in [sibling_scene, sibling_script]:
		var source := "extends Node\nconst ITEM = preload(%s)\n" % var_to_str(dependency.get_file())
		_write(script, source)
		fs.scan()
		await _settle()
		var delete := Operation.new()
		var prepared := delete.prepare("dependent_delete", {"operation": "delete", "path": dependent_folder})
		_expect(not prepared.get("success", false) and str(prepared.get("error", "")).contains(script), "Delete must not offer an inverse that cannot compile with sibling " + dependency.get_file())
		_expect(FileAccess.get_file_as_string(script) == source, "denying Delete leaves the exact GDScript source intact")
	_expect(FileAccess.file_exists(sibling_scene) and FileAccess.file_exists(sibling_script), "all sibling source paths stay available")
	# A runtime load does not require the sibling to exist while Revert
	# compiles this script, so the same tree remains eligible for Delete.
	var runtime_source := "extends Node\nfunc dep():\n\treturn load(%s)\n" % var_to_str(sibling_scene.trim_prefix("res://"))
	_write(script, runtime_source)
	fs.scan()
	await _settle()
	var supported := await _apply({"operation": "delete", "path": dependent_folder})
	if supported != null:
		await _undo(supported)
		_expect(FileAccess.get_file_as_string(script) == runtime_source and FileAccess.file_exists(sibling_scene),
			"Delete/Revert restores the runtime-load control byte for byte")
	_write(script, "extends Node\n")
	fs.scan()
	await _settle()


func _grouped_deletion(directory: String) -> void:
	var art := directory.path_join("group_art")
	var scenes := directory.path_join("group_scenes")
	DirAccess.make_dir_absolute(art)
	DirAccess.make_dir_absolute(scenes)
	var image_path := art.path_join("art.png")
	var scene_path := scenes.path_join("wrapper.tscn")
	var sidecar := image_path + ".import"
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE_VIOLET)
	image.save_png(image_path)
	fs.scan()
	await _settle()
	var image_uid := ResourceLoader.get_resource_uid(image_path)
	var scene_uid := ResourceUID.create_id()
	var scene := '[gd_scene format=3 uid="%s"]\n\n[ext_resource type="Texture2D" uid="%s" path="%s" id="1"]\n\n[node name="Art" type="Sprite2D"]\ntexture = ExtResource("1")\n' % [
		ResourceUID.id_to_text(scene_uid), ResourceUID.id_to_text(image_uid), image_path]
	_write(scene_path, scene)
	var image_hash := FileAccess.get_sha256(image_path)
	var import_text := FileAccess.get_file_as_string(sidecar)
	var args := {"operation": "delete", "path": image_path, "related_paths": [scene_path]}
	var swapped := {"operation": "delete", "path": scene_path, "related_paths": [image_path]}
	var expected_paths := [image_path, sidecar, scene_path]
	var intact := func(): return FileAccess.get_sha256(image_path) == image_hash and FileAccess.get_file_as_string(sidecar) == import_text \
		and FileAccess.get_file_as_string(scene_path) == scene
	var absent := func(): return expected_paths.all(func(path): return not FileAccess.file_exists(path))
	var lone := Operation.new().prepare("single", {"operation": "delete", "path": image_path})
	_expect(str(lone.get("error", "")).contains(scene_path), "single Delete still refuses a PNG referenced by its saved wrapper")
	for related in [null, "not an array", [], [42], [image_path], [scene_path, scene_path], [sidecar], [scenes],
			[scene_path, scene_path, scene_path, scene_path]]:
		_expect(not Operation.new().prepare("bad_group", {"operation": "delete", "path": image_path, "related_paths": related}).get("success", false),
			"reject malformed grouped Delete selection: " + str(related))
	_expect(not Operation.new().prepare("bad_group", {"operation": "delete", "path": art, "related_paths": [scene_path]}).get("success", false),
		"grouped Delete cannot include any folder, including the primary")
	_expect(not Operation.new().prepare("bad_group", {"operation": "duplicate", "path": image_path, "destination": art.path_join("copy.png"),
		"related_paths": [scene_path]}).get("success", false), "related_paths is Delete-only")
	_expect(Operation.new().prepare("bad_primary", args, "stale").get("error") == LocalAssetImport.ATTACHED_IMAGE_CHANGED
		and Operation.new().prepare("bad_related", swapped, "", {image_path: "stale"}).get("error") == LocalAssetImport.ATTACHED_IMAGE_CHANGED,
		"the live attachment hash binds a PNG as primary or related")
	_expect(Operation.new().prepare("matched_related", swapped, "", {image_path: image_hash}).get("success", false),
		"an exact matching image binding permits the swapped selection")
	var first_config := directory.path_join("cycle_a.cfg")
	var second_config := directory.path_join("cycle_b.cfg")
	_write(first_config, '[fixture]\nreference="%s"\n' % second_config)
	_write(second_config, '[fixture]\nreference="%s"\n' % first_config)
	var cycle := Operation.new().prepare("cycle", {"operation": "delete", "path": first_config, "related_paths": [second_config]})
	_expect(str(cycle.get("error", "")).contains("cyclic"), "a group with no safe publication order is denied before review")
	_write(first_config, "a")
	_write(second_config, "b")
	var independent := Operation.new()
	var pair := {"operation": "delete", "path": first_config, "related_paths": [second_config]}
	_expect(independent.prepare("independent", pair).get("success", false), "two unrelated files can share one review")
	var edit_first := func():
		if not FileAccess.file_exists(second_config) and FileAccess.get_file_as_string(first_config) == "a":
			_write(first_config, "independent change")
		return true
	var raced := independent.apply(edit_first, _helper())
	_expect(raced.begins_with("Conflict:") and FileAccess.get_file_as_string(first_config) == "independent change"
		and FileAccess.get_file_as_string(second_config) == "b", "roll back the independent member after a competing save: " + raced)
	await _settle()
	var different_case := directory.path_join("Cycle_A.cfg")
	if not FileAccess.file_exists(different_case):
		_write(different_case, "distinct file on a case-sensitive volume")
		_write(directory.path_join("case_owner.cfg"), '[fixture]\npath="%s"\n' % different_case)
		_expect(Operation.new().prepare("case", pair).get("success", false), "do not treat a case-distinct reference as a group member")
		DirAccess.remove_absolute(directory.path_join("case_owner.cfg"))
		DirAccess.remove_absolute(different_case)
	DirAccess.remove_absolute(first_config)
	DirAccess.remove_absolute(second_config)

	var outside := directory.path_join("outside_group.cfg")
	for reference in [ResourceUID.id_to_text(scene_uid), scene_path, sidecar]:
		_write(outside, '[fixture]\nreference="%s"\n' % reference)
		var blocked := Operation.new().prepare("outside", args)
		var blocker: Dictionary = blocked.get("file_blocker", {})
		_expect(str(blocked.get("error", "")).contains(outside) and blocker.get("code") == "referenced" \
			and blocker.get("owner") == outside and blocker.get("path") == (sidecar if reference == sidecar else scene_path),
			"an outside reference to a UID, selected file or companion names the exact file and its owner")
	DirAccess.remove_absolute(outside)
	var late := Operation.new()
	_expect(late.prepare("late_group_ref", args).get("success", false), "prepare the exact group before outside evidence changes")
	_write(outside, '[fixture]\nreference="%s"\n' % scene_path)
	_expect(late.apply(_allow, _helper()).begins_with("Conflict:") and intact.call(), "Apply rechecks outside references to every member")
	DirAccess.remove_absolute(outside)
	var stale := Operation.new()
	_expect(stale.prepare("stale_group_member", args).get("success", false), "prepare before a sidecar revision")
	_write(sidecar, import_text + "\n")
	_expect(stale.apply(_allow, _helper()).begins_with("Conflict:") and FileAccess.get_file_as_string(scene_path) == scene \
		and FileAccess.get_file_as_string(sidecar) == import_text + "\n", "a stale companion blocks all group writes")
	_write(sidecar, import_text)

	var interrupted := Operation.new()
	var proposal := interrupted.prepare("interrupted_group", args, image_hash)
	_expect(proposal.get("success", false), "prepare the reviewed cross-directory group: " + str(proposal.get("error", "")))
	if proposal.get("success", false):
		var card := FileCard.new()
		root.add_child(card)
		card.configure(proposal)
		_expect(Array(card._paths.text.split("\n")) == expected_paths and card._apply.text == "Delete",
			"one explicit Delete review lists exactly the PNG, its sidecar, and the wrapper")
		card.free()
	var delete_steps := []
	var stop_delete := func():
		if FileAccess.file_exists(scene_path): return true
		delete_steps.append(FileAccess.file_exists(image_path) and FileAccess.file_exists(sidecar))
		return false
	var stopped := interrupted.apply(stop_delete, _helper())
	_expect(stopped.contains("rolled back") and delete_steps == [true] and intact.call() and interrupted.evidence().is_empty(),
		"the wrapper is removed before the image, and cancellation rolls it back without reporting committed files: " + stopped)
	await _settle()

	var operation := await _apply(args)
	if operation != null:
		_expect(absent.call() and operation.evidence() == {image_path: "", sidecar: "", scene_path: ""}
			and not ResourceUID.has_id(image_uid) and not ResourceUID.has_id(scene_uid)
			and DirAccess.dir_exists_absolute(art) and DirAccess.dir_exists_absolute(scenes),
			"confirmed group Delete records all absences, keeps both folders and removes the reviewed UIDs")
		_write(scene_path, '[gd_scene format=3]\n[node name="Independent" type="Node"]\n')
		_expect(operation.revert(_allow, _helper()).begins_with("Error:") and operation.revert_conflict \
			and not FileAccess.file_exists(image_path) and not FileAccess.file_exists(sidecar),
			"an independently recreated wrapper blocks all of Revert")
		DirAccess.remove_absolute(scene_path)
		var restore_steps := []
		var stop_restore := func():
			if not FileAccess.file_exists(image_path): return true
			restore_steps.append(FileAccess.get_file_as_string(sidecar) == import_text and not FileAccess.file_exists(scene_path))
			return false
		var stopped_restore := operation.revert(stop_restore, _helper())
		_expect(stopped_restore.contains("rolled back") and restore_steps == [true] and absent.call(),
			"Revert restores the image with its exact sidecar before the wrapper, and rolls back a partial inverse: " + stopped_restore)
		await _settle()
		var restored := operation.revert(_allow, _helper())
		_expect(restored.begins_with("Reverted") and intact.call() and ResourceUID.get_id_path(image_uid) == image_path \
			and ResourceUID.get_id_path(scene_uid) == scene_path, "Revert restores exact group bytes and UID mappings: " + restored)
		await _settle()
		if intact.call():
			await _grouped_cache_history(scenes, image_path, scene_path, args)
			await _grouped_revert_guards(args, image_path, sidecar, scene_path, scene)
	for path in expected_paths:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(art)
	DirAccess.remove_absolute(scenes)
	fs.scan()
	await _settle()


func _grouped_cache_history(directory: String, image: String, wrapper: String, arguments: Dictionary) -> void:
	var host := directory.path_join("host.tscn")
	_write(host, '[gd_scene format=3]\n[ext_resource type="PackedScene" path="%s" id="1"]\n[node name="Host" type="Node2D"]\n[node name="Art" parent="." instance=ExtResource("1")]\n' % wrapper)
	fs.scan()
	await _settle()
	EditorInterface.open_scene_from_path(host)
	await _settle()
	var level := EditorInterface.get_edited_scene_root()
	var removed := level.get_node_or_null("Art") if level != null else null
	_expect(is_instance_valid(removed), "open the level with the real linked wrapper")
	if not is_instance_valid(removed):
		if EditorInterface.get_open_scenes().has(host): EditorInterface.close_scene()
		DirAccess.remove_absolute(host)
		return
	var removal := InstanceRemoval.new()
	var review := removal.build("cache_fixture", host, FileAccess.get_sha256(host), {"operation": "remove_node", "node_path": "./Art"})
	_expect(review.get("success", false), "prepare an exact native detachment: " + str(review.get("error", "")))
	if review.get("success", false):
		var result := removal.apply(review, _allow)
		_expect(result.begins_with("Applied"), "commit the native detachment: " + result)
	EditorInterface.save_scene_as(host, false)
	await _settle()
	var cached_image := ResourceLoader.has_cached(image)
	var cached_wrapper := ResourceLoader.has_cached(wrapper)
	_expect(not FileAccess.get_file_as_string(host).contains(wrapper) and is_instance_valid(removed) and removed.get_parent() == null,
		"the saved level stopped referencing the prefab, but native Undo still owns the detached node")
	print("Grouped Delete native Undo cache: image=", cached_image, " wrapper=", cached_wrapper)
	var retained := Operation.new().prepare("retained_wrapper", {"operation": "delete", "path": wrapper})
	_expect(retained.get("file_blocker", {}).get("code") == "retained_instance" and str(retained.get("error", "")).contains("Undo"),
		"the undo blocker identifies the detached wrapper regardless of PackedScene cache")
	if cached_image or cached_wrapper:
		var denied := Operation.new().prepare("cached_group", arguments)
		_expect(str(denied.get("error", "")).contains("still loaded") or str(denied.get("error", "")).contains("Undo"),
			"a cached or retained member blocks the complete group")
	EditorInterface.close_scene()
	await _settle()
	var closed := Operation.new().prepare("closed_group", arguments)
	_expect(not is_instance_valid(removed) and closed.get("success", false),
		"closing the saved host releases its detached node and cached dependencies: " + str(closed.get("error", "")))
	DirAccess.remove_absolute(host)


func _grouped_revert_guards(arguments: Dictionary, image: String, sidecar: String, wrapper: String, scene: String) -> void:
	var external := wrapper.get_base_dir().path_join("separate_curve.tres")
	var resource := '[gd_resource type="Curve" format=3]\n[resource]\n'
	var linked := scene.replace("\n\n[node", '\n[ext_resource type="Curve" path="%s" id="2"]\n\n[node' % external) \
		+ 'metadata/curve = ExtResource("2")\n'
	_write(external, resource)
	_write(wrapper, linked)
	var operation := await _apply(arguments)
	if operation != null:
		_expect(FileAccess.get_file_as_string(external) == resource, "an external dependency is never implicitly included in Delete")
		DirAccess.remove_absolute(external)
		_expect(operation.revert(_allow, _helper()).contains(external) and not FileAccess.file_exists(image)
			and not FileAccess.file_exists(sidecar) and not FileAccess.file_exists(wrapper), "Revert cannot restore a wrapper with a now-missing serialized dependency")
		_write(external, resource)
		await _undo(operation)
		_expect(FileAccess.get_file_as_string(wrapper) == linked, "Revert succeeds when its external dependency is available again")
	_write(wrapper, scene)
	DirAccess.remove_absolute(external)
	var competing_scene := scene + "\n; independently restored wrapper\n"
	var collision := await _apply(arguments)
	if collision != null:
		var compete := func():
			if FileAccess.file_exists(image) and not FileAccess.file_exists(wrapper):
				_write(wrapper, competing_scene)
			return true
		var partial := collision.revert(compete, _helper())
		_expect(partial.begins_with("Recovery required:") and FileAccess.file_exists(image) and FileAccess.file_exists(sidecar)
			and FileAccess.get_file_as_string(wrapper) == competing_scene and not collision.recovery_location().is_empty(),
			"an independent wrapper wins a Revert collision and rollback keeps its prerequisites: " + partial)
		await _settle()


func _texture_history(directory: String) -> void:
	view._start_new_session()
	var scene := directory.path_join("sprite_history.tscn")
	_write(scene, '[gd_scene format=3]\n[node name="Root" type="Node2D"]\n[node name="Art" type="Sprite2D" parent="."]\n')
	var first := directory.path_join("texture_a.png")
	var second := directory.path_join("texture_b.png")
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.ROYAL_BLUE)
	image.save_png(first)
	image.fill(Color.ORANGE)
	image.save_png(second)
	fs.scan()
	await _settle()
	var moved := first.get_basename() + "_moved.png"
	var prepared_move := Operation.new()
	var rename := {"operation": "rename", "path": first, "destination": moved}
	_expect(prepared_move.prepare("late_texture", rename).get("success", false), "the unreferenced texture can be reviewed before it enters history")
	EditorInterface.open_scene_from_path(scene)
	await _settle()
	var root_node := EditorInterface.get_edited_scene_root()
	var sprite := root_node.get_node("Art") as Sprite2D
	_send()
	for path in [first, second]:
		var id: String = path.get_file().get_basename()
		_call(id, {"scene_path": scene, "base_hash": FileAccess.get_sha256(scene), "node_path": "./Art", "texture_path": path}, "propose_sprite_texture_change")
		var card = view._change_cards.get(id)
		_expect(is_instance_valid(card), "review current Sprite2D texture " + path + ": " + _result(id))
		if not is_instance_valid(card):
			await _complete_turn()
			return
		card._apply_button.pressed.emit()
		_expect(sprite.texture != null and sprite.texture.resource_path == path, "native texture assignment " + path)
	await _complete_turn()
	EditorInterface.save_scene_as(scene, false)
	var controller = view.agent_controller
	controller.record_editor_scene_save(scene)
	await _settle()
	_expect(FileAccess.get_file_as_string(scene).contains(second), "save the second texture")

	for args in [rename, {"operation": "delete", "path": first}]:
		var denied := Operation.new().prepare("undo_texture", args)
		_expect(str(denied.get("error", "")).contains("Undo"), "the prior texture retained by Undo blocks " + args["operation"])
	var late_apply := prepared_move.apply(_allow, _helper())
	_expect(late_apply.begins_with("Conflict:") and late_apply.contains("Undo"), "Apply rechecks texture history acquired after review")
	if FileAccess.file_exists(moved):
		# The old code can move the texture even though Undo still needs it.
		# Restore it before the independent prior-revision check.
		await _settle()
		await _undo(prepared_move)
	var transaction = controller._proposals["texture_b"]["_editor_transaction"]
	var displaced := first + ".fixture-held"
	_expect(DirAccess.rename_absolute(first, displaced) == OK, "simulate an independent move of the previous texture")
	var missing_inverse: String = transaction.revert(_allow)
	_expect(missing_inverse.contains("import revision") and sprite.texture.resource_path == second,
		"Orca's inverse cannot restore a missing external texture")
	_expect(DirAccess.rename_absolute(displaced, first) == OK, "restore the independent texture move")
	var first_bytes := FileAccess.get_file_as_bytes(first)
	# An independent edit to the prior source must block the inverse even
	# though Godot still owns the exact texture object.
	image.fill(Color.VIOLET)
	image.save_png(first)
	var inverse: String = transaction.revert(_allow)
	var stayed := sprite.texture != null and sprite.texture.resource_path == second
	_expect(stayed and inverse.contains("import revision"), "Orca's inverse does not restore an out-of-date external texture: " + inverse)
	var restore := FileAccess.open(first, FileAccess.WRITE)
	restore.store_buffer(first_bytes)
	restore.close()
	if not stayed: return

	await _texture_history_shortcut(false)
	_expect(sprite.texture.resource_path == first, "native Undo restores the untouched first texture")
	EditorInterface.save_scene_as(scene, false)
	await _settle()
	_expect(FileAccess.get_file_as_string(scene).contains(first), "save the scene with the first texture")
	view._start_new_session()
	var redo_target := second.get_basename() + "_moved.png"
	var blocked := Operation.new().prepare("redo_texture", {"operation": "rename", "path": second, "destination": redo_target})
	_expect(str(blocked.get("error", "")).contains("Undo") and FileAccess.file_exists(second), "New Session cannot release a texture that Godot Redo still retains")
	await _texture_history_shortcut(true)
	_expect(sprite.texture.resource_path == second, "native Redo still has a valid texture")
	EditorInterface.save_scene_as(scene, false)
	await _settle()
	_expect(FileAccess.get_file_as_string(scene).contains(second), "save the scene after Redo")
	EditorInterface.reload_scene_from_path(scene)
	await _settle()
	var reloaded := EditorInterface.get_edited_scene_root().get_node("Art") as Sprite2D
	_expect(reloaded.texture != null and reloaded.texture.resource_path == second, "reopened scene resolves the redone texture")
	_send()
	_call("valid_texture_inverse", {"scene_path": scene, "base_hash": FileAccess.get_sha256(scene), "node_path": "./Art", "texture_path": first}, "propose_sprite_texture_change")
	var card = view._change_cards.get("valid_texture_inverse")
	_expect(is_instance_valid(card), "review another assignment from the reloaded external texture")
	if not is_instance_valid(card):
		await _complete_turn()
		return
	card._apply_button.pressed.emit()
	await _complete_turn()
	controller.revert_edit("valid_texture_inverse")
	_expect(reloaded.texture != null and reloaded.texture.resource_path == second
		and controller._proposals.get("valid_texture_inverse", {}).is_empty(), "Orca still reverts an exact, unchanged prior external texture")


func _texture_history_shortcut(redo: bool) -> void:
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


func _empty_file(path: String, folder_card) -> void:
	var controller = view.agent_controller
	var args := {"filepath": path, "base_hash": "", "edits": [{"start_line": 1, "end_line": 0, "replacement": ""}]}
	_send()
	# A later response can use the same provider ID for an entirely different tool.
	_call("create", args, "apply_patch")
	var patch = view._change_cards.get(controller._pending_change_id)
	_expect(is_instance_valid(patch) and patch != folder_card and not FileAccess.file_exists(path), "a new empty file needs its own review, even with a reused provider ID")
	if not is_instance_valid(patch) or patch == folder_card:
		if controller.is_busy(): controller.cancel_current_request()
		return
	_expect(patch._title_label.text == "New file · empty.txt", "a zero-line diff still identifies the proposed creation")
	_expect(controller._proposals["create"].kind == "project_files" and folder_card._revert.visible, "a reused ID preserves the earlier folder's Revert")
	patch._apply_button.pressed.emit()
	_expect(FileAccess.file_exists(path) and FileAccess.get_size(path) == 0, "Apply creates a zero-byte file")
	var results: Array = api.requests[-1].messages.filter(func(message): return message.get("tool_call_id") == "create")
	_expect(results.size() == 2 and results.back().content.begins_with("Applied"), "both protocol results use the provider ID")
	args.base_hash = "".sha256_text()
	_call("unchanged", args, "apply_patch")
	_expect(_result("unchanged").begins_with("No changes") and controller._pending_change_id.is_empty(), "an existing unchanged empty file is a no-op")
	if api.busy: api.complete({"content": "Done"})
	else: controller.cancel_current_request()
	await _settle()
	patch._revert_button.pressed.emit()
	_expect(not FileAccess.file_exists(path) and DirAccess.dir_exists_absolute(path.get_base_dir()), "Revert removes only the new empty file")
	await _settle()
	_expect(controller.set_project_auto_apply_enabled(true), "enable the project grant for an empty text file")
	args.base_hash = ""
	_send()
	_call("auto_empty", args, "apply_patch")
	var applied: Dictionary = controller._proposals.get("auto_empty", {})
	var record: Dictionary = controller._project_change_records.get(applied.get("_checkpoint_id", ""), {})
	_expect(record.get("status") == "applied" and not record.get("existed", true) and FileAccess.file_exists(path) and FileAccess.get_size(path) == 0,
		"automatic empty-file creation retains a checkpoint with an absent original")
	if api.busy: api.complete({"content": "Done"})
	else: controller.cancel_current_request()
	await _settle()
	controller.revert_edit("auto_empty")
	_expect(not FileAccess.file_exists(path), "the automatic checkpoint can restore the missing-file state")
	controller.set_project_auto_apply_enabled(false)
	await _settle()


func _operations(nested: String) -> void:
	var path := nested + "/notes.txt"
	var target := folder + "/new.txt"
	_write(path, "")
	var empty_copy := await _apply({"operation": "duplicate", "path": path, "destination": target})
	if empty_copy != null:
		_expect(FileAccess.file_exists(target) and FileAccess.get_size(target) == 0, "duplicating an empty project file preserves its existence")
		await _undo(empty_copy)
	_write(path, "original\r\n")
	var missing_helper := Operation.new()
	_expect(missing_helper.prepare("no_helper", {"operation": "delete", "path": path}).get("success", false), "prepare a deletion that would need the helper for recovery")
	_expect(missing_helper.apply(_allow).contains("verified Orca native helper") and FileAccess.get_file_as_string(path) == "original\r\n",
		"deletion cannot proceed without the helper needed to restore the file")
	await _cleanup_warning_delete(path)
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
	_expect(interrupted.apply(revoke, _helper()).contains("rolled back") and FileAccess.file_exists(path) and not FileAccess.file_exists(target), "authority lost after destination publication rolls back the write")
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
	var relative_owner := nested + "/relative.gd"
	var keys := ['""', '"12 inch display"', r'"12\" display"', r'"folder\\"', r"'12\' display'"]
	for key in keys:
		_write(relative_owner, 'extends Node\nconst MAP = {%s: preload("hero.gd")}\n' % key)
		for arguments in [{"operation": "move", "path": script, "destination": clone}, {"operation": "delete", "path": script}]:
			var denied := Operation.new().prepare("relative", arguments)
			_expect(str(denied.get("error", "")).contains(relative_owner), "a relative preload after literal %s blocks %s" % [key, arguments.operation])
	_write(relative_owner, 'extends Node\nconst MAP = {%s: "example/hero.gd"}\n' % r'"12\" display"')
	_expect(Operation.new().prepare("unrelated", {"operation": "move", "path": script, "destination": clone}).get("success", false),
		"a similar unrelated path after a quoted literal should not block the move")
	DirAccess.remove_absolute(relative_owner)
	var moved_script := await _apply({"operation": "move", "path": script, "destination": clone})
	if moved_script != null:
		var new_owner := folder + "/relative.gd"
		for key in keys:
			_write(new_owner, 'extends Node\nconst MAP = {%s: preload("copy.gd")}\n' % key)
			_expect(moved_script.revert(_allow, _helper()).contains(new_owner), "a new relative preload after literal %s blocks Revert" % key)
			if not FileAccess.file_exists(clone):
				break
		DirAccess.remove_absolute(new_owner)
		if FileAccess.file_exists(clone):
			await _undo(moved_script)
		else:
			await _settle()
	_write(owner, source)
	var scene_copy_path := folder + "/hero_copy.tscn"
	var scene_copy := await _apply({"operation": "duplicate", "path": owner, "destination": scene_copy_path})
	if scene_copy != null:
		var copied := FileAccess.get_file_as_string(scene_copy_path)
		_expect(not copied.contains(scene_uid) and copied.contains(uid) and copied.contains(script), "scene copy replaces only its own UID")
		await _undo(scene_copy)
	var new_dir := folder + "/code"
	var move_args := {"operation": "move", "path": nested, "destination": new_dir}
	var child_scene := nested + "/player.tscn"
	var with_child := source.replace(scene_uid, ResourceUID.id_to_text(ResourceUID.create_id())) + '\n[node name="Art" type="Sprite2D" parent="."]\n'
	_write(child_scene, with_child)
	var with_scene := await _apply(move_args)
	if with_scene != null:
		_expect(FileAccess.get_file_as_string(new_dir + "/player.tscn") == with_child.replace(nested, new_dir), "folder moves rewrite internal resource references and preserve scene node paths")
		await _undo(with_scene)
		_expect(FileAccess.get_file_as_string(child_scene) == with_child, "the scene inside the folder reverts byte for byte")
	DirAccess.remove_absolute(child_scene)
	await _settle()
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
	var ignored := folder + "/ignored"
	DirAccess.make_dir_absolute(ignored)
	_write(ignored + "/.gdignore", "")
	var ignored_asset := ignored + "/texture.png"
	var skipped := await _apply({"operation": "move", "path": asset, "destination": ignored_asset})
	if skipped != null:
		var sidecar := ignored_asset + ".import"
		var staged := FileAccess.get_file_as_string(sidecar)
		var committed: String = skipped.evidence()[sidecar]
		_expect(committed == staged.sha256_text() and committed != skipped.expected_reimports()[sidecar],
			"an ignored destination retains the actual committed metadata instead of an assumed reimport")
		var changed := staged.replace("[remap]", "[remap]\nvalid=false")
		_write(sidecar, changed)
		_expect(skipped.revert(_allow, _helper()).begins_with("Error:") and FileAccess.get_file_as_string(sidecar) == changed,
			"unexpected failed-import metadata blocks Revert and is preserved")
		_write(sidecar, staged)
		await _undo(skipped)
		_expect(FileAccess.file_exists(asset) and not FileAccess.file_exists(ignored_asset), "an unimported but unchanged asset can be safely reverted")
	DirAccess.remove_absolute(ignored + "/.gdignore")
	DirAccess.remove_absolute(ignored)
	await _settle()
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


func _dependent_image_import(directory: String) -> void:
	var controller = view.agent_controller
	var source := directory.path_join("copy_source.png")
	var scene := directory.path_join("image_consumer.tscn")
	var content := '[gd_scene format=3]\n[node name="Art" type="Sprite2D"]\n'
	var ignored := directory.path_join("unindexed")
	DirAccess.make_dir_absolute(ignored)
	_write(ignored.path_join(".gdignore"), "")
	var image := Image.create(23, 23, false, Image.FORMAT_RGB8)
	image.fill(Color.RED)
	image.save_png(source)
	_write(scene, content)
	fs.scan()
	await _settle()
	_send("Duplicate and assign an image, then check startup.")
	var copy := ignored.path_join("copy.png")
	_call("ignored_texture", {"operation": "duplicate", "path": source, "destination": copy})
	var card = view._change_cards.get("ignored_texture")
	_expect(is_instance_valid(card), "prepare the ignored-destination duplicate")
	if not is_instance_valid(card):
		await _complete_turn()
		return
	card._apply.pressed.emit()
	await _settle()
	var duplicate: Dictionary = controller._proposals.get("ignored_texture", {})
	var sidecar := copy + ".import"
	_expect(FileAccess.file_exists(copy) and FileAccess.get_sha256(sidecar) != duplicate.get("expected_reimports", {}).get(sidecar)
		and not controller._startup_check.has_changes(), "a copied asset with no Godot reimport does not launch the game by itself")
	image = Image.create(31, 31, false, Image.FORMAT_RGB8)
	image.fill(Color.BLUE)
	image.save_png(source)
	fs.reimport_files(PackedStringArray([source]))
	await _settle()
	var assignment := {"scene_path": scene, "base_hash": content.sha256_text(), "node_path": ".", "texture_path": copy}
	_call("ignored_assignment", assignment, "propose_sprite_texture_change")
	card = view._change_cards.get("ignored_assignment")
	if is_instance_valid(card):
		_expect(controller._proposals["ignored_assignment"]["scene_summary"]["width"] == 23, "review reads the duplicate's 23-pixel source")
		card._apply_button.pressed.emit()
		if FileAccess.get_file_as_string(scene) != content:
			var loaded := ResourceLoader.load(scene, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
			if loaded != null:
				var sprite := loaded.instantiate() as Sprite2D
				if sprite != null:
					print("M01: the reviewed 23-pixel duplicate loads at ", sprite.texture.get_size() if sprite.texture != null else Vector2.ZERO)
					sprite.free()
			var binding: Dictionary = controller._capture_startup_binding(scene)
			print("M01: wrong-cache scene binding accepted: ", binding.get("success", false))
	_expect(FileAccess.get_file_as_string(scene) == content and _result("ignored_assignment").contains("import"),
		"a closed scene must not assign a duplicate whose metadata still points at the original cache")
	await _complete_turn()
	_write(scene, content)
	var imported_copy := directory.path_join("imported_copy.png")
	_send("Duplicate an image into an indexed folder and verify its use.")
	_call("ready_texture", {"operation": "duplicate", "path": source, "destination": imported_copy})
	card = view._change_cards.get("ready_texture")
	_expect(is_instance_valid(card), "prepare an indexed copy for the control")
	if not is_instance_valid(card):
		await _complete_turn()
		return
	card._apply.pressed.emit()
	await _settle()
	_expect(not controller._startup_check.has_changes(), "a successful asset-only copy still has no launch obligation")
	assignment["texture_path"] = imported_copy
	var metadata := imported_copy + ".import"
	var current := FileAccess.get_file_as_string(metadata)
	var redirected := current.replace(Operation._cache_prefix(imported_copy), Operation._cache_prefix(source))
	_call("stale_import_assignment", assignment, "propose_sprite_texture_change")
	card = view._change_cards.get("stale_import_assignment")
	_expect(is_instance_valid(card), "review an indexed copy before independent metadata drift")
	if is_instance_valid(card):
		_write(metadata, redirected)
		card._apply_button.pressed.emit()
		_write(metadata, current)
		_expect(_result("stale_import_assignment").contains("import") and FileAccess.get_file_as_string(scene) == content,
			"Apply rechecks the duplicate's import remap without changing the reviewed scene")
	_call("ready_assignment", assignment, "propose_sprite_texture_change")
	card = view._change_cards.get("ready_assignment")
	_expect(is_instance_valid(card), "a correctly reimported copy still permits a closed-scene assignment: " + _result("ready_assignment"))
	if is_instance_valid(card):
		card._apply_button.pressed.emit()
		await _settle()
		var binding: Dictionary = controller._capture_startup_binding(scene)
		_expect(binding.get("success", false), "the correct source, sidecar and cache qualify for startup: " + str(binding.get("error", "")))
		_write(metadata, redirected)
		_expect(not controller._startup_check.is_fresh(binding, Tools._validate_path), "redirected reimport metadata invalidates the source binding")
		_write(metadata, current)
		var cache := Operation._cache_prefix(imported_copy) + "ctex"
		var held := cache + ".fixture-held"
		_expect(DirAccess.rename_absolute(cache, held) == OK, "temporarily withhold the imported cache")
		if FileAccess.file_exists(held):
			_expect(not controller._startup_check.is_fresh(binding, Tools._validate_path), "missing cache invalidates the source binding")
			DirAccess.rename_absolute(held, cache)
		_expect(controller._startup_check.is_fresh(binding, Tools._validate_path), "restoring the exact import restores the source binding")
	await _complete_turn()
	DirAccess.remove_absolute(ignored.path_join(".gdignore"))
	for path in [scene, source, source + ".import", copy, sidecar, imported_copy, imported_copy + ".import"]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(ignored)
	fs.scan()
	await _settle()


func _runtime_cleanup_warning(directory: String) -> void:
	var controller = view.agent_controller
	var scene := directory.path_join("startup_control.tscn")
	var deleted := directory.path_join("unused_runtime.tscn")
	var original := '[gd_scene format=3]\n[node name="Unused" type="Node"]\n'
	_write(deleted, original)
	fs.scan()
	await _settle()
	_send("Create a scene, check it, and remove the unused level.")
	_call("cleanup_control", {"scene_path": scene, "base_hash": "", "operations": [{"operation": "create_scene", "root_name": "ControlScene", "root_type": "Node"}]}, "propose_scene_changes")
	var card = view._change_cards.get("cleanup_control")
	_expect(is_instance_valid(card), "prepare a saved runtime scene as the prior startup binding")
	if not is_instance_valid(card):
		await _complete_turn()
		return
	card._apply_button.pressed.emit()
	await _settle()
	var state = controller._startup_check
	var revision: int = state.revision
	var binding: Dictionary = controller._capture_startup_binding(scene)
	_expect(state.accept(binding, {"status": "passed", "scene_path": scene, "criteria": state.DEFAULT_CRITERIA}, Tools._validate_path)
		and state.has_fresh_result(Tools._validate_path), "start with an accepted synthetic verdict bound to real saved bytes")
	_call("runtime_cleanup", {"operation": "delete", "path": deleted})
	card = view._change_cards.get("runtime_cleanup")
	_expect(is_instance_valid(card), "review the runtime Delete before injecting backup cleanup failure")
	if is_instance_valid(card):
		OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
		Tools._set_replacement_test_faults({"backup_cleanup_failure": 1})
		card._apply.pressed.emit()
		Tools._clear_replacement_test_faults()
		OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
		_expect(controller._proposals["runtime_cleanup"]["status"] == "applied_recovery" and not FileAccess.file_exists(deleted),
			"runtime Delete committed with a cleanup warning")
		_expect(state.revision == revision + 1 and state.changed_paths.get(deleted, {}).get("absent", false)
			and not state.has_fresh_result(Tools._validate_path), "a committed Delete with cleanup invalidates the earlier passing startup binding")
		_expect(str(controller._capture_startup_binding(scene).get("error", "")).contains("recovery"),
			"pending file recovery must block startup credit for the new revision")
	await _complete_turn()
	if is_instance_valid(card):
		_expect(state.status == "blocked" and state.reason.contains("recovery"), "the final startup card explains the recovery requirement")
		card._revert.pressed.emit()
		await _settle()
		_expect(FileAccess.get_file_as_string(deleted) == original, "cleanup-qualified runtime Delete retains exact Revert")
	_remove_test_backups(directory)


func _crlf_move_reimport(directory: String) -> void:
	var source := directory.path_join("crlf_move.png")
	var moved := directory.path_join("crlf_moved.png")
	var image := Image.create(9, 9, false, Image.FORMAT_RGB8)
	image.fill(Color.LIME)
	image.save_png(source)
	fs.scan()
	await _settle()
	var original := FileAccess.get_file_as_string(source + ".import").replace("\r\n", "\n").replace("\n", "\r\n")
	_expect(original.contains("\r\n"), "write a valid CRLF texture sidecar")
	_write(source + ".import", original)
	var moved_file := await _apply({"operation": "rename", "path": source, "destination": moved})
	if moved_file == null: return
	var sidecar := moved + ".import"
	var imported := FileAccess.get_file_as_string(sidecar)
	_expect(not imported.contains("\r") and imported.contains(Operation._cache_prefix(moved)), "Godot reimports the moved PNG with LF metadata")
	var changed := imported.replace("mipmaps/generate=false", "mipmaps/generate=true")
	_expect(changed != imported, "the mipmap parameter is present in the Godot sidecar")
	_write(sidecar, changed)
	_expect(moved_file.revert(_allow, _helper()).begins_with("Error:") and FileAccess.get_file_as_string(sidecar) == changed,
		"a meaningful import-parameter edit after reimport still blocks Revert")
	_write(sidecar, imported)
	var result := moved_file.revert(_allow, _helper())
	_expect(result.begins_with("Reverted") and FileAccess.get_file_as_string(source + ".import") == original and not FileAccess.file_exists(moved),
		"Revert accepts Godot's LF rewrite and restores the original CRLF recovery bytes: " + result)
	await _settle()


func _registered_global_class(directory: String) -> void:
	var original := directory.path_join("registered_class.gd")
	var renamed := directory.path_join("renamed_class.gd")
	var source := "class_name OrcaFileOperationFixtureClass\nextends Node2D\n"
	_write(original, source)
	fs.scan()
	await _settle()
	_expect(_global_class_path() == original, "Godot has registered the exact closed script")
	var uid := FileAccess.get_file_as_string(original + ".uid")
	var operation := await _apply({"operation": "rename", "path": original, "destination": renamed})
	if operation != null:
		_expect(_global_class_path() == renamed and FileAccess.get_file_as_string(renamed) == source
			and not uid.is_empty() and FileAccess.get_file_as_string(renamed + ".uid") == uid,
			"Rename preserves the global class and UID at its new path after scanning")
		await _undo(operation)
		_expect(_global_class_path() == original and FileAccess.get_file_as_string(original) == source
			and FileAccess.get_file_as_string(original + ".uid") == uid and not FileAccess.file_exists(renamed),
			"Revert restores the registered class, its identity and exact source (registered path: %s, UID: %s, restored UID: %s)" %
				[_global_class_path(), uid.strip_edges(), FileAccess.get_file_as_string(original + ".uid").strip_edges()])
	for path in [original, original + ".uid", renamed, renamed + ".uid"]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	fs.scan()
	await _settle()


func _global_class_path() -> String:
	for candidate in ProjectSettings.get_global_class_list():
		if candidate["class"] == "OrcaFileOperationFixtureClass": return candidate["path"]
	return ""


func _removed_destination_parent(directory: String) -> void:
	var original_parent := directory.path_join("parent_from")
	var destination_parent := directory.path_join("parent_to")
	DirAccess.make_dir_absolute(original_parent)
	var source := original_parent.path_join("file.txt")
	var destination := destination_parent.path_join("file.txt")
	var arguments := {"operation": "move", "path": source, "destination": destination}
	var content := "Keep the exact file without recreating a removed folder."
	_write(source, content)
	for late in [false, true]:
		DirAccess.make_dir_absolute(destination_parent)
		var operation := Operation.new()
		_expect(operation.prepare("removed_parent", arguments).get("success", false), "an existing parent permits review")
		var calls := [0]
		var authorized := func():
			calls[0] += 1
			if late and calls[0] == 2: DirAccess.remove_absolute(destination_parent)
			return true
		if not late: DirAccess.remove_absolute(destination_parent)
		var result := operation.apply(authorized, _helper())
		_expect(result.begins_with("Conflict:") and not DirAccess.dir_exists_absolute(destination_parent)
			and FileAccess.get_file_as_string(source) == content, "Move must not recreate an unreviewed missing parent (commit-time: %s): %s" % [late, result])
		await _settle()
		if result.begins_with("Applied"):
			await _undo(operation)
			DirAccess.remove_absolute(destination_parent)
	DirAccess.make_dir_absolute(destination_parent)
	var move := await _apply(arguments)
	if move == null: return
	DirAccess.remove_absolute(original_parent)
	var inverse := move.revert(_allow, _helper())
	_expect(not inverse.begins_with("Reverted") and not DirAccess.dir_exists_absolute(original_parent)
		and FileAccess.get_file_as_string(destination) == content, "Revert does not recreate an unreviewed parent")
	await _settle()
	if FileAccess.file_exists(destination):
		DirAccess.make_dir_absolute(original_parent)
		await _undo(move)
		_expect(FileAccess.get_file_as_string(source) == content and not FileAccess.file_exists(destination),
			"after the user restores the parent, Revert moves the exact file back")


func _bom_reference_scan(directory: String) -> void:
	var csharp := directory.path_join("unrelated.cs")
	var note := directory.path_join("bom_note.txt")
	var renamed := directory.path_join("bom_renamed.txt")
	var csharp_source := "\uFEFF// Unrelated valid UTF-8 with a byte-order mark.\r\n"
	_write(csharp, csharp_source)
	_write(note, "unrelated content")
	for arguments in [{"operation": "rename", "path": note, "destination": renamed}, {"operation": "delete", "path": note}]:
		var operation := await _apply(arguments)
		if operation != null: await _undo(operation)
		_expect(FileAccess.get_file_as_bytes(csharp) == csharp_source.to_utf8_buffer(), "reference scan preserves unrelated BOM-prefixed source")
	DirAccess.remove_absolute(csharp)
	var resource := directory.path_join("bom_resource.tres")
	var moved_resource := directory.path_join("moved_resource.tres")
	# Godot's resource loader does not accept a BOM on a scene header. Use
	# an unindexed owner to test byte preservation in Orca's lexical scan.
	var unindexed := directory.path_join("bom_serialized")
	DirAccess.make_dir_absolute(unindexed)
	_write(unindexed.path_join(".gdignore"), "")
	var owner := unindexed.path_join("bom_owner.tscn")
	var scene := '\uFEFF[gd_scene format=3]\n[ext_resource type="Curve" path="%s" id="1"]\n[node name="Owner" type="Node"]\nmetadata/curve = ExtResource("1")\n' % resource
	_write(resource, '[gd_resource type="Curve" format=3]\n[resource]\n')
	_write(owner, scene)
	var move := await _apply({"operation": "rename", "path": resource, "destination": moved_resource})
	if move != null:
		_expect(FileAccess.get_file_as_bytes(owner) == scene.replace(resource, moved_resource).to_utf8_buffer(), "permitted scene rewrites retain the BOM and unrelated bytes")
		await _undo(move)
		_expect(FileAccess.get_file_as_bytes(owner) == scene.to_utf8_buffer(), "Revert restores the complete BOM-prefixed owner")
	for path in [owner, resource, moved_resource]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(unindexed.path_join(".gdignore"))
	DirAccess.remove_absolute(unindexed)
	fs.scan()
	await _settle()


func _oversized_capture_recovery(directory: String) -> void:
	var path := directory.path_join("grown_capture.txt")
	var original := "saved bytes\n"
	var captured := original.to_utf8_buffer()
	captured.resize(Tools.MAX_READ_FILE_BYTES + 1)
	var preload_library := OS.get_environment("LD_PRELOAD")
	for occupied in [false, true]:
		_write(path, original)
		OS.set_environment("LD_PRELOAD", OS.get_environment("ORCA_TEST_FILE_SYSCALL_LIBRARY"))
		OS.set_environment("ORCA_TEST_GROW_CAPTURE", "1")
		OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
		if occupied: Tools._set_replacement_test_faults({"competing_save_before_restore": 1})
		var result := Tools._write_file_safely(path, "candidate", original.sha256_text(), true)
		Tools._clear_replacement_test_faults()
		OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
		OS.unset_environment("ORCA_TEST_GROW_CAPTURE")
		if preload_library.is_empty(): OS.unset_environment("LD_PRELOAD")
		else: OS.set_environment("LD_PRELOAD", preload_library)
		if occupied:
			var recovery := str(result["message"]).get_slice("Recovery copy: ", 1)
			_expect(result["outcome"] == Tools.SafeWriteOutcome.RECOVERY_FAILURE
				and FileAccess.get_file_as_string(path) == "independent fault-injected bytes\n"
				and not recovery.is_empty() and FileAccess.get_file_as_bytes(recovery) == captured,
				"a new destination occupant wins and the entire oversized capture is retained")
		else:
			_expect(result["outcome"] == Tools.SafeWriteOutcome.CONFLICT and FileAccess.get_file_as_bytes(path) == captured,
				"restore the exact grown capture to a vacant name without reading it into the writer")
		_remove_test_backups(directory)
	DirAccess.remove_absolute(path)


func _private_recovery_paths(directory: String) -> void:
	var controller = view.agent_controller
	var path := directory.path_join("private_recovery.txt")
	var original := "original\n"
	var local := {}
	var observer := func(id, _status, message): local[id] = message
	controller.edit_resolved.connect(observer)
	var cases := [
		[{"competing_save_before_publish": 1}, "Recovery required:"],
		[{"replacement_failure": 1, "competing_save_before_restore": 1}, "Recovery required:"],
		[{"backup_cleanup_failure": 1}, "Cleanup required:"],
		[{"temporary_verification_failure": 1, "temporary_cleanup_failure": 1}, "Error:"],
	]
	for index in cases.size():
		_write(path, original)
		_send()
		var id := "private_recovery_" + str(index)
		_call(id, {"filepath": path, "base_hash": original.sha256_text(),
			"edits": [{"start_line": 1, "end_line": 1, "replacement": "candidate"}]}, "apply_patch")
		var card = view._change_cards.get(id)
		_expect(is_instance_valid(card), "prepare a reviewed patch before injecting a recovery path")
		if not is_instance_valid(card):
			await _complete_turn()
			break
		OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
		Tools._set_replacement_test_faults(cases[index][0])
		card._apply_button.pressed.emit()
		Tools._clear_replacement_test_faults()
		OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
		var receipt := _result(id)
		var project_root := ProjectSettings.globalize_path("res://")
		_expect(str(local.get(id, "")).contains(project_root), "the live card retains the absolute recovery location")
		_expect(receipt.begins_with(cases[index][1]) and receipt.contains(path) and not receipt.contains(project_root)
			and not receipt.contains(".orca_backup_") and not receipt.contains(".orca_tmp_"),
			"provider continuation keeps the outcome and reviewed project path without the local recovery location (case %d)" % index)
		await _complete_turn()
		var dir := DirAccess.open(directory)
		dir.include_hidden = true
		for name in dir.get_files():
			if name.begins_with(".orca_backup_") or name.begins_with(".orca_tmp_"): dir.remove(name)
	controller.edit_resolved.disconnect(observer)


func _apply(args: Dictionary) -> Operation:
	var operation := Operation.new()
	var proposal := operation.prepare("fixture", args)
	if not proposal.get("success", false):
		failures.append(str(args) + ": " + proposal.error)
		return null
	var result := operation.apply(_allow, _helper())
	await _settle()
	_expect(result.begins_with("Applied"), str(args) + ": " + result)
	return operation if result.begins_with("Applied") else null


func _undo(operation: Operation) -> void:
	var result := operation.revert(_allow, _helper())
	_expect(result.begins_with("Reverted"), result)
	await _settle()


func _allow() -> bool: return true


func _cleanup_warning_delete(path: String) -> void:
	_send()
	_call("cleanup_delete", {"operation": "delete", "path": path})
	var card = view._change_cards.get("cleanup_delete")
	_expect(is_instance_valid(card), "cleanup warning fixture should require Work review")
	if not is_instance_valid(card):
		view.agent_controller.cancel_current_request()
		return
	OS.set_environment("ORCA_TEST_FAULT_INJECTION", "1")
	Tools._set_replacement_test_faults({"backup_cleanup_failure": 1})
	card._apply.pressed.emit()
	Tools._clear_replacement_test_faults()
	OS.unset_environment("ORCA_TEST_FAULT_INJECTION")
	_expect(_result("cleanup_delete").begins_with("Cleanup required: Applied") and not FileAccess.file_exists(path),
		"a completed file operation with a retained backup still reports Apply")
	if api.busy: api.complete({"content": "Done"})
	await _settle()
	_expect(card._revert.visible and not card._revert.disabled, "a cleanup warning keeps guarded Revert on the file card")
	card._revert.pressed.emit()
	await _settle()
	_expect(FileAccess.get_file_as_string(path) == "original\r\n", "Revert restores the exact file after a cleanup warning")
	var dir := DirAccess.open(path.get_base_dir())
	dir.include_hidden = true
	var retained := Array(dir.get_files()).filter(func(file): return file.begins_with(".orca_backup_"))
	_expect(retained.size() == 1, "cleanup status should leave exactly one recovery copy")
	if retained.size() == 1:
		_expect(FileAccess.get_file_as_string(path.get_base_dir().path_join(retained[0])) == "original\r\n",
			"the retained recovery copy must contain the captured bytes")
		dir.remove(retained[0])


func _helper() -> String: return view.agent_controller._asset_helper_executable()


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


func _send(prompt: String = "Organize files. Do not run the game.") -> void:
	view.prompt_input.text = prompt
	view._on_send_button_pressed()


func _offered() -> bool:
	return api.requests[-1].tools.any(func(tool): return tool.function.name == Operation.NAME)


func _call(id: String, args: Dictionary, name: String = Operation.NAME) -> void:
	api.complete({"content": "", "tool_calls": [{"id": id, "type": "function", "function": {"name": name, "arguments": JSON.stringify(args)}}]})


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
