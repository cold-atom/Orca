@tool
extends RefCounted

## Memory-only, reviewed current-scene property/script operation. Undo operations reference
## native nodes/resources, never this coordinator or a dock that may be unloaded.
const Contract = preload("res://addons/orca/scripts/scene_proposal.gd")
const EditorContext = preload("res://addons/orca/scripts/editor_context.gd")
const DependencyInspector = preload("res://addons/orca/scripts/dependency_inspector.gd")
const PublicSave = preload("res://addons/orca/scripts/editor_scene_save.gd")

var _root: WeakRef
var _node: WeakRef
var _proposal: Dictionary
var _script: GDScript
var _before: Dictionary
var _after: Dictionary
var _properties: Dictionary = {}
var _history_id := -1
var _version := 0
var _action_index := -1
var _history_count := 0
var _review_history: WeakRef
var _review_invalidated := false
var _action_name := ""
var _applied := false
var _before_value
var _after_value
var _clean_before := false
var _save_review: Dictionary = {}
var _save_expected: Dictionary = {}
var _automatic_saved_hash := ""
var _save_history_invalidated := false
var _own_undo_commit := false
var _native_saving := false

const NODE2D_PROPERTIES := ["position", "rotation", "scale", "skew"]
const CONTROL_PROPERTIES := ["anchor_left", "anchor_top", "anchor_right", "anchor_bottom", "offset_left", "offset_top", "offset_right", "offset_bottom"]


func prepare(proposal: Dictionary) -> String:
	if not _proposal.is_empty(): return "An editor transaction cannot be prepared twice."
	var normalized := Contract._normalize_operations(proposal.get("operations"))
	if not normalized.get("success", false) or normalized["operation"]["operation"] not in ["attach_script", "detach_script", "set_property"]: return "The editor scene operation is invalid."
	_proposal = proposal.duplicate(true)
	_root = proposal.get("_editor_root")
	_clean_before = not EditorContext.has_unsaved_file(str(proposal.get("filepath", "")))
	var error := _check_identity(true)
	if not error.is_empty(): return error
	var operation: Dictionary = _proposal["operations"][0]
	if _is_property():
		error = _prepare_property(operation)
		if not error.is_empty(): return error
	else:
		error = _prepare_script(operation)
		if not error.is_empty(): return error
	var before := _content_snapshot(false)
	var after := _content_snapshot(true)
	if not before.get("success", false) or not after.get("success", false): return "The reviewed scene snapshots could not be verified."
	_before = before["snapshot"]
	_after = after["snapshot"]
	var live := _live_snapshot()
	if not live.get("success", false): return str(live.get("error", "Live scene inspection failed."))
	if live["snapshot"] != _before: return "The live scene differs from its saved baseline. Save it and prepare a fresh proposal."
	var manager := EditorInterface.get_editor_undo_redo()
	_history_id = manager.get_object_history_id(_root.get_ref())
	if _history_id <= 0: return "Godot did not provide an isolated scene Undo history."
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()
	if _is_property():
		_review_history = weakref(history)
		history.version_changed.connect(_on_review_history_changed)
	return _check_identity(true)


func _on_review_history_changed() -> void:
	_review_invalidated = true


func _release_review_observer() -> void:
	if _review_history != null and is_instance_valid(_review_history.get_ref()):
		var history := _review_history.get_ref() as UndoRedo
		if history.version_changed.is_connected(_on_review_history_changed): history.version_changed.disconnect(_on_review_history_changed)
	_review_history = null


func dispose_pending() -> void:
	_release_review_observer()
	release_automatic_save_review()


