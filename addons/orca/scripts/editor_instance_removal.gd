@tool
extends "res://addons/orca/scripts/editor_scene_transaction.gd"

## Native grouped detachment. The retained text is a saved-file projection;
## only the native scene/history can identify placements not yet on disk.
const Native = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
const Placement = preload("res://addons/orca/scripts/editor_scene_instance_transaction.gd")
const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const MAX_TARGETS := 16
const MAX_RETAINED_INSTANCES := EditorContext.MAX_EDITOR_PATH_CHECKS
static var _undo_instances := {}
var _targets: Array[Dictionary] = []
var _saved_hash := ""
var _wrapper_image := ""
var _unlinked_on_disk := false


func build(id: String, path: String, hash: String, op: Dictionary) -> Dictionary:
	var paths = op.get("node_paths", [op.get("node_path")])
	if op.get("operation") != "remove_node" or op.size() != 2 or typeof(paths) != TYPE_ARRAY or paths.is_empty() or paths.size() > MAX_TARGETS: return Contract._failure("Specify 1–16 exact sibling instance paths for remove_node.")
	var unique := {}
	for p in paths:
		if typeof(p) != TYPE_STRING or p.length() > 512 or p == "." or not Contract._validate_parent_path(p).is_empty() or unique.has(p): return Contract._failure("Removal needs distinct exact non-root paths beginning with './'.")
		unique[p] = true
	var file := Contract._read_scene_file(path)
	if not file.get("success", false) or file["content"].sha256_text() != hash: return Contract._failure("The saved level changed. Read its base hash again.")
	var source := Source.parse_source(file["content"])
	if not source.get("success", false): return source
	if source["nodes"]["."]["fields"].has("instance"): return Contract._failure("Inherited level roots need a separate removal workflow.")
	var projected := _projection(source, unique)
	if not projected.get("success", false): return projected
	var error := EditorContext.focus_open_scene(path)
	if not error.is_empty(): return Contract._failure(error)
	var scene := EditorInterface.get_edited_scene_root()
	_root = weakref(scene)
	_clean_before = not EditorContext.has_unsaved_file(path)
	var live := _live_snapshot()
	if not live.get("success", false): return live
	_before = live["snapshot"]
	var parent: Node
	var asset := ""
	var removed := {}
	var indices: Array[int] = []
	for p in paths:
		var target := scene.get_node_or_null(NodePath(p)) as Node2D
		if target == null or target.owner != scene or target.scene_file_path.get_extension() != "tscn": return Contract._failure("Target is not a level-owned linked 2D instance: " + p)
		if parent == null:
			parent = target.get_parent()
			asset = target.scene_file_path
		if target.get_parent() != parent or target.scene_file_path != asset: return Contract._failure("Group only sibling instances of the same source scene.")
		if source["nodes"].has(p):
			var reference := Source._external(source["nodes"][p]["fields"].get("instance", ""), source)
			if reference.get("reference", {}).get("path") != asset: return Contract._failure("Saved and live instance identity differ: " + p)
		else:
			# A live-only placement cannot establish a clean saved baseline.
			_clean_before = false
		if not Placement._native_methods_available(target, ["set_owner"]) or not Placement._native_methods_available(parent, ["add_child", "move_child", "remove_child"]): return Contract._failure("A script overrides a native editing method.")
		var subtree := Native.native_scene_snapshot(target)
		if not subtree.get("success", false): return subtree
		var sources := PackedStringArray()
		for record in subtree["snapshot"]["nodes"]:
			var n := instance_from_id(record["id"]) as Node
			if n != target and (n.owner == null or (n.owner != target and not target.is_ancestor_of(n.owner))): return Contract._failure("The instance contains additional level-owned or unowned children: " + p)
			removed[record["id"]] = true
			var source_path: String = record.instance
			if not source_path.is_empty() and source_path not in sources: sources.append(source_path)
		indices.append(target.get_index())
		_targets.append({"node": weakref(target), "index": target.get_index(), "snapshot": subtree["snapshot"], "paths": sources})
	if parent != scene and parent.owner != scene: return Contract._failure("Prefab-internal parents are unsupported.")
	_node = weakref(parent)
	_targets.sort_custom(func(a, b): return a.index < b.index)
	_after = {"nodes": [], "scripts": {}}
	for record in _before["nodes"]:
		if removed.has(record.id): continue
		var kept: Dictionary = record.duplicate(true)
		if kept.parent == parent.get_instance_id():
			for index in indices:
				if index < record.index: kept.index -= 1
		_after.nodes.append(kept)
		var script := (instance_from_id(record.id) as Node).get_script() as GDScript
		while script != null:
			_after.scripts[script.resource_path] = _before.scripts[script.resource_path]
			script = script.get_base_script()
	var child_file := Contract._read_scene_file(asset)
	if not child_file.get("success", false): return child_file
	if not _after.nodes.any(func(record): return record.instance == asset):
		_wrapper_image = _single_sprite_image(child_file.content)
	var manager := EditorInterface.get_editor_undo_redo()
	_history_id = manager.get_object_history_id(scene)
	if _history_id <= 0 or manager.is_committing_action(): return Contract._failure("A stable native Undo history is required.")
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()
	_review_history = weakref(history)
	history.version_changed.connect(_on_review_history_changed)
	_proposal = {
		"success": true, "kind": "scene", "id": id, "tool_name": "propose_scene_changes",
		"filepath": path, "existed": true, "application_strategy": "editor_current",
		"editor_validation": "instance_removal", "editor_baseline": "live",
		"old_content": file.content, "old_hash": hash, "new_content": projected.content,
		"new_hash": projected.content.sha256_text(), "operations": [op.duplicate(true)],
		"scene_summary": {"operation": "remove_scene_instances", "paths": paths.duplicate(), "scene_path": asset},
		"reference_hashes": {asset: child_file.content.sha256_text()}, "status": "pending", "no_changes": false,
		"validation": {"valid": true, "message": "Validated live linked instances and exact sibling order. One native Undo restores the group."}
	}
	error = _check_identity(true)
	if error.is_empty(): error = _validate_reviewed_candidate(_proposal)
	if not error.is_empty(): return Contract._failure(error)
	var result := _proposal.duplicate(true)
	result["_editor_transaction"] = self
	return result


