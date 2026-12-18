@tool
extends "res://addons/orca/scripts/editor_scene_transaction.gd"

const Sprites = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const SavedScene = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const NativeScene = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
const ImageBounds = preload("res://addons/orca/scripts/image_attachments.gd")
const MAX_CACHE_BYTES := 16 * 1024 * 1024
var _import: Dictionary
var _observed_saved_hash := ""


func build(proposal: Dictionary, image: Dictionary) -> Dictionary:
	_proposal = proposal.duplicate(true)
	var root := EditorInterface.get_edited_scene_root()
	if not is_instance_valid(root) or ClassDB.class_get_property(root, "scene_file_path") != proposal["filepath"]:
		return Sprites._failure("Make the saved Sprite2D scene the current editor tab before requesting an assignment.")
	_root = weakref(root)
	var operation: Dictionary = proposal["operations"][0]
	var saved := Sprites._local_target(proposal["old_content"], operation["node_path"])
	if not saved.get("success", false): return saved
	var node := root.get_node_or_null(NodePath(operation["node_path"]))
	if not node is Sprite2D or node.get_script() != null or not _is_local(root, node):
		return Sprites._failure("The target must be a saved local Sprite2D without an attached script.")
	_node = weakref(node)
	var identity_error := _check_identity(true)
	if not identity_error.is_empty(): return Sprites._failure(identity_error)
	var scene_guard := NativeScene.native_scene_snapshot(root)
	if not scene_guard.get("success", false): return scene_guard
	_import = _import_identity(operation["texture_path"], image)
	if _import.is_empty():
		return Sprites._failure("This image needs a current Godot texture import with standard PNG/WebP cache data. Reimport it in Godot before assigning it.")
	_before_value = ClassDB.class_get_property(node, "texture")
	if _before_value != null and (_before_value.get_script() != null or ClassDB.class_get_api_type(_before_value.get_class()) != ClassDB.API_CORE):
		return Sprites._failure("The previous texture must be an ordinary Godot texture or empty.")
	var before_path := _texture_path(_before_value)
	var summary: Dictionary = proposal["scene_summary"]
	summary["before_texture"] = before_path if not before_path.is_empty() else _before_value.get_class() if _before_value != null else ""
	_before = {"texture": _before_value}
	proposal["no_changes"] = before_path == operation["texture_path"] and _before_value is CompressedTexture2D and _before_value.get_load_path() == _import["path"]
	if proposal["no_changes"]: return proposal
	proposal["_editor_transaction"] = self
	_proposal["scene_summary"] = summary.duplicate(true)
	var manager := EditorInterface.get_editor_undo_redo()
	_history_id = manager.get_object_history_id(root)
	if _history_id <= 0: return Sprites._failure("Godot did not provide an isolated scene Undo history.")
	var history := manager.get_history_undo_redo(_history_id)
	_version = history.get_version()
	_action_index = history.get_current_action()
	_history_count = history.get_history_count()
	_review_history = weakref(history)
	history.version_changed.connect(_on_review_history_changed)
	return proposal


func _validate_reviewed_candidate(proposal: Dictionary) -> String:
	var image := Sprites._read_texture(proposal["operations"][0]["texture_path"])
	var source_path: String = proposal["operations"][0]["texture_path"]
	if not image.get("success", false) or proposal["reference_hashes"] != {source_path: image["sha256"]} or _import_identity(source_path, image) != _import:
		return "The reviewed source image or its Godot import changed. Prepare a fresh proposal."
	var scene_guard := NativeScene.native_scene_snapshot(_root.get_ref())
	if not scene_guard.get("success", false): return str(scene_guard["error"])
	if not _proposal["_execution_authorization"].call(): return "The original scene approval is no longer active."
	# Invoke the native decoder directly. Do not dispatch a project-supplied
	# ResourceFormatLoader or load/pack the scene. Set only the serialized source
	# path, without taking over an existing resource in Godot's global cache.
	var texture := CompressedTexture2D.new()
	if texture.load(_import["path"]) != OK or _import_identity(source_path, image) != _import:
		return "The approved Godot texture cache could not be verified."
	texture.set_path_cache(source_path)
	_after_value = texture
	_after = {"texture": texture}
	return ""