func prepare_automatic_save(proposal: Dictionary, authorization: Callable) -> String:
	if not _clean_before or EditorContext.has_unsaved_file(_proposal["filepath"]): return "Earlier unsaved work is preserved; save pending."
	if not _same_proposal(proposal) or not _check_identity(true).is_empty() or not _history_matches(): return "The scene changed before automatic save preparation."
	var extra: Array = []
	var operation: Dictionary = _proposal["operations"][0]
	for field in ["script_path", "child_scene_path"]:
		if operation.has(field): extra.append(operation[field])
	_save_review = PublicSave.inspect(_root.get_ref(), extra, authorization)
	if not _save_review.get("success", false): return str(_save_review.get("error", "Native saving is unavailable."))
	_save_review["authorization"] = authorization
	if _save_review["hashes"].get(_proposal["filepath"]) != _proposal["old_hash"]: return "The saved scene changed before automatic save preparation."
	_save_expected = _save_review["resources"].duplicate(true)
	if _is_property():
		var id := str(_node.get_ref().get_instance_id())
		_save_expected["nodes"][id][operation["property_name"]] = var_to_str(Contract._decode_typed_value(operation["value"])["value"])
		if _proposal.get("scene_summary", {}).has("derived_anchors_preset"):
			_save_expected["nodes"][id]["anchors_preset"] = var_to_str(Contract._decode_typed_value(_proposal["scene_summary"]["derived_anchors_preset"]["after"])["value"])
	_save_history_invalidated = false
	var manager := EditorInterface.get_editor_undo_redo()
	if not manager.version_changed.is_connected(_on_save_history_changed): manager.version_changed.connect(_on_save_history_changed)
	return ""


func _on_save_history_changed() -> void:
	if not _own_undo_commit and not _native_saving: _save_history_invalidated = true


func release_automatic_save_review() -> void:
	if Engine.is_editor_hint():
		var manager := EditorInterface.get_editor_undo_redo()
		if manager.version_changed.is_connected(_on_save_history_changed): manager.version_changed.disconnect(_on_save_history_changed)
	_save_review.clear()
	_save_expected.clear()


func automatic_save(proposal: Dictionary, authorization: Callable) -> Dictionary:
	_proposal["_execution_authorization"] = authorization
	var result: Dictionary = await _automatic_save_authorized(proposal, authorization)
	_proposal.erase("_execution_authorization")
	return result


func _automatic_save_authorized(proposal: Dictionary, authorization: Callable) -> Dictionary:
	if not _clean_before or not _save_review.get("success", false) or _save_expected.is_empty(): return {"success": false, "saved": false, "message": "Save pending; earlier work or native serialization eligibility prevented automatic saving."}
	if not authorization.is_valid() or not authorization.call() or not _applied or not _same_proposal(proposal) or _save_history_invalidated or not _check_identity(false).is_empty() or not _history_matches(): return {"success": false, "saved": false, "message": "Automatic saving stopped because permission, scene or Undo state changed."}
	var error := PublicSave.check_hashes(_save_review["hashes"], "", _proposal["filepath"])
	if not error.is_empty(): return {"success": false, "saved": false, "message": error}
	var resources := PublicSave.resource_state(_root.get_ref(), _save_review["hashes"], authorization)
	var live := _live_snapshot()
	if not resources.get("success", false) or resources.get("snapshot") != _save_expected or not live.get("success", false) or live["snapshot"] != _after or not _history_matches() or _save_history_invalidated: return {"success": false, "saved": false, "message": "Native scene/resource state changed before saving; save pending."}
	if not authorization.call(): return {"success": false, "saved": false, "message": "Automatic saving was revoked."}
	# A linked scene transaction may still be observable from a background tab.
	# save_scene_as always writes the current tab, including after a checkpoint callback.
	if EditorInterface.get_edited_scene_root() != _root.get_ref():
		return {"success": false, "saved": false, "message": "The active tab changed; save the edited level yourself."}
	_native_saving = true
	EditorInterface.save_scene_as(_proposal["filepath"], false)
	_native_saving = false
	var receipt := PublicSave.capture_receipt(_proposal["filepath"])
	# Godot temporarily substitutes reset AnimationPlayers while saving, then
	# restores the original native objects through deferred editor work. Retain
	# the synchronous save receipt and validate only after that work settles.
	await (Engine.get_main_loop() as SceneTree).process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	if not _check_identity(false).is_empty(): return {"success": false, "saved": true, "recovery_required": true, "message": "The editor scene changed while public saving settled. Check recovery."}
	var source := Contract._read_scene_file(_proposal["filepath"])
	var hashes: Dictionary = _save_review["hashes"].duplicate()
	hashes.erase(_proposal["filepath"])
	resources = PublicSave.resource_state(_root.get_ref(), hashes, authorization)
	live = _live_snapshot()
	if receipt.is_empty() or not _matches_save_receipt(receipt) or not source.get("success", false) or source["content"].sha256_text() != receipt.get("hash") or not _history_matches() or not resources.get("success", false) or resources.get("snapshot") != _save_expected or not live.get("success", false) or live["snapshot"] != _after or not authorization.call():
		return {"success": false, "saved": true, "recovery_required": true, "message": "Godot saving returned without matching live/source evidence. Check recovery before further automatic edits."}
	record_saved_state(receipt)
	var saved := _safe_saved_snapshot(source["content"])
	if not saved.get("success", false) or saved["snapshot"] != _after or not authorization.call() or not PublicSave.check_hashes(hashes).is_empty(): return {"success": false, "saved": true, "recovery_required": true, "message": "The saved scene could not be bound to the exact editor change. Check recovery."}
	live = _live_snapshot()
	resources = PublicSave.resource_state(_root.get_ref(), hashes, authorization)
	var confirmed := PublicSave.capture_receipt(_proposal["filepath"])
	if _save_history_invalidated or not _history_matches() or not live.get("success", false) or live["snapshot"] != _after or not resources.get("success", false) or resources.get("snapshot") != _save_expected or confirmed.get("hash") != receipt["hash"] or not _matches_save_receipt(confirmed): return {"success": false, "saved": true, "recovery_required": true, "message": "The editor or saved source changed during final save validation. Check recovery."}
	_automatic_saved_hash = receipt["hash"]
	return {"success": true, "saved": true, "receipt": receipt, "hash": receipt["hash"], "message": "Saved automatically; earlier user work was clean. Startup remains unverified."}


