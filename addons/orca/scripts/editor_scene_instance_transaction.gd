@tool
extends "res://addons/orca/scripts/editor_scene_transaction.gd"

## One reviewed local addition, including under an existing prefab root. The
## host is never packed, saved or reloaded. Undo retains native node references.
const Instance = preload("res://addons/orca/scripts/scene_instance_proposal.gd")
const NativeSnapshot = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
var _candidate: Node2D
var _observed_saved_hash := ""


func prepare(proposal: Dictionary) -> String:
	if not _proposal.is_empty() or proposal.get("editor_validation") != "scene_instance" or proposal.get("operations", []).size() != 1 or proposal["operations"][0].get("operation") != "instantiate_child_scene": return "Invalid editor instance transaction."
	_proposal = proposal.duplicate(true)
	_proposal.erase("_editor_transaction")
	_root = proposal.get("_editor_root")
	_clean_before = not EditorContext.has_unsaved_file(str(proposal.get("filepath", "")))
	var error := _check_identity(true)
	if not error.is_empty(): return error
	var parent := (_root.get_ref() as Node).get_node_or_null(NodePath(proposal["operations"][0]["parent_path"]))
	if parent == null or (parent != _root.get_ref() and ClassDB.class_get_property(parent, "owner") != _root.get_ref()): return "Choose a local parent or a level-owned scene-instance root."
	if parent.get_class() != proposal["scene_summary"]["instance"]["parent_type"]: return "The live destination differs from its saved node/instance identity."
	if not _native_methods_available(parent, ["add_child", "remove_child"]): return "The destination script overrides native child-editing methods; placement needs a dedicated contract."
	_node = weakref(parent)
	var live := _live_snapshot()
	if not live.get("success", false): return str(live.get("error", "Native editor inspection failed."))
	_before = live["snapshot"]
	var manager := EditorInterface.get_editor_undo_redo()
	_history_id = manager.get_object_history_id(_root.get_ref())
	if _history_id <= 0 or manager.is_committing_action(): return "Godot did not provide a stable scene Undo history."
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()
	_review_history = weakref(history)
	history.version_changed.connect(_on_review_history_changed)
	return ""