func _check_identity(require_baseline: bool) -> String:
	if not Engine.is_editor_hint(): return "Sprite2D texture editing requires the Godot editor."
	var root: Node = _root.get_ref() if _root != null else null
	if not is_instance_valid(root) or root != EditorInterface.get_edited_scene_root() or root.is_queued_for_deletion():
		return "The reviewed scene is no longer the current open tab."
	var path: String = _proposal["filepath"]
	if not DependencyInspector._validate_project_file(path).is_empty():
		return "The reviewed scene source is unavailable."
	var operation: Dictionary = _proposal["operations"][0]
	var node: Node = _node.get_ref() if _node != null else null
	if ClassDB.class_get_property(root, "scene_file_path") != path or not is_instance_valid(node) or node.is_queued_for_deletion() or node.get_script() != null or root.get_node_or_null(NodePath(operation["node_path"])) != node or not _is_local(root, node):
		return "The reviewed Sprite2D identity changed."
	# A native property write emits these signals even in the editor. Do not
	# invoke callbacks attached to the edited sprite as part of a reviewed edit.
	for signal_name in [&"texture_changed", &"item_rect_changed"]:
		if node.has_connections(signal_name): return "The Sprite2D has texture or rectangle callbacks. Use Godot's Inspector for this assignment."
	if EditorInterface.get_editor_undo_redo().is_committing_action():
		return "Another editor Undo action is committing."
	if require_baseline:
		var disk := Sprites._read_scene(path)
		if not disk.get("success", false) or disk["content"].sha256_text() != _proposal["old_hash"]:
			return "The saved scene changed during review."
	return ""


func _is_property() -> bool:
	return true


func _live_snapshot() -> Dictionary:
	return {"success": true, "snapshot": {"texture": ClassDB.class_get_property(_node.get_ref(), "texture")}}


func _safe_saved_snapshot(content: String) -> Dictionary:
	return {"success": content.sha256_text() == _observed_saved_hash, "snapshot": _after}


func _startup_content_matches(content: String, receipt: Dictionary) -> bool:
	record_saved_state(receipt)
	return content.sha256_text() == _observed_saved_hash


func record_saved_state(receipt: Dictionary) -> void:
	if not _applied or not _check_identity(false).is_empty() or not _history_matches() or not _matches_save_receipt(receipt) or _live_snapshot()["snapshot"] != _after:
		return
	var path: String = _proposal["filepath"]
	var disk := Sprites._read_scene(path)
	if not disk.get("success", false) or disk["content"].sha256_text() != receipt.get("hash"): return
	var operation: Dictionary = _proposal["operations"][0]
	var saved := Sprites._local_target(disk["content"], operation["node_path"])
	if not saved.get("success", false): return
	var serialized: String = saved["target"]["properties"].get("texture", "")
	var reference := SavedScene._external(serialized, saved["source"])
	if reference.get("success", false) and reference["reference"].get("path") == operation["texture_path"]:
		_observed_saved_hash = receipt["hash"]


func observe() -> Dictionary:
	if not _applied: return {}
	if not _check_identity(false).is_empty():
		return {"status": "editor_changed", "message": "The reviewed Sprite2D is no longer available in the current scene."}
	var live: Dictionary = _live_snapshot()["snapshot"]
	if live == _before:
		return {"status": "undone_editor", "message": "The texture change is undone in the editor. Disk state is separate."}
	if live != _after:
		return {"status": "editor_changed", "message": "The live Sprite2D texture changed independently."}
	if EditorContext.has_unsaved_file(_proposal["filepath"]):
		return {"status": "applied_editor", "message": "The reviewed texture is present in the editor. Save pending; startup has not been verified."}
	var disk := Sprites._read_scene(_proposal["filepath"])
	if disk.get("success", false) and disk["content"].sha256_text() == _observed_saved_hash:
		return {"status": "saved_editor", "message": "The texture reference was verified in the saved scene. Startup has not been verified."}
	return {"status": "save_observed_editor", "message": "Godot reports the scene saved, but the saved texture reference has not been independently verified."}