static func _single_sprite_image(content: String) -> String:
	# The cleanup shortcut is only for an image sprite, optionally under a
	# plain Node2D. A general-purpose prefab has no obvious deletion scope.
	var source := Source.parse_source(content)
	if not source.get("success", false) or source.external.size() != 1 or source.nodes.size() > 2 \
			or source.records.size() != source.nodes.size() + 2:
		return ""
	if source.nodes.size() == 2 and source.nodes["."].fields.get("type") != "Node2D": return ""
	for path in source.nodes:
		var record: Dictionary = source.nodes[path]
		if path == "." and source.nodes.size() == 2: continue
		if record.fields.get("type") != "Sprite2D": return ""
		var texture := Source._external(record.properties.get("texture", ""), source)
		if texture.get("reference", {}).get("type") == "Texture2D":
			return texture.reference.path
	return ""


static func _projection(source: Dictionary, paths: Dictionary) -> Dictionary:
	var omit := {}
	for path in paths:
		if source.nodes.has(path): omit[source.nodes[path].line] = true
	for path in source.nodes:
		for target in paths:
			if path.begins_with(target + "/"): return Contract._failure("The target has local child or override records: " + target)
	for record in source.records:
		for key in (["from", "to"] if record.kind == "connection" else ["path"] if record.kind == "editable" else []):
			var endpoint := "./" + str(record.fields.get(key, "")).trim_prefix("./")
			for target in paths:
				if endpoint == target or endpoint.begins_with(target + "/"): return Contract._failure("The level has a connection or editable override on " + target)
	var lines := PackedStringArray()
	for i in source.records.size():
		var start: int = source.records[i].line
		if omit.has(start): continue
		var end: int = source.records[i + 1].line if i + 1 < source.records.size() else source.lines.size()
		lines.append_array(source.lines.slice(0 if i == 0 else start, end))
	return {"success": true, "content": "\n".join(lines)}


func _live_snapshot() -> Dictionary:
	return Native.native_scene_snapshot(_root.get_ref())


func _check_identity(baseline: bool) -> String:
	var scene := _root.get_ref() as Node
	var path: String = _proposal.filepath
	if not is_instance_valid(scene) or scene.is_queued_for_deletion() or scene.scene_file_path != path or not EditorContext.is_scene_open(path) or not DependencyInspector._validate_project_file(path).is_empty(): return "The reviewed level is unavailable."
	if baseline and EditorInterface.get_edited_scene_root() != scene: return "The reviewed target changed."
	if EditorInterface.get_editor_undo_redo().is_committing_action(): return "Another Undo action is committing."
	if baseline:
		var file := Contract._read_scene_file(path)
		if not file.get("success", false) or file.content.sha256_text() != _proposal.old_hash: return "The saved level changed during review."
	return Placement.Instance.check_hashes(_proposal.reference_hashes)


func _history_matches() -> bool:
	return (_applied or not _review_invalidated) and super._history_matches() \
		and EditorInterface.get_editor_undo_redo().get_history_undo_redo(_history_id).get_history_count() == _history_count


