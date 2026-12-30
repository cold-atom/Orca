@tool
extends "res://addons/orca/scripts/editor_scene_transaction.gd"

const VALIDATION := "live_sprite_addition"
const Source = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const NativeScene = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
const SpriteImage = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const TextureEdit = preload("res://addons/orca/scripts/editor_sprite_texture_transaction.gd")
const Placement = preload("res://addons/orca/scripts/editor_scene_instance_transaction.gd")

var _sprite: Sprite2D
var _texture_identity := {}
var _import := {}
var _observed_saved_hash := ""
var _applied_at := 0


func build(id: String, path: String, base_hash: String, operation: Dictionary) -> Dictionary:
	if not _proposal.is_empty(): return Contract._failure("An editor transaction cannot be prepared twice.")
	if not Engine.is_editor_hint():
		return Contract._failure("Adding a textured Sprite2D requires the Godot editor.", "current_scene_required")
	var root := EditorInterface.get_edited_scene_root()
	if not is_instance_valid(root) or ClassDB.class_get_property(root, "scene_file_path") != path:
		return Contract._failure("Use the exact saved path of the current scene tab. Open or switch to the intended 2D scene before retrying.", "current_scene_required")
	var disk := SpriteImage._read_scene(path)
	if not disk.get("success", false): return disk
	var content: String = disk["content"]
	if content.sha256_text() != base_hash:
		return Contract._failure("The saved scene changed. Read its base hash again.", "stale_scene_hash")
	var parsed := Source.parse_source(content)
	if not parsed.get("success", false): return parsed
	var root_fields: Dictionary = parsed["nodes"]["."]["fields"]
	if parsed["records"][0]["fields"].get("format") != "3" or root_fields.has("instance") or not root is Node2D or root.get_class() != root_fields.get("type"):
		return Contract._failure("Sprite placement needs a saved, non-inherited native Node2D scene.")
	var parent := root.get_node_or_null(NodePath(operation["parent_path"]))
	var parent_fields: Dictionary = parsed["nodes"].get(operation["parent_path"], {}).get("fields", {})
	if not parent is Node2D or parent.get_class() != parent_fields.get("type") or parent_fields.has("instance") or not TextureEdit._is_local(root, parent):
		return Contract._failure("Choose a saved local Node2D parent, outside linked scene instances.")
	var node_path := ("." if parent == root else str(operation["parent_path"])) + "/" + str(operation["node_name"])
	if parsed["nodes"].has(node_path) or parent.has_node(NodePath(operation["node_name"])):
		return Contract._failure("A child already uses this name at the saved or live destination. Choose another name.")
	var texture_path: String = operation["texture_path"]
	var image := SpriteImage._read_texture(texture_path)
	if not image.get("success", false): return Contract._failure(image["error"], "unsupported_texture")
	_import = TextureEdit._import_identity(texture_path, image)
	if _import.is_empty():
		return Contract._failure("The image needs a current Godot texture import with standard PNG/WebP cache data. Finish or refresh its import before placing it.", "unsupported_texture")
	_root = weakref(root)
	_node = weakref(parent)
	_proposal = {
		"success": true, "id": id, "kind": "scene", "tool_name": "propose_scene_changes",
		"filepath": path, "existed": true, "application_strategy": "editor_current", "scene_validation": VALIDATION,
		"editor_baseline": "live", "old_content": content, "old_hash": base_hash, "operations": [operation.duplicate(true)],
		"scene_summary": {"operation": "add_sprite_2d", "node_path": node_path, "parent_path": operation["parent_path"],
			"texture_path": texture_path, "position": operation["position"].duplicate(), "scale": operation["scale"].duplicate()},
		"reference_hashes": {texture_path: image["sha256"]},
		"validation": {"valid": true, "message": "Validated the destination and the imported Sprite2D texture."},
		"status": "pending",
	}
	var error := _check_identity(true)
	if not error.is_empty(): return Contract._failure(error)
	var live := _live_snapshot()
	if not live.get("success", false): return live
	_before = live["snapshot"]
	if _before["nodes"].size() + 1 >= NativeScene.MAX_LIVE_NODES:
		return Contract._failure("The live scene has no room for another node within the placement limit.")
	if not Placement._native_methods_available(parent, ["add_child", "remove_child"]):
		return Contract._failure("The parent script overrides native child-editing methods.")
	var manager := EditorInterface.get_editor_undo_redo()
	_history_id = manager.get_object_history_id(root)
	if _history_id <= 0: return Contract._failure("Godot did not provide an isolated scene Undo history.")
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()
	_review_history = weakref(history)
	history.version_changed.connect(_on_review_history_changed)
	var proposal := _proposal.duplicate(true)
	proposal["_editor_transaction"] = self
	return proposal


