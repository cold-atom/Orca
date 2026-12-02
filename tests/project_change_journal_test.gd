extends SceneTree

const Journal = preload("res://addons/orca/scripts/project_change_journal.gd")
const Tools = preload("res://addons/orca/scripts/tools.gd")
const Store = preload("res://addons/orca/scripts/session_store.gd")
const Controller = preload("res://addons/orca/scripts/agent_controller.gd")

var failures := PackedStringArray()
var path := ""
var store


func _init() -> void: call_deferred("_run")


func _run() -> void:
	path = "res://tests/project_journal_fixture_%d.tscn" % Time.get_ticks_usec()
	var old := '[gd_scene format=3]\n[node name="Root" type="Node2D"]\n'
	_write(path, old)
	var proposal := Tools.prepare_reviewed_change("propose_scene_changes", "journal", {"scene_path": path, "base_hash": old.sha256_text(), "operations": [{"operation": "set_property", "node_path": ".", "property_name": "position", "value": {"type": "Vector2", "x": 2, "y": 3}}]})
	_expect(proposal.get("success", false), "a real bounded scene candidate must prepare")
	var record := Journal.prepare(proposal)
	_expect(not record.is_empty() and Journal.validate_records([record]).is_empty(), "canonical project checkpoints validate")
	for mutation in [record.merged({"auto_apply_enabled": true}, true), record.merged({"kind": true}, true), record.merged({"observed_hash": "bad"}, true), record.merged({"filepath": "res://addons/orca/tool.tscn"}, true), record.merged({"filepath": "res://../outside.tscn"}, true), record.merged({"old_content": old + "tampered"}, true), record.merged({"sync_paths": ["application/run/main_scene"]}, true)]:
		_expect(not Journal.validate_record(mutation).is_empty(), "malformed records cannot carry authority, unsafe paths or mismatched source")
	_expect(not Journal.validate_records([record, record]).is_empty(), "checkpoint identities remain unique")
	var many: Array = []
	for index in Journal.MAX_RECORDS + 1:
		var extra := record.duplicate(true)
		extra["id"] = "project_change_%032x" % index
		many.append(extra)
	_expect(not Journal.validate_records(many).is_empty(), "project recovery count is bounded independently of source")
	var large: Array = []
	for index in 3:
		var extra := record.duplicate(true)
		extra["id"] = "project_change_%032x" % index
		extra["old_content"] = "#".repeat(Journal.MAX_SOURCE_BYTES)
		extra["new_content"] = "#".repeat(Journal.MAX_SOURCE_BYTES - 1) + "x"
		extra["old_hash"] = extra["old_content"].sha256_text()
		extra["new_hash"] = extra["new_content"].sha256_text()
		large.append(extra)
	_expect(not Journal.validate_records(large).is_empty(), "serialized recovery bytes are bounded")
	_expect(Journal.inspect_current(record)["state"] == "original", "the original source is identified without execution")
	_write(path, proposal["new_content"])
	_expect(Journal.inspect_current(record)["state"] == "applied", "the exact applied source is identified")
	var native := Journal.prepare(proposal, true)
	var observed := native.duplicate(true)
	observed["status"] = "applied"
	observed["observed_hash"] = proposal["new_content"].sha256_text()
	_expect(Journal.immutable_matches(native, observed), "a prepared native save can bind one actual serialization hash")
	var forged := observed.merged({"observed_hash": old.sha256_text()}, true)
	_expect(not Journal.immutable_matches(observed, forged), "an observed native save hash can never be replaced")
	store = Store.new("user://project_change_journal_%d" % Time.get_ticks_usec())
	var session: Dictionary = store.create_session(1, "openai", "fixture")
	session["project_changes"] = [native]
	_expect(store.save_session(session).get("success", false), "prepared source is durable")
	session["project_changes"] = [observed]
	_expect(store.save_session(session).get("success", false), "only the final native receipt may complete the record")
	var stale: Dictionary = store.load_session(session["id"])
	stale.erase("project_changes")
	_expect(store.save_session(stale).get("success", false) and store.load_session(session["id"])["project_changes"].size() == 1, "stale display saves cannot erase durable project checkpoints")
	session["project_changes"] = [forged]
	_expect(not store.save_session(session).get("success", true), "persistence rejects replaced observed evidence")
	var controller := Controller.new()
	root.add_child(controller)
	_expect(controller.restore_project_changes([observed]) and not controller.auto_apply_enabled(), "restoring source evidence never restores editing permission")
	var recovered: Dictionary = controller.recovered_script_change(observed["id"])
	_expect(recovered.get("_project_checkpoint", false) and not recovered.has("_editor_transaction") and not recovered.has("_execution_authorization"), "recovery restores no native objects, script trust or executable callbacks")
	_write(path, old + "\n; independent owner change\n")
	controller.revert_edit(observed["id"])
	_expect(FileAccess.get_file_as_string(path).contains("independent owner change"), "historical recovery protects unrelated newer source")
	controller.free()
	store.delete_all_sessions()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root().path_join("index.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.storage_root()))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".uid"))
	for failure in failures: push_error(failure)
	print("project_change_journal_test: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)


func _write(target: String, content: String) -> void:
	var file := FileAccess.open(target, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _expect(value: bool, message: String) -> void:
	if not value: failures.append(message)
