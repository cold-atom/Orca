@tool
extends "res://tests/editor_test_case.gd"

const Chat = preload("res://addons/orca/scenes/chat_window.tscn")
const Config = preload("res://addons/orca/scripts/config.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")
const Operation = preload("res://addons/orca/scripts/project_file_operation.gd")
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
		await _settings_on_limited_filesystem()
		await _empty_file(nested + "/empty.txt", card)
		await _auto_apply_conflicts(nested)
		await _new_dependency_cases(nested)
		await _spaced_scene_identity(nested)
		await _unrestorable_deletion(nested)
		await _operations(nested)
		card._revert.pressed.emit()
		_expect(DirAccess.dir_exists_absolute(folder), "Revert never removes a folder with new files")
		await _texture_history(nested)
	await _finish()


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


func _send() -> void:
	view.prompt_input.text = "Organize files. Do not run the game."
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