func confirms_absence(missing: Dictionary) -> bool:
	if not _applied or missing.get("scene_path") != _proposal.filepath \
			or missing.get("node_path") not in _proposal.scene_summary.paths:
		return false
	return EditorInterface.get_edited_scene_root() == _root.get_ref() and _check_identity(false).is_empty() \
		and _history_matches() and _live_snapshot().get("snapshot") == _after


func _validate_reviewed_candidate(proposal: Dictionary) -> String:
	if not _same_proposal(proposal): return "The reviewed instance removal changed."
	# Unsaved connections won't appear in the level's text projection. Internal
	# prefab signals stay with the detached object; level wiring requires review.
	var deadline := Time.get_ticks_msec() + Source.TIMEOUT_MS
	for entry in _targets:
		var target := entry.node.get_ref() as Node
		if not is_instance_valid(target): return "A reviewed instance is no longer available."
		for record in entry.snapshot.nodes:
			if Time.get_ticks_msec() >= deadline: return "Instance signal inspection reached its time limit."
			var node := instance_from_id(record.id) as Node
			if not is_instance_valid(node): return "A reviewed instance child is no longer available."
			var incoming := node.get_incoming_connections()
			var signals := node.get_signal_list()
			if incoming.size() > 128 or signals.size() > 128: return "Instance signal inspection exceeded its bound."
			for link in incoming:
				if link.flags & CONNECT_PERSIST and not _within(target, link.signal.get_object()): return "A persistent signal enters this instance from outside."
			for signal_info in signals:
				var outgoing := node.get_signal_connection_list(signal_info.name)
				if outgoing.size() > 128: return "Instance signal inspection exceeded its bound."
				for link in outgoing:
					if link.flags & CONNECT_PERSIST and not _within(target, link.callable.get_object()): return "A persistent signal leaves this instance."
	return ""


static func _within(target: Node, endpoint: Object) -> bool:
	return endpoint is Node and (endpoint == target or target.is_ancestor_of(endpoint))


func prepare_automatic_save(proposal: Dictionary, authorization: Callable) -> String:
	var error := super.prepare_automatic_save(proposal, authorization)
	if not error.is_empty(): return error
	# Inspect the whole level first (including unsaved external resources), then
	# walk only the surviving branches. Subtracting the subtrees' resource IDs
	# would also discard textures, shapes, etc. used by a surviving sibling.
	var excluded := {}
	for entry in _targets:
		var node := entry.node.get_ref() as Node
		if not is_instance_valid(node): return "A reviewed instance is no longer available."
		excluded[node.get_instance_id()] = true
	var surviving := PublicSave.resource_state(_root.get_ref(), _save_review["hashes"], authorization, false, excluded)
	if not surviving.get("success", false): return surviving["error"]
	for kind in ["nodes", "resources"]:
		for id in surviving.snapshot[kind]:
			if _save_expected[kind].get(id) != surviving.snapshot[kind][id]:
				return "The level changed during native save preparation."
	_save_expected = surviving.snapshot
	return ""


static func retained_scene_paths() -> PackedStringArray:
	# A detached instance still needs its source for native Undo even when
	# Godot has evicted the PackedScene itself. The history owns the objects.
	var paths := PackedStringArray()
	for id in _undo_instances.keys():
		var entry: Dictionary = _undo_instances[id]
		if entry.node.get_ref() == null:
			_undo_instances.erase(id)
		else:
			for path in entry.paths:
				if path not in paths: paths.append(path)
	return paths


func apply(p: Dictionary, auth: Callable) -> String:
	if not auth.is_valid() or not auth.call(): return "Error: Apply requires Work approval."
	var error := EditorContext.focus_open_scene(_proposal.filepath, _root)
	if not error.is_empty(): return "Conflict: " + error
	var sources := retained_scene_paths()
	var additions := 0
	for entry in _targets:
		var target := entry.node.get_ref() as Node
		if not is_instance_valid(target): return "Conflict: A reviewed instance is no longer available."
		if not _undo_instances.has(target.get_instance_id()): additions += 1
		for path in entry.paths:
			if path not in sources: sources.append(path)
	if maxi(_undo_instances.size() + additions, sources.size()) > MAX_RETAINED_INSTANCES:
		return "Error: The editor is retaining too many removed instances for Undo. Close saved levels you no longer need before retrying."
	return super.apply(p, auth)