func _matches_save_receipt(receipt: Dictionary) -> bool:
	return _matches_save_identity(receipt) and receipt.get("version") == _version and receipt.get("index") == _action_index and receipt.get("count") == _history_count and receipt.get("action") == _action_name


func save_history_binding() -> Dictionary:
	if not Engine.is_editor_hint() or not _applied or _history_id <= 0: return {}
	var root: Node = _root.get_ref()
	if not is_instance_valid(root): return {}
	var manager := EditorInterface.get_editor_undo_redo()
	if manager.get_object_history_id(root) != _history_id: return {}
	var history := manager.get_history_undo_redo(_history_id)
	return {"root": _root, "history_id": _history_id, "history": weakref(history)} if history != null else {}


func _matches_save_identity(receipt: Dictionary) -> bool:
	if receipt.get("path") != _proposal["filepath"] or not receipt.get("root") is WeakRef or receipt["root"].get_ref() != _root.get_ref(): return false
	var manager := EditorInterface.get_editor_undo_redo()
	var root: Node = _root.get_ref()
	if not is_instance_valid(root) or manager.get_object_history_id(root) != _history_id: return false
	var history := manager.get_history_undo_redo(_history_id)
	return history != null and receipt.get("history") is WeakRef and receipt["history"].get_ref() == history


func _prepare_property(operation: Dictionary) -> String:
	var target := (_root.get_ref() as Node).get_node_or_null(NodePath(operation["node_path"]))
	if target == null: return "The target node no longer exists."
	var name: String = operation["property_name"]
	if not ((target is Node2D and name in NODE2D_PROPERTIES) or (target is Control and name in CONTROL_PROPERTIES)):
		return "Current-scene property editing supports Node2D position/rotation/scale/skew and Control anchors/offsets only. Other properties require Orca's closed-tab workflow."
	if target is Control:
		var parent := target.get_parent()
		while parent != null:
			if parent is Container: return "Container-managed Controls require a layout-specific workflow; no editor change was made."
			if parent == _root.get_ref(): break
			parent = parent.get_parent()
	var decoded := Contract._decode_typed_value(operation["value"])
	if not decoded.get("success", false): return str(decoded.get("error", "Invalid property value."))
	_before_value = ClassDB.class_get_property(target, name)
	_after_value = decoded["value"]
	if typeof(_before_value) != typeof(_after_value): return "The proposed value does not match the native property type."
	if _proposal.get("scene_summary", {}).get("before") != Contract._encode_typed_value(_before_value): return "The live property differs from the reviewed saved value."
	var error := Contract.validate_editor_property_operation(operation)
	if not error.is_empty(): return error
	_node = weakref(target)
	return ""