func _check_identity(require_baseline: bool) -> String:
	var root: Node = _root.get_ref()
	var parent: Node = _node.get_ref()
	var path: String = _proposal["filepath"]
	if not is_instance_valid(root) or root != EditorInterface.get_edited_scene_root() or root.is_queued_for_deletion() or ClassDB.class_get_property(root, "scene_file_path") != path:
		return "The reviewed scene is no longer the current open tab."
	var error := DependencyInspector._validate_project_file(path)
	if not error.is_empty(): return error
	var operation: Dictionary = _proposal["operations"][0]
	if not is_instance_valid(parent) or parent.is_queued_for_deletion() or root.get_node_or_null(NodePath(operation["parent_path"])) != parent or not TextureEdit._is_local(root, parent):
		return "The reviewed destination parent changed."
	if EditorInterface.get_editor_undo_redo().is_committing_action(): return "Another scene Undo action is committing."
	if require_baseline:
		var disk := SpriteImage._read_scene(path)
		if not disk.get("success", false) or disk["content"].sha256_text() != _proposal["old_hash"]:
			return "The saved scene changed during review."
		if parent.has_node(NodePath(operation["node_name"])): return "The destination now contains the proposed node name."
	return ""


func _history_matches() -> bool:
	var manager := EditorInterface.get_editor_undo_redo()
	if manager.get_object_history_id(_root.get_ref()) != _history_id: return false
	var history := manager.get_history_undo_redo(_history_id)
	return history != null and (_applied or (_review_history.get_ref() == history and not _review_invalidated)) and history.get_history_count() == _history_count \
		and history.get_version() == _version and history.get_current_action() == _action_index \
		and (_action_name.is_empty() or history.get_current_action_name() == _action_name)


func _live_snapshot() -> Dictionary:
	var live := NativeScene.native_scene_snapshot(_root.get_ref())
	if live.get("success", false) and is_instance_valid(_sprite) and _sprite.get_parent() != null:
		live["snapshot"]["texture"] = TextureEdit._texture_snapshot(_sprite.texture)
	return live


func _validate_reviewed_candidate(proposal: Dictionary) -> String:
	if is_instance_valid(_sprite): return "Prepare a fresh Sprite2D review."
	var operation: Dictionary = proposal["operations"][0]
	var path: String = operation["texture_path"]
	var image := SpriteImage._read_texture(path)
	if not image.get("success", false) or proposal["reference_hashes"] != {path: image["sha256"]} or TextureEdit._import_identity(path, image) != _import:
		return "The reviewed image or its Godot import changed. Prepare a fresh placement."
	if not _proposal["_execution_authorization"].call(): return "The original scene approval is no longer active."
	var texture := TextureEdit._load_reviewed_texture(path, image, _import)
	if texture == null: return "The approved Godot texture cache could not be verified."
	if not TextureEdit._retain_undo_textures(null, texture, _import):
		return "The retained editor texture limit was reached. Close scenes that no longer need their Undo history before placing more sprites."
	_sprite = Sprite2D.new()
	_sprite.name = operation["node_name"]
	_sprite.position = Contract._decode_typed_value(operation["position"])["value"]
	_sprite.scale = Contract._decode_typed_value(operation["scale"])["value"]
	_sprite.texture = texture
	var candidate := NativeScene.native_scene_snapshot(_sprite)
	if not candidate.get("success", false): return str(candidate["error"])
	var record: Dictionary = candidate["snapshot"]["nodes"][0]
	record["parent"] = _node.get_ref().get_instance_id()
	record["owner"] = _root.get_ref().get_instance_id()
	record["index"] = _node.get_ref().get_child_count(false)
	_texture_identity = TextureEdit._texture_snapshot(texture)
	_after = _before.duplicate(true)
	_after["nodes"].append(record)
	_after["nodes"].sort_custom(func(a, b): return a["id"] < b["id"])
	_after["texture"] = _texture_identity
	return ""