func revert(auth: Callable) -> String:
	if not auth.is_valid() or not auth.call(): return "Error: Revert requires Work approval."
	var error := EditorContext.focus_open_scene(_proposal.filepath, _root)
	if not error.is_empty(): return "Conflict: " + error
	for entry in _targets:
		var node := entry.node.get_ref() as Node
		if not is_instance_valid(node) or node.get_parent() != null: return "Conflict: The removed instance changed."
		var detached := Native.native_scene_snapshot(node)
		var expected: Dictionary = entry.snapshot.duplicate(true)
		for record in expected.nodes:
			if record.id == node.get_instance_id():
				record.owner = 0
				record.index = node.get_index()
		if detached.get("snapshot") != expected: return "Conflict: The removed subtree changed."
	return super.revert(auth)


func _commit(inverse: bool) -> void:
	var manager := EditorInterface.get_editor_undo_redo()
	var history := manager.get_history_undo_redo(_history_id)
	var parent := _node.get_ref() as Node
	_action_name = ("Orca restore instances " if inverse else "Orca remove instances ") + Crypto.new().generate_random_bytes(8).hex_encode()
	manager.create_action(_action_name, UndoRedo.MERGE_DISABLE, _root.get_ref(), false, true)
	for entry in _targets:
		var node := entry.node.get_ref() as Node
		if inverse:
			manager.add_do_method(parent, &"add_child", node)
			manager.add_do_method(node, &"set_owner", _root.get_ref())
			manager.add_do_method(parent, &"move_child", node, entry.index)
			manager.add_do_reference(node)
			manager.add_undo_method(parent, &"remove_child", node)
		else:
			_undo_instances[node.get_instance_id()] = {"node": entry.node, "paths": entry.paths}
			manager.add_do_method(parent, &"remove_child", node)
			manager.add_undo_method(parent, &"add_child", node)
			manager.add_undo_method(node, &"set_owner", _root.get_ref())
			manager.add_undo_method(parent, &"move_child", node, entry.index)
			manager.add_undo_reference(node)
	manager.commit_action()
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()


func record_saved_state(receipt: Dictionary) -> void:
	if receipt.is_empty() or receipt.get("hash") == _saved_hash: return
	if not _applied or not _check_identity(false).is_empty() or not _history_matches() or not _matches_save_receipt(receipt): return
	# Saving a level with reset animations can temporarily swap native
	# AnimationPlayers. Bind this save to the exact Undo action and verify the
	# removal itself now; open-scene Revert/startup still require the full live
	# snapshot after the editor has restored its original nodes.
	var root: Node = _root.get_ref()
	for p in _proposal.scene_summary.paths:
		if root.has_node(NodePath(p)): return
	var file := Contract._read_scene_file(_proposal.filepath)
	if not file.get("success", false) or file.content.sha256_text() != receipt.get("hash"): return
	var source := Source.parse_source(file.content)
	if not source.get("success", false): return
	for p in _proposal.scene_summary.paths:
		if source.nodes.has(p): return
	_saved_hash = receipt.hash
	var prefab: String = _proposal.scene_summary.scene_path
	_unlinked_on_disk = not source.external.values().any(func(reference): return reference.path == prefab)


func wrapper_image() -> String:
	return _wrapper_image


func matches_closed_save() -> bool:
	if not _applied or _saved_hash.is_empty() or not Engine.is_editor_hint() \
			or EditorContext.is_scene_open(_proposal.filepath) or not DependencyInspector._validate_project_file(_proposal.filepath).is_empty():
		return false
	var file := Contract._read_scene_file(_proposal.filepath)
	return file.get("success", false) and file.content.sha256_text() == _saved_hash


func unlinked_on_disk() -> bool:
	return _unlinked_on_disk


func cleanup_level_hash() -> String:
	if not _unlinked_on_disk or not matches_closed_save() or _proposal.scene_summary.scene_path in retained_scene_paths() \
			or not Placement.Instance.check_hashes(_proposal.reference_hashes).is_empty():
		return ""
	return _saved_hash


func _safe_saved_snapshot(content: String) -> Dictionary:
	return {"success": not _saved_hash.is_empty() and content.sha256_text() == _saved_hash, "snapshot": _after}


func observe() -> Dictionary:
	if matches_closed_save():
		return {"status": "saved_closed", "message": "The level was saved with the removal and is now closed."}
	var state := super.observe()
	if state.get("status") in ["saved_editor", "save_observed_editor"]:
		var file := Contract._read_scene_file(_proposal.filepath)
		if not file.get("success", false) or not _safe_saved_snapshot(file.content).success:
			return {"status": "editor_changed", "message": "No matching save receipt for this removal. Startup remains unverified."}
		return {"status": "saved_editor", "message": "The saved level and the editor both confirm the removal. Project files are separate."}
	return state


func _startup_content_matches(content: String, receipt: Dictionary) -> bool:
	record_saved_state(receipt)
	return _safe_saved_snapshot(content).success