func begin_trust(proposal: Dictionary, authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Execution trust requires the active Work-mode original proposal."
	if not _same_proposal(proposal): return "The reviewed instance intent changed."
	var error := EditorContext.focus_open_scene(_proposal["filepath"], _root)
	if not error.is_empty(): return error
	error = _check_identity(true)
	if not error.is_empty(): return error
	var live := _live_snapshot()
	if not _history_matches() or not live.get("success", false) or live["snapshot"] != _before: return "The live level or Undo history changed during review. Prepare a fresh placement."
	return ""


func prepare_automatic_save(proposal: Dictionary, authorization: Callable) -> String:
	var error := super.prepare_automatic_save(proposal, authorization)
	if error.is_empty() and is_instance_valid(_candidate): _extend_automatic_save_candidate()
	return error


func _extend_automatic_save_candidate() -> void:
	if not _save_review.get("success", false): return
	var resources := PublicSave.resource_state(_candidate, _save_review["hashes"], _save_review["authorization"])
	if not resources.get("success", false):
		_save_review.clear()
		_save_expected.clear()
	else:
		_save_expected["nodes"].merge(resources["snapshot"]["nodes"], true)
		_save_expected["resources"].merge(resources["snapshot"]["resources"], true)


func prepare_candidate(proposal: Dictionary, packed: PackedScene) -> String:
	if _candidate != null or packed == null: return "The instance candidate is unavailable or was already constructed."
	var state := packed.get_state()
	if state == null or state.get_base_scene_state() != null or state.get_node_count() > Instance.MAX_NODES: return "The child scene exceeds the supported native instance contract."
	for index in state.get_node_count():
		for property in state.get_node_property_count(index):
			if str(state.get_node_property_name(index, property)) != "script": continue
			var script = state.get_node_property_value(index, property)
			if script == null: continue
			if not script is GDScript or script.is_tool() or script.resource_path not in proposal.get("instance_scripts", []) or script.source_code.sha256_text() != proposal["reference_hashes"].get(script.resource_path): return "The loaded child script differs from the exact non-@tool source reviewed for placement."
			var native_type := str(state.get_node_type(index))
			var nested: PackedScene = state.get_node_instance(index)
			if native_type.is_empty() and nested != null: native_type = str(nested.get_state().get_node_type(0))
			if native_type.is_empty() or not ClassDB.is_parent_class(native_type, script.get_instance_base_type()): return "The reviewed child script's native base is incompatible with its scene node."
	var child = packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	if not child is Node2D:
		if child is Node: child.free()
		return "The reviewed child did not instantiate as a native Node2D."
	_candidate = child
	if not _native_methods_available(child, ["set_owner"]): return "The child script overrides native ownership methods."
	var instance: Dictionary = proposal["scene_summary"]["instance"]
	ClassDB.class_set_property(child, "name", instance["name"])
	ClassDB.class_set_property(child, "position", Vector2(float(instance["position"]["x"]), float(instance["position"]["y"])))
	if child.get_class() != instance["node_type"] or str(ClassDB.class_get_property(child, "scene_file_path")) != instance["scene_path"]: return "The constructed child differs from the reviewed scene identity."
	var live := _live_snapshot()
	if not _history_matches() or not live.get("success", false) or live["snapshot"] != _before or not _check_identity(true).is_empty(): return "The level or source changed while constructing the trusted child. Prepare a fresh placement."
	var candidate := NativeSnapshot.native_scene_snapshot(child)
	if not candidate.get("success", false): return str(candidate.get("error", "The child snapshot is unavailable."))
	_extend_automatic_save_candidate()
	_after = _before.duplicate(true)
	for record in candidate["snapshot"]["nodes"]:
		if record["id"] == child.get_instance_id():
			record["parent"] = _node.get_ref().get_instance_id()
			record["owner"] = _root.get_ref().get_instance_id()
			record["index"] = (_node.get_ref() as Node).get_child_count(false)
		_after["nodes"].append(record)
	_after["nodes"].sort_custom(func(a, b): return a["id"] < b["id"])
	for path in candidate["snapshot"]["scripts"]: _after["scripts"][path] = candidate["snapshot"]["scripts"][path]
	_proposal = proposal.duplicate(true)
	_proposal.erase("_editor_transaction")
	return ""


func apply(proposal: Dictionary, authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Error: Apply requires the active Work-mode original-proposal approval."
	if not is_instance_valid(_candidate) or _after.is_empty(): return "Error: The reviewed instance has not completed candidate preparation."
	var error := EditorContext.focus_open_scene(_proposal["filepath"], _root)
	if not error.is_empty(): return "Conflict: " + error
	return super.apply(proposal, authorization)


func revert(authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Error: Revert requires current Work-mode user authorization."
	var error := EditorContext.focus_open_scene(_proposal["filepath"], _root)
	if not error.is_empty(): return "Conflict: " + error
	return super.revert(authorization)


func _check_identity(require_baseline: bool) -> String:
	if not Engine.is_editor_hint() or _root == null or not is_instance_valid(_root.get_ref()): return "The reviewed editor level is unavailable."
	var scene := _root.get_ref() as Node
	var path: String = _proposal["filepath"]
	if scene.is_queued_for_deletion() or not EditorContext.is_scene_open(path) or str(ClassDB.class_get_property(scene, "scene_file_path")) != path: return "The reviewed level was closed or its path changed."
	if require_baseline and scene != EditorInterface.get_edited_scene_root(): return "The existing target tab must be focused before committing this action."
	var error := DependencyInspector._validate_project_file(path)
	if not error.is_empty(): return error
	if require_baseline:
		var disk := Contract._read_scene_file(path)
		if not disk.get("success", false) or str(disk["content"]).sha256_text() != _proposal["old_hash"]: return "The saved level changed during review."
	error = Instance.check_hashes(_proposal.get("reference_hashes", {}))
	if not error.is_empty(): return error
	if _node != null:
		var parent := scene.get_node_or_null(NodePath(_proposal["operations"][0]["parent_path"]))
		if not is_instance_valid(_node.get_ref()) or parent != _node.get_ref() or parent.is_queued_for_deletion() or (parent != scene and ClassDB.class_get_property(parent, "owner") != scene): return "The reviewed destination parent changed."
		if not _applied and parent.has_node(NodePath(_proposal["operations"][0]["node_name"])): return "The destination now contains the proposed node name."
	if EditorInterface.get_editor_undo_redo().is_committing_action(): return "Another scene Undo action is committing."
	return ""


func _history_matches() -> bool:
	if _root == null or not is_instance_valid(_root.get_ref()): return false
	var manager := EditorInterface.get_editor_undo_redo()
	if manager.get_object_history_id(_root.get_ref()) != _history_id: return false
	var history := manager.get_history_undo_redo(_history_id)
	if (not _applied and _review_invalidated) or history.get_history_count() != _history_count: return false
	return history.get_version() == _version and history.get_current_action() == _action_index and (_action_name.is_empty() or history.get_current_action_name() == _action_name)


func _live_snapshot() -> Dictionary:
	return NativeSnapshot.native_scene_snapshot(_root.get_ref()) if _root != null else {"success": false, "error": "The level is unavailable."}


func _commit(inverse: bool) -> void:
	var manager := EditorInterface.get_editor_undo_redo()
	var parent := _node.get_ref() as Node
	_action_name = ("Orca revert instance " if inverse else "Orca add instance ") + Crypto.new().generate_random_bytes(8).hex_encode()
	manager.create_action(_action_name, UndoRedo.MERGE_DISABLE, _root.get_ref(), false, true)
	if inverse:
		manager.add_do_method(parent, &"remove_child", _candidate)
		manager.add_undo_method(parent, &"add_child", _candidate)
		manager.add_undo_method(_candidate, &"set_owner", _root.get_ref())
		manager.add_undo_reference(_candidate)
	else:
		manager.add_do_method(parent, &"add_child", _candidate)
		manager.add_do_method(_candidate, &"set_owner", _root.get_ref())
		manager.add_do_reference(_candidate)
		manager.add_undo_method(parent, &"remove_child", _candidate)
	manager.commit_action()
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()


func _safe_saved_snapshot(content: String) -> Dictionary:
	if content.sha256_text() not in [_proposal["new_hash"], _observed_saved_hash] or not Instance.matches_saved(content, _proposal["operations"][0], _proposal["scene_summary"]): return {"success": false, "error": "No matching saved instance/structural receipt."}
	return {"success": true, "snapshot": _after.duplicate(true)}


func _matches_save_receipt(receipt: Dictionary) -> bool:
	if receipt.get("path") != _proposal["filepath"] or not receipt.get("root") is WeakRef or receipt["root"].get_ref() != _root.get_ref(): return false
	var history := EditorInterface.get_editor_undo_redo().get_history_undo_redo(_history_id)
	return receipt.get("history") is WeakRef and receipt["history"].get_ref() == history and receipt.get("version") == _version and receipt.get("index") == _action_index and receipt.get("count") == _history_count and receipt.get("action") == _action_name


func record_saved_state(receipt: Dictionary) -> void:
	if not _applied or not _check_identity(false).is_empty() or not _history_matches() or not _matches_save_receipt(receipt): return
	var live := _live_snapshot()
	if not live.get("success", false) or live["snapshot"] != _after: return
	var disk := Contract._read_scene_file(_proposal["filepath"])
	if not disk.get("success", false) or str(disk["content"]).sha256_text() != receipt.get("hash") or not Instance.matches_saved(disk["content"], _proposal["operations"][0], _proposal["scene_summary"]): return
	_observed_saved_hash = receipt["hash"]


func _startup_content_matches(content: String, receipt: Dictionary) -> bool:
	if content.sha256_text() == receipt.get("hash") and _matches_save_receipt(receipt) and Instance.matches_saved(content, _proposal["operations"][0], _proposal["scene_summary"]): return true
	return _safe_saved_snapshot(content).get("success", false)


func observe() -> Dictionary:
	if not _applied: return {}
	if not _check_identity(false).is_empty(): return {"status": "editor_changed", "message": "The reviewed level, destination or instance source changed. Inspect the current scene before further edits."}
	var live := _live_snapshot()
	if not live.get("success", false): return {"status": "editor_changed", "message": "The current editor state could not be verified."}
	if live["snapshot"] == _before: return {"status": "undone_editor", "message": "The added instance is undone in the editor. Earlier edits are preserved; disk state is separate."}
	if live["snapshot"] != _after: return {"status": "editor_changed", "message": "The level has additional editor changes. Use native Undo or prepare a fresh proposal."}
	if EditorContext.has_unsaved_file(_proposal["filepath"]): return {"status": "applied_editor", "message": "The linked instance is present in the editor with earlier edits preserved. Save pending; startup remains unverified."}
	var disk := Contract._read_scene_file(_proposal["filepath"])
	if disk.get("success", false) and _safe_saved_snapshot(disk["content"]).get("success", false): return {"status": "save_observed_editor", "message": "Observed the linked instance in the saved level and current editor. Startup and gameplay remain unverified."}
	return {"status": "editor_changed", "message": "The saved level has no matching structural save receipt. Use native Undo or prepare a fresh proposal."}


static func _native_methods_available(node: Node, names: Array) -> bool:
	var script := node.get_script() as GDScript
	var depth := 0
	while script != null:
		depth += 1
		if depth > 16: return false
		var methods := script.get_script_method_list()
		if methods.size() > 512: return false
		for method in methods:
			if str(method.get("name", "")) in names: return false
		script = script.get_base_script() as GDScript
	return true


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	# RefCounted methods cannot be called through self once native predelete has
	# begun. Controllers explicitly disconnect pending reviews; Godot also drops
	# object-bound signal connections on deletion. Release only orphan nodes here.
	if is_instance_valid(_candidate) and not _applied and _candidate.get_parent() == null: _candidate.free()


func dispose_pending() -> void:
	super.dispose_pending()
	if is_instance_valid(_candidate) and not _applied and _candidate.get_parent() == null:
		_candidate.free()
		_candidate = null
