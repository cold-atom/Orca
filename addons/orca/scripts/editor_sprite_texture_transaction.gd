@tool
extends "res://addons/orca/scripts/editor_scene_transaction.gd"

const Sprites = preload("res://addons/orca/scripts/sprite_texture_proposal.gd")
const SavedScene = preload("res://addons/orca/scripts/saved_scene_transform.gd")
const NativeScene = preload("res://addons/orca/scripts/editor_transform_transaction.gd")
const ImageBounds = preload("res://addons/orca/scripts/image_attachments.gd")
const MAX_CACHE_BYTES := 16 * 1024 * 1024
const MAX_RETAINED_TEXTURES := 128
# The Godot ResourceLoader cache does not index textures assigned with
# set_path_cache(). Track them while any scene or Undo action still owns them.
static var _retained_textures := {}
var _import: Dictionary
var _prior_import := {}
var _observed_saved_hash := ""
var _applied_at := 0


func build(proposal: Dictionary, image: Dictionary) -> Dictionary:
	_proposal = proposal.duplicate(true)
	var root := EditorInterface.get_edited_scene_root()
	if not is_instance_valid(root) or ClassDB.class_get_property(root, "scene_file_path") != proposal["filepath"]:
		return Sprites._failure("Use the exact saved path of the current Sprite2D scene tab before requesting an assignment.")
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
		return Contract._failure("This image needs a current Godot texture import with standard PNG/WebP cache data. Reimport it in Godot before assigning it.", "unsupported_texture")
	var previous: Texture2D = ClassDB.class_get_property(node, "texture")
	if previous != null and (previous.get_script() != null or ClassDB.class_get_api_type(previous.get_class()) != ClassDB.API_CORE):
		return Sprites._failure("The previous texture must be an ordinary Godot texture or empty.")
	var before_path := _texture_path(previous)
	_prior_import = _prior_import_revision(previous)
	var summary: Dictionary = proposal["scene_summary"]
	summary["before_texture"] = before_path if not before_path.is_empty() else previous.get_class() if previous != null else ""
	_before = _texture_snapshot(previous)
	proposal["no_changes"] = before_path == operation["texture_path"] and previous is CompressedTexture2D and _matches_import(previous, before_path, image)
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


func _matches_import(texture: CompressedTexture2D, source_path: String, image: Dictionary) -> bool:
	if texture.get_load_path() != _import["path"]: return false
	var retained: Dictionary = _retained_textures.get(texture.get_instance_id(), {})
	if retained.get("revision") != null and retained["texture"].get_ref() == texture:
		return retained["revision"] == _import
	# Godot's shared texture can still contain a previous import of this path.
	# Compare its native pixels when the renderer exposes them.
	if not ImageBounds._valid_dimensions(Vector2i(texture.get_size())): return false
	var live := texture.get_image()
	if live == null or not ImageBounds._valid_dimensions(live.get_size()): return false
	var candidate := CompressedTexture2D.new()
	if candidate.load(_import["path"]) != OK or candidate.get_size() != texture.get_size() or _import_identity(source_path, image) != _import:
		return false
	var imported := candidate.get_image()
	return imported != null and live.get_size() == imported.get_size() and live.get_format() == imported.get_format() \
		and live.has_mipmaps() == imported.has_mipmaps() and live.get_data() == imported.get_data()


func apply(proposal: Dictionary, authorization: Callable) -> String:
	_before_value = instance_from_id(_before["texture"]) if _before["texture"] != 0 else null
	var result := super.apply(proposal, authorization)
	_before_value = null
	_after_value = null
	if _applied and _applied_at == 0:
		_applied_at = Time.get_ticks_usec()
	return result


func revert(authorization: Callable) -> String:
	if not _applied: return "Conflict: This editor change was not applied."
	_before_value = instance_from_id(_before["texture"]) if _before["texture"] != 0 else null
	_after_value = instance_from_id(_after["texture"])
	var result := "Conflict: Godot no longer retains the reviewed textures."
	if (_before["texture"] == 0 or _before_value != null) and _after_value != null:
		result = super.revert(authorization)
	_before_value = null
	_after_value = null
	return result