static func _is_local(root: Node, target: Node) -> bool:
	var current := target
	while current != root:
		if current == null or ClassDB.class_get_property(current, "owner") != root or not str(ClassDB.class_get_property(current, "scene_file_path")).is_empty():
			return false
		current = current.get_parent()
	return true


static func _texture_path(texture: Texture2D) -> String:
	return str(ClassDB.class_get_property(texture, "resource_path")) if texture != null else ""


static func _import_identity(path: String, image: Dictionary) -> Dictionary:
	var filesystem := EditorInterface.get_resource_filesystem()
	if filesystem.is_scanning() or filesystem.is_importing() or filesystem.get_file_type(path) != "CompressedTexture2D":
		return {}
	var cache_base := "res://.godot/imported/".path_join(path.get_file() + "-" + path.md5_text())
	var cache := cache_base + ".ctex"
	var settings := _read_bounded(path + ".import", 16384).get_string_from_utf8()
	var remap := settings.get_slice("[remap]", 1).get_slice("[", 0).split("\n")
	for required in ['importer="texture"', 'type="CompressedTexture2D"', "path=" + var_to_str(cache)]:
		if remap.count(required) != 1: return {}
	for line in remap:
		if line.begins_with("path.") or line == "valid=false": return {}
	var digest := _read_bounded(cache_base + ".md5", 256).get_string_from_ascii().split("\n")
	var bytes := _read_bounded(cache, MAX_CACHE_BYTES)
	if not _valid_cache(bytes): return {}
	var md5 := HashingContext.new()
	md5.start(HashingContext.HASH_MD5)
	md5.update(bytes)
	if 'source_md5="%s"' % image["md5"] not in digest or 'dest_md5="%s"' % md5.finish().hex_encode() not in digest:
		return {}
	var sha256 := HashingContext.new()
	sha256.start(HashingContext.HASH_SHA256)
	sha256.update(bytes)
	return {"path": cache, "sha256": sha256.finish().hex_encode(), "import_settings": settings.sha256_text()}


static func _read_bounded(path: String, limit: int) -> PackedByteArray:
	if not DependencyInspector._validate_project_file(path).is_empty(): return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return PackedByteArray()
	var size := file.get_length()
	var bytes := file.get_buffer(size) if size > 0 and size <= limit else PackedByteArray()
	file.close()
	return bytes if bytes.size() == size else PackedByteArray()


static func _valid_cache(bytes: PackedByteArray) -> bool:
	# Godot GST2 v1's 36-byte outer header followed by one PNG/WebP mip chain.
	if bytes.size() < 56 or bytes.slice(0, 4).get_string_from_ascii() != "GST2" or bytes.decode_u32(4) != 1:
		return false
	var kind := bytes.decode_u32(36)
	var size := Vector2i(bytes.decode_u16(40), bytes.decode_u16(42))
	var mipmaps := bytes.decode_u32(44)
	if kind not in [1, 2] or not ImageBounds._valid_dimensions(size) or mipmaps > 14 or bytes.decode_u32(48) > Image.FORMAT_RGBA8:
		return false
	if not ImageBounds._valid_dimensions(Vector2i(bytes.decode_u32(8), bytes.decode_u32(12))): return false
	var offset := 52
	for level in mipmaps + 1:
		if offset + 4 > bytes.size(): return false
		var count := bytes.decode_u32(offset)
		offset += 4
		if count <= 0 or count > bytes.size() - offset: return false
		var image := bytes.slice(offset, offset + count)
		if kind == 1 and image.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]): return false
		if kind == 2 and (image.slice(0, 4).get_string_from_ascii() != "RIFF" or image.slice(8, 12).get_string_from_ascii() != "WEBP"): return false
		if ImageBounds._source_dimensions(image) != size: return false
		size = Vector2i(maxi(size.x >> 1, 1), maxi(size.y >> 1, 1))
		offset += count
	return offset == bytes.size()