func _prepare_script(operation: Dictionary) -> String:
	var validated := Contract._validate_script_operation(operation, _proposal.get("_execution_authorization", Callable()))
	if not validated.get("success", false): return str(validated.get("error", "Script validation failed."))
	_script = validated["script"]
	if _script.is_tool(): return "Open-scene attachment currently supports non-@tool scripts only. No editor change was made."
	var target := (_root.get_ref() as Node).get_node_or_null(NodePath(operation["node_path"]))
	if target == null: return "The target node no longer exists."
	_node = weakref(target)
	var attaching: bool = operation["operation"] == "attach_script"
	if (attaching and target.get_script() != null) or (not attaching and not _matches_script(target.get_script())):
		return "The live script attachment differs from the reviewed saved scene."
	var descriptors := _script.get_script_property_list()
	if descriptors.size() > Contract.MAX_MUTATION_PROPERTIES: return "The script property list exceeds the editor attachment limit."
	if not attaching:
		for property in descriptors:
			if (int(property.get("usage", 0)) & PROPERTY_USAGE_STORAGE) == 0: continue
			var name := str(property.get("name", ""))
			var value = target.get(name)
			if typeof(value) not in [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_COLOR, TYPE_RECT2] or (typeof(value) in [TYPE_STRING, TYPE_STRING_NAME] and str(value).length() > 4096):
				return "The attachment has unsupported exported state; use Godot's normal attachment controls."
			_properties[name] = value
	return ""


func apply(proposal: Dictionary, authorization: Callable) -> String:
	_proposal["_execution_authorization"] = authorization
	var result := _apply_authorized(proposal, authorization)
	_proposal.erase("_execution_authorization")
	return result