func _validate_inverse_candidate() -> String:
	var path := _texture_path(_before_value)
	if path != _before["path"]:
		return "The prior texture path changed. Prepare a fresh texture assignment."
	if path.is_empty() or path.begins_with(str(_proposal["filepath"]) + "::"):
		return ""
	if _prior_import.is_empty() or _prior_import_revision(_before_value) != _prior_import:
		return "The previous external texture or its import revision could not be verified. Prepare a fresh texture assignment."
	return ""


func _prior_import_revision(texture: Texture2D) -> Dictionary:
	if not texture is CompressedTexture2D:
		return {}
	var path := _texture_path(texture)
	if not path.begins_with("res://") or path.contains("::"):
		return {}
	var image := Sprites._read_texture(path)
	if not image.get("success", false):
		return {}
	var revision := _import_identity(path, image)
	if revision.is_empty() or texture.get_load_path() != revision["path"]:
		return {}
	var retained: Dictionary = _retained_textures.get(texture.get_instance_id(), {})
	if retained.has("revision") and retained["texture"].get_ref() == texture and retained["revision"] != revision:
		return {}
	return revision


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
	var texture := _load_reviewed_texture(source_path, image, _import)
	if texture == null:
		return "The approved Godot texture cache could not be verified."
	if not _retain_undo_textures(_before_value, texture, _import):
		return "The retained editor texture limit was reached. Close scenes that no longer need their Undo history before assigning more textures."
	_after_value = texture
	_after = _texture_snapshot(texture)
	return ""


static func _load_reviewed_texture(path: String, image: Dictionary, revision: Dictionary) -> CompressedTexture2D:
	var texture := CompressedTexture2D.new()
	if texture.load(revision["path"]) != OK or _import_identity(path, image) != revision: return null
	texture.set_path_cache(path)
	return texture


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
	return {"success": true, "snapshot": _texture_snapshot(ClassDB.class_get_property(_node.get_ref(), "texture"))}


static func _texture_snapshot(texture: Texture2D) -> Dictionary:
	# Godot already owns the textures in the scene and Undo. The review keeps
	# identities so closing the tab can release its cache and texture memory.
	return {"texture": texture.get_instance_id() if texture != null else 0, "path": _texture_path(texture)}


static func retained_texture_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	for id in _retained_textures.keys():
		var texture: Texture2D = _retained_textures[id]["texture"].get_ref()
		if texture == null:
			_retained_textures.erase(id)
		else:
			var path := _texture_path(texture).get_slice("::", 0)
			if path.begins_with("res://") and path not in paths: paths.append(path)
	return paths


static func _retain_undo_textures(before: Texture2D, after: CompressedTexture2D, revision: Dictionary) -> bool:
	retained_texture_paths() # Prune freed textures before checking capacity.
	var before_id := before.get_instance_id() if before != null and _texture_path(before).begins_with("res://") else 0
	var track_before := before_id != 0 and not _retained_textures.has(before_id)
	if _retained_textures.size() + 1 + int(track_before) > MAX_RETAINED_TEXTURES:
		return false
	if track_before: _retained_textures[before_id] = {"texture": weakref(before)}
	var id := after.get_instance_id()
	_retained_textures[id] = {"texture": weakref(after), "revision": revision}
	after.changed.connect(func(): _retained_textures[id]["revision"] = null, CONNECT_ONE_SHOT)
	return true


func _safe_saved_snapshot(content: String) -> Dictionary:
	return {"success": content.sha256_text() == _observed_saved_hash, "snapshot": _after}


func applied_texture_target_id() -> int:
	var node: Node = _node.get_ref() if _node != null else null
	return node.get_instance_id() if _applied and is_instance_valid(node) else 0