func _commit(inverse: bool) -> void:
	_commit_child(_sprite, "Orca revert Sprite2D " if inverse else "Orca add Sprite2D ", inverse)
	if not inverse: _applied_at = Time.get_ticks_usec()


func applied_texture_target_id() -> int:
	return _sprite.get_instance_id() if _applied and is_instance_valid(_sprite) else 0


func _placement_matches() -> bool:
	var operation: Dictionary = _proposal["operations"][0]
	return is_instance_valid(_sprite) and _sprite.get_parent() == _node.get_ref() and _sprite.owner == _root.get_ref() \
		and str(_sprite.name) == operation["node_name"] and _sprite.get_script() == null \
		and _sprite.position == Contract._decode_typed_value(operation["position"])["value"] \
		and _sprite.scale == Contract._decode_typed_value(operation["scale"])["value"] \
		and TextureEdit._texture_snapshot(_sprite.texture) == _texture_identity


func _safe_saved_snapshot(content: String) -> Dictionary:
	return {"success": content.sha256_text() == _observed_saved_hash, "snapshot": _after}


func record_saved_state(receipt: Dictionary) -> void:
	if not _applied or receipt.get("captured_at", -1) < _applied_at or not _check_identity(false).is_empty() \
		or not _matches_save_identity(receipt) or not _placement_matches():
		return
	var disk := SpriteImage._read_scene(_proposal["filepath"])
	if not disk.get("success", false) or disk["content"].sha256_text() != receipt.get("hash"): return
	var operation: Dictionary = _proposal["operations"][0]
	var saved := SpriteImage._local_target(disk["content"], _proposal["scene_summary"]["node_path"])
	if not saved.get("success", false): return
	var target: Dictionary = saved["target"]
	if target["fields"].get("parent") != str(operation["parent_path"]).trim_prefix("./") or target["properties"].has("script"): return
	var texture := Source._external(target["properties"].get("texture", ""), saved["source"])
	if texture.get("reference", {}).get("type") != "Texture2D" or texture["reference"]["path"] != operation["texture_path"]: return
	for property in ["position", "scale"]:
		var value := Source._value(target["properties"].get(property, "Vector2(0, 0)" if property == "position" else "Vector2(1, 1)"), true)
		if not value.get("success", false) or value["value"] != Contract._decode_typed_value(operation[property])["value"]: return
	_observed_saved_hash = receipt["hash"]


func matches_saved_startup(content: String, receipt: Dictionary) -> bool:
	if not _applied or not _check_identity(false).is_empty() or EditorContext.has_unsaved_file(_proposal["filepath"]) or not _placement_matches(): return false
	record_saved_state(receipt)
	if content.sha256_text() != _observed_saved_hash: return false
	var path: String = _proposal["operations"][0]["texture_path"]
	var image := SpriteImage._read_texture(path)
	return image.get("success", false) and image["sha256"] == _proposal["reference_hashes"][path] \
		and TextureEdit._import_identity(path, image) == _import


func observe() -> Dictionary:
	if not _applied: return {}
	if not _check_identity(false).is_empty():
		return {"status": "editor_changed", "message": "The reviewed Sprite2D destination is no longer in the current scene."}
	if not _placement_matches():
		if is_instance_valid(_sprite) and _sprite.get_parent() == null:
			return {"status": "undone_editor", "message": "The Sprite2D placement is undone in the editor. Disk state is separate."}
		return {"status": "editor_changed", "message": "The Sprite2D placement changed independently."}
	if EditorContext.has_unsaved_file(_proposal["filepath"]):
		return {"status": "applied_editor", "message": "The reviewed Sprite2D is present in the editor. Save pending; startup has not been verified."}
	var disk := SpriteImage._read_scene(_proposal["filepath"])
	if disk.get("success", false) and disk["content"].sha256_text() == _observed_saved_hash:
		return {"status": "saved_editor", "message": "The Sprite2D placement was verified in the saved scene. Startup has not been verified."}
	return {"status": "save_observed_editor", "message": "Godot reports the scene saved, but the saved Sprite2D placement has not been independently verified."}


func dispose_pending() -> void:
	super.dispose_pending()
	if not _applied and is_instance_valid(_sprite) and _sprite.get_parent() == null:
		_sprite.free()
		_sprite = null