func _apply_authorized(proposal: Dictionary, authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Error: Apply requires the current Work-mode original-proposal approval."
	if _applied or not _same_proposal(proposal): return "Error: The editor scene proposal is stale."
	var error := _check_identity(true)
	if not error.is_empty(): return "Conflict: " + error
	error = _validate_reviewed_candidate(proposal)
	if not error.is_empty(): return "Error: " + error
	# Revalidation can execute trusted code. Recheck live identity, history,
	# saved bytes, source, permissions and dirty state after it returns.
	error = _check_identity(true)
	if not error.is_empty(): return "Conflict: " + error
	if not _history_matches(): return "Conflict: The scene Undo history changed during review."
	var live := _live_snapshot()
	if not live.get("success", false) or live.get("snapshot") != _before: return "Conflict: The live scene changed during review."
	error = _check_identity(true)
	if not error.is_empty(): return "Conflict: " + error
	if not _history_matches(): return "Conflict: The scene Undo history changed during validation."
	if not authorization.is_valid() or not authorization.call(): return "Error: The original scene approval is no longer active."
	_release_review_observer()
	_own_undo_commit = true
	_commit(false)
	_own_undo_commit = false
	_applied = true
	live = _live_snapshot()
	if not live.get("success", false) or live.get("snapshot") != _after or not _history_matches():
		return "Recovery required: The editor operation completed but its final state could not be verified. Keep the scene open and inspect Godot's Undo history. No file was saved."
	return "Applied in editor: " + str(_proposal["filepath"]) + ". Normal Godot Undo is available. Save pending: save this scene before running or verifying it. No scene file was written or game launched."


func _validate_reviewed_candidate(proposal: Dictionary) -> String:
	return Contract.validate_candidate(proposal)


func revert(authorization: Callable) -> String:
	_proposal["_execution_authorization"] = authorization
	var result := _revert_authorized(authorization)
	_proposal.erase("_execution_authorization")
	return result


func _revert_authorized(authorization: Callable) -> String:
	if not authorization.is_valid() or not authorization.call(): return "Error: Revert requires current Work-mode user authorization."
	if not _applied: return "Conflict: This editor change was not applied."
	var error := _check_identity(false)
	if not error.is_empty(): return "Conflict: " + error
	if not _history_matches(): return "Conflict: The scene Undo history changed. Use Godot's Undo, or request a fresh scene proposal."
	var live := _live_snapshot()
	if not live.get("success", false) or live.get("snapshot") != _after: return "Conflict: The live scene changed after the reviewed operation."
	var disk := Contract._read_scene_file(str(_proposal["filepath"]))
	if not disk.get("success", false): return "Conflict: The saved scene is unavailable."
	if str(disk["content"]).sha256_text() != _proposal["old_hash"]:
		var saved := _safe_saved_snapshot(str(disk["content"]))
		if not saved.get("success", false) or saved.get("snapshot") != _after: return "Conflict: The saved scene changed independently."
	error = _check_identity(false)
	if not error.is_empty(): return "Conflict: " + error
	if not _history_matches() or not authorization.is_valid() or not authorization.call(): return "Conflict: Revert authorization or Undo state changed."
	error = _validate_inverse_candidate()
	if not error.is_empty(): return "Conflict: " + error
	_commit(true)
	live = _live_snapshot()
	if not live.get("success", false) or live.get("snapshot") != _before or not _history_matches():
		return "Recovery required: The inverse editor action could not be verified. Inspect Godot's Undo history; no file was saved."
	return "Reverted in editor: " + str(_proposal["filepath"]) + ". Save pending: saving the scene persists this inverse action. Normal Godot Undo remains available."


func _validate_inverse_candidate() -> String:
	return ""


func matches_saved_startup(content: String, receipt: Dictionary) -> bool:
	if not _applied or not _check_identity(false).is_empty() or not _history_matches(): return false
	if EditorContext.has_unsaved_file(_proposal["filepath"]): return false
	var live := _live_snapshot()
	return live.get("success", false) and live["snapshot"] == _after and _startup_content_matches(content, receipt)


func _startup_content_matches(content: String, _receipt: Dictionary) -> bool:
	# Control and script receipts with different serialization are observation only.
	# Do not reload a scripted scene to try to promote that observation to proof.
	return content.sha256_text() in [_proposal["new_hash"], _automatic_saved_hash]


func record_saved_state(_receipt: Dictionary) -> void:
	pass


func observe() -> Dictionary:
	# Event-driven evidence only; never a save, edit, or authorization source.
	if not _applied: return {}
	if not _check_identity(false).is_empty():
		return {"status": "editor_changed", "message": "Editor scene identity or source state changed. Inspect the current scene before further edits."}
	var live := _live_snapshot()
	if not live.get("success", false): return {"status": "editor_changed", "message": "The current editor state could not be verified."}
	if live.get("snapshot") == _before:
		return {"status": "undone_editor", "message": "The reviewed change is undone in the editor. Disk state is separate; save the scene to persist editor changes."}
	if live.get("snapshot") != _after:
		return {"status": "editor_changed", "message": "The scene has additional editor changes. Use native Undo or prepare a fresh proposal."}
	if EditorContext.has_unsaved_file(str(_proposal["filepath"])):
		return {"status": "applied_editor", "message": "The reviewed change is present in the editor. Save pending; startup has not been verified."}
	var disk := Contract._read_scene_file(str(_proposal["filepath"]))
	if disk.get("success", false):
		var hash: String = str(disk["content"]).sha256_text()
		if hash == _proposal["new_hash"]:
			return {"status": "saved_editor", "message": "Observed the exact reviewed bytes in the saved scene and the reviewed change in the editor. Startup has not been verified."}
		if hash != _proposal["old_hash"]:
			# Native saves can assign different resource IDs/UIDs. Observation must
			# never load/compile that file (it also runs when the user is in Plan).
			# A later explicit Work-mode inverse independently validates semantics.
			return {"status": "save_observed_editor", "message": "Godot reports the scene saved, and the reviewed change remains in the editor. Saved serialization differs from the candidate and has not been independently verified. Startup remains unverified."}
	return {"status": "editor_changed", "message": "The saved scene no longer matches the reviewed editor change."}


func _commit(inverse: bool) -> void:
	var target := _node.get_ref() as Node
	var manager := EditorInterface.get_editor_undo_redo()
	_action_name = ("Orca revert scene " if inverse else "Orca scene change ") + Crypto.new().generate_random_bytes(8).hex_encode()
	manager.create_action(_action_name, UndoRedo.MERGE_DISABLE, _root.get_ref(), false, true)
	if _is_property():
		var name: String = _proposal["operations"][0]["property_name"]
		manager.add_do_property(target, name, _before_value if inverse else _after_value)
		manager.add_undo_property(target, name, _after_value if inverse else _before_value)
	else:
		var attaching: bool = _proposal["operations"][0]["operation"] == "attach_script"
		var set_script: bool = attaching != inverse
		manager.add_do_method(target, &"set_script", _script if set_script else null)
		manager.add_undo_method(target, &"set_script", null if set_script else _script)
		for name in _properties:
			if set_script: manager.add_do_property(target, name, _properties[name])
			else: manager.add_undo_property(target, name, _properties[name])
	manager.commit_action()
	if not is_instance_valid(_root.get_ref()) or _root.get_ref() != EditorInterface.get_edited_scene_root(): return
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()


func _commit_child(child: Node2D, action: String, inverse: bool) -> void:
	var manager := EditorInterface.get_editor_undo_redo()
	var parent := _node.get_ref() as Node
	_action_name = action + Crypto.new().generate_random_bytes(8).hex_encode()
	manager.create_action(_action_name, UndoRedo.MERGE_DISABLE, _root.get_ref(), false, true)
	if inverse:
		manager.add_do_method(parent, &"remove_child", child)
		manager.add_undo_method(parent, &"add_child", child)
		manager.add_undo_method(child, &"set_owner", _root.get_ref())
		manager.add_undo_reference(child)
	else:
		manager.add_do_method(parent, &"add_child", child)
		manager.add_do_method(child, &"set_owner", _root.get_ref())
		manager.add_do_reference(child)
		manager.add_undo_method(parent, &"remove_child", child)
	manager.commit_action()
	var history := manager.get_history_undo_redo(_history_id)
	if history == null: return
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()


func _check_identity(require_clean: bool) -> String:
	if not Engine.is_editor_hint() or _root == null or not is_instance_valid(_root.get_ref()) or _root.get_ref() != EditorInterface.get_edited_scene_root():
		return "The reviewed scene must remain the current open tab. Prepare a fresh proposal if it was reopened."
	var path := str(_proposal.get("filepath", ""))
	if (_root.get_ref() as Node).is_queued_for_deletion(): return "The reviewed scene is closing."
	if str(ClassDB.class_get_property(_root.get_ref(), "scene_file_path")) != path: return "The scene path changed."
	for source in [path] + ([] if _is_property() else [str(_proposal["operations"][0]["script_path"])]):
		var error := DependencyInspector._validate_project_file(source)
		if not error.is_empty(): return error
	if require_clean and EditorContext.has_unsaved_file(path): return "The scene has unsaved changes. Save it and prepare a fresh proposal."
	if not _is_property():
		var script_path: String = _proposal["operations"][0]["script_path"]
		if EditorContext.has_unsaved_file(script_path): return "The reviewed script has unsaved changes."
		var script := Contract._read_script_file(script_path)
		if not script.get("success", false) or str(script.get("content", "")).sha256_text() != _proposal["operations"][0]["script_hash"]: return "The reviewed script changed."
		if _script != null and not _matches_script(_script): return "The retained script resource changed."
	if require_clean:
		var disk := Contract._read_scene_file(path)
		if not disk.get("success", false) or str(disk.get("content", "")).sha256_text() != _proposal["old_hash"]: return "The saved scene changed."
	if _node != null and (not is_instance_valid(_node.get_ref()) or (_root.get_ref() as Node).get_node_or_null(NodePath(_proposal["operations"][0]["node_path"])) != _node.get_ref()): return "The reviewed node identity changed."
	if _node != null and (_node.get_ref() as Node).is_queued_for_deletion(): return "The reviewed node is being removed."
	if EditorInterface.get_editor_undo_redo().is_committing_action(): return "Another editor Undo action is committing."
	return ""


func _history_matches() -> bool:
	var manager := EditorInterface.get_editor_undo_redo()
	if manager.get_object_history_id(_root.get_ref()) != _history_id: return false
	var history := manager.get_history_undo_redo(_history_id)
	# A new action that was subsequently undone still creates a newer redo branch.
	# Native property approval must not discard that branch by reviving old review.
	if _is_property() and ((not _applied and _review_invalidated) or history.get_history_count() != _history_count): return false
	return history.get_version() == _version and history.get_current_action() == _action_index and (_action_name.is_empty() or history.get_current_action_name() == _action_name)


func _same_proposal(proposal: Dictionary) -> bool:
	for key in ["id", "kind", "tool_name", "approval_stage", "existed", "filepath", "old_content", "new_content", "old_hash", "new_hash", "operations", "scene_summary", "requested_value", "trust_binding", "candidate_binding", "application_strategy", "editor_validation", "editor_baseline", "scene_validation", "reference_hashes", "instance_scripts"]:
		if proposal.get(key) != _proposal.get(key): return false
	return true


func _matches_script(script) -> bool:
	return not _is_property() and script is GDScript and script.resource_path == _proposal["operations"][0]["script_path"] and script.source_code.sha256_text() == _proposal["operations"][0]["script_hash"] and not script.is_tool()


func _is_property() -> bool:
	return _proposal.get("operations", [{}])[0].get("operation") == "set_property"


func _live_snapshot() -> Dictionary:
	if _root == null or not is_instance_valid(_root.get_ref()) or (_root.get_ref() as Node).is_queued_for_deletion(): return {"success": false, "error": "The scene was closed or is closing."}
	var pending: Array[Node] = [_root.get_ref()]
	var visited := 0
	while not pending.is_empty():
		var node := pending.pop_back() as Node
		if ClassDB.class_get_api_type(node.get_class()) != ClassDB.API_CORE: return {"success": false, "error": "Live editor changes support native core nodes only."}
		if node.is_queued_for_deletion(): return {"success": false, "error": "The live scene contains a node being removed."}
		if _is_property() and node != _root.get_ref() and ClassDB.class_get_property(node, "owner") != _root.get_ref(): return {"success": false, "error": "Current-scene properties require all live nodes to belong to the saved local scene."}
		visited += 1
		if visited + pending.size() > Contract.MAX_MUTATION_NODES: return {"success": false, "error": "Live scene exceeds the node limit."}
		if node.get_script() != null and not _matches_script(node.get_script()): return {"success": false, "error": "Live scene contains an unreviewed script."}
		if node.get_child_count() + visited + pending.size() > Contract.MAX_MUTATION_NODES: return {"success": false, "error": "Live scene exceeds the node limit."}
		pending.append_array(node.get_children())
	var packed := PackedScene.new()
	if packed.pack(_root.get_ref()) != OK: return {"success": false, "error": "Could not inspect the live scene."}
	return _normalized(Contract._snapshot_state(packed.get_state(), [] if _is_property() else [_proposal["operations"][0]["script_path"]]))


func _content_snapshot(candidate: bool) -> Dictionary:
	if _is_property():
		var error := Contract.preflight_editor_property_content(_proposal["new_content" if candidate else "old_content"])
		if not error.is_empty(): return {"success": false, "error": error}
	return _normalized(Contract._snapshot_content(_proposal["new_content" if candidate else "old_content"], Contract._operation_dependencies(_proposal["operations"][0], candidate), _proposal.get("_execution_authorization", Callable())))


func _safe_saved_snapshot(content: String) -> Dictionary:
	if _is_property():
		var error := Contract.preflight_editor_property_content(content)
		if not error.is_empty(): return {"success": false, "error": error}
	return _normalized(Contract._snapshot_content(content, Contract._operation_dependencies(_proposal["operations"][0], true), _proposal.get("_execution_authorization", Callable())))


func _normalized(result: Dictionary) -> Dictionary:
	if not result.get("success", false): return result
	for node in result["snapshot"]["nodes"]:
		for property in node["properties"]:
			if _is_property() and typeof(property["value"]) == TYPE_FLOAT:
				var native_2d: bool = node["type"] == "Node2D" or ClassDB.is_parent_class(node["type"], "Node2D")
				var native_control: bool = node["type"] == "Control" or ClassDB.is_parent_class(node["type"], "Control")
				if (native_2d and property["name"] in NODE2D_PROPERTIES) or (native_control and property["name"] in CONTROL_PROPERTIES):
					# Text serialization uses decimal doubles; these exact core fields
					# materialize as real_t. Compare that native identity, without
					# tolerances or relaxing complete candidate/raw-byte validation.
					property["value"] = PackedFloat32Array([property["value"]])[0]
			if property["name"] == "script" and property["value"] != null:
				if not _matches_script(property["value"]): return {"success": false, "error": "Script identity changed during validation."}
				property["value"] = property["value"].resource_path
		node["properties"].sort_custom(func(a, b): return a["name"] < b["name"])
	return result