func refresh_arguments() -> Dictionary:
	if not _applied or not _check_identity(false).is_empty() or _live_snapshot()["snapshot"] != _after:
		return {}
	if not _import_evidence_changed(): return {}
	var path: String = _proposal["filepath"]
	var disk := Sprites._read_scene(path)
	if not disk.get("success", false): return {}
	var operation: Dictionary = _proposal["operations"][0]
	return {"scene_path": path, "base_hash": disk["content"].sha256_text(),
		"node_path": operation["node_path"], "texture_path": operation["texture_path"]}


func _import_evidence_changed() -> bool:
	# Bounded notification evidence only. Review and Apply still validate the
	# full source and cache rather than trusting Godot's digest sidecar.
	var path: String = _proposal["operations"][0]["texture_path"]
	var cache: String = _import["path"]
	var digest := _read_bounded(cache.trim_suffix(".ctex") + ".md5", 256).get_string_from_ascii().split("\n")
	return 'source_md5="%s"' % _import["source_md5"] not in digest or 'dest_md5="%s"' % _import["dest_md5"] not in digest \
		or Sprites._texture_remap(path).get("sha256") != _import["import_settings"]


func matches_saved_startup(content: String, receipt: Dictionary) -> bool:
	if not _applied or not _check_identity(false).is_empty() or EditorContext.has_unsaved_file(_proposal["filepath"]): return false
	if _live_snapshot()["snapshot"] != _after: return false
	record_saved_state(receipt)
	if content.sha256_text() != _observed_saved_hash: return false
	var source_path: String = _proposal["operations"][0]["texture_path"]
	var image := Sprites._read_texture(source_path)
	return image.get("success", false) and image["sha256"] == _proposal["reference_hashes"].get(source_path) \
		and _import_identity(source_path, image) == _import


func record_saved_state(receipt: Dictionary) -> void:
	# A later Undo action can change other properties without changing which
	# texture the saved scene refers to. Revert still requires the exact history.
	if not _applied or receipt.get("captured_at", -1) < _applied_at or not _check_identity(false).is_empty() \
		or not _matches_save_identity(receipt) or _live_snapshot()["snapshot"] != _after:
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
	var stale := _import_evidence_changed()
	if EditorContext.has_unsaved_file(_proposal["filepath"]):
		return {"status": "applied_editor", "texture_import_stale": stale, "message": "The reviewed texture is present in the editor. Save pending; startup has not been verified."}
	var disk := Sprites._read_scene(_proposal["filepath"])
	if disk.get("success", false) and disk["content"].sha256_text() == _observed_saved_hash:
		return {"status": "saved_editor", "texture_import_stale": stale, "message": "The texture reference was verified in the saved scene. Startup has not been verified."}
	return {"status": "save_observed_editor", "texture_import_stale": stale, "message": "Godot reports the scene saved, but the saved texture reference has not been independently verified."}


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
	var remap := Sprites._texture_remap(path)
	if remap.get("paths") != PackedStringArray([cache]): return {}
	var digest := _read_bounded(cache_base + ".md5", 256).get_string_from_ascii().split("\n")
	var bytes := _read_bounded(cache, MAX_CACHE_BYTES)
	if not _valid_cache(bytes): return {}
	var md5 := HashingContext.new()
	md5.start(HashingContext.HASH_MD5)
	md5.update(bytes)
	var dest_md5 := md5.finish().hex_encode()
	if 'source_md5="%s"' % image["md5"] not in digest or 'dest_md5="%s"' % dest_md5 not in digest:
		return {}
	var sha256 := HashingContext.new()
	sha256.start(HashingContext.HASH_SHA256)
	sha256.update(bytes)
	return {"path": cache, "sha256": sha256.finish().hex_encode(), "source": image["sha256"], "import_settings": remap["sha256"],
		"source_md5": image["md5"], "dest_md5": dest_md5}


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
